from __future__ import annotations

from datetime import datetime, timedelta, timezone
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import Mock

import pytest

from channelos.broadcaster import BroadcasterService
from channelos.library import MediaLibrary
from channelos.loader import load_channel
from channelos.portable import PortableSetupError, load_setup
from channelos.portable_copy import plan_copy, publish_snapshot, snapshot_setup
from channelos.probe import MediaProbeResult
from channelos.radio import RadioVisualPlayer, radio_visual_files
from channelos.resolve import resolve_channel
from channelos.runtime import ChannelRuntime, RuntimeStore, TelevisionRuntime
from channelos.scanner import MediaScanner
from channelos.television import TelevisionSession


class FixtureProbe:
    def probe(self, path):
        return MediaProbeResult(duration_seconds=30, container_format=path.suffix[1:].lower())


def station(tmp_path, visual):
    source = tmp_path / "Songs"
    source.mkdir()
    for name in ("01 song.MP3", "02 music video.mp4"):
        (source / name).write_bytes(name.encode())
    database = tmp_path / "data"
    library = MediaLibrary(database / "library.db")
    MediaScanner(library, FixtureProbe()).scan(source)
    service = BroadcasterService([], database / "channels", library)
    raw = {"channel": 7, "name": "Mixed radio", "sources": [str(source)],
           "mode": "sequential", "radioEnabled": True, "radioVisualPath": str(visual)}
    return source, library, service, raw


def test_scan_create_and_tune_mp3_and_mp4_with_silent_loop(tmp_path):
    visual = tmp_path / "Songs" / "03 station backdrop.mp4"
    source, library, service, raw = station(tmp_path, visual)
    visual.write_bytes(b"backdrop only")
    assert MediaScanner(library, FixtureProbe()).scan(source).discovered == 3
    record = service.create(raw).record
    assert service.snapshot()["channels"][0]["radioVisualPath"] == str(visual)
    assert service.snapshot()["channels"][0]["radioEnabled"] is True
    assert load_channel(record.path).presentation.radio_visual_path == visual
    resolved = resolve_channel(record.definition, library)
    assert [item.location.path.name for item in resolved.media] == ["01 song.MP3", "02 music video.mp4"]
    clock = datetime(2026, 1, 1, tzinfo=timezone.utc)
    store = RuntimeStore(tmp_path / "data" / "runtime.db")
    channel = ChannelRuntime.open(resolved, store, now=clock)
    backend = Mock()
    backend.playback_error.return_value = None
    session = TelevisionSession(TelevisionRuntime((channel,), store), backend)
    try:
        session.tune(7, now=clock + timedelta(seconds=4))
        backend.set_radio_visual.assert_called_with(visual)
        backend.load.assert_called_with(source / "01 song.MP3")
        backend.seek.assert_called_with(4)
        session.sync(now=clock + timedelta(seconds=31))
        backend.set_radio_visual.assert_called_with(None)
        backend.load.assert_called_with(source / "02 music video.mp4")
        session.sync(now=clock + timedelta(seconds=61))
        backend.set_radio_visual.assert_called_with(visual)
        backend.load.assert_called_with(source / "01 song.MP3")
    finally:
        if channel.break_store:
            channel.break_store.close()


@pytest.mark.parametrize("kind", ["loop.mp4", "still.png", "slides"])
def test_unindexed_visuals_relocate_with_portable_setup(tmp_path, kind):
    background = tmp_path / "Visuals" / kind
    background.parent.mkdir()
    if kind == "slides":
        background.mkdir()
        (background / "B.jpg").write_bytes(b"second")
        (background / "a.png").write_bytes(b"first")
        (background / "readme.txt").write_bytes(b"not a slide")
    else:
        background.write_bytes(b"visual")
        (background.parent / "cover.jpg").write_bytes(b"not part of the visual")
    source, library, service, raw = station(tmp_path, background)
    service.create(raw)
    store = RuntimeStore(library.database_path.with_name("runtime.db"))
    destination = tmp_path / "Portable"
    with pytest.raises(PortableSetupError, match="outside the destination"):
        plan_copy(library, service.paths, destination)
    plan = plan_copy(library, service.paths, destination, copy_media=True)
    assert plan.summary()["mediaFilesToCopy"] == 2 + len(radio_visual_files(background))
    publish_snapshot(snapshot_setup(plan, library, store.database_path, service.managed_directory))
    renamed = tmp_path / "After moving drives"
    destination.rename(renamed)
    setup = load_setup(renamed)
    relocated = load_channel(next((setup.data_directory / "channels").glob("*.yaml")))
    path = relocated.presentation.radio_visual_path
    assert path.is_relative_to(renamed)
    assert [i.read_bytes() for i in radio_visual_files(path)] == [
        i.read_bytes() for i in radio_visual_files(background)
    ]
    assert not list(renamed.rglob("cover.jpg"))


def test_silent_visual_player_cycles_pauses_and_falls_back(tmp_path):
    (tmp_path / "B.jpg").touch()
    (tmp_path / "a.png").touch()
    (tmp_path / "track.mp3").touch()
    instance = Mock()
    player = instance.media_player_new.return_value
    states = SimpleNamespace(Ended="ended", Playing="playing", Error="error")
    attach = Mock()
    visual = RadioVisualPlayer(instance, states, attach)
    visual.attach("native-handle")
    visual.select(tmp_path)
    visual.play()
    assert [p.name for p in radio_visual_files(tmp_path)] == ["a.png", "B.jpg"]
    instance.media_new_path.assert_called_with(str(tmp_path / "a.png"))
    assert (":no-audio",) in [c.args for c in instance.media_new_path.return_value.add_option.call_args_list]
    attach.assert_called_once_with(player, "native-handle")
    visual.pause()
    player.set_pause.assert_called_with(1)
    visual.play()
    player.set_pause.assert_called_with(0)
    player.get_state.return_value = states.Ended
    visual.poll()
    instance.media_new_path.assert_called_with(str(tmp_path / "B.jpg"))
    player.get_state.return_value = states.Error
    visual.poll()
    visual.poll()
    player.release.assert_called_once()
    visual.select(tmp_path / "missing.mp4")
    visual.play()
    assert instance.media_player_new.call_count == 1


@pytest.mark.parametrize("fails", [False, True])
def test_native_media_reference_is_released_even_if_player_rejects_it(tmp_path, fails):
    from channelos.playback import LibVLCBackend

    track = tmp_path / "song.mp3"
    track.write_bytes(b"audio")
    backend = object.__new__(LibVLCBackend)
    backend._instance, backend._player = Mock(), Mock()
    if fails:
        backend._player.set_media.side_effect = RuntimeError("unavailable")
        with pytest.raises(RuntimeError, match="unavailable"):
            backend.load(track)
    else:
        backend.load(track)
    backend._instance.media_new_path.return_value.release.assert_called_once()




def test_radio_opt_in_does_not_change_legacy_tv_sharing_same_library(tmp_path):
    source, library, service, raw = station(tmp_path, tmp_path / "unused.mp4")
    radio = service.create(dict(raw, radioVisualPath="")).record
    legacy = service.create({"channel": 8, "name": "Normal TV", "sources": [str(source)],
                             "mode": "sequential"}).record
    assert [entry.location.path.suffix.lower() for entry in resolve_channel(legacy.definition, library).media] == [".mp4"]
    resolved = resolve_channel(radio.definition, library)
    assert [entry.location.path.suffix.lower() for entry in resolved.media] == [".mp3", ".mp4"]
    assert radio.definition.presentation.radio_enabled
    assert radio.definition.presentation.radio_visual_path is None
    assert not load_channel(legacy.path).presentation.radio_enabled
    assert service.snapshot()["channels"][0]["radioEnabled"] is True
    assert service.studio_draft(7)["radioEnabled"] is True
    clock = datetime(2026, 1, 1, tzinfo=timezone.utc)
    store = RuntimeStore(tmp_path / "data" / "runtime.db")
    runtime = ChannelRuntime.open(resolved, store, now=clock)
    backend = Mock()
    try:
        session = TelevisionSession(TelevisionRuntime((runtime,), store), backend)
        session.tune(7, now=clock)
        backend.set_radio_visual.assert_called_once_with(None)
        backend.load.assert_called_once_with(source / "01 song.MP3")
        backend.play.assert_called_once()
    finally:
        if runtime.break_store:
            runtime.break_store.close()
