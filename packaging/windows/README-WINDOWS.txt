ChannelOS | Detached Player Alpha | Ad rotation and startup update | Windows x64
Local review build based on @RELEASE@. Unsigned. Keep separate from Beta 2.

Open ChannelOS.exe. Start a channel or a Library video and press Ctrl+D.
You can also use Settings > General > Video Window > Separate.
Drag the title bar of ChannelOS Player to your TV or second monitor.
Press F11 to fill that display and F11 again to return to the window.
The main app stays available while you work. Ctrl+D or the player's X
returns the picture. Closing the main app exits both windows.

For moving snow and the original TV dance, open Settings > Extras.
Choose TV Static for Boot Video and Dancing TV for Loading Style.
Use Preview Startup to try it. Reduced Motion in Settings > General
keeps the picture still. The update preserves your saved preferences.

In Least Played and Complete Rotation, new ads join the current round
after a folder rescan. The next break avoids starting with the previous
ad when another eligible spot fits. Airing and viewing history stay intact.

Back up existing ChannelOS data before testing. Extract the whole folder to
a new location. The app uses your existing local setup by default.
This preview has no expiry timer. The matching MPL 2.0 source is included
in source\@SOURCE@. See PACKAGE-BOM.json for the exact Git revision.
Read docs/releases/v@RELEASE@.md for changes and known limitations.

Broadcast Planner: open Channels, then New in Studio or Open Studio. Select
Planner. Add owned
collections, choose shared airing windows or independent reruns, inspect Forecast
and Channel Cycle, and Apply. Classic Builder and Manual Studio remain available.
Advanced rules are available in the Rules editor. Profile changes remain pinned
per channel until explicitly reapplied. Original-airing data must be supplied by
the user; era recreation is labelled approximate. Keep a setup backup for testing.
===========================

START
-----
Keep the entire ChannelOS folder together. Double-click ChannelOS.exe.
ChannelOS does not require a separate Python, Qt, or VLC installation.

On a fresh ChannelOS data directory, choose New Library or Open Existing Setup.
New Library asks for one folder containing media you own, indexes it in place and
creates an initial sequential channel so the television can start without
PowerShell, hand-written YAML, or a pre-existing database. Your media files are
not moved, renamed, or copied into ChannelOS.

You can cancel the first scan and try again at next launch. Files whose
durations cannot be read are skipped. Check them and rescan in Library.
Large folders can take time on their first scan because ChannelOS establishes
stable media identity and inspects each file for scheduling information. If you
cancel the folder chooser, no channel is created; double-click ChannelOS.exe
again whenever you want to retry setup.

PORTABLE SETUP
--------------
Open Settings > Extras > Portable Setup & Backup > Copy / Open Setup.
Choose Browse and select the drive itself if your media is already on it.
ChannelOS reuses the saved index and leaves
existing media in place. Enable "Copy media outside the destination" if videos
also need to be brought from this PC. The packaged app can be included too.

Choose Review Copy, Copy Setup, then Open Copied Setup. Once opened, that drive
is the active save location. Channel edits, watch progress and ad history save
there, so they are already present on the next computer. The copy tool omits
profiles.json. Recheck the PIN and profile restrictions on the copy.

On another PC, double-click ChannelOS-App\ChannelOS.exe on the drive, or choose
Open Existing Setup from a compatible ChannelOS install. Select the folder
containing ChannelOS.portable.json. No full library scan is required. Keep that
marker, ChannelOS-Data and the referenced media folders together when moving
the setup. Audio output device selection stays on each computer.

Exit ChannelOS and safely eject the drive before moving it. If it disconnects
during use, playback stops and writes are blocked until the same setup returns.
An interrupted copy can be recovered with Open Existing Setup. A setup can be
open in only one ChannelOS process at a time. Windows and Linux need their own
compatible native application builds; this download is for Windows x64.

WATCHING AHEAD
--------------
Skip Forward can move past Live into upcoming local programs. The TV badge and
Home show whether you are ahead of Live, behind Live, or Live. Go Live returns to
the current broadcast from either side and resumes playing. Pause and seeking
change your viewing position while the channel's broadcast schedule keeps
running. Continue Watching preserves that position across restarts.

AD SETTINGS
-----------
In Studio, switch the left panel to Ad Bin and add indexed folders. Expand a
folder to choose its clips. Open Ad Breaks, enable ads and choose Sequential or
Shuffle. The default plays one complete ad after every planned show.

Timed scheduling adds Timed Ad Breaks or Aligned Show Starts, with a 15-minute
default and other intervals. Advanced Ad Settings retains the detailed rules;
its Profiles tab contains collections, saved profiles, IDs and assignments.
Classic New/Edit uses the same ad controls.

On a spare draft, try Auto Fill + Ads with the new ad settings. Check the result
before Apply to Channel. Clear Range also removes hand-placed fixed programs
overlapping the range. New simple-ad configurations use channel schema
0.6 and need this version or a compatible later build.

DISPLAY MODE
------------
ChannelOS is fullscreen by default for couch/TV use. Settings > General >
Display Mode switches the main app between Fullscreen and Windowed mode.
When the player is separate F11 affects only that player. Otherwise F11
toggles the main app. The --windowed command-line flag remains an
explicit development/startup override.

USER DATA AND LOGS
------------------
ChannelOS stores its normal writable data in:

    %LOCALAPPDATA%\ChannelOS

This includes library.db, runtime.db, settings.json, managed channel definitions,
artwork cache data, and logs. Set CHANNELOS_DATA_DIR before launch only when you
deliberately want another data directory, such as a clean test environment.
An active portable setup instead stores shared data and logs in ChannelOS-Data
on the selected drive. Recent-setup shortcuts and audio device IDs stay local.

For troubleshooting, check these files in the logs folder and remove private
paths or filenames before sharing relevant lines:

    channelos.log
    channelos-crash.log

channelos.log rotates automatically and keeps the three previous files as
channelos.log.1 through channelos.log.3. It records startup details, Qt/QML
warnings, Library and Studio background work, playback failures, and Python
exceptions. channelos-crash.log is a smaller last-resort trace for fatal native
or Python crashes and keeps two previous files. Routine entries do not list the
contents of your media library, although an error emitted by a decoder or the
operating system can include the path of the file involved.

REPLACEABLE THIRD-PARTY LIBRARIES
---------------------------------
The Qt/PySide6 runtime is visible beneath _internal\PySide6. The LGPL-only
libVLC runtime is visible beneath runtime\vlc. They are dynamically loaded
sidecars, not hidden inside a one-file executable.

See licenses\DISTRIBUTION.md, licenses\REPLACING-LGPL-LIBRARIES.md, the
included license texts, and PACKAGE-BOM.json for the exact build inventory and
replacement/compliance information.

ChannelOS is free and open-source software under MPL-2.0.
Copyright (c) 2026 William Robert Adams.

RELEASE-CANDIDATE CHECKS
------------------------
Use docs/releases/V2_BETA_HANDS_ON.md for the test route. Physical audio,
controller and USB acceptance results are separate from automated smoke checks.
Keep a copy of an existing setup before testing runtime schema-3 migration.
