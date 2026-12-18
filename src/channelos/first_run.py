from __future__ import annotations

import logging
import json
import time
from pathlib import Path
from typing import Callable

from .broadcaster import BroadcasterError, BroadcasterService
from .library import MediaLibrary
from .scanner import MediaScanner, ScanCancelled, ScanProgress, ScanSummary
from .vlc_probe import LibVLCMediaProbe


FIRST_RUN_CANCELLED = 10
FIRST_RUN_OPEN_PORTABLE = 12
PORTABLE_HANDOFF = 'open-portable.json'

logger = logging.getLogger(__name__)


class FirstRunError(RuntimeError):
    """Raised when the packaged first-run setup cannot produce usable television."""


def first_run_required(data_directory: str | Path) -> bool:
    """Return whether an ordinary packaged launch still needs initial setup."""

    root = Path(data_directory)
    database = root / "library.db"
    channels = root / "channels"

    if not database.is_file():
        return True
    try:
        library = MediaLibrary(database)
        if library.has_completed_setup():
            return False
        # Recognize older setups, including an indexed library whose last
        # channel was deleted. An empty database alone could be an aborted setup.
        legacy_channels = channels.is_dir() and any(
            path.is_file()
            for pattern in ("*.yaml", "*.yml")
            for path in channels.glob(pattern)
        )
        if not legacy_channels and (library.setup_interrupted() or not library.has_indexed_media()):
            return True
        library.mark_setup_completed()
        return False
    except (OSError, ValueError):
        return True


def first_channel_editor(
    source: str | Path, *, channel: int = 1, radio_enabled: bool = False,
) -> dict[str, object]:
    source_path = Path(source).expanduser().resolve(strict=False)
    label = source_path.name.strip() or "My Channel"
    return {
        "channel": int(channel),
        "name": label,
        "description": "Created by ChannelOS first-run setup",
        "sources": [str(source_path)],
        "mode": "sequential",
        "preserveEpisodeOrder": True,
        "avoidRepeatDays": 0,
        "numberWidth": 3,
        "radioEnabled": radio_enabled,
    }


def bootstrap_first_channel(
    media_folder: str | Path,
    data_directory: str | Path,
    *,
    on_progress: Callable[[ScanProgress], None] | None = None,
    should_cancel: Callable[[], bool] | None = None,
) -> tuple[ScanSummary, int | None]:
    """Index one owned-media folder and create a first channel when needed."""

    root = Path(data_directory).expanduser().resolve(strict=False)
    root.mkdir(parents=True, exist_ok=True)
    channels = root / "channels"
    channels.mkdir(parents=True, exist_ok=True)

    source = Path(media_folder).expanduser().resolve(strict=False)
    library = MediaLibrary(root / "library.db")
    library.begin_setup()
    scanner = MediaScanner(
        library,
        probe=LibVLCMediaProbe(),
        skip_unreadable=True,
    )
    summary = scanner.scan(source, on_progress=on_progress, should_cancel=should_cancel)
    if summary.probe_errors and summary.probe_errors == summary.discovered:
        raise FirstRunError(
            "ChannelOS couldn't read a duration for any file in this folder. "
            "Try a different folder or check that the files play correctly."
        )
    if summary.discovered <= 0:
        raise FirstRunError(
            "That folder does not contain any media files ChannelOS currently supports."
        )

    broadcaster = BroadcasterService([], channels, library)
    if broadcaster.records:
        library.mark_setup_completed()
        return summary, None

    channel_number = broadcaster.suggested_channel_number()
    # Audio-only collections (including audiobooks) need a Radio Station to
    # get started. Mixed folders still default to TV unless the user opts in.
    indexed = library.list_online_media_for_source(source)
    radio_enabled = bool(indexed) and all(
        item.location.path.suffix.casefold() == ".mp3" for item in indexed
    )
    try:
        broadcaster.create(first_channel_editor(
            source, channel=channel_number, radio_enabled=radio_enabled,
        ))
    except BroadcasterError as exc:
        raise FirstRunError(str(exc)) from exc
    library.mark_setup_completed()
    return summary, channel_number


def run_first_run_setup(data_directory: str | Path) -> int:
    """Run the small packaged Windows setup UI in a helper process."""

    from PySide6.QtCore import Qt
    from PySide6.QtGui import QIcon
    from PySide6.QtWidgets import (
        QApplication,
        QFileDialog,
        QMessageBox,
        QProgressDialog,
    )

    app = QApplication.instance() or QApplication([])
    app.setApplicationName("ChannelOS")
    app.setOrganizationName("ChannelOS")

    icon_path = Path(__file__).resolve().parent / "assets" / "ChannelOS.png"
    if icon_path.is_file():
        app.setWindowIcon(QIcon(str(icon_path)))

    welcome = QMessageBox()
    welcome.setWindowTitle('Welcome to ChannelOS')
    welcome.setText('Create your first channel, or open a setup already saved on a drive.\n\n'
                    'An existing setup keeps its channels, index and history on that drive.')
    create_button = welcome.addButton('New Library', QMessageBox.ButtonRole.AcceptRole)
    open_button = welcome.addButton('Open Existing Setup…', QMessageBox.ButtonRole.ActionRole)
    welcome.addButton(QMessageBox.StandardButton.Cancel)
    welcome.exec()
    if welcome.clickedButton() == open_button:
        folder = QFileDialog.getExistingDirectory(None, 'Open Existing ChannelOS Setup')
        if not folder:
            return FIRST_RUN_CANCELLED
        try:
            from .portable_copy import inspect_setup
            summary = inspect_setup(folder)
            path = Path(data_directory) / PORTABLE_HANDOFF
            temporary = path.with_suffix('.tmp')
            temporary.write_text(json.dumps({'root': summary['root']}), encoding='utf-8')
            temporary.replace(path)
        except Exception as exc:
            logger.error('Portable setup could not open', exc_info=True)
            QMessageBox.critical(None, 'Setup could not open', str(exc))
            return 6
        return FIRST_RUN_OPEN_PORTABLE
    if welcome.clickedButton() != create_button:
        return FIRST_RUN_CANCELLED

    folder = QFileDialog.getExistingDirectory(
        None,
        "ChannelOS — Choose Your Media Folder",
        str(Path.home()),
        QFileDialog.Option.ShowDirsOnly,
    )
    if not folder:
        return FIRST_RUN_CANCELLED

    progress = QProgressDialog(
        "Discovering supported media files…",
        "Cancel",
        0,
        0,
    )
    progress.setWindowTitle("ChannelOS — Building Your First Channel")
    progress.setWindowModality(Qt.WindowModality.ApplicationModal)
    progress.setMinimumDuration(0)
    progress.setAutoClose(False)
    progress.setAutoReset(False)
    progress.show()

    # Discovery, hashing one large file and waiting for the decoder can all
    # take a long time between ordinary file-level progress reports.
    next_pump = 0.0

    def cancelled() -> bool:
        nonlocal next_pump
        now = time.monotonic()
        if now >= next_pump:
            next_pump = now + 0.05
            QApplication.processEvents()
        return progress.wasCanceled()

    def publish(state: ScanProgress) -> None:
        if state.total <= 0:
            progress.setRange(0, 0)
            progress.setLabelText("Discovering supported media files…")
        else:
            progress.setRange(0, state.total)
            progress.setValue(min(state.current, state.total))
            if state.path is None:
                progress.setLabelText(
                    f"Found {state.total} media file(s). Preparing index…"
                )
            else:
                progress.setLabelText(
                    f"Indexing {state.current} of {state.total}\n{state.path.name}"
                )
        QApplication.processEvents()

    try:
        logger.info("First-run media scan started")
        summary, channel_number = bootstrap_first_channel(
            folder,
            data_directory,
            on_progress=publish,
            should_cancel=cancelled,
        )
    except ScanCancelled:
        progress.close()
        logger.info("First-run setup cancelled by the viewer")
        return FIRST_RUN_CANCELLED
    except Exception as exc:
        logger.exception("First-run setup failed")
        progress.close()
        QMessageBox.critical(
            None,
            "ChannelOS setup could not finish",
            f"ChannelOS could not build the first channel.\n\n{exc}",
        )
        return 6

    logger.info(
        "First-run setup completed discovered=%d channel_created=%s",
        summary.discovered,
        channel_number is not None,
    )
    progress.close()
    indexed_count = summary.discovered - summary.probe_errors
    if channel_number is None:
        detail = (
            f"Indexed {indexed_count} media file(s). Existing channel definitions "
            "will be checked when ChannelOS starts."
        )
    else:
        detail = (
            f"Indexed {indexed_count} media file(s) and created Channel "
            f"{channel_number:03d}."
        )
    if summary.probe_errors:
        detail += (f"\n\nSkipped {summary.probe_errors} file(s) with unreadable durations. "
                   "Check those files and rescan the folder in Library to try again.")
    QMessageBox.information(
        None,
        "ChannelOS is ready",
        detail + "\n\nChannelOS will open your television now.",
    )
    return 0
