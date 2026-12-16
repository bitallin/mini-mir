"""Stage Nightfall artifacts and publish complete sets under a per-target lock."""

import fcntl
import os
import shutil
import tempfile
from contextlib import contextmanager
from pathlib import Path


class StagingError(ValueError):
    pass


def _recover_stale(target, parent, names):
    for stale in sorted(parent.glob(f".{target.name}.staging-*")):
        if not stale.is_dir():
            continue
        backups = sorted(path for path in stale.glob(".backup-*") if path.is_dir())
        if backups:
            target.mkdir(parents=True, exist_ok=True)
            for name in names:
                saved = next((backup / name for backup in backups if (backup / name).is_file()), None)
                if saved is not None:
                    os.replace(saved, target / name)
                elif not (stale / name).exists() and (target / name).exists():
                    (target / name).unlink()
        shutil.rmtree(stale, ignore_errors=True)


@contextmanager
def staged_artifacts(target, names):
    target = Path(target)
    names = tuple(names)
    if not names or len(set(names)) != len(names):
        raise StagingError("artifact names must be a non-empty unique list")
    for name in names:
        if not isinstance(name, str) or not name or Path(name).name != name:
            raise StagingError(f"invalid artifact name {name!r}")
    parent = target.parent
    parent.mkdir(parents=True, exist_ok=True)
    lock_path = parent / f".{target.name}.lock"
    staging = None
    with lock_path.open("a+") as lock:
        fcntl.flock(lock.fileno(), fcntl.LOCK_EX)
        try:
            _recover_stale(target, parent, names)
            staging = Path(tempfile.mkdtemp(prefix=f".{target.name}.staging-", dir=parent))
            yield staging
            missing = [name for name in names if not (staging / name).is_file()]
            if missing:
                raise StagingError(f"staging missing artifacts: {', '.join(missing)}")
            target.mkdir(parents=True, exist_ok=True)
            backup = Path(tempfile.mkdtemp(prefix=".backup-", dir=staging))
            placed = []
            try:
                for name in names:
                    current = target / name
                    if current.exists():
                        os.replace(current, backup / name)
                    os.replace(staging / name, target / name)
                    placed.append(name)
            except Exception:
                for name in placed:
                    current = target / name
                    if current.exists():
                        current.unlink()
                for name in names:
                    saved = backup / name
                    if saved.exists():
                        os.replace(saved, target / name)
                raise
        finally:
            if staging is not None:
                shutil.rmtree(staging, ignore_errors=True)
            fcntl.flock(lock.fileno(), fcntl.LOCK_UN)
