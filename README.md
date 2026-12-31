# Blur Grain

I came across a fun Reddit post where someone asked how to make a specific effect. [Link](https://www.reddit.com/r/web_design/comments/1y8jd9x/what_is_the_best_way_to_create_backgrounds_like/)

Wanted to whip up my own little tool to achieve the same effect.

![example images](./res/collage.png)

A small native macOS app: drop an image, get a heavily blurred version with a fine film-grain texture on top — the "social media post background" look. Two sliders control blur and grain; **Save…** exports the full-resolution result as PNG or JPEG.

![ui screenshot](./res/SCR-20261231-sgfp.png)


Built with Swift, SwiftUI and Core Image, compiled with `swiftc` — no Xcode project needed (the Xcode command-line tools are enough).

```sh
./build.sh                  # builds build/Blur Grain.app
open "build/Blur Grain.app"
tests/run.sh                # headless check of the blur/grain pipeline; sample images land in build/test-output
```

Layout: `Sources/Processor.swift` is the image pipeline (no UI), `Sources/App.swift` is the window. Project specs live in `.spox/`.
