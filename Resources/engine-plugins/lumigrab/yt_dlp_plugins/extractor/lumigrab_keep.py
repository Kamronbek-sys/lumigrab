"""Part of Lumigrab. The engine loads it by itself (--plugin-dirs).

To find the addresses of a video the engine needs the code of YouTube's player: 3 MB, the same for all videos for days.
Without this it fetches and takes apart that code anew for every single video. The engine can keep the result on disk,
but that is switched off in it; here it is switched on, and old results are cleared away.
Whatever goes wrong here must not get in the engine's way: then it simply works as it does without this file.
"""

KEPT = 3


def _switch_on():
    from yt_dlp.extractor.youtube.jsc._builtin.ejs import EJSBaseJCP

    if getattr(EJSBaseJCP, '_ENABLE_PREPROCESSED_PLAYER_CACHE', None) is not False:
        return
    solve = EJSBaseJCP._real_bulk_solve

    def _real_bulk_solve(self, requests):
        yield from solve(self, requests)
        try:
            _clear(self.ie.cache, self._CACHE_SECTION)
        except Exception:
            pass

    EJSBaseJCP._real_bulk_solve = _real_bulk_solve
    EJSBaseJCP._ENABLE_PREPROCESSED_PLAYER_CACHE = True


def _clear(cache, section):
    """A new player comes every few days, and nobody needs the one before the last."""
    import pathlib

    folder = pathlib.Path(cache._get_root_dir()) / section
    players = sorted(folder.glob('player*.json'), key=lambda f: f.stat().st_mtime, reverse=True)
    for old in players[KEPT:]:
        old.unlink(missing_ok=True)


try:
    _switch_on()
except Exception:
    pass
