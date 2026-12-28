#!/usr/bin/env python3
"""Download a DropMeFiles share through its normal web interface.

CAPTCHA is not bypassed. The workflow fails visibly if DropMeFiles requires
human verification or the share is unavailable.
"""
from __future__ import annotations

import os
import re
import sys
from pathlib import Path
from urllib.parse import urlparse

from playwright.sync_api import TimeoutError as PlaywrightTimeoutError
from playwright.sync_api import sync_playwright

MAX_BYTES = int(os.environ.get("MAX_DOWNLOAD_BYTES", str(2 * 1024**3)))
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
        or parsed.username or parsed.password
        or not SHARE_RE.fullmatch(parsed.path)
        or parsed.query or parsed.fragment
    ):
        fail("Expected a DropMeFiles URL such as https://dropmefiles.com/ABCDE")
    return f"https://dropmefiles.com{parsed.path}"


def captcha_present(page) -> bool:
    frames = page.locator(
        'iframe[src*="recaptcha"], iframe[title*="reCAPTCHA" i], iframe[src*="hcaptcha"]'
    )
    if any(frames.nth(i).is_visible() for i in range(min(frames.count(), 5))):
        return True
    for phrase in ("подтвердите, что вы не робот", "please confirm that you are not a robot"):
        if page.get_by_text(re.compile(re.escape(phrase), re.I)).count():
            return True
    return False


def main() -> None:
    share_url = validate_share_url(os.environ.get("DROPMEFILES_URL", ""))
    password = os.environ.get("DROPMEFILES_PASSWORD", "")
    output = Path(os.environ.get("OUTPUT_DIR", "incoming"))
    output.mkdir(parents=True, exist_ok=True)

    with sync_playwright() as p:
        browser = p.chromium.launch(headless=True)
        context = browser.new_context(accept_downloads=True, locale="en-US")
        page = context.new_page()
        page.set_default_timeout(20_000)
        try:
            response = page.goto(share_url, wait_until="domcontentloaded", timeout=60_000)
            if response is not None and response.status >= 400:
                fail(f"DropMeFiles returned HTTP {response.status}")
            page.wait_for_timeout(4000)
            if captcha_present(page):
                fail("DropMeFiles CAPTCHA detected; automatic bypass is not attempted.")

            password_input = page.locator('input[type="password"]:visible')
            if password_input.count():
                if not password:
                    fail("The share requires a password.")
                password_input.first.fill(password)
                password_input.first.press("Enter")
                page.wait_for_timeout(3000)
                if captcha_present(page):
                    fail("DropMeFiles CAPTCHA detected after password entry.")
                if page.locator('input[type="password"]:visible').count():
                    fail("DropMeFiles did not accept the supplied password.")

            try:
                page.wait_for_function(
                    """() => [...document.querySelectorAll('a,button,[role="button"]')]
                    .some(e => /download|скачать/i.test((e.innerText || '') + ' ' + (e.className || '')))""",
                    timeout=30_000,
                )
            except PlaywrightTimeoutError:
                pass

            controls = page.locator(
                'a.fileDownload:visible, button:visible, a:visible, [role="button"]:visible'
            )
            downloaded = None
            last_error = None
            for i in range(min(controls.count(), 30)):
                item = controls.nth(i)
                try:
                    label = (item.inner_text(timeout=2000) or "") + " " + (item.get_attribute("class") or "")
                    if not re.search(r"download|скачать", label, re.I):
                        continue
                    with page.expect_download(timeout=120_000) as info:
                        item.click(timeout=10_000)
                    downloaded = info.value
                    break
                except Exception as exc:
                    last_error = exc
                    if captcha_present(page):
                        fail("DropMeFiles CAPTCHA detected during download.")
            if downloaded is None:
                fail(f"No download started. Last error: {last_error}")

            name = Path(downloaded.suggested_filename or "gold-valley-run.zip").name
            destination = output / name
            downloaded.save_as(str(destination))
            if not destination.is_file() or destination.stat().st_size == 0:
                fail("Downloaded file is empty.")
            if destination.stat().st_size > MAX_BYTES:
                destination.unlink(missing_ok=True)
                fail(f"Download exceeds configured limit of {MAX_BYTES} bytes.")
            with destination.open("rb") as stream:
                header = stream.read(1024).lstrip().lower()
            if header.startswith(b"<!doctype html") or header.startswith(b"<html"):
                destination.unlink(missing_ok=True)
                fail("Received an HTML page instead of an archive.")
            print(f"DOWNLOAD_OK={destination}")
            print(f"DOWNLOAD_SIZE={destination.stat().st_size}")
        finally:
            context.close()
            browser.close()


if __name__ == "__main__":
    main()
