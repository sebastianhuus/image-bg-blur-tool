# Blur Grain

A small native macOS app: drop an image, get a heavily blurred version with a fine film-grain texture on top — the "social media post background" look. Two sliders control blur and grain; **Save…** exports the full-resolution result as PNG or JPEG.

Built with Swift, SwiftUI and Core Image, compiled with `swiftc` — no Xcode project needed (the Xcode command-line tools are enough).

```sh
./build.sh                  # builds build/Blur Grain.app
open "build/Blur Grain.app"
tests/run.sh                # headless check of the blur/grain pipeline; sample images land in build/test-output
```

Layout: `Sources/Processor.swift` is the image pipeline (no UI), `Sources/App.swift` is the window. Project specs live in `.spox/`.
