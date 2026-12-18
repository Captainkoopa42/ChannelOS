"""The player moves one native playback surface between two real QML windows."""

import os
from pathlib import Path
from time import monotonic

import pytest

os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
pytest.importorskip("PySide6")

from PySide6.QtCore import QCoreApplication, QEvent, QObject, Property, Qt, QUrl, Signal
from PySide6.QtGui import QGuiApplication, QWindow
from PySide6.QtQml import QQmlApplicationEngine
from PySide6.QtTest import QTest

import channelos
from channelos.control import ControlCommand, ControlIntent
from channelos.couch_qt import CouchKeyFilter
from test_couch_qml import FakeChannelOS


def _wait_for(ready):
    # WindowContainer applies the new native parent and geometry during polish.
    deadline = monotonic() + 2
    while not ready() and monotonic() < deadline:
        QTest.qWait(10)
    assert ready()


class _StartingChannel(FakeChannelOS):
    startupChanged = Signal()
    ready = False

    @Property("QVariantMap", notify=startupChanged)
    def startupState(self):
        return {"active": not self.ready, "firstReady": self.ready}


@pytest.fixture
def player(request):
    app = QGuiApplication.instance() or QGuiApplication([])
    booting = getattr(request, "param", None) == "startup"
    controller = _StartingChannel() if booting else FakeChannelOS()
    controller._playback = {"active": True, "isLive": True, "channelNumber": 7}
    controller._home_television = {**controller._playback, "mode": "current"}
    video = QWindow()
    video.setFlag(Qt.WindowType.FramelessWindowHint, True)
    video.setFlag(Qt.WindowType.WindowDoesNotAcceptFocus, True)
    engine = QQmlApplicationEngine()
    engine.rootContext().setContextProperty("channelOS", controller)
    engine.rootContext().setContextProperty("channelOSVideoWindow", video)
    engine.load(QUrl.fromLocalFile(str(Path(channelos.__file__).parent / "qml/Main.qml")))
    root = engine.rootObjects()[0]
    try:
        root.setProperty("screen", "home" if booting else "live")
        root.showNormal()
        root.requestActivate()
        _wait_for(lambda: root.isActive() and (booting or (video.isVisible() and video.parent() is root)))
        detached = root.findChild(QWindow, "detachedPlayer")
        assert detached is not None
        yield root, detached, video, controller
    finally:
        # Release the Python-owned QWindow before destroying its QML parent.
        if root.property("playerDetached"):
            root.togglePlayer()
        video.hide()
        root.findChild(QObject, "embeddedVideo").setProperty("window", None)
        root.close()
        engine.deleteLater()
        QCoreApplication.sendPostedEvents(None, QEvent.Type.DeferredDelete)


def _check_host(root, detached, video, handle, *, separate):
    host = detached if separate else root
    _wait_for(lambda: video.parent() is host and video.isVisible() and video.size() == host.size())
    assert root.property("playerDetached") is separate
    assert detached.isVisible() is separate
    embedded = root.findChild(QObject, "embeddedVideo")
    external = detached.findChild(QObject, "externalVideo")
    assert embedded.property("window") is (None if separate else video)
    assert external.property("window") is (video if separate else None)
    # libVLC attaches to the handle just once, before any detach operation.
    assert video.winId() == handle


@pytest.mark.parametrize("player", ["startup"], indirect=True)
def test_home_video_does_not_cover_mascot_during_startup_or_fade(player):
    root, _, video, controller = player
    boot = root.findChild(QObject, "mainBootScreen")
    _wait_for(lambda: boot.property("animating") and boot.property("opacity") == 1)
    QTest.qWait(80)
    assert not video.isVisible()
    controller.ready = True
    controller.startupChanged.emit()
    _wait_for(lambda: 0 < boot.property("opacity") < 1)
    assert not video.isVisible()
    _wait_for(lambda: not boot.property("visible") and video.isVisible())
    assert video.parent() is root and video.width() > 0


def test_detach_resize_navigate_and_close_during_on_demand(player):
    root, detached, video, controller = player
    handle = video.winId()
    _check_host(root, detached, video, handle, separate=False)
    root.togglePlayer()
    detached.resize(720, 450)
    _check_host(root, detached, video, handle, separate=True)
    for screen in ("home", "guide", "library", "studio"):
        root.setProperty("screen", screen)
        QTest.qWait(25)
        _check_host(root, detached, video, handle, separate=True)

    controller._playback = {"active": False, "eventType": "offair"}
    controller.playbackChanged.emit()
    _wait_for(lambda: not video.isVisible())
    controller._on_demand = {"active": True, "title": "Orbit", "durationSeconds": 120}
    controller.onDemandChanged.emit()
    root.setProperty("screen", "ondemand")
    _check_host(root, detached, video, handle, separate=True)
    router = CouchKeyFilter(controller, root)
    assert router.dispatch_command(ControlCommand(ControlIntent.HOME))
    assert root.property("screen") == "home"
    _check_host(root, detached, video, handle, separate=True)
    detached.close()
    _check_host(root, detached, video, handle, separate=False)
    assert root.property("screen") == "ondemand"
    assert root.isVisible()


def test_player_shortcuts_toggle_only_the_playback_window(player):
    root, detached, video, _ = player
    handle = video.winId()
    normal = QWindow.Visibility.Windowed
    full = QWindow.Visibility.FullScreen
    QTest.keyClick(root, Qt.Key.Key_D, Qt.KeyboardModifier.ControlModifier)
    _check_host(root, detached, video, handle, separate=True)
    for expected in (full, normal):
        QTest.keyClick(detached, Qt.Key.Key_F11)
        _wait_for(lambda: detached.visibility() == expected)
        _check_host(root, detached, video, handle, separate=True)
        assert root.visibility() == normal
    QTest.keyClick(detached, Qt.Key.Key_D, Qt.KeyboardModifier.ControlModifier)
    _check_host(root, detached, video, handle, separate=False)
    QTest.keyClick(root, Qt.Key.Key_F11)
    _wait_for(lambda: root.visibility() == full)
    assert not detached.isVisible()


def test_closing_main_window_also_closes_detached_player(player):
    root, detached, video, _ = player
    root.togglePlayer()
    _wait_for(lambda: detached.isVisible() and video.parent() is detached)
    root.close()
    QTest.qWait(25)
    assert not root.isVisible()
    assert not detached.isVisible()
    assert not video.isVisible()
