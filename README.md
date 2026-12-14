# Phillip II Launcher

Play local Super Smash Bros. Melee matches against [Phillip II](https://github.com/vladfi1/slippi-ai). This independent launcher uses Slippi Dolphin and CPU inference through ONNX Runtime.

[Download a release](https://github.com/towenaarspace/phillip-launcher/releases) · [Model catalog](https://huggingface.co/vladfi/phillip-models) · [Report an issue](https://github.com/towenaarspace/phillip-launcher/issues)

## Before you play

Install and configure Slippi Launcher, run Melee once, and verify your controller works on port 1. You supply your own uncompressed NTSC-U 1.02 Melee ISO. Close any other Dolphin instance using the adapter.

### Mac

Download the Apple Silicon ZIP, extract it, and move **Phillip II.app** to Applications. This is a locally signed test build without Apple notarization. It targets macOS 14 or later. Testing so far covers an M2 Max on macOS 27. The selected Slippi build may require Rosetta.

### Windows x64

Download the Windows ZIP and use **Extract All** into a short folder such as `C:\Games\Phillip`. Open **Phillip.exe**. Keep the engine folder next to it. The launcher is unsigned and bundles Python and ONNX Runtime. You may need the [Microsoft Visual C++ x64 runtime](https://aka.ms/vs/17/release/vc_redist.x64.exe). You do not need to install Python.

If auto-detection misses a custom Slippi install, open **Settings** and choose the Dolphin executable, the User folder containing Config, and your Melee ISO. The launcher stores settings, cached models and logs under `%LOCALAPPDATA%\Phillip II`. For testing reports, include your Windows version, Slippi build, controller type and the last relevant lines of Launch log.

## Start a match

1. Select the AI fighter and skill level. The matchup and reaction filters narrow the available models. A higher rating indicates a stronger model for that fighter.
2. Click **Play**. The launcher uses its bundled runtime and downloads the selected model when necessary. The first download requires internet access. Model files are checked against SHA-256 hashes in the bundled catalog.
3. In Dolphin, join on port 1, choose your fighter and press Start. Select the stage in-game. Phillip controls port 2.
4. Use **Stop** in the launcher to end the session.

The two-frame Slippi input delay is separate from the AI's trained reaction delay. Settings lets you override the Dolphin executable, User folder, disc image and controller. The connect code in the header is a local display preference. It does not change your Slippi login or start online play.

Click a column heading to sort by model, update date, file size, cache status, delay or rating. Click again to reverse order. Updated shows the UTC date of the last Hugging Face file change for that exact model hash. The catalog is bundled, so sorting works offline. Run `python update_dates.py` in the source directory to refresh metadata before rebuilding.

The launcher copies the selected profile's saved Dolphin window layout and respects the fullscreen preference. If the saved display is disconnected, Dolphin may choose another screen. To change the saved layout, move the normal Slippi game window and close Dolphin normally, then start a new Phillip session.

### Data and troubleshooting

On macOS, the engine, cached models and latest launch log live in `~/Library/Application Support/Phillip II`. The launcher reads Slippi settings and uses temporary copies of selected configuration files, enabled Melee codes and the standard save. Check **Launch log** if startup fails. Remove personal file paths before sharing logs.

## Build from source

On an Apple Silicon Mac with Xcode, Git and uv installed, run `bash build.sh` from this directory. The first build fetches Python and dependencies. The app is written to the parent directory. The dependency archive is cached in `.build`. Run `bash runtime.sh` to regenerate it. Run `python check_profile.py` with the play dependencies installed to check the isolated profile without running Dolphin.

For Windows, run the **Windows build** workflow in GitHub Actions. It builds a portable x64 app from CPython 3.12, runs profile checks, launches the packaged GUI in test mode, and uploads the folder as a ZIP. The automated checks do not use a game image or a physical controller.

Slippi-AI is pinned to [4344e9d](https://github.com/vladfi1/slippi-ai/tree/4344e9d66452acd7789d3920ddfb985ade4f9df0). See [its MIT license](Slippi-AI-LICENSE). [libmelee](https://github.com/vladfi1/libmelee) 0.49.0 is distributed as a separate Python package under LGPL-3.0-only. The runtime retains package notices and Python source files. The [model index](https://huggingface.co/vladfi/phillip-models/blob/main/index-v1.json) is a snapshot. Model weights, Dolphin, game images, saves and user profiles are excluded from the distribution.

This project is independent of Nintendo, Project Slippi and the Slippi-AI authors.
