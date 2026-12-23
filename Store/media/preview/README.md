# App Store preview

A 25.5-second App Store preview for Browsify, made entirely from code. No video editor, stock footage or recorded music.

```bash
make -C Store/media/preview
```

This writes `/tmp/coder-browsify/browsify-motion-preview.mp4`. Use `OUT=/path/to/file.mp4` to write somewhere else.

Needs a logged-in Mac desktop session, Xcode 26+, `brew install ffmpeg`, and Safari, Google Chrome and Brave Browser (for their icons).

The capture step holds keyboard focus for a few seconds, so don't type or click until it finishes. If it loses focus, it stops with an error; run `make` again.

## How it works

1. `Capture.swift` compiles the app's own views with `DEBUG` and `--demo-data`, and saves them as 3x images. It never reads real browser profiles, rules or settings: each run gets its own bundle identifier, and its preferences are deleted afterwards. The windows sit just off the screen edge. ScreenCaptureKit reads them through `SCShareableContent.currentProcess`, which covers only the capture tool's own windows and, per Apple's documentation, needs no Screen Recording permission.

   It also sends each demo link through Browsify's real rules and `URLHandler`, and stops if the browser, profile or app differs from what the film shows. Zoom, Teams and Slack are stand-ins that record the link; nothing opens.
2. `Film.swift` draws every frame from those images. `Cut` holds the scene times.
3. `Soundtrack.swift` synthesizes the stereo track, timed to the same scenes.
4. The `Makefile` renders frames in parallel and encodes them for App Store Connect: 1920×1080, 30 fps, H.264 High 4.0 at about 11 Mbps, 256 kbps AAC.

The demo links are in `Story.swift`.

## Checking changes

```bash
make -C Store/media/preview stills T="5 12.5 25"
```

This draws single frames, at the given seconds, into `build/stills`. If an app screen changes layout, check the highlights: their positions in `Film.swift` are measured from the captured windows.
