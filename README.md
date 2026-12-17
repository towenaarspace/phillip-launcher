# Phillip Launcher

Play local Super Smash Bros. Melee matches against [Phillip II](https://github.com/vladfi1/slippi-ai). This independent launcher uses Slippi Dolphin and CPU inference through ONNX Runtime.

[Download a release](https://github.com/towenaarspace/phillip-launcher/releases) · [Model catalog](https://huggingface.co/vladfi/phillip-models) · [Report an issue](https://github.com/towenaarspace/phillip-launcher/issues)

## Before you play

Install and configure Slippi Launcher, run Melee once, and verify your controller works on port 1. You supply your own uncompressed NTSC-U 1.02 Melee ISO. Close any other Dolphin instance using the adapter.

### Mac

Download the Apple Silicon ZIP, extract it, and move **Phillip Launcher.app** to Applications. This is a locally signed test build without Apple notarization. It targets macOS 14 or later. Testing so far covers an M2 Max on macOS 27. The selected Slippi build may require Rosetta.

### Windows x64 (test build)

The Windows layout uses a portrait preview, a color menu and a Settings button. Use Settings for Data Management and Launch log. Files removed through the launcher go to the Recycle Bin.

Download the Windows ZIP and use **Extract All** into a short folder such as `C:\Games\Phillip`. Open **Phillip.exe**. Keep the engine folder next to it. The launcher is unsigned and bundles Python and ONNX Runtime. You may need the [Microsoft Visual C++ x64 runtime](https://aka.ms/vs/17/release/vc_redist.x64.exe). You do not need to install Python.

If auto-detection misses a custom Slippi install, open **Settings** and choose the Dolphin executable, the User folder containing Config, and your Melee ISO. The launcher stores settings, cached models and logs under `%LOCALAPPDATA%\Phillip II`. For testing reports, include your Windows version, Slippi build, controller type and the last relevant lines of Launch log.

## Start a match

1. Select the AI fighter and skill level. The matchup and reaction filters narrow the available models. A higher rating indicates a stronger model for that fighter.
2. Click **Play**. The launcher uses its bundled runtime and downloads the selected model when necessary. The first download requires internet access. Model files are checked against SHA-256 hashes in the selected catalog.
3. In Dolphin, join on port 1, choose your fighter and press Start. Select the stage in-game. Phillip controls port 2.
4. Use **Stop** in the launcher to end the session.

The two-frame Slippi input delay is separate from the AI's trained reaction delay. Settings lets you override the Dolphin executable, User folder, disc image and controller. Local play requires no Slippi login. The Mac launcher bundles the [Melee CSProject](https://github.com/AeonSSB/Melee-CSProject/tree/92b84b2574bba6409ed9fb7d4c20b55fc084451f) HD Melee pose portraits by AeonSSB and contributors. Portraits follow the selected fighter and costume. The 408 × 564 WebP files retain the original dimensions and transparency (cwebp quality 93). [Slippi](https://slippi.gg/) rank badges use Division III artwork for Bronze through Master and the Grand Master badge for GM, Super GM and legacy GM v1. Badges reflect model names, independent of matchup ratings.

Choose **Download** below the model list or right-click an uncached model and choose **Download model**. The Mac launcher verifies the file without opening Dolphin or requiring a disc image. Use **Stop** to cancel.

Switch on **Ranked Models Only** to show Bronze, Silver, Gold, Platinum, Diamond, Master, Grandmaster and Super Grandmaster. The filter remembers your preference. Turn it off to see legacy and matchup-specific models again.

Click a column heading to sort by model, update date, file size, cache status, delay or rating. Click again to reverse order. Updated shows the UTC date of the last Hugging Face file change for that exact model hash. If a file date is unavailable, the list shows a dash.

### Manage downloads

Open Settings and choose **Data Management** to see file sizes and total model storage across all fighters. **Open Models Folder** opens the cache in Finder. **Show in Finder** selects a specific file. You can also right-click a cached model in Local play.

**Move to Trash** on Mac or **Remove selected** on Windows asks for confirmation and moves just that file. Stop an active session before removing downloads. Finder changes are detected automatically. **Update Cache** rescans local files and checks for newer or incomplete downloads. Confirm the size to download them. Previous versions remain on disk. **Clear Cache** moves all listed models and partial downloads to Trash after confirmation. Preferences and Slippi files stay in place. If you delete a current model, it stays in the catalog and downloads again the next time you play it. Older versions outside the catalog may only be recoverable through Finder’s **Put Back** command.

### AI colors

Select a swatch on Mac or use the **AI color** menu on Windows. Phillip remembers a separate choice for each fighter. The circles approximate the main costume colors. Hover to see the costume name. For a mirror match, Melee reserves a costume already taken by the other player. Wait for the P2 color to settle before pressing Start.

Costume IDs follow the [Slippi character table](https://github.com/project-slippi/slippi-js/blob/a11acabbed5c991b6c8d461926b90ee01688b4ef/src/common/melee/characters.json). Labels also reference [Melee alternate costumes](https://www.ssbwiki.com/Alternate_costume_(SSBM)). Local selection reads both players’ costumes using the temporary profile’s menu reporting code and taps X or Y on port 2. See the [Melee menu implementation](https://github.com/doldecomp/melee/blob/cf1955f4cc84b60289d83509cea5031749318946/src/melee/mn/mncharsel.c) and the [menu data layout](https://github.com/doldecomp/melee/blob/cf1955f4cc84b60289d83509cea5031749318946/src/melee/mn/types.h). Run `python check_costumes.py` to simulate selection with the pinned backend. These tests do not run Dolphin.

### Checking for app updates

Click the white Fox beside Play to check GitHub for a newer stable release for your platform. If one is available, open the release page to download it. This check runs only when clicked and never installs software. Set CFBundleShortVersionString in Info.plist to match the release tag without the leading v before packaging.

### Keeping models current

Phillip checks the official Hugging Face index at startup and hourly while idle. Click **Refresh** for a check on demand. The count shows how many compatible models match the current filters out of the catalog total. The timestamp shows the last successful check in local time. Only metadata is requested during refresh. You can still play cached models while offline. A failed update keeps the last valid catalog or the bundled snapshot on first use.

New or changed model files are downloaded when you choose Download or Play. The launcher matches the selection by name and SHA-256, so an update cannot silently substitute different weights. Older cached files are retained.

The launcher copies the selected profile's saved Dolphin window layout and respects the fullscreen preference. If the saved display is disconnected, Dolphin may choose another screen. To change the saved layout, move the normal Slippi game window and close Dolphin normally, then start a new Phillip session.

### Data and troubleshooting

On macOS, the engine, cached models and latest launch log live in `~/Library/Application Support/Phillip II`. The launcher reads Slippi settings and uses temporary copies of selected configuration files, enabled Melee codes and the standard save. Check **Settings → Launch log** if startup fails. Remove personal file paths before sharing logs.

## Build from source

On an Apple Silicon Mac with Xcode, Git and uv installed, run `bash build.sh` from this directory. The first build fetches Python and dependencies. The app is written to the parent directory. The dependency archive is cached in `.build`. Run `bash runtime.sh` to regenerate it. Run `python check_profile.py` with the play dependencies installed to check the isolated profile without running Dolphin.

For Windows, run the **Windows build** workflow in GitHub Actions. It builds a portable x64 app from CPython 3.12, runs profile checks, launches the packaged GUI in test mode, and uploads the folder as a ZIP. The automated checks do not use a game image or a physical controller.

Slippi-AI is pinned to [4344e9d](https://github.com/vladfi1/slippi-ai/tree/4344e9d66452acd7789d3920ddfb985ade4f9df0). See [its MIT license](Slippi-AI-LICENSE). [libmelee](https://github.com/vladfi1/libmelee) 0.49.0 is distributed as a separate Python package under LGPL-3.0-only. The runtime retains package notices and Python source files. The bundled [model index](https://huggingface.co/vladfi/phillip-models/blob/main/index-v1.json) is a snapshot. Model weights, Dolphin, game images, saves and user profiles are excluded from the distribution.

This project is independent of Nintendo, Project Slippi and the Slippi-AI authors.

### Experimental Melee Unlocked support (macOS source build)

Slippi Dolphin remains the default. The selector beside Play also supports one local standalone Intel build of Melee Unlocked 1.0.19 on macOS 15+ with Rosetta. The game is not included. The adapter checks the exact host hash in unlocked.py because it implements only that host's ONNX calls. The YouGame installation and updater app are unsupported. Put the compatible MeleeUnlocked.app beside Phillip Launcher or choose it in Settings.

Choose a bot and fighter, then press Play. In local VS, use an SDL controller or keyboard on P1 and set P2 to CPU with the selected fighter. Pick a P1 matchup the model supports. Check for “Phillip is responding on port 2” after play starts. Without that message the game may be running a regular CPU. This build has no direct GameCube adapter support. Use Dolphin for adapter play or automatic costume selection.

Each offline session runs a temporary copy with its own settings, saves and replays. Changes are discarded on exit. The Intel adapter connects to the launcher's Apple Silicon ONNX Runtime via a private socket pair. ONNX Runtime headers are under Unlocked/include with license in Unlocked/ONNX-LICENSE.

After building, cache Diamond and run `bash Unlocked/check.sh /path/to/melee-unlocked-1.0.19/port` with the compatible app beside the launcher. This substitutes an AI-only probe in the temporary copy, feeds 90 synthetic frames and checks for controller responses. It does not test live gameplay.
