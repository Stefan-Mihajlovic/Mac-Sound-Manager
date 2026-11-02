# Mixer icon

Source: `Resources/SoundManager.icon` — editable in Apple Icon Composer.

Eight vector layers in four groups:
- Recessed rails: three tracks.
- Channel levels: cyan, blue and amber volume fills, each a separate SVG.
- Glass faders: three independently editable slider handles.
- Grip highlights: small horizontal marks on the handles.

The light blue-white background, glass highlights, translucency, blur, refraction and shadows are rendered by Icon Composer. Default and Dark appearances were inspected in Icon Composer. No generated bitmap is part of the icon package.

Run `bash scripts/export-icon.sh` after changes to refresh the preview and Dock fallback. The app adds a transparent 10% inset to the fallback at runtime for consistent Dock sizing.
