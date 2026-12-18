"""The Broadcast Planner lives in Channel Studio as its Planner tab."""
from __future__ import annotations

import os
import threading
import time
from datetime import datetime, timedelta, timezone
from pathlib import Path
from types import SimpleNamespace

import pytest

os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
os.environ.setdefault("QT_QUICK_CONTROLS_STYLE", "Fusion")
pytest.importorskip("PySide6")

from PySide6.QtCore import QCoreApplication, QUrl
from PySide6.QtGui import QGuiApplication
from PySide6.QtQml import QQmlApplicationEngine, QQmlComponent, QQmlExpression

from channelos import broadcaster_qt, media_resilience
from channelos.channel_jobs import install_channel_operations_support
from channelos.planner_qt import install_planner_support, planner_iso_to_local, planner_local_to_iso
from channelos.scanner import MediaScanner
from test_studio_autofill_qt import FixedProbe, _controller

QML = Path(__file__).resolve().parents[1] / "src" / "channelos" / "qml"


def until(predicate, seconds: float = 20) -> None:
    end = time.monotonic() + seconds
    while not predicate() and time.monotonic() < end:
        QCoreApplication.processEvents()
        time.sleep(.005)
    assert predicate()


def _studio(tmp_path: Path, *, new=False):
    app = QGuiApplication.instance() or QGuiApplication([])
    original, media_root = _controller(tmp_path)
    library = original._library
    if new:
        clip_dir = os.environ.get("CHANNELOS_STUDIO_REHEARSAL")
        probe = FixedProbe()
        if clip_dir:
            from channelos.vlc_probe import LibVLCMediaProbe
            clips = sorted(Path(clip_dir).glob("*/*.mp4"))
            assert len(clips) == 2
            (media_root / "program.mp4").write_bytes(clips[0].read_bytes())
            (media_root / "other.mp4").write_bytes(clips[1].read_bytes())
            probe = LibVLCMediaProbe()
        else:
            (media_root / "other.mp4").write_bytes(b"another-owned-video")
        MediaScanner(library, probe).scan(media_root)
    asset = library.list_online_media_for_source(media_root)[0].asset.asset_id
    start = (datetime.now(timezone.utc) + timedelta(days=1)).replace(hour=18, minute=0, second=0, microsecond=0)
    original._broadcaster.create({
        "channel": 9, "name": "Calendar Nine", "sources": [str(media_root)], "mode": "calendar",
        "fillerMode": "sequential", "preserveEpisodeOrder": False, "avoidRepeatDays": 0, "numberWidth": 3,
        "calendarBlocks": [{"assetId": asset, "startUtc": start.isoformat()}],
    })
    module = SimpleNamespace(BroadcasterCouchController=broadcaster_qt.BroadcasterCouchController,
                             BroadcasterKeyFilter=broadcaster_qt.BroadcasterKeyFilter)
    if new:
        media_resilience.install_media_resilience_support(module)
    install_channel_operations_support(module)
    install_planner_support(module)
    controller = module.BroadcasterCouchController(original._service, original._actions.runtime,
                                                   original._library, original._broadcaster, original._runtime_store)
    engine = QQmlApplicationEngine()
    engine.rootContext().setContextProperty("channelOS", controller)
    engine.loadData(b'import QtQuick; import QtQuick.Controls; ApplicationWindow { width:1600; height:1000; '
                    b'visible:true; property string screen:"home"; property int studioChannelNumber:9; '
                    b'property int plannerChannelNumber:0; property string statusMessage:"" }')
    host = engine.rootObjects()[0]
    if new:
        host.setProperty("studioChannelNumber", 0)
    component = QQmlComponent(engine, QUrl.fromLocalFile(str(QML / "ChannelStudioScreen.qml")))
    until(lambda: not component.isLoading())
    assert component.isReady(), [e.toString() for e in component.errors()]
    studio = component.create()
    studio.setParentItem(host.contentItem())
    host._channelos_keep = (component, studio)
    studio.setProperty("hostWindow", host)
    host.setProperty("screen", "studio")

    def evaluate(code):
        expression = QQmlExpression(engine.contextForObject(studio), studio, code)
        value, _ = expression.evaluate()
        assert not expression.hasError(), expression.error().toString()
        return value.toVariant() if hasattr(value, "toVariant") else value

    return app, original, controller, engine, host, studio, evaluate


def _screenshot(host, name: str) -> None:
    directory = os.environ.get("CHANNELOS_PLANNER_SCREENSHOTS")
    if not directory:
        return
    path = Path(directory)
    path.mkdir(parents=True, exist_ok=True)
    for _ in range(6):
        QCoreApplication.processEvents()
        time.sleep(.03)
    image = host.grabWindow()
    assert not image.isNull() and image.save(str(path / name), "PNG")


def test_planner_tab_converts_a_calendar_channel_with_one_identity_and_apply(tmp_path: Path) -> None:
    app, original, controller, engine, host, studio, evaluate = _studio(tmp_path)
    try:
        until(lambda: evaluate("calendarBlocks.count") == 1 and not evaluate("loading"))
        assert evaluate("viewMode") != "planner", "calendar channels open on the calendar"
        evaluate('viewMode = "planner"')
        until(lambda: evaluate("plannerPanel.loaded") and controller._planner_thread is None)
        # Studio owns the identity and Apply: the planner's own are hidden.
        assert evaluate("plannerPanel.embedded")
        assert evaluate("plannerPanel.mediaBin.length") == 1
        assert evaluate("timelinePanel.visible") is False
        # Only visiting the tab never converts the channel.
        assert evaluate("plannerPanel.rules.tracks.length") == 0 and not evaluate("plannerPanel.hasRules")

        # Adding the first rule to a calendar channel asks before converting.
        evaluate("plannerPanel.addTrack(plannerPanel.mediaBin[0], false)")
        assert evaluate("convertDialog.visible")
        assert evaluate("plannerPanel.rules.tracks.length") == 0
        evaluate("convertDialog.reject()")
        app.processEvents()
        assert evaluate("plannerPanel.rules.tracks.length") == 0
        assert not evaluate("plannerPanel.dirty")

        evaluate("plannerPanel.addTrack(plannerPanel.mediaBin[0], false)")
        evaluate("convertDialog.accept()")
        app.processEvents()
        assert evaluate("plannerPanel.rules.tracks.length") == 1
        assert evaluate("draftDirty")
        until(lambda: evaluate("plannerPanel.previewCurrent") and controller._planner_thread is None)
        assert evaluate("plannerPanel.forecast.confidence") != "Blocked", evaluate("plannerPanel.feedback")
        # A second rule does not ask again.
        evaluate("plannerPanel.addTrack(plannerPanel.mediaBin[0], true)")
        assert not evaluate("convertDialog.visible")
        until(lambda: evaluate("plannerPanel.previewCurrent") and controller._planner_thread is None)
        _screenshot(host, "studio-planner-tab-1600.png")

        evaluate('channelNameField.text = "Planner Nine"')
        evaluate("applyDraft()")
        until(lambda: controller._mutation_thread is None and not evaluate("pendingChannelSave"))
        assert not evaluate("feedbackIsError"), evaluate("feedbackMessage")
        saved = controller._broadcaster._records[9].definition
        assert saved.name == "Planner Nine"
        assert saved.programming.mode == "planner"
        assert len(saved.programming.planner.tracks) == 2
        assert evaluate("plannerIntent") is not None
        until(lambda: evaluate("plannerPanel.loaded") and controller._planner_thread is None)
        assert not evaluate("draftDirty")
        # Studio blocks survive as protected manual blocks of the planner.
        draft = controller._broadcaster.studio_draft(9)
        assert len(draft["calendarBlocks"]) == 1

        # Reopening Studio lands planner channels on the Planner tab.
        evaluate('viewMode = "week"')
        host.setProperty("screen", "home")
        app.processEvents()
        host.setProperty("screen", "studio")
        until(lambda: not evaluate("loading") and evaluate("viewMode") == "planner")
        until(lambda: evaluate("plannerPanel.loaded") and controller._planner_thread is None)
        assert evaluate("plannerPanel.rules.tracks.length") == 2
        assert evaluate("mediaPanel.visible")

        for width, height in [(1600, 1000), (1280, 760)]:
            host.setWidth(width)
            host.setHeight(height)
            until(lambda: evaluate("plannerPanel.previewCurrent") and controller._planner_thread is None)
            assert evaluate("plannerPanel.width") > 0
            _screenshot(host, f"studio-planner-reopen-{width}.png")
    finally:
        controller.stop()
        original.stop()
        host.close()
        app.processEvents()
        del engine


@pytest.mark.parametrize("cancel", [False, True])
def test_studio_creates_new_channel_after_inflight_media_recovery(tmp_path, monkeypatch, cancel):
    app, original, controller, engine, host, studio, evaluate = _studio(tmp_path, new=True)
    held, release = threading.Event(), threading.Event()
    usable = media_resilience._usable_channel

    def wait_for_media(*args, **kwargs):
        held.set()
        assert release.wait(10)
        return usable(*args, **kwargs)

    monkeypatch.setattr(media_resilience, "_usable_channel", wait_for_media)
    try:
        until(lambda: evaluate("mediaLibrary.length") == 2 and not evaluate("loading"))
        assert evaluate("editingChannelNumber") == 0
        evaluate('channelNameField.text = "Rehearsal Channel"')
        evaluate('channelNumberField.text = "21"')
        evaluate('addAssetAtMinute(mediaLibrary[0], addDays(new Date(), 1), 18*60)')
        evaluate('addAssetAtMinute(mediaLibrary[1], addDays(new Date(), 1), 18*60+3)')
        assert evaluate("calendarBlocks.count") == 2, evaluate("feedbackMessage")
        controller._request_media_recovery(restore_if_active=False)
        until(held.is_set)
        evaluate("applyDraft()")
        assert evaluate("pendingChannelSave"), evaluate("feedbackMessage")
        assert controller.channelMutation["phase"] == "waiting_for_library"
        assert controller._mutation_thread is None
        assert 21 not in controller._broadcaster._records
        # A repeated Apply cannot clear the UI's ownership of the first save.
        evaluate("applyDraft()")
        assert evaluate("pendingChannelSave")
        if cancel:
            assert evaluate("channelOS.cancelChannelMutation().ok")
            assert evaluate("draftDirty")
            assert not evaluate("pendingChannelSave")
            assert evaluate("calendarBlocks.count") == 2
        release.set()
        until(lambda: controller._recovery_thread is None and not controller._recovery_adopting)
        until(lambda: not evaluate("pendingChannelSave") and controller._mutation_thread is None)
        if cancel:
            assert 21 not in controller._broadcaster._records
            assert controller.channelMutation["phase"] == "cancelled"
        else:
            assert not evaluate("feedbackIsError"), evaluate("feedbackMessage")
            assert not evaluate("draftDirty")
            saved = controller._broadcaster._records[21].definition
            assert saved.name == "Rehearsal Channel"
            assert len(controller._broadcaster.studio_draft(21)["calendarBlocks"]) == 2
    finally:
        release.set()
        controller.stop()
        original.stop()
        host.close()
        app.processEvents()
        del engine


def test_planner_superseded_results_and_shutdown_stay_on_gui(tmp_path, monkeypatch):
    from channelos.planner_qt import PlannerService

    app, original, controller, engine, host, studio, evaluate = _studio(tmp_path)
    owner = threading.get_ident()
    release = threading.Event()
    started = threading.Event()
    calls, results = [], []

    def calculate(self, action, payload, cancelled):
        calls.append((action, threading.get_ident()))
        started.set()
        release.wait(5)
        return {}

    monkeypatch.setattr(PlannerService, "task", calculate)
    controller.plannerResult.connect(
        lambda action, raw: results.append((action, threading.get_ident()))
    )
    try:
        controller.plannerTask("first", "{}")
        assert started.wait(3)
        controller.plannerTask("superseded", "{}")
        controller.plannerTask("latest", "{}")
        release.set()
        until(lambda: controller._planner_thread is None)
        assert [action for action, _ in calls] == ["first", "latest"]
        assert all(worker != owner for _, worker in calls)
        assert results == [("latest", owner)]
        controller.plannerTask("shutting_down", "{}")
        worker = controller._planner_thread
        controller.stop()
        assert not worker.is_alive()
        controller._planner_relay._drain()
        assert results == [("latest", owner)]
    finally:
        release.set()
        controller.stop()
        original.stop()
        host.close()
        app.processEvents()
        del engine


def test_planner_entry_points_live_in_studio_only() -> None:
    broadcaster = (QML / "BroadcasterScreen.qml").read_text(encoding="utf-8")
    assert "New Planner" not in broadcaster and "Open Planner" not in broadcaster
    assert 'screen = "planner"' not in broadcaster
    studio = (QML / "ChannelStudioScreen.qml").read_text(encoding="utf-8")
    assert studio.index('text: "Month"') < studio.index('text: "Planner"')


def test_planner_time_pickers_convert_wall_clock_in_the_channel_zone() -> None:
    assert planner_local_to_iso("2026-07-04", "19:30", "America/New_York") == \
        {"ok": True, "iso": "2026-07-04T19:30:00-04:00"}
    assert planner_local_to_iso("2026-12-04", "19:30", "America/New_York")["iso"].endswith("-05:00")
    skipped = planner_local_to_iso("2026-03-08", "02:30", "America/New_York")
    assert not skipped["ok"] and "does not exist" in skipped["message"]
    assert not planner_local_to_iso("2026-03-08", "02:30", "Mars/Olympus")["ok"]
    local = planner_iso_to_local("2026-07-04T23:30:00+00:00", "America/New_York")
    assert (local["date"], local["time"]) == ("2026-07-04", "19:30")
    assert "UTC-04:00" in local["zoneLabel"]
