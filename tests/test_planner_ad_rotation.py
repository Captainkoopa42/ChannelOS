"""Advanced Planner reservations must survive edits, projections and restarts."""
import json
from collections import Counter
from contextlib import closing
from dataclasses import replace
from datetime import timedelta

import pytest

from channelos.ad_break_engine import PlannedSegment
from channelos.broadcast_planner.advertising import AdPlanner
from channelos.broadcast_planner.engine import Compiler
from channelos.broadcast_planner.runtime import assets_for
from channelos.broadcaster import channel_to_mapping
from channelos.models import AdPlacementDefinition, CalendarBlockDefinition, ChannelDefinition
from channelos.runtime import ChannelRuntime, RuntimeStore
from channelos.simple_ads import snapshot
from planner_helpers import planner_rules
from test_planner_runtime import START
from test_runtime import build_resolved_channel


NOON = START + timedelta(hours=12)


def station(tmp_path, strategy='least_played', durations=(8, 10, 12, 14)):
    owned = build_resolved_channel(tmp_path, [40, 40, 40])
    spots = build_resolved_channel(tmp_path, durations, channel_number=12).media
    rules = planner_rules(start_at=NOON.isoformat(), cycle={'action': 'restart'})
    rules['groups'][0]['asset_ids'] = [item.asset.asset_id for item in owned.media]
    rules['windows'][0].update(end='13:00', bracket_minutes=1)
    raw = channel_to_mapping(owned.definition)
    raw.update(schema_version='0.7', programming={'mode': 'planner', 'planner': rules})
    raw['advertising'] = {
        'enabled': True, 'asset_ids': [item.asset.asset_id for item in spots],
        'selection_strategy': strategy, 'triggers': ['between_programs'], 'break_duration_seconds': 15,
    }
    return replace(owned, definition=ChannelDefinition.from_mapping(raw), ad_media=spots)


def spot_time(index):
    return NOON + timedelta(minutes=index, seconds=41)


@pytest.mark.parametrize('strategy', ['least_played', 'complete_rotation'])
@pytest.mark.parametrize('rescan', [False, True])
def test_pending_edit_inherits_all_advanced_reservations_up_to_activation(tmp_path, strategy, rescan):
    channel = station(tmp_path, strategy)
    store = RuntimeStore(tmp_path / 'runtime.db')
    now = NOON + timedelta(seconds=5)
    if rescan:
        # Two more spots become available after the live parent has been
        # reserved, but before the edit schedules the next cycle.
        old = ChannelRuntime.open(replace(channel, ad_media=channel.ad_media[:2]), store, now=NOON)
        old.break_store.close()
    live = ChannelRuntime.open(channel, store, now=now)
    with closing(live.break_store):
        original = [live.project_at(spot_time(i)).media.asset.asset_id for i in range(4)]
        assert len(set(original)) == 4
        assert len(live.break_store.plans_for_channel(7, start=NOON, end=spot_time(4))) == 1

    raw = channel_to_mapping(channel.definition)
    raw['programming']['planner']['edit_effect'] = 'next_cycle'
    raw['programming']['planner']['groups'][0]['name'] = 'Revised'
    edited = replace(channel, definition=ChannelDefinition.from_mapping(raw))
    pending = ChannelRuntime.open(edited, store, now=now)
    with closing(pending.break_store):
        assert spot_time(2) < pending.timeline.activation < spot_time(3)
        assert pending.timeline.initial_seed['ads']['counts'] == Counter(original[:3])
        assert pending.project_at(spot_time(3)).media.asset.asset_id == original[3]
        assert len(pending.break_store.plans_for_channel(7, start=NOON, end=spot_time(4))) == 1
        assert not pending.break_store.play_counts(7)

    reopened = ChannelRuntime.open(edited, store, now=spot_time(3))
    with closing(reopened.break_store):
        assert reopened.broadcast_at(spot_time(3)).media.asset.asset_id == original[3]
        assert reopened.break_store.play_counts(7) == Counter(original[:3])


@pytest.mark.parametrize('strategy', ['least_played', 'complete_rotation'])
@pytest.mark.parametrize('legacy_seed', [False, True])
def test_rescan_after_staging_refreshes_pending_seed_and_boundary(tmp_path, strategy, legacy_seed):
    channel = station(tmp_path, strategy, (8, 10))
    raw = channel_to_mapping(channel.definition)
    raw['advertising'].update(asset_ids=[], sources=[{'path': str(tmp_path / 'channel-12')}])
    channel = replace(channel, definition=ChannelDefinition.from_mapping(raw))
    store = RuntimeStore(tmp_path / 'runtime.db')
    live = ChannelRuntime.open(channel, store, now=NOON)
    live.break_store.close()
    raw['programming']['planner']['edit_effect'] = 'next_cycle'
    raw['programming']['planner']['groups'][0]['name'] = 'Revised'
    edited = replace(channel, definition=ChannelDefinition.from_mapping(raw))
    pending = ChannelRuntime.open(edited, store, now=NOON + timedelta(seconds=5))
    pending.break_store.close()
    if legacy_seed:
        # Before projected signatures, a pending edit carried only the ads
        # already reserved at edit time and no replayable rotation state.
        seed = pending.timeline.initial_seed
        seed['ads'] = live.timeline._checkpoint(NOON + timedelta(seconds=5))['ads']
        del seed['ads']['rotation_state']
        with store.connect() as connection:
            connection.execute('UPDATE planner_revisions SET seed=? WHERE channel_number=7 AND revision=?',
                               (json.dumps(seed), pending.timeline.revision))

    expanded = build_resolved_channel(tmp_path, [8, 10, 12, 14], channel_number=12)
    updated = replace(edited, ad_media=expanded.media)
    resumed = ChannelRuntime.open(updated, store, now=NOON + timedelta(seconds=10))
    with closing(resumed.break_store):
        projected = [resumed.project_at(spot_time(i)).media.asset.asset_id for i in range(4)]
        assert len(set(projected)) == 4
        assert resumed.timeline.initial_seed['ads']['counts'] == Counter(projected[:3])
        assert resumed.timeline.activation == resumed.project_at(spot_time(2)).parent_program_ends_at
        assert not resumed.break_store.play_counts(7)
        with store.connect() as connection:
            saved = connection.execute('SELECT seed FROM planner_revisions WHERE channel_number=7 AND revision=?',
                                       (pending.timeline.revision,)).fetchone()
            assert json.loads(saved[0])['ads']['projected_signature']

    reopened = ChannelRuntime.open(updated, store, now=spot_time(3))
    with closing(reopened.break_store):
        assert reopened.broadcast_at(spot_time(3)).media.asset.asset_id == projected[3]
        assert reopened.break_store.play_counts(7) == Counter(projected[:3])


@pytest.mark.parametrize('strategy', ['least_played', 'complete_rotation'])
def test_checkpoint_keeps_scores_on_pool_growth_and_restart(tmp_path, strategy):
    channel = station(tmp_path, strategy)
    store = RuntimeStore(tmp_path / 'runtime.db')
    old = replace(channel, ad_media=channel.ad_media[:2])
    before = NOON + timedelta(minutes=7, seconds=59)
    live = ChannelRuntime.open(old, store, now=before)
    with closing(live.break_store):
        history = live.break_store.play_counts(7)
        assert sorted(history.values()) == [4, 4]

    expanded = ChannelRuntime.open(channel, store, now=before)
    with closing(expanded.break_store):
        projected = [expanded.project_at(spot_time(i)).media.asset.asset_id for i in range(8, 16)]
        pool = set(channel.definition.advertising.asset_ids)
        assert set(projected[:4]) == set(projected[4:]) == pool
        assert expanded.break_store.play_counts(7) == history
        assert expanded.broadcast_at(spot_time(8)).media.asset.asset_id == projected[0]

    reopened = ChannelRuntime.open(channel, store, now=spot_time(8))
    with closing(reopened.break_store):
        actual = [reopened.broadcast_at(spot_time(i)).media.asset.asset_id for i in range(8, 16)]
        assert actual == projected
        assert reopened.break_store.play_counts(7) == Counter(history) + Counter(projected[:-1])


def test_manual_break_reserves_only_ads_once_across_checkpoint(tmp_path):
    channel = station(tmp_path)
    settings = replace(channel.definition.advertising, transition_behavior='hold', transition_seconds=1)
    first, second = settings.asset_ids[:2]
    show = channel.media[0].asset.asset_id

    def selector():
        return AdPlanner(channel.media, channel.ad_media, settings, 'test', 7)

    plans, end = selector().plan(show, NOON, 'fixed', NOON + timedelta(minutes=1))
    plan, = plans
    filler = PlannedSegment(show, plan.duration_seconds, 0, 1, event_type='filler')
    plan = replace(plan, segments=plan.segments + (filler,), reserved_seconds=plan.duration_seconds + 1)
    manual = CalendarBlockDefinition(NOON, show,
        ad_plan=snapshot((plan,), NOON, end + timedelta(seconds=1), 'test'))

    def compile_from(seed=None):
        return Compiler(channel.definition.programming.planner, assets_for(channel.media),
                        channel=7, manual=(manual,), ads=selector(), seed=seed)

    original = compile_from()
    original.day(until=NOON + timedelta(seconds=5))
    checkpoint = json.loads(json.dumps(original.snapshot()))
    assert checkpoint['ads']['counts'] == {first: 1}
    resumed = compile_from(checkpoint)
    projected = resumed.day(until=spot_time(1))
    assert [s.asset_id for s in projected.segments if s.kind == 'advertisement'] == [second]
    assert resumed.ads.counts == {first: 1, second: 1}


@pytest.mark.parametrize('priority,winner', [(30, 'calendar_boundary'), (1, 'between_programs'),
                                             (10, 'calendar_boundary')])
def test_boundary_collision_reserves_only_winning_placement(tmp_path, priority, winner):
    channel = station(tmp_path)
    settings = channel.definition.advertising
    first, second = settings.asset_ids[:2]
    placements = (
        AdPlacementDefinition('tail', 'between_programs', replace(settings, asset_ids=(first,), priority=10)),
        AdPlacementDefinition('edge', 'calendar_boundary', replace(settings, asset_ids=(second,), priority=priority)),
    )
    ads = AdPlanner(channel.media, channel.ad_media, replace(settings, placements=placements), 'test', 7)
    plans, _ = ads.plan(channel.media[0].asset.asset_id, NOON, 'show', NOON + timedelta(seconds=55))
    assert [p.trigger for p in plans] == [winner]
    assert ads.counts == {(first if winner == 'between_programs' else second): 1}


def test_legacy_counts_load_and_restored_scores_are_independent(tmp_path):
    channel = station(tmp_path)
    ads = AdPlanner(channel.media, channel.ad_media, channel.definition.advertising, 'test', 7)
    first, second = channel.definition.advertising.asset_ids[:2]
    legacy = ads.snapshot()
    del legacy['rotation_state']
    legacy['counts'] = {first: 5, second: 5}
    ads.restore(legacy)
    ads.counts.record(first)
    checkpoint = json.loads(json.dumps(ads.snapshot()))
    ads.restore(checkpoint)
    ads.counts.record(second)
    ads.restore(checkpoint)
    assert ads.counts == {first: 6, second: 5}
    assert ads.counts.last == {first: 11}


@pytest.mark.parametrize('order', ['sequential', 'shuffle'])
def test_simple_queue_resumes_with_unplayed_spot_after_pool_growth(tmp_path, order):
    channel = station(tmp_path)
    settings = replace(channel.definition.advertising, setup_mode='after_show', play_order=order)
    old = AdPlanner(channel.media, channel.ad_media[:2], settings, 'old', 7)
    show = channel.media[0].asset.asset_id
    first, _ = old.plan(show, NOON, 'one', NOON + timedelta(minutes=1))
    updated = AdPlanner(channel.media, channel.ad_media, settings, 'new', 7)
    updated.restore(old.snapshot())
    second, _ = updated.plan(show, NOON + timedelta(minutes=1), 'two', NOON + timedelta(minutes=2))
    assert {p.segments[0].asset_id for p in first + second} == set(settings.asset_ids[:2])


def test_next_fit_rejected_candidate_does_not_spend_an_ad_turn(tmp_path):
    channel = station(tmp_path)
    settings = channel.definition.advertising
    placements = (
        AdPlacementDefinition('mid', 'breakpoint', replace(settings, breakpoints_seconds=(25,))),
        AdPlacementDefinition('tail', 'between_programs', settings),
    )
    # The first show fits with its first break but fails on the second.
    media = tuple(replace(m, asset=replace(m.asset, duration_seconds=d))
                  for m, d in zip(channel.media, (49, 20, 40)))
    rules = channel.definition.programming.planner
    rules = replace(rules, windows=(replace(rules.windows[0], fit='next_fit'),))
    ads = AdPlanner(media, channel.ad_media, replace(settings, placements=placements), 'test', 7)
    compiler = Compiler(rules, assets_for(media), ads=ads, channel=7)
    projected = compiler.day(until=NOON + timedelta(seconds=5))
    assert projected.segments[0].asset_id == media[1].asset.asset_id
    assert ads.counts == {settings.asset_ids[0]: 1}
    assert ads.counts.last == {settings.asset_ids[0]: 1}
