# Arcade Racing

A personal arcade-driving prototype made with Godot 4.8.

## Current build

- Procedural canyon road with a sequence of bends, hairpins, cliff walls, intermittent barriers and a start/finish.
- Third-person chase camera with speed-sensitive field of view.
- Three different handling presets and distinct placeholder body shapes:
  - Mazda RX-7 FD — lighter and more agile.
  - Dodge Challenger — heavier, powerful and less eager to turn.
  - BMW M3 GTR E46 — balanced, track-focused grip.
- Custom arcade driving model: acceleration, braking, reverse, speed-sensitive steering, lateral grip, handbrake drift and recovery.
- Speed, gear, RPM-style bar, race timer and route progress HUD.
- One timed point-to-point canyon run.
- Procedurally generated engine and tyre audio (prototype sound, not sampled vehicle recordings).

The cars and canyon are currently built from procedural placeholder geometry. They are intentionally functional placeholders, not final-quality vehicle models or a finished environment art pass.

## Controls

| Input | Action |
|---|---|
| W / Up | Accelerate |
| S / Down | Brake / reverse |
| A / Left | Steer left |
| D / Right | Steer right |
| Space | Handbrake |
| R | Restart from the start |
| Escape | Return to vehicle selection |

## Run

Open this folder in Godot 4.8 and press F6/F5, or run the Main.tscn scene.

## Development priorities

Driving feel comes first. The handling is an original arcade model, taking broad inspiration from classic arcade street racing rather than reproducing another game's physics or content.

## Validation

GitHub Actions runs a headless import/parse check and a short headless main-scene launch on pushes and pull requests.
