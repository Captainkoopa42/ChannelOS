"""Folder rescans, projected breaks and live history must agree on ad rotation."""
from collections import Counter
from contextlib import contextmanager
from datetime import datetime, timedelta, timezone
from threading import Event

import pytest
import yaml

from channelos.broadcaster import BroadcasterService, channel_to_mapping, definition_from_editor
from channelos.guide import GuideService
from channelos.library import MediaLibrary
from channelos.models import ChannelDefinition
from channelos.probe import MediaProbeResult
from channelos.resolve import resolve_channel
from channelos.runtime import ChannelRuntime, RuntimeStore, advertising_signature
from channelos.scanner import MediaScanner

EPOCH = datetime(2026, 12, 1, tzinfo=timezone.utc)
OLD_BREAKS = 24


def at(index, seconds=0):
    """Each cycle has a ten-second program followed by one five-second ad."""
    return EPOCH + timedelta(seconds=index * 15 + seconds)


class Probe:
    def probe(self, path):
        return MediaProbeResult(duration_seconds=10 if path.name == 'show.mp4' else 5,
                                container_format='mp4')


def scan_clip(library, path, duration):
    class ClipProbe:
        def probe(self, clip):
            assert clip == path
            return MediaProbeResult(duration_seconds=duration, container_format='mp4')

    path.write_bytes(f'{path.name}-{duration}'.encode())
    assert MediaScanner(library, ClipProbe()).scan(path.parent).new_assets == 1


def indexed_folders(tmp_path):
    programs = tmp_path / 'programs'
    ads = tmp_path / 'ads'
    programs.mkdir()
    ads.mkdir()
    (programs / 'show.mp4').write_bytes(b'show')
    library = MediaLibrary(tmp_path / 'library.db')
    scanner = MediaScanner(library, Probe())
    scanner.scan(programs)

    def rescan(*added):
        for name in added:
            (ads / f'{name}.mp4').write_bytes(name.encode())
        return scanner.scan(ads)

    rescan('first', 'second')
    return library, programs, ads, rescan


@pytest.fixture
def station(tmp_path):
    library, programs, ads, rescan = indexed_folders(tmp_path)
    definition = ChannelDefinition.from_mapping({
        'schema_version': '0.6', 'channel': 7, 'name': 'Movie night',
        'sources': [{'path': str(programs)}],
        'programming': {'mode': 'sequential'},
        'advertising': {
            'enabled': True, 'sources': [{'path': str(ads)}], 'setup_mode': 'advanced',
            'triggers': ['between_programs'], 'break_duration_seconds': 5,
            'selection_strategy': 'least_played',
        },
    })

    @contextmanager
    def reopen(now):
        runtime = ChannelRuntime.open(resolve_channel(definition, library),
                                      RuntimeStore(tmp_path / 'runtime.db'), now=now)
        try:
            yield runtime
        finally:
            runtime.break_store.close()

    # Build real reservations and completed airings, including one viewer record.
    with reopen(EPOCH) as runtime:
        runtime.broadcast_at(at(OLD_BREAKS, 1))
        store = runtime.break_store
        history = store.play_counts(7)
        assert sorted(history.values()) == [12, 12]
        first, = store.plans_for_channel(7, start=EPOCH, end=at(1))
        watched = first.segments[0].asset_id
        store.record_viewed(first.plan_id, 0, watched, consumed_seconds=5, completed_at=at(1))
    return rescan, reopen, history, {watched: 1}


@pytest.mark.parametrize('added', [('third',), ('third', 'fourth')])
def test_new_ads_join_existing_rotation_without_catching_up_lifetime_counts(station, added):
    rescan, reopen, history, viewed = station
    now = at(OLD_BREAKS, 1)
    size = len(history) + len(added)
    end = at(OLD_BREAKS + 2 * size)
    with reopen(now) as runtime:
        # Old Guide reservations must not hide changes to the folder.
        GuideService((runtime,)).horizon(now, end, generated_at=now)
        assert len(runtime.break_store.plans_for_channel(7, start=now, end=end)) == 2 * size

    scan = rescan(*added)
    assert (scan.new_assets, scan.cache_hits) == (len(added), 2)
    with reopen(now) as runtime:
        assert runtime.epoch_utc == EPOCH
        eligible = {ad.asset.asset_id for ad in runtime.channel.ad_media}
        assert len(eligible) == size and set(history) < eligible
        GuideService((runtime,)).horizon(now, end, generated_at=now)
        plans = runtime.break_store.plans_for_channel(7, start=now, end=end)
        assert len(plans) == 2 * size
        assert runtime.break_store.play_counts(7) == history
        assert runtime.break_store.viewer_counts(7) == viewed

    # Reopening after an unchanged scan must reuse those exact reservations.
    unchanged = rescan()
    assert (unchanged.new_assets, unchanged.cache_hits) == (0, size)
    with reopen(at(OLD_BREAKS, 2)) as runtime:
        assert runtime.policy_revision_changed_at is None
        assert runtime.break_store.plans_for_channel(7, start=now, end=end) == plans
        aired = []
        for index, plan in enumerate(plans):
            selection = runtime.broadcast_at(at(OLD_BREAKS + index, 11))
            assert selection.origin == 'advertisement'
            assert selection.media.asset.asset_id == plan.segments[0].asset_id
            aired.append(selection.media.asset.asset_id)
        runtime.broadcast_at(end)
        assert runtime.break_store.play_counts(7) == Counter(history) + Counter(aired)
        assert runtime.break_store.viewer_counts(7) == viewed
        assert set(aired[:size]) == eligible
        assert set(aired[size:]) == eligible


def test_live_rotation_survives_noop_rescan_mid_round_and_later_growth(station):
    rescan, reopen, history, viewed = station
    rescan('third')
    with reopen(at(OLD_BREAKS, 1)) as runtime:
        eligible = {ad.asset.asset_id for ad in runtime.channel.ad_media}
        first = runtime.broadcast_at(at(OLD_BREAKS, 11))
        assert first.origin == 'advertisement'

    # No Guide lookahead. The remaining choices have to survive a cold reopen.
    assert rescan().cache_hits == 3
    with reopen(at(OLD_BREAKS, 12)) as runtime:
        rest = [runtime.broadcast_at(at(i, 11)).media.asset.asset_id
                for i in range(OLD_BREAKS + 1, OLD_BREAKS + 3)]
        assert {first.media.asset.asset_id, *rest} == eligible
        runtime.broadcast_at(at(OLD_BREAKS + 3, 1))
        after_round = Counter(history) + Counter(eligible)
        assert runtime.break_store.play_counts(7) == after_round

    # One previous newcomer now has a single real airing to the others' 13.
    # Another new addition should join this pool without resetting that history.
    rescan('fourth')
    with reopen(at(OLD_BREAKS + 3, 2)) as runtime:
        expanded = {ad.asset.asset_id for ad in runtime.channel.ad_media}
        assert len(expanded) == 4
        runtime.broadcast_at(at(OLD_BREAKS + 7, 1))
        assert runtime.break_store.play_counts(7) == after_round + Counter(expanded)
        assert runtime.break_store.viewer_counts(7) == viewed


def test_new_ad_scanned_mid_break_preserves_active_slot_and_history(station):
    rescan, reopen, history, viewed = station
    now = at(OLD_BREAKS, 12)
    with reopen(now) as runtime:
        active = runtime.broadcast_at(now)
        assert active.origin == 'advertisement'
    rescan('third')
    with reopen(now) as runtime:
        continuing = runtime.broadcast_at(at(OLD_BREAKS, 13))
        assert continuing.break_id == active.break_id
        assert continuing.media.asset.asset_id == active.media.asset.asset_id
        assert continuing.offset_seconds == pytest.approx(active.offset_seconds + 1)
        assert runtime.break_store.play_counts(7) == history
        runtime.broadcast_at(at(OLD_BREAKS + 1))
        assert runtime.break_store.play_counts(7) == Counter(history) + Counter([active.media.asset.asset_id])
        assert runtime.break_store.viewer_counts(7) == viewed


def test_long_new_clip_waits_for_a_sufficient_calendar_gap(tmp_path):
    from test_simple_ads import setup

    library, service, raw = setup(tmp_path)
    raw['mode'] = 'calendar'
    end = EPOCH + timedelta(seconds=600)
    blocks = service.auto_fill_studio(raw, EPOCH.isoformat(), end.isoformat())['blocks']
    # A 15s gap comes first. Leave an 85s gap after the following show.
    del blocks[4]
    raw['calendarBlocks'] = blocks
    definition = definition_from_editor(raw)
    store = RuntimeStore(tmp_path / 'runtime.db')
    now = EPOCH + timedelta(seconds=76)
    runtime = ChannelRuntime.open(resolve_channel(definition, library), store, now=EPOCH)
    try:
        runtime.events_between(EPOCH, end)
        runtime.broadcast_at(now)
        history = runtime.break_store.play_counts(7)
        assert sum(history.values()) == 1
    finally:
        runtime.break_store.close()

    clip = tmp_path / 'commercials' / 'third.mp4'
    scan_clip(library, clip, 30)
    resolved = resolve_channel(definition, library)
    for _ in range(2):
        runtime = ChannelRuntime.open(resolved, store, now=now)
        try:
            events = runtime.events_between(EPOCH, end)
            assert [e.start_utc for e in events if e.event_type == 'program'] == [
                datetime.fromisoformat(block['startUtc']) for block in blocks]
            assert runtime.project_at(EPOCH + timedelta(seconds=206)).origin == 'filler'
            selected = runtime.project_at(EPOCH + timedelta(seconds=281))
            assert selected.origin == 'advertisement'
            assert selected.media.location.path == clip
            assert runtime.break_store.play_counts(7) == history
        finally:
            runtime.break_store.close()


@pytest.mark.parametrize('mode', ['sequential', 'calendar'])
def test_rescan_keeps_current_timed_show_intact_then_uses_new_clip(tmp_path, mode):
    from test_simple_ads import setup

    library, service, raw = setup(tmp_path, mode='timed')
    scan_clip(library, tmp_path / 'programs' / 'show.mp4', 450)
    raw['mode'] = mode
    if mode == 'calendar':
        raw['calendarBlocks'] = service.auto_fill_studio(
            raw, EPOCH.isoformat(), (EPOCH + timedelta(seconds=1200)).isoformat())['blocks']
    definition = definition_from_editor(raw)
    store = RuntimeStore(tmp_path / 'runtime.db')
    now = EPOCH + timedelta(seconds=136)
    next_show = EPOCH + timedelta(seconds=500)
    runtime = ChannelRuntime.open(resolve_channel(definition, library), store, now=EPOCH)
    try:
        runtime.events_between(EPOCH, EPOCH + timedelta(seconds=700))
        runtime.broadcast_at(now)
        planned = runtime.break_store.plans_for_channel(7, start=EPOCH, end=next_show)
        assert [int((p.scheduled_at - EPOCH).total_seconds()) for p in planned] == [120, 240, 360, 490]
    finally:
        runtime.break_store.close()

    clip = tmp_path / 'commercials' / 'third.mp4'
    scan_clip(library, clip, 10)
    resolved = resolve_channel(definition, library)
    for _ in range(2):
        runtime = ChannelRuntime.open(resolved, store, now=now)
        try:
            assert runtime.project_at(EPOCH + timedelta(seconds=241)).origin == 'advertisement'
            assert runtime.break_store.plans_for_channel(7, start=EPOCH, end=next_show) == planned
            assert runtime.project_at(EPOCH + timedelta(seconds=601)).media.location.path == clip
            assert sum(runtime.break_store.play_counts(7).values()) == 1
        finally:
            runtime.break_store.close()


@pytest.mark.parametrize('scenario', ['complete', 'missing_program', 'watched_ahead'])
def test_calendar_rescan_replans_only_eligible_future_gaps(tmp_path, monkeypatch, scenario):
    from channelos.recovery_jobs import RecoveryWorker
    from channelos.runtime_jobs import adopt_runtime

    library, programs, ads, rescan = indexed_folders(tmp_path)
    later = programs / 'later.mp4'
    later.write_bytes(b'later')
    MediaScanner(library, Probe()).scan(programs)
    ids = {item.location.path.name: item.asset.asset_id for item in library.list_online_media_for_source(programs)}
    definition = ChannelDefinition.from_mapping({
        'schema_version': '0.6', 'channel': 7, 'name': 'Calendar',
        'sources': [{'path': str(programs)}],
        'programming': {'mode': 'calendar', 'calendar': [
            {'start_utc': at(i).isoformat(), 'asset_id': ids['show.mp4' if i < 6 else 'later.mp4']}
            for i in range(7)
        ]},
        'advertising': {
            'enabled': True, 'sources': [{'path': str(ads)}], 'setup_mode': 'advanced',
            'triggers': ['calendar_boundary'], 'break_duration_seconds': 5,
            'selection_strategy': 'least_played',
        },
    })
    path = tmp_path / 'calendar.yaml'
    path.write_text(yaml.safe_dump(channel_to_mapping(definition)), encoding='utf-8')
    service = BroadcasterService([path], tmp_path / 'channels', library)
    store = RuntimeStore(service.runtime_database_path)
    original = resolve_channel(definition, library)
    runtime = ChannelRuntime.open(original, store, now=EPOCH)
    now, end = at(2, 1), at(5)
    try:
        runtime.broadcast_at(now)
        GuideService((runtime,)).horizon(now, end, generated_at=now)
        history = runtime.break_store.play_counts(7)
        planned = runtime.break_store.plans_for_channel(7, start=now, end=end)
        assert len(planned) == 3 and sum(history.values()) == 2
        if scenario == 'watched_ahead':
            # The viewer already watched the last gap ahead of its air time.
            part = planned[-1].segments[0]
            runtime.break_store.record_viewed(planned[-1].plan_id, 0, part.asset_id,
                                              consumed_seconds=part.duration_seconds, completed_at=now)
    finally:
        runtime.break_store.close()

    rescan('third')
    if scenario == 'missing_program':
        later.unlink()
    monkeypatch.setattr('channelos.runtime.utc_now', lambda: now)
    worker = RecoveryWorker(library, service, store, {7: original}, set(), Event())
    results = []
    worker.completed.connect(results.append)
    worker.run()
    recovered = adopt_runtime(results[0]['prepared'][7], store.database_path)
    assert recovered is not None, 'Refreshing a folder must keep the calendar on air'
    try:
        assert recovered.transient == (scenario == 'missing_program')
        assert recovered.break_store.play_counts(7) == history
        if scenario == 'missing_program':
            assert recovered.break_store.plans_for_channel(7, start=now, end=end) == planned
            return
        GuideService((recovered,)).horizon(now, end, generated_at=now)
        updated = recovered.break_store.plans_for_channel(7, start=now, end=end)
        assert len(updated) == 3
        if scenario == 'watched_ahead':
            assert updated[-1] == planned[-1]
            assert recovered.break_store.viewer_counts(7) == {part.asset_id: 1}
        replaced = updated[:-1] if scenario == 'watched_ahead' else updated
        assert {plan.policy_revision for plan in replaced} == {advertising_signature(recovered.channel)}
        eligible = {ad.asset.asset_id for ad in recovered.channel.ad_media}
        assert len(eligible) == 3
        due = Counter(plan.segments[0].asset_id for plan in updated)
        if scenario == 'complete':
            assert due == Counter(eligible)
        assert recovered.break_store.play_counts(7) == history
        recovered.broadcast_at(end)
        assert recovered.break_store.play_counts(7) == Counter(history) + due
    finally:
        recovered.break_store.close()
