from __future__ import annotations

from pathlib import Path

import pytest

from channelos import first_run


def test_first_run_required_for_fresh_data_directory(tmp_path: Path) -> None:
    assert first_run.first_run_required(tmp_path) is True


def test_first_run_ready_when_library_and_channel_exist(tmp_path: Path) -> None:
    from channelos.library import MediaLibrary

    library = MediaLibrary(tmp_path / "library.db")
    channels = tmp_path / "channels"
    channels.mkdir()
    (channels / "channel-0001.yaml").write_text("channel: 1\n", encoding="utf-8")

    assert first_run.first_run_required(tmp_path) is False
    assert library.has_completed_setup()


def test_first_channel_editor_uses_owned_folder_without_moving_it(tmp_path: Path) -> None:
    source = tmp_path / "Saturday Cartoons"
    source.mkdir()

    editor = first_run.first_channel_editor(source, channel=7)

    assert editor["channel"] == 7
    assert editor["name"] == "Saturday Cartoons"
    assert editor["sources"] == [str(source.resolve())]
    assert editor["mode"] == "sequential"
    assert editor["preserveEpisodeOrder"] is True
    assert editor["numberWidth"] == 3


def test_existing_index_without_channels_does_not_reopen_setup(tmp_path):
    from channelos.library import MediaLibrary
    from channelos.probe import MediaProbeResult

    data = tmp_path / "data"
    media = tmp_path / "media"
    media.mkdir()
    track = media / "fixture.mp4"
    track.write_bytes(b"already indexed")
    library = MediaLibrary(data / "library.db")
    library.upsert_file(track, media, content_sha256="a" * 64,
                        probe=MediaProbeResult(duration_seconds=20, container_format="mp4"))
    assert first_run.first_run_required(data) is False


def test_completed_setup_can_be_empty_without_reopening_wizard(tmp_path):
    from channelos.library import MediaLibrary

    library = MediaLibrary(tmp_path / "library.db")
    assert first_run.first_run_required(tmp_path) is True
    library.mark_setup_completed()
    assert first_run.first_run_required(tmp_path) is False


def test_frozen_relaunch_uses_legacy_index_without_invoking_setup(tmp_path, monkeypatch):
    from channelos import windows_app
    from channelos.library import MediaLibrary
    from channelos.probe import MediaProbeResult

    data = tmp_path / "state"
    media = tmp_path / "owned"
    media.mkdir()
    fixture = media / "show.mp4"
    fixture.write_bytes(b"offline database fixture")
    MediaLibrary(data / "library.db").upsert_file(
        fixture, media, content_sha256="c" * 64,
        probe=MediaProbeResult(duration_seconds=10, container_format="mp4"))
    fixture.unlink()
    reopened = []
    monkeypatch.setenv("CHANNELOS_DATA_DIR", str(data))
    monkeypatch.setattr(windows_app.sys, "frozen", True, raising=False)
    def unexpected_setup(_):
        raise AssertionError("Startup requested a new media scan")
    monkeypatch.setattr(windows_app, "_run_first_run_helper", unexpected_setup)
    monkeypatch.setattr(windows_app.couch, "main", lambda argv: reopened.append(argv) or 0)
    for _ in range(2):
        assert windows_app.main(["--windowed"]) == 0
    assert len(reopened) == 2


@pytest.mark.parametrize("video_present", [False, True])
def test_first_run_only_enables_radio_for_audio_only_source(tmp_path, monkeypatch, video_present):
    from channelos.loader import load_channel
    from channelos.probe import MediaProbeResult

    class Probe:
        def probe(self, path):
            return MediaProbeResult(duration_seconds=30, container_format=path.suffix[1:])

    monkeypatch.setattr(first_run, "LibVLCMediaProbe", Probe)
    media = tmp_path / "media"
    media.mkdir()
    (media / "episode.MP3").write_bytes(b"audio fixture")
    if video_present:
        (media / "music.mp4").write_bytes(b"video fixture")
    data = tmp_path / "new-setup"
    summary, number = first_run.bootstrap_first_channel(media, data)
    assert number == 1 and summary.discovered == (2 if video_present else 1)
    assert not first_run.first_run_required(data)
    definition = load_channel(next((data / "channels").glob("*.yaml")))
    assert definition.presentation.radio_enabled is (not video_present)


def test_first_run_resumes_after_partial_scan(tmp_path, monkeypatch):
    from channelos.probe import MediaProbeResult

    class Probe:
        def probe(self, path):
            return MediaProbeResult(duration_seconds=12, container_format="mp4")

    monkeypatch.setattr(first_run, "LibVLCMediaProbe", Probe)
    data, folder = tmp_path / "data", tmp_path / "media"
    folder.mkdir()
    for name in ("a.mp4", "b.mp4"):
        (folder / name).write_bytes(name.encode())
    progress = []
    with pytest.raises(first_run.ScanCancelled):
        first_run.bootstrap_first_channel(
            folder, data, on_progress=progress.append,
            should_cancel=lambda: bool(progress and progress[-1].current == 1),
        )
    assert first_run.first_run_required(data)
    summary, number = first_run.bootstrap_first_channel(folder, data)
    assert summary.cache_hits == 1 and number == 1
    assert not first_run.first_run_required(data)


def test_first_run_recovers_from_bad_files_and_creates_only_playable_channel(tmp_path, monkeypatch):
    from channelos.probe import MediaProbeError, MediaProbeResult
    from channelos.loader import load_channel

    class Probe:
        def probe(self, path):
            if path.suffix == ".mp4":
                raise MediaProbeError("Unfinished file")
            return MediaProbeResult(duration_seconds=12, container_format="mp3")

    monkeypatch.setattr(first_run, "LibVLCMediaProbe", Probe)
    data, folder = tmp_path / "data", tmp_path / "media"
    folder.mkdir()
    (folder / "partial.mp4").write_bytes(b"bad")
    with pytest.raises(first_run.FirstRunError, match="duration"):
        first_run.bootstrap_first_channel(folder, data)
    assert first_run.first_run_required(data)
    (folder / "music.mp3").write_bytes(b"audio")
    summary, number = first_run.bootstrap_first_channel(folder, data)
    assert summary.probe_errors == 1 and number == 1
    assert load_channel(next((data / "channels").glob("*.yaml"))).presentation.radio_enabled
    assert (folder / "partial.mp4").read_bytes() == b"bad"
