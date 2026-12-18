"""Optional silent pictures for audio-only Radio Station programmes."""
from __future__ import annotations

import logging
from pathlib import Path

logger = logging.getLogger(__name__)
STILL_SUFFIXES = frozenset({".png", ".jpg", ".jpeg", ".bmp"})
SLIDE_SECONDS = 10


def radio_visual_files(source: Path) -> tuple[Path, ...]:
    """Resolve one MP4/still, or deterministic non-recursive slideshow files."""
    try:
        if source.is_dir():
            return tuple(sorted(
                (path for path in source.iterdir()
                 if path.suffix.casefold() in STILL_SUFFIXES and path.is_file()),
                key=lambda path: (path.name.casefold(), path.name),
            ))
        if source.suffix.casefold() in STILL_SUFFIXES | {".mp4"} and source.is_file():
            return (source,)
    except OSError:
        logger.warning("Radio visual is unavailable: %s", source)
    return ()


class RadioVisualPlayer:
    """Independent native image/video playback; never owns station audio."""

    def __init__(self, instance, states, attach):
        self._instance = instance
        self._states = states
        self._attach = attach
        self._source = None
        self._surface = None
        self._player = None
        self._items = ()
        self._index = 0
        self._failures = 0
        self._active = False
        self._attempted = False

    def select(self, source: Path | None) -> None:
        if self._source == source:
            return
        self.stop()
        self._source = source

    def attach(self, surface) -> None:
        self._surface = surface
        if self._player is not None:
            try:
                self._attach(self._player, surface)
            except Exception:
                logger.warning("Could not move the silent Radio Station visual", exc_info=True)
                self._drop()

    def _show_current(self) -> None:
        player = self._player
        path = self._items[self._index]
        media = self._instance.media_new_path(str(path))
        try:
            media.add_option(":no-audio")
            media.add_option(":no-video-title-show")
            if path.suffix.casefold() in STILL_SUFFIXES:
                media.add_option(f":image-duration={SLIDE_SECONDS}")
            if len(self._items) == 1:
                media.add_option(":input-repeat=-1")
            player.set_media(media)
        finally:
            media.release()
        if player.play() == -1:
            raise RuntimeError("could not play the selected visual")

    def play(self) -> None:
        if self._source is None or self._surface is None or self._active:
            return
        try:
            if self._player is not None:
                self._player.set_pause(0)
                self._active = True
                return
            if self._attempted:
                return
            self._attempted = True
            self._items = radio_visual_files(self._source)
            if not self._items:
                return
            self._player = self._instance.media_player_new()
            self._attach(self._player, self._surface)
            self._show_current()
            self._active = True
        except Exception:
            logger.warning("Could not start the silent Radio Station visual", exc_info=True)
            self._drop()

    def pause(self) -> None:
        if self._player is not None and self._active:
            try:
                self._player.set_pause(1)
                self._active = False
            except Exception:
                logger.warning("Could not pause the silent Radio Station visual", exc_info=True)
                self._drop()

    def poll(self) -> None:
        if self._player is None or not self._active:
            return
        try:
            state = self._player.get_state()
            if state == self._states.Playing:
                self._failures = 0
                return
            if state == self._states.Error:
                self._failures += 1
                if self._failures >= len(self._items):
                    logger.warning("Radio visual could not be decoded: %s", self._source)
                    self._drop()
                    return
            elif state != self._states.Ended:
                return
            self._index = (self._index + 1) % len(self._items)
            self._player.stop()
            self._show_current()
        except Exception:
            logger.warning("Could not continue the silent Radio Station visual", exc_info=True)
            self._drop()

    def _drop(self) -> None:
        player, self._player = self._player, None
        self._active = False
        if player is not None:
            try:
                player.stop()
            except Exception:
                logger.debug("Could not stop the silent Radio Station visual", exc_info=True)
            try:
                player.release()
            except Exception:
                logger.debug("Could not release the silent Radio Station visual", exc_info=True)

    def stop(self) -> None:
        self._drop()
        self._attempted = False
        self._index = 0
        self._failures = 0
