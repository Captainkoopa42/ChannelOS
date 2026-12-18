"""Preserve the requested volume while a decoder output is changing."""
from types import SimpleNamespace

import pytest

from channelos.playback import LibVLCBackend


def test_output_handoff_retries_volume_and_mute_on_next_poll():
    calls = []
    backend = object.__new__(LibVLCBackend)
    backend._transition_level = .5
    backend._user_muted = True
    backend._player = SimpleNamespace(
        audio_set_volume=lambda value: calls.append(value) or (-1 if len(calls)==1 else 0),
        audio_set_mute=lambda muted: calls.append(("mute", muted)),
    )
    backend.set_volume(70)
    assert backend._volume_pending
    assert backend.get_volume() == 70
    backend._apply_audio_settings()
    assert calls == [35, 35, ("mute", True)]
    assert not backend._volume_pending
    with pytest.raises(ValueError):
        backend.set_volume(101)

