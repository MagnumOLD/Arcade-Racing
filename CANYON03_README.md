# Arcade Racing — Canyon03

Open this folder in Godot 4.8 and run the project (F5). The original Arcade Racing vehicle selection, driving model, chase camera, audio and HUD are retained; the placeholder canyon has been replaced by the recovered Canyon03 scene.

## Controls
- W / Up: accelerate
- S / Down: brake / reverse
- A / Left and D / Right: steer
- Space: handbrake
- R: restart at Canyon03 start
- Escape: return to vehicle selection

The start position, heading and 149-point route centerline are loaded from the recovered Canyon03 source audit. The original road Colmesh is the drivable collision surface; recovered scenery and reconstructed ground use the scenery collision layer.

The automated headless check verifies project import, scene startup and initial forward movement. It does not replace a complete manual start-to-finish drive. Please perform that drive and report any road, terrain, collision, visual or progression problems.
