All notable changes to ReaTC — the REAPER timecode bridge for lighting and media — will be documented here.
Format: [Keep a Changelog](https://keepachangelog.com/en/1.0.0/).
Versioning: `MAJOR.MINOR.PATCH[-PRE]` per [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

| Example         | When             | Bump      |
|-----------------|------------------|-----------|
| `2.0.0`         | Breaking changes | **MAJOR** |
| `1.1.0`         | New features     | **MINOR** |
| `1.0.1`         | Bug fixes        | **PATCH** |
| `X-X-X-beta-1`  | Pre-release      | **PRE**   |
--------------------------------------------------

# ReaTC Changelog

## [Unreleased]

## [1.3.0-beta-3] - 2026-12-15

### Changed

- **Art-Net and OSC are sent natively by the ReaTC extension** — the C++ extension now exports a ReaScript API (`ReaTC_SetTC`, `ReaTC_SetArtNetOutput`, `ReaTC_SetOSCOutput`, `ReaTC_GetPacketCount`, `ReaTC_GetLastError`, `ReaTC_GetLastWarning`, `ReaTC_ListInterfaces`, `ReaTC_GetVersion`) and sends UDP directly from REAPER. No Python, no subprocesses, no console windows; settings changes apply on the next packet. The extension is now **required** for network output — the UI shows "ReaTC extension not loaded" without it, and warns when the extension and script versions differ
- **Python is only needed for Bake LTC** — the main script no longer looks for Python at startup
- **Interface list** shows only adapters that are up

### Removed

- `reatc_artnet.py`, `reatc_osc.py`, `reatc_netdiscover.py` Python daemons (packet tests ported to C++: `src/extension/tests/test_packets.cpp`, run in CI)

### Added

- **Fake-broadcast warning** — Art-Net and OSC settings warn when a destination looks like a broadcast (`x.y.z.255`) but is not the broadcast address of the bound / matching interface (e.g. `10.101.6.255` on a `/8` network), since such packets are silently dropped

### Fixed

- **Windows: Art-Net / OSC output never started** — `cmd.exe` quote stripping mangled the daemon command line; the UI showed "Running" with 0 packets sent
- **Windows: Interface list empty** — network interface discovery failed for the same reason; it now runs via `reaper.ExecProcess`
- **Windows: Bake LTC failed** — LTC generation used the same broken quoting; now runs via `reaper.ExecProcess`, and the output folder is created with `RecursiveCreateDirectory`
- **Windows: slow script start and console popups** — Python detection now uses `reaper.ExecProcess` (no console window, ~50 ms instead of ~6 s), tries `python` / `py` before the Microsoft Store `python3` stub, and no longer probes Unix paths
- **Daemon restarts while typing** — editing an IP, port, address, Stream ID or interface restarts the daemon once, 0.75 s after the last change, instead of on every keystroke
- **Art-Net / OSC skipped every other frame** — packets were sent from the ~30 Hz script loop with a one-frame throttle, so at 25 fps they went out every ~60 ms (16–17 per second). The extension now sends from its own thread, one packet per frame on the frame boundary, phase-locked to the JSFX (exact sub-frame phase for the Timeline source). While paused nothing is sent (a locate while stopped sends the new frame once)
- **macOS: deployment target ignored** — `CMAKE_OSX_DEPLOYMENT_TARGET` was set after `project()`, so the extension required the build machine's macOS version instead of 10.15 (Intel) / 11.0 (Apple Silicon)
- **MTC output running at half speed** — the quarter-frame generator advanced one frame per 8-piece cycle instead of two (8 quarter-frames span 2 frames per SMPTE 12M); this v1.1.1 fix had been lost on the 1.3 branch

## [1.3.0-beta-2] - 2026-11-12

### Added

- **Art-Net Stream ID** — set the Art-Net 4 TimeCode Stream ID (0-255, default `0` = master) in Settings → Art-Net Output; written to byte 13 of the ArtTimeCode packet so receivers can tell multiple timecode streams apart
- **Region name display** — in Region Timeline mode the JSFX shows the current region's name under the timecode in larger window sizes (long names are truncated with an ellipsis); the script's status line shows it too

## [1.3.0-beta-1] - 2026-11-12

### Added

- **Preferred IP + Interface override for network outputs** — Art-Net and OSC settings gained a gma3-style "Preferred IP" CIDR field (e.g. `10.0.0.0/8`) and an Interface combo; the daemon's sending socket binds to the local NIC whose IP falls inside the Preferred IP range, or to an explicitly chosen interface when subnets overlap
- **Art-Net multi-unicast** — Art-Net "Destination IP" now accepts a comma-separated list (e.g. `192.168.0.50, 192.168.0.51`) and sends the same TimeCode packet to each target
- **Region Timeline mode** — Timeline source can output TC relative to the current region's start; toggled with the ABS / RGN button on the JSFX Timeline row (new *Timeline Mode* parameter), with start TC and optional hours = region number in the script's Settings → Region Timeline; region list is synced from the Lua script to the JSFX via gmem
- **`reatc_netdiscover.py`** — locale-independent IPv4 interface enumeration daemon; on Windows uses `iphlpapi.GetAdaptersAddresses` via ctypes (works regardless of system language), parses `ifconfig` on macOS

### Fixed

- **MTC output with TC Offset** — Timeline-source MTC drift correction now compares against the output TC (after offset) instead of the raw play position, so a non-zero offset no longer forces a resync every two frames

## [1.2.1] - 2026-04-04

### Changed

- **Local build naming** — `make all` / `make install` now names the extension binary with architecture suffix matching CI artifacts (e.g. `reaper_reatc-arm64.dylib`)

### Fixed

- **LTC extended hours** — accept LTC timecode with hours 0-39 (full BCD range); REAPER and some systems output hours >= 24 which were previously rejected
- **Duplicate extension loading** — C++ extension no longer fatally exits when action IDs are already registered (e.g. local + ReaPack install coexisting); logs a warning instead

## [1.2.0] - 2026-04-04

### Added

- **Open Script button in JSFX** — launch the Lua script directly from the JSFX GUI when it's not running
- **LTC User Bits** — set user bits format (None/Characters/Date-Timezone) and 4-byte value in the JSFX settings; numeric input with Tab/Shift-Tab navigation; defaults to Characters mode matching REAPER
- **BGF Position Mode** — choose SMPTE (REAPER-compatible) or EBU standard bit positions at 25fps
- **LTC Diagnostics JSFX** — new analysis plugin with responsive UI, waveform display, frame bit histogram, timing histogram, decoder statistics, auto-detected frame rate, and auto-detected BGF positioning (SMPTE/EBU)
- **Clickable output toggles** — Art-Net and OSC can now be toggled directly from the main window
- **`make install`** — one-command build and install to your REAPER resource folder

### Changed

- **All timecode outputs always active** — LTC and MTC run whenever valid TC is present, even when stopped; enables live format conversion (e.g. MTC→LTC)
- **LTC waveform** — slew-rate limiter replaces low-pass filter; produces clean trapezoidal wave matching REAPER's LTC generator (flat tops, no droop)
- **Unified install paths** — manual install now matches the ReaPack layout; one zip, extract and go
- **Cleaner main window** — less whitespace, TC scales to fit window, version shown inline
- **Settings closes on ESC**
- **OSC port** — plain text field instead of +/- stepper

### Fixed

- **Source display stuck on "No active source"** — JSFX gmem variables silently overwritten due to EEL2 local variable pool overflow; all gmem indices and frame builder now use hardcoded values
- **Open Script button** — now works from any JSFX instance, not just the first one
- **LTC output level** — peak level now matches configured dBFS exactly
- **BGF flags at 25fps** — correct bit positions for both SMPTE and EBU conventions; parity no longer bleeds into BGF1

### CI / DEV

- **`build/reapack.env`** — single source of truth for ReaPack index name and category
- **Dist structure** — `dist/ReaTC-{VERSION}/` with full REAPER resource folder layout; CI produces a single zip with all platforms

## [1.1.1] — 2026-03-03

### Fixed

- MTC output running at half speed — QF cycle now correctly advances by 2 frames per 8-piece cycle

## [1.1.0] — 2026-02-27

First public release.

### Timecode Sources

- **LTC audio decoder** — real-time biphase-mark decoding with adaptive clock recovery (IIR filter); auto-detects frame rate (24/25/29.97DF/30); configurable threshold; supports varispeed LTC
- **MTC input decoder** — parses incoming MIDI quarter-frame messages and full-frame SysEx; mid-cycle reporting (every frame instead of every 2 frames); instant locate via Full Frame SysEx; 2-frame lag compensation
- **REAPER Timeline** — reads timecode directly from transport play position
- **Source priority system** — each source configurable as High/Normal/Low priority with automatic failover; ties broken LTC > MTC > Timeline

### Timecode Outputs

- **Art-Net TimeCode** — broadcasts SMPTE TC over UDP (port 6454); unicast or broadcast destination; configurable IP
- **MIDI Timecode (MTC)** — JSFX-native quarter-frame generator at sample-accurate offsets; no external MIDI library required
- **OSC** — broadcasts SMPTE TC as raw OSC (`/tc ,iiiii H M S F type`) at ~30 fps; configurable destination IP, port, and OSC address
- **LTC audio generator** — encodes timecode to LTC audio with rise-time filtering per SMPTE 12M spec; configurable output level
- **Bake LTC from regions** — standalone tool generates offline LTC WAV files from project regions; per-region TC start, FPS, and selection; configurable output level, track, and filename template

### Features

- **TC Offset** — user-configurable HH:MM:SS:FF offset applied inside the JSFX before all outputs; supports add/subtract, drop-frame wrap-around, and 24-hour wrap; persisted across sessions
- **Unified Timecode Converter JSFX** — single `reatc_tc.jsfx` plugin handles all TC sources and outputs with interactive @gfx UI
- **Network sync status** — Art-Net and OSC indicators show packet counts and daemon health (green/red/orange)
- **JSFX detection warning** — Lua script shows orange warning when the JSFX is not loaded or has Script Output disabled
- **C++ extension** — registers custom REAPER action IDs (`_REATC_MAIN`, `_REATC_BAKE_LTC`, `_REATC_TOGGLE_ARTNET`, `_REATC_TOGGLE_OSC`) for OSC/MIDI controller automation; prints load confirmation with assigned command IDs to REAPER console
- **All standard frame rates** — 24fps (Film), 25fps (EBU/PAL), 29.97fps Drop Frame, 30fps (SMPTE)
- **Dark UI** — Lua window and JSFX share a unified dark visual style; TC display and text scale proportionally when resizing
- **Cross-platform** — macOS (10.15+) and Windows (10+); Python 3 standard library only
- **ReaPack compatible** — install via package manager; ReaImGui auto-installed as dependency
