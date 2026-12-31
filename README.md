# ApertureXXI

**Aperture is rising from its ashes.** 🔥

Apple stopped developing Aperture in 2014, and many photographers never quite got over it. No modules, no detours: you sorted, organized and edited your pictures in one place, at the speed of thought. ApertureXXI brings that way of working back to the modern Mac.

This is a **complete rewrite, from scratch**. It contains no Aperture code: just Swift, Core Image, Metal, and a lot of affection for the original.

## Where we are heading

- **Your Aperture 3 libraries, alive again.** Open them and work right inside them. Aperture's own data is never modified.
- **One workspace.** Browse, rate, organize and edit without switching modules, and with the same interface in full screen.
- **Originals are sacred.** All editing is non-destructive.
- **Serious image quality.** RAW support through macOS, with editing computed in 32-bit float per channel.
- **Familiar keys.** Aperture's shortcuts by default, all configurable.
- **Yours.** Local, no account, no subscription, free software.

## Where we are today

Early days! You can import folders or open Aperture 3.6 libraries, browse them in a grid and a zoomable viewer, add ratings, flags, color labels and keywords, and search or filter by any of them. In an Aperture library, your changes go to a separate folder inside it. Albums, editing and export are still to come. **Please don't trust it with your only copy of anything yet.**

## Build it

You need a recent Xcode (developed with Xcode 27). The app targets macOS 12.4 and later, on Intel and Apple Silicon.

Open `ApertureXXI.xcodeproj` and press ⌘R. To run the tests:

```sh
cd Packages/ApertureKit && swift test
```

The [functional specs](docs/SPEC.md) and [implementation notes](docs/IMPLEMENTATION.md) are in French.

## Join in

Still keeping an old Mac around just for Aperture? You are exactly who this is for. Ideas, bug reports and pull requests are welcome.

## License

[GNU GPL v3](LICENSE).

ApertureXXI is an independent project, not affiliated with or endorsed by Apple Inc. Aperture, Mac and macOS are trademarks of Apple Inc. "ApertureXXI" is a working title and may change.
