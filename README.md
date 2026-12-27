# kiri-screenshot

Lossless PNG screenshots with the phone's own buttons, as a sandboxed **Lua 5.4.9** extension for [Kirizuku](https://github.com/kasimeka/kirizuku). HyperOS and MIUI save compressed JPEGs; this saves what is on the screen, in `DCIM/Screenshots`.

It needs Kirizuku 2.6.0 or newer, with the service running. It uses the public [extension API](https://github.com/kasimeka/kirizuku/blob/main/docs/lua-extensions.md) and nothing else, and replaces [shizuku-screenshot](https://github.com/kasimeka/shizuku-screenshot).

## Installing

Download `fxckmiui-screenshot.zip` from the [latest release](https://github.com/kasimeka/kiri-screenshot/releases/latest) and open it with Kirizuku, or add this repository in **Extensions -> Manage extensions**. Then open **Screenshot**, turn on the switch and choose **Always allow**.

## What the buttons do

- **Power and volume down** takes a PNG. The phone's own screenshot waits meanwhile: it only comes when you hold the buttons for 3 seconds, which also works if Kirizuku was killed. Turning the switch off puts the usual timing back. On newer Android versions (17 is one, 15 is not) only a service started with root may do that; without it you get both screenshots, and the extension says so.
- **Volume up and volume down** takes a PNG too, and the volume may move one step.

A notification with a preview and buttons to share and edit the picture, a band of light down the screen and the shutter sound tell you that it worked; each has a switch, and none is in the picture.

Each button alone does what it always did. Apps that forbid screenshots come out black.

## Structure

- `manifest.lua` — what Kirizuku reads about the extension.
- `init.lua` — the screen and the press; the texts are in `src/strings/` (English and simplified Chinese).
- `test.lua` — stays out of the package.
- `scripts/build-zip.sh` — packages the extension into `dist/fxckmiui-screenshot.zip`, a zip.

## Cutting a release

Raise the version in `manifest.lua`, then push it as a tag: `v1.0.0` for version 1.0.0.
