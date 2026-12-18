from __future__ import annotations

import os
from pathlib import Path

import pytest

os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")

pytest.importorskip("PySide6")

from PySide6.QtCore import (
    QObject,
    Property,
    QUrl,
    Signal,
    Slot,
    qInstallMessageHandler,
)
from PySide6.QtGui import QGuiApplication, QWindow
from PySide6.QtQml import QQmlApplicationEngine, QQmlComponent
from PySide6.QtQuick import QQuickWindow

import channelos


class FakeSettingsHost(QObject):
    screenChanged = Signal()
    settingsSelectionChanged = Signal()
    statusMessageChanged = Signal()
    volumePercentChanged = Signal()
    mutedChanged = Signal()
    visibilityChanged = Signal()

    def __init__(self) -> None:
        super().__init__()
        self._screen = "settings"
        self._settings_selection = 0
        self._status_message = ""
        self._volume_percent = 100
        self._muted = False
        self._visibility = QWindow.Visibility.FullScreen.value

    @Property(str, notify=screenChanged)
    def screen(self) -> str:
        return self._screen

    @screen.setter
    def screen(self, value: str) -> None:
        if value != self._screen:
            self._screen = value
            self.screenChanged.emit()

    @Property(int, notify=settingsSelectionChanged)
    def settingsSelection(self) -> int:
        return self._settings_selection

    @settingsSelection.setter
    def settingsSelection(self, value: int) -> None:
        self._settings_selection = int(value)
        self.settingsSelectionChanged.emit()

    @Property(str, notify=statusMessageChanged)
    def statusMessage(self) -> str:
        return self._status_message

    @statusMessage.setter
    def statusMessage(self, value: str) -> None:
        self._status_message = str(value)
        self.statusMessageChanged.emit()

    @Property(int, notify=volumePercentChanged)
    def volumePercent(self) -> int:
        return self._volume_percent

    @volumePercent.setter
    def volumePercent(self, value: int) -> None:
        self._volume_percent = int(value)
        self.volumePercentChanged.emit()

    @Property(bool, notify=mutedChanged)
    def muted(self) -> bool:
        return self._muted

    @muted.setter
    def muted(self, value: bool) -> None:
        self._muted = bool(value)
        self.mutedChanged.emit()

    @Property(int, notify=visibilityChanged)
    def visibility(self) -> int:
        return self._visibility

    @Slot()
    def showNormal(self) -> None:
        self._visibility = QWindow.Visibility.Windowed.value
        self.visibilityChanged.emit()

    @Slot()
    def showFullScreen(self) -> None:
        self._visibility = QWindow.Visibility.FullScreen.value
        self.visibilityChanged.emit()


class FakeSettingsController(QObject):
    settingsChanged = Signal()
    displayModeChanged = Signal()

    def __init__(self) -> None:
        super().__init__()
        self._display_mode = "fullscreen"
        self._settings = {
            "volumePercent": 100,
            "muted": False,
            "audioOutputDeviceId": "",
            "audioOutputDeviceName": "System Default",
            "audioOutputDevices": [],
            "skipBackSeconds": 10,
            "skipForwardSeconds": 30,
            "controllerEnabled": True,
            "performanceProfile": "standard",
            "generateVideoThumbnails": True,
            "artworkCacheLimitMb": 0,
            "backgroundArtworkDuringPlayback": True,
            "reducedMotion": False,
            "thumbnailWidth": 640,
            "ffmpegThreads": 0,
            "artworkCacheBytes": 0,
            "artworkCacheFiles": 0,
        }

    @Property("QVariantMap", notify=settingsChanged)
    def settings(self):
        return self._settings

    @Property(str, notify=displayModeChanged)
    def displayMode(self):
        return self._display_mode

    @Slot(int, result="QVariantMap")
    def changeDisplayMode(self, direction):
        _ = direction
        self._display_mode = (
            "windowed" if self._display_mode == "fullscreen" else "fullscreen"
        )
        self.displayModeChanged.emit()
        self.settingsChanged.emit()
        return {
            "ok": True,
            "message": f"Display mode: {self._display_mode}",
            "displayMode": self._display_mode,
            "settings": self._settings,
        }

    @Slot(str, int, result="QVariantMap")
    def adjustSetting(self, name, direction):
        return {
            "ok": True,
            "message": f"adjusted {name} {direction}",
            "settings": self._settings,
        }

    @Slot(result="QVariantMap")
    def resetSettings(self):
        self._display_mode = "fullscreen"
        self.displayModeChanged.emit()
        self.settingsChanged.emit()
        return {
            "ok": True,
            "message": "reset",
            "volume": 100,
            "muted": False,
            "settings": self._settings,
        }

    @Slot(result="QVariantMap")
    def clearArtworkCache(self):
        return {
            "ok": True,
            "message": "cleared",
            "removedFiles": 0,
            "removedBytes": 0,
            "settings": self._settings,
        }

    @Slot(result="QVariantMap")
    def openDiagnosticLogs(self):
        return {"ok": True, "message": "opened diagnostic logs"}


def test_settings_qml_instantiates_headlessly() -> None:
    app = QGuiApplication.instance() or QGuiApplication([])
    controller = FakeSettingsController()
    host = FakeSettingsHost()
    surface = QQuickWindow()
    surface.resize(1280, 720)
    surface.show()

    engine = QQmlApplicationEngine()
    engine.rootContext().setContextProperty("channelOS", controller)
    qml_path = (
        Path(channelos.__file__).resolve().parent
        / "qml"
        / "SettingsScreen.qml"
    )
    messages: list[str] = []
    previous_handler = qInstallMessageHandler(
        lambda _mode, _context, message: messages.append(message)
    )
    try:
        component = QQmlComponent(engine)
        component.loadUrl(QUrl.fromLocalFile(str(qml_path)))
        if component.isLoading():
            app.processEvents()

        errors = "\n".join(error.toString() for error in component.errors())
        assert component.isReady(), errors

        item = component.create(engine.rootContext())
        assert item is not None, errors
        item.setProperty("hostWindow", host)
        item.setParent(surface)
        item.setParentItem(surface.contentItem())
        app.processEvents()
        assert item.property("visible") is True

        host.screen = "home"
        app.processEvents()
        assert item.property("visible") is False

        item.deleteLater()
        surface.close()
        app.processEvents()
    finally:
        qInstallMessageHandler(previous_handler)

    settings_warnings = [
        message
        for message in messages
        if "SettingsScreen.qml" in message
    ]
    assert settings_warnings == []


def test_settings_qml_exposes_all_persistent_controls() -> None:
    qml_path = (
        Path(channelos.__file__).resolve().parent
        / "qml"
        / "SettingsScreen.qml"
    )
    text = qml_path.read_text(encoding="utf-8")

    assert "preferences.volumePercent" in text
    assert "preferences.muted" in text
    assert "preferences.audioOutputDeviceName" in text
    assert 'key: "audioOutput"' in text
    assert "Audio Output" in text
    assert "preferences.skipBackSeconds" in text
    assert "preferences.skipForwardSeconds" in text
    assert "preferences.performanceProfile" in text
    assert "preferences.generateVideoThumbnails" in text
    assert "preferences.artworkCacheLimitMb" in text
    assert "preferences.backgroundArtworkDuringPlayback" in text
    assert "preferences.reducedMotion" in text
    assert "Diagnostic Logs" in text
    assert "channelOS.openDiagnosticLogs()" in text
    assert "preferences.controllerEnabled" in text
    assert 'key: "controllerEnabled"' in text
    assert "Controller Input" in text
    assert "preferences.artworkCacheBytes" in text
    assert "channelOS.displayMode" in text
    assert "channelOS.changeDisplayMode" in text
    assert 'sequence: "F11"' in text
    assert "channelOS.clearArtworkCache()" in text
    assert "channelOS.resetSettings()" in text


def test_settings_tabs_group_rows_and_switch_with_controls() -> None:
    from PySide6.QtCore import QUrl
    from PySide6.QtGui import QGuiApplication
    from PySide6.QtQml import QQmlApplicationEngine, QQmlComponent, QQmlExpression
    from PySide6.QtQuick import QQuickWindow

    app = QGuiApplication.instance() or QGuiApplication([])
    controller = FakeSettingsController()
    host = FakeSettingsHost()
    window = QQuickWindow()
    engine = QQmlApplicationEngine()
    engine.rootContext().setContextProperty("channelOS", controller)
    component = QQmlComponent(engine, QUrl.fromLocalFile(str(Path(channelos.__file__).resolve().parent / "qml" / "SettingsScreen.qml")))
    item = component.create(engine.rootContext())
    assert item is not None, [e.toString() for e in component.errors()]
    item.setProperty("hostWindow", host)
    item.setParentItem(window.contentItem())

    def evaluate(code):
        expression = QQmlExpression(engine.contextForObject(item), item, code)
        value, _ = expression.evaluate()
        assert not expression.hasError(), expression.error().toString()
        return value.toVariant() if hasattr(value, "toVariant") else value

    try:
        tabs = evaluate("tabs.map(function(t) { return t.title })")
        assert tabs == ["General", "Video & Audio", "Extras", "Controller", "Profiles"]
        keys = lambda: evaluate("settingsRows.map(function(r) { return r.key })")
        general = keys()
        assert general[0] == "displayMode" and "controllerEnabled" not in general and "audioOutput" not in general
        # Every setting appears on exactly one tab.
        everything = evaluate("allRows.map(function(r) { return r.key })")
        assert general[1] == "videoWindow"
        assert len(everything) == len(set(everything)) == 44

        host.settingsSelection = 3
        evaluate('handleControllerIntent("CHANNEL_UP")')
        assert evaluate("currentTab") == 1 and host.settingsSelection == 0
        media = keys()
        assert media[:3] == ["audioOutput", "volume", "muted"] and "videoAspectRatio" in media
        evaluate('handleControllerIntent("DOWN")')
        evaluate('handleControllerIntent("RIGHT")')
        assert host.statusMessage == "adjusted volume 1"

        evaluate('handleControllerIntent("FAST_FORWARD")')
        assert keys() == ["theme", "themeBuilder", "bootVideo", "bootVideoFile", "bootVideoSound", "bootSound", "bootSoundFile", "bootSoundVolume", "loadingStyle", "bootPreview", "portable"]
        evaluate('handleControllerIntent("DOWN")')
        evaluate('handleControllerIntent("SELECT")')
        assert evaluate("themeBuilderOpen")
        evaluate('handleControllerIntent("BACK")')
        assert not evaluate("themeBuilderOpen") and host.screen == "settings"
        evaluate('handleControllerIntent("CHANNEL_UP")')
        assert evaluate("currentTab") == 3
        assert keys() == ["controllerEnabled", "controllerLayout", "buttonMapper", "keyboardMapper", "dedicatedController"]
        evaluate('handleControllerIntent("CHANNEL_UP")')
        assert evaluate("currentTab") == 4
        assert keys() == ["activeProfile", "profilePin", "editKids", "editDaycare", "editLobby"]
        evaluate('handleControllerIntent("CHANNEL_UP")')
        assert evaluate("currentTab") == 0, "tabs wrap around"
    finally:
        window.close()
        app.processEvents()
