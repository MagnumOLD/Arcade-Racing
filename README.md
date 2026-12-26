# Arcade Racing

A small personal arcade-driving prototype built with Godot 4.8.

## Current prototype

- Procedural canyon test road and surrounding rock walls.
- Third-person chase camera.
- Three selectable handling presets: Mazda RX-7 FD, Dodge Challenger, BMW M3 GTR.
- Arcade driving model with acceleration, braking, reverse, speed-sensitive steering, handbrake and controllable drift.
- Basic speed / gear / tachometer HUD.

The first pass uses procedural placeholder geometry so the project can be driven immediately without waiting for external vehicle or environment assets. Replace the placeholders with properly licensed models and environment assets as the project develops.

## Controls

- W / Up: accelerate
- S / Down: brake / reverse
- A / D or Left / Right: steer
- Space: handbrake
- R: reset car
- Escape: return to the vehicle selection menu

## Run

Open the project folder in Godot 4.8 and run the project (F6/F5).

## Development priorities

Driving feel comes first. The handling is an original arcade model, primarily inspired by the responsiveness and drift balance of classic arcade street racers. No existing game's branding or assets are included.
