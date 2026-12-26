# Universal Silent Aim

Self-contained Luau silent aim for Roblox.

## Files

- `UniversalSilentAim.lua` — current silent aim source (no UI, RightAlt toggle).
- `UniversalSilentAim_Linoria.lua` — Linoria UI build (two tabs, themes, binds, rounded dark UI).
- `Linoria/Library.lua` — Linoria UI Library source, mirrored from violin-suzutsuki/LinoriaLib.

## Configuration

Edit the `Configuration` table at the top:

- `Aiming.Enabled` — start enabled.
- `Aiming.SilentAimMethod` — `Raycast`, `FindPartOnRay`, `FindPartOnRayWithIgnoreList`, `FindPartOnRayWithWhitelist`, or `Mouse`.
- `Aiming.TargetPart` — `Head`, `HumanoidRootPart`, or `Random`.
- `FOV.ShowCircle` — animated dot ring.
- `FOV.Radius` — clamped 60..250.
- `FOV.RingColor` — dot ring color.

Settings save per place to `UniversalSilentAim/<PlaceId>.json`.

Toggle with `RightAlt`. Reload with a stable label so metamethod hooks never stack.
