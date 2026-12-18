# ChannelOS V2 · Windows preview 692cc02

**What’s on your TV tonight?** Pick a folder of your own videos, make a channel and flip through a live TV guide. Come back an hour later and the schedule has moved on. Pause, rewind or jump back to what’s airing now.

![The ChannelOS guide](docs/images/v2/guide.png)

### Try it on Windows

This is the source branch for the free, unsigned Windows 10/11 x64 alpha. The program uses the Beta 2 internal version (2.0.0b2). Use the Windows ZIP and the matching source ZIP attached to the release for the original build at `692cc025cc91191cae5bf7845c9551cc9ee464a3`. The source branch keeps the public main branch’s GitHub workflows and this revised introduction. The application code matches the build.

Press **Ctrl+D** to detach the video, move the player to another display and press **F11** there. You can keep editing channels on the PC. New ad clips share turns with existing ones after a rescan. The original dancing TV and live static return when Reduced Motion is off.

See [published builds](https://github.com/Captainkoopa42/ChannelOS/releases) for availability and [Beta 2 notes](docs/releases/v2.0.0-beta.2.md) for setup and known limitations. Keep the whole folder together and back up your setup before testing.

- **Start with a folder.** Your first channel plays in sequence. You can cancel the scan and try again. Files with unreadable durations are skipped during setup.
- **Plan your own weekend lineup.** Use Channel Studio or Broadcast Planner to schedule shows, build repeat blocks and add your own bumpers.
- **Watch from the couch.** Use the Guide, controller mapping, household profiles, themes and On Demand playback.
- **Try radio.** Create an experimental station from MP3 files and choose a still, slideshow or silent loop.
- **Take it with you.** Copy your setup to a portable drive. Your media, channels and history stay under your control.

ChannelOS runs locally. No account, subscription or media server is required for local viewing. Bring files you have the right to play. Media is not included.

[Hands-on test](docs/releases/V2_BETA_HANDS_ON.md) · [Report an issue](https://github.com/Captainkoopa42/ChannelOS/issues) · [License](LICENSE.md) · [Distribution notes](docs/DISTRIBUTION.md)

## Core promise

ChannelOS must never become the thing standing between a person and their media.

- Media remains ordinary user-controlled files.
- Core local playback must not require a cloud account.
- Channel definitions are human-readable and portable.
- Runtime/index state is kept separate from media.
- Export must become real migration, not an ecosystem trap.
- ChannelOS never forces advertising. Optional broadcast ad breaks use only user-owned, indexed media and stay disabled until configured.
- A distribution platform must never become an entitlement requirement for local use.

If ChannelOS disappears, the library survives.

## What a channel is

A ChannelOS channel is **not a folder**. It is a programmable view over media sources with an identity, channel number, selection rules, scheduling rules, and continuity state.

```yaml
schema_version: "0.1"
channel: 7
name: Sci-Fi
sources:
  - path: /media/TV/Stargate SG-1
  - path: /media/TV/Star Trek - The Next Generation
programming:
  mode: sequential
  preserve_episode_order: true
```

The intended experience is deliberately television-like: press `7`, and Channel 7 starts at whatever point its schedule has reached. Open the Guide if you care what is next. Browse the Library only when you actually want to choose.

## Architecture

```text
user-owned files
      |
      v
Media Library / Index
      |
      v
Programming + Channel Runtime
  schedule epoch
  Broadcast Clock
  Viewer Clock
  sequential / deterministic shuffle / calendar + filler
      |
      v
Guide / Television Service Boundary
  schedule horizon
  Now / Next
  Guide rows
  explain-why
  control intents
      |
      +--------------------+
      |                    |
      v                    v
TV / Couch UI        Management / future clients
      |
      v
TelevisionSession
      |
      v
PlaybackBackend
      |
      v
LibVLCBackend
```

The UI is a client of ChannelOS state. It must not become the place where authoritative scheduling logic lives.

The Phase 0 full-file SHA-256 identity is intentionally conservative. A path is a location, not the media identity. Moving unchanged content and rescanning resolves to the same `sha256:...` asset.

Runtime state is deliberately separate from the media index. Schedule epochs, current/previous channel, and Viewer Clock continuity can be discarded or exported without changing the media itself.

## Virtual television instead of background decoding

Suppose Channel 007 begins at 10:00:00 and contains three timed programs:

```text
10:00:00–10:00:30  Program A
10:00:30–10:01:15  Program B
10:01:15–10:02:15  Program C
```

If you tune at 10:00:42, ChannelOS calculates:

```text
Program B
seek = 12 seconds
```

Channel 007 did not have to consume CPU/GPU resources for those 42 seconds. Its schedule advanced mathematically.

That is the mechanism that lets many personal channels behave like live television while only the tuned channel is actually decoded.

## Distribution

The current preview targets Windows x64. Official Windows and Android TV store editions are planned. The project remains available under MPL 2.0. No store purchase is required to use a standalone source build.

## Product packaging

During development, ChannelOS may use a system-installed libVLC or the `CHANNELOS_VLC_DIR` development override.

A finished packaged application should carry the compatible native playback runtime it needs rather than asking ordinary users to discover DLLs or install VLC in a particular location. The backend boundary remains unchanged:

```text
Channel Runtime -> PlaybackBackend -> LibVLCBackend -> packaged libVLC
```

Any bundled third-party runtime must be distributed in compliance with its license.

The active packaging foundation builds an audited Windows x64 portable folder
and ZIP with visible, replaceable Qt and libVLC sidecars. It pins the LGPL-only
VideoLAN runtime by version and hash and emits a complete `PACKAGE-BOM.json`.
See **[Distribution policy](docs/DISTRIBUTION.md)** for the exact boundary. The
Windows package is still a preview until it passes the real-machine package
gate. The preview uses a first-run wizard and a portable ZIP.

Packaged Windows builds keep rotating diagnostic logs in
`%LOCALAPPDATA%\ChannelOS\logs`. `channelos.log` includes startup, Qt/QML,
Library/Studio worker, playback, and exception diagnostics;
`channelos-crash.log` captures fatal crash traces. These files are intended to
be shareable when a problem cannot be reproduced locally. Routine messages do
not inventory media-library contents, though third-party decoder or operating
system errors may name the file involved.

## Visual direction

The default couch UI should use a dark, cool living-room palette: deep navy/charcoal surfaces, cool blue focus and selection states, bright readable text, and a restrained LIVE indicator. This intentionally feels at home when launched from SteamOS while remaining visually distinct ChannelOS branding rather than a copy of Steam's interface.

The Theme Builder supports custom colors and backgrounds. Accessibility, television readability, and unmistakable focus states matter more than decorative fidelity to any platform.

## Development quick start

Requires Python 3.11+.

```bash
python -m pip install -e ".[dev]"
channelos validate examples/channels/sci-fi.yaml
pytest
```

On Windows, the couch UI automatically discovers an Xbox-compatible XInput
controller; no extra Python package is required. Steam Input can expose other
supported controllers through its normal gamepad/XInput emulation. Keyboard
controls remain available, and controller discovery can be disabled for
diagnosis with `CHANNELOS_DISABLE_CONTROLLER=1`. See
**[Controller input](docs/CONTROL_INPUT.md)** for the complete layout and honest
platform limits.

Scan a real local folder without moving its files:

```bash
channelos scan "D:\Media" --db ".channelos\library.db"
channelos library --db ".channelos\library.db"
```

Persistent scheduling requires real durations. `ffprobe` is used when available for duration/container/stream information. Use `--require-probe` when preparing a media set for the Broadcast Clock.

For source-tree playback development:

```bash
python -m pip install -e ".[playback]"
```

The development runtime can use a compatible system libVLC, a bundled `runtime/vlc` layout, or `CHANNELOS_VLC_DIR` where supported. The eventual user-facing package should hide this setup.

Inspect one persistent channel without launching a decoder:

```bash
channelos broadcast my-channel.yaml \
  --db ".channelos/library.db" \
  --state-db ".channelos/runtime.db"
```

Run the current multi-channel engineering harness:

```bash
channelos tv channel-7.yaml channel-12.yaml \
  --db ".channelos/library.db" \
  --state-db ".channelos/runtime.db"
```

The console accepts the control-intent vocabulary that future UI and remotes will use:

```text
TUNE 007
CHANNEL_UP
CHANNEL_DOWN
PREVIOUS_CHANNEL
PAUSE
PLAY
SKIP_BACK 10
SKIP_FORWARD 30
GO_LIVE
STATUS
QUIT
```

This remains an engineering harness. The finished product is intended to hide the computer behind a couch-first television interface or an open dedicated appliance.

## Read first

1. **[Master Design — start here](docs/MASTER_DESIGN.md)**
2. **[Implementation Status — current reality](docs/IMPLEMENTATION_STATUS.md)**
3. [Persistent Channel Runtime — completed Phase 1](docs/PERSISTENT_CHANNEL_RUNTIME.md)
4. [First Broadcast — completed Phase 0](docs/FIRST_BROADCAST.md)
5. [Architecture](docs/ARCHITECTURE.md)
6. [Roadmap](docs/ROADMAP.md)
7. [Product vision](docs/VISION.md)
8. [Channel format specification](docs/specs/CHANNEL_FORMAT.md)
9. [ADR-0001: Local-first portable core](docs/decisions/0001-local-first-portable-core.md)
10. [ADR-0002: Media identity and playback](docs/decisions/0002-media-identity-and-playback.md)
11. [ADR-0003: Persistent channel clocks](docs/decisions/0003-persistent-channel-clocks.md)
12. [ADR-0004: Distribution and appliance neutrality](docs/decisions/0004-distribution-and-appliance-neutrality.md)

## North Star

Every major feature should answer five questions:

1. Does this increase the user's control over their media?
2. Does it still work if ChannelOS loses internet access?
3. Can the user understand what the system did?
4. Can the user export or migrate the result?
5. Does it make television easier to use from a couch?

## License

ChannelOS is open-source software licensed under the [Mozilla Public License
2.0](LICENSE.md). Copyright (c) 2026 William Robert Adams.

Third-party components keep their own licenses. See
[`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md) for the current development
inventory, [`ACKNOWLEDGMENTS.md`](ACKNOWLEDGMENTS.md) for thanks, and
[`docs/DISTRIBUTION.md`](docs/DISTRIBUTION.md) for the rules and remaining audit
required before publishing a packaged release.

---

**The user is not the audience of ChannelOS. The user is the broadcaster.**
