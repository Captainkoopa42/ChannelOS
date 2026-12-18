from types import SimpleNamespace
from unittest.mock import Mock

import pytest

pytest.importorskip("PySide6")


def test_shutdown_events_use_plain_channel_save_state():
    from channelos.channel_jobs import _mutation_active

    class Closing:
        @property
        def channelMutation(self):
            raise AssertionError("Qt wrapper is no longer usable")

    controller = Closing()
    assert not _mutation_active(controller)
    controller._channel_mutation = {"active": True}
    assert _mutation_active(controller)
    controller._channel_mutation = {"active": False}
    assert not _mutation_active(controller)


def test_static_home_does_not_attempt_to_tune_an_unassigned_channel():
    from channelos.couch_qt import CouchController

    home = SimpleNamespace(_surface_ready=True, _home_television={"mode": "static"},
                           _on_demand=SimpleNamespace(active=False), _playback={},
                           _actions=Mock(), _publish=Mock())
    CouchController.startHomePlayback(home)
    home._actions.continue_watching.assert_not_called()
    home._home_television = {"mode": "default"}
    CouchController.startHomePlayback(home)
    home._actions.continue_watching.assert_called_once_with(default_channel=1)
