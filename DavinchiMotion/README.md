# Davinchi Motion

A layer-based motion graphics and video editor for iPhone. Version 0.6.

## What's in this build

- **Projects home screen**: every project as a card with a thumbnail, plus New project (name, canvas size, frame rate, background), rename, duplicate and delete
- **Bigger preview** with a selection box; tap a layer on the preview to select it, drag to move, pinch to scale, twist to rotate
- **Layers**: video, image, text, shapes (square, rounded, circle, triangle, star, polygon, line) and vector drawings (freehand brush and a pen tool with draggable points)
- **Alight-style bottom box**: big tool buttons; tap Move, Colour, Effects, Style or Blend and it expands into a full panel with large controls
- **Keyframes on everything**, including every effect setting; tap a layer's icon in the timeline to show one row of keyframes per property, tap a diamond to jump to it, and use the ◆ arrows to step between keyframes
- **33 effects**: oscillate, shake, skew, mirror, strobe, wave warp, twirl, bulge, pinch, turbulent displace, kaleidoscope, glitch, RGB split, blur, directional blur, zoom blur, glow, sharpen, pixelate, halftone, posterize, crystallize, edges, comic, film grain, vignette, black & white, invert, hue shift, colourize, fill colour, drop shadow, outline
- **Colour grading**: exposure, contrast, saturation, temperature, tint, vibrance, hue, highlights, shadows, lift/gamma/gain colour wheels, a 5-point curve and .cube LUT import
- **16 blend modes**, anchor point, separate X/Y stretch
- **Text styling**: font style, weight, alignment, letter and line spacing, outline
- Undo/redo, autosave, export to MP4 saved to Photos
- **0.4**: drag the timeline to scrub (with momentum), hold a clip to move it; effect picker with a preview picture for every effect; canvas sheet with any resolution, frame rate, colour swatches, custom colours and image backgrounds; Alight-style vector shapes (tap to add points, drag to curve, blue handles); white keyframes that turn blue when selected, with delete; haptics, springy panels and smoother scrubbing

- **0.6**: oscillate with frequency/magnitude/angle; speed graphs on keyframes; Alight-style move pad (also moves vector points); light mode and transform style in Settings; save current frame to Photos; motion blur and chroma key effects; groups; fit/fill/stretch; audio layers, extract audio, beats (manual and automatic), 10 built-in sound effects, voice effects (deeper, higher, underwater, reverb, bass boost, phone, robot); background removal for photos; quick stroke and shadow buttons

## Building the IPA

You never need your certificate for this. GitHub builds an unsigned IPA and Feather signs it on your phone.

1. Create a new repository on GitHub. Public repos get free macOS build time without a cap; private repos have a limited monthly allowance.
2. Upload everything in this folder, keeping the folder structure. On github.com: **Add file → Upload files**, then drag the folder contents in.
3. Check that `.github/workflows/build.yml` made it. Some systems hide folders that start with a dot. If it's missing, use **Add file → Create new file**, type `.github/workflows/build.yml` as the name, and paste in the file's contents.
4. Open the **Actions** tab. A build starts on every upload. You can also pick "Build IPA" and press **Run workflow**.
5. When it goes green, open the run and download **DavinchiMotion-ipa** at the bottom. It's a zip with the `.ipa` inside.
6. On your phone, unzip it in the Files app, then import the `.ipa` into Feather and sign/install it with your certificate.

## If the build fails

Open the failed run. The summary page shows a **Compile errors** box. Copy everything in it and paste it to Claude.

## Project layout

- `Sources/Model` – project, layers, keyframes
- `Sources/Engine` – renderer, custom video compositor, composition builder
- `Sources/Editor` – editor state, undo, playback, import and export
- `Sources/UI` – the screens
- `project.yml` – XcodeGen project definition
- `.github/workflows/build.yml` – the cloud build
