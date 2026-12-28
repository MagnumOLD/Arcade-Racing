#!/usr/bin/env python3
"""Download a DropMeFiles share through its normal browser interface.

CAPTCHA is never solved or bypassed.
"""
from __future__ import annotations

import os
import re
import sys
from pathlib import Path
from urllib.parse import urlparse

from playwright.sync_api import TimeoutError as PlaywrightTimeoutError
from playwright.sync_api import sync_playwright

MAX_BYTES = int(os.environ.get("MAX_DOWNLOAD_BYTES", str(9 * 1024**3)))
SHARE_RE = re.compile(r"^/[A-Za-z0-9]{5}(?:/[^/]*)?/?$")


def fail(message: str) -> None:
    print(f"ERROR: {message}", file=sys.stderr)
    raise SystemExit(1)


def validate_share_url(value: str) -> str:
    parsed = urlparse(value.strip())
    if (
        parsed.scheme != "https"
        or parsed.hostname not in {"dropmefiles.com", "www.dropmefiles.com"}
        or parsed.port not in (None, 443)
        or parsed.username
        or parsed.password
        or not SHARE_RE.fullmatch(parsed.path)
        or parsed.query
        or parsed.fragment
    ):
        fail("Expected https://dropmefiles.com/ABCDE with a five-character share code.")
    return f"https://dropmefiles.com{parsed.path}"


def visible(locator) -> bool:
    try:
        return locator.count() > 0 and locator.first.is_visible()
    except Exception:
        return False


def captcha_present(page) -> bool:
    frames = page.locator(
        'iframe[src*="recaptcha"], iframe[title*="reCAPTCHA" i], '
        'iframe[src*="hcaptcha"]'
    )
    if any(frames.nth(i).is_visible() for i in range(min(frames.count(), 5))):
        return True
    for phrase in ("confirm that you are not a robot", "подтвердите, что вы не робот"):
        if visible(page.get_by_text(re.compile(re.escape(phrase), re.I))):
            return True
    return False


def visible_download_controls(page) -> list:
    candidates = [
        page.locator("a.fileDownload:visible"),
        page.locator("button:visible").filter(has_text=re.compile(r"download|скачать", re.I)),
        page.locator("a:visible").filter(has_text=re.compile(r"download|скачать", re.I)),
        page.locator('[role="button"]:visible').filter(has_text=re.compile(r"download|скачать", re.I)),
        page.get_by_text(re.compile(r"^\\s*(download|скачать)\\s*$", re.I)),
    ]
    result, seen = [], set()
    for locator in candidates:
        try:
            for i in range(min(locator.count(), 20)):
                item = locator.nth(i)
                if item.is_visible():
                    key = item.evaluate(
                        "(el) => el.tagName + ':' + (el.id || '') + ':' + "
                        "(el.className || '') + ':' + (el.textContent || '').trim()"
                    )
                    if key not in seen:
                        seen.add(key)
                        result.append(item)
        except Exception:
            continue
    return result


def main() -> None:
    share_url = validate_share_url(os.environ.get("DROPMEFILES_URL", ""))
    password = os.environ.get("DROPMEFILES_PASSWORD", "")
    output_dir = Path(os.environ.get("OUTPUT_DIR", "incoming"))
    output_dir.mkdir(parents=True, exist_ok=True)

    with sync_playwright() as p:
        browser = p.chromium.launch(headless=True)
        context = browser.new_context(accept_downloads=True, locale="en-US")
        page = context.new_page()
        page.set_default_timeout(15_000)
        try:
            response = page.goto(share_url, wait_until="domcontentloaded", timeout=60_000)
            if response is not None and response.status >= 400:
                fail(f"DropMeFiles returned HTTP {response.status}.")
            page.wait_for_timeout(5000)
            if captcha_present(page):
                fail("DropMeFiles presented CAPTCHA. Download stopped; CAPTCHA is not bypassed.")

            password_inputs = page.locator('input[type="password"]:visible')
            if password_inputs.count():
                if not password:
                    fail("This share requires a password; provide the workflow Password input.")
                password_inputs.first.fill(password)
                password_inputs.first.press("Enter")
                page.wait_for_timeout(4000)
                if captcha_present(page):
                    fail("CAPTCHA appeared after password entry; download stopped.")
                if page.locator('input[type="password"]:visible').count():
                    fail("DropMeFiles rejected the password or the share is unavailable.")

            try:
                page.wait_for_function(
                    """() => [...document.querySelectorAll('a,button,[role="button"]')]
                      .some(e => /download|скачать/i.test((e.innerText || '') + ' ' + (e.getAttribute('class') || '')))""",
                    timeout=30_000,
                )
            except PlaywrightTimeoutError:
                pass
            if captcha_present(page):
                fail("DropMeFiles presented CAPTCHA. Download stopped.")

            controls = visible_download_controls(page)
            if not controls:
                title = (page.title() or "").strip()
                body = re.sub(r"\\s+", " ", page.locator("body").inner_text()[:700]).strip()
                fail(f"No download control found. Title={title!r}; page={body!r}")

            downloaded, last_error = None, None
            for control in controls:
                try:
                    with page.expect_download(timeout=120_000) as download_info:
                        control.click(timeout=10_000)
                    downloaded = download_info.value
                    break
                except Exception as exc:
                    last_error = exc
                    if captcha_present(page):
                        fail("CAPTCHA appeared during download; download stopped.")
            if downloaded is None:
                fail(f"Could not start browser download: {last_error}")

            filename = Path(downloaded.suggested_filename or "dropmefiles-download").name
            if filename in {"", ".", ".."}:
                filename = "dropmefiles-download"
            destination = output_dir / filename
            downloaded.save_as(str(destination))
            if not destination.is_file() or destination.stat().st_size == 0:
                fail("Downloaded file is empty or missing.")
            if destination.stat().st_size > MAX_BYTES:
                destination.unlink(missing_ok=True)
                fail(f"Downloaded file exceeds {MAX_BYTES} bytes.")
            with destination.open("rb") as stream:
                header = stream.read(1024).lstrip().lower()
            if header.startswith(b"<!doctype html") or header.startswith(b"<html"):
                destination.unlink(missing_ok=True)
                fail("Received an HTML page instead of an archive.")

            print(f"DOWNLOAD_OK={destination}")
            print(f"DOWNLOAD_SIZE={destination.stat().st_size}")
            print(f"DOWNLOAD_NAME={destination.name}")
        finally:
            context.close()
            browser.close()


if __name__ == "__main__":
    main()
