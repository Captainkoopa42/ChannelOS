"""Launch the real Windows UI against a disposable channel fixture and save a new channel."""
from __future__ import annotations

import hashlib
import os
import tempfile
import threading
import time
from pathlib import Path

from PySide6.QtCore import QTimer
from PySide6.QtWidgets import QApplication
from channelos.broadcaster import BroadcasterService
from channelos.couch import run_couch
from channelos.library import MediaLibrary
from channelos.probe import MediaProbeResult
from smoke_ad_playback import create_test_video

with tempfile.TemporaryDirectory(prefix="channelos-mutation-smoke-") as temp:
    root = Path(temp)
    os.environ["CHANNELOS_DATA_DIR"] = str(root / "profile")
    media = root / "owned"
    media.mkdir()
    sample = media / "smoke.avi"
    create_test_video(sample, 30, color=(80, 150, 210))
    library = MediaLibrary(root / "library.db")
    library.upsert_file(sample, media, content_sha256=hashlib.sha256(sample.read_bytes()).hexdigest(),
                        probe=MediaProbeResult(duration_seconds=30, container_format="avi"))
    service = BroadcasterService([], root / "channels", library)
    service.create({"channel": 7, "name": "Existing", "sources": [str(media)], "mode": "sequential"})
    app = QApplication([])
    gui_thread = threading.get_ident()
    assert run_couch([], db=library.database_path, state_db=service.runtime_database_path,
                     channels_dir=service.managed_directory, windowed=True) == 0
    cutoff = time.monotonic() + 40
    state = {"started": False, "done": False}
    reports, errors = [], []

    def check():
        window = getattr(app, "_channelos_window", None)
        controller = getattr(window, "_channelos_controller", None)
        try:
            assert time.monotonic() < cutoff, (state, reports)
            if controller is None or controller.startupState["active"]:
                return
            if not state["started"]:
                assert controller.homeTelevision.get("mode") == "static", controller.homeTelevision
                assert not controller.playback.get("error"), controller.playback
                window.setProperty("screen", "broadcaster")
                assert window._channelos_broadcaster_item is not None
                editor = {"channel": 9, "name": "New Windows channel",
                          "sources": [str(media)], "mode": "sequential"}
                assert controller.previewChannel(editor)["ok"]
                controller.channelMutationCompleted.connect(
                    lambda result: reports.append((threading.get_ident(), result)))
                outcome = controller.startChannelMutation("create", 9, editor)
                assert outcome["pending"], outcome
                state["started"] = True
                return
            if controller._mutation_thread is not None:
                return
            assert len(reports) == 1, reports
            assert reports[0][0] == gui_thread and reports[0][1]["ok"], reports
            assert 9 in controller._actions.runtime.channels
            service.refresh()
            assert service._records[9].definition.name == "New Windows channel"
            state["done"] = True
        except Exception as exc:
            errors.append(repr(exc))
        if state["done"] or errors:
            timer.stop()
            if window is not None:
                window.close()
            app.quit()

    timer = QTimer()
    timer.setInterval(20)
    timer.timeout.connect(check)
    timer.start()
    app.exec()
    assert state["done"] and not errors, errors
    print("Windows startup, Preview, background Save, published lineup, and saved channel file passed.")
