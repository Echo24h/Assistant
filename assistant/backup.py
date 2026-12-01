"""Backups of the household's data: python -m assistant backup.

One file per run, in <data dir>/backups/, the last N kept:
    assistant-2026-12-01-0330.tar.gz
It holds a consistent copy of the database (SQLite's own backup, safe while
the app writes), the Google token (no new login after a restore) and the
tool-call log. Not the .env file: it holds the API keys, kept apart.

Not encrypted (yet): the files are readable by this user only (mode 600, in
a folder of mode 700), like the data itself.

The copies stay on the server (they protect against mistakes); taking them
elsewhere (the PC, a USB key) is a separate step, see docs/INSTALL.md.
Restore: python -m assistant restore FILE (restore_backup below).
"""

import shutil
import sqlite3
import tarfile
import tempfile
from datetime import datetime
from pathlib import Path

PREFIX = "assistant-"
EXTRA_FILES = ("token.json", "tool_calls.jsonl")  # copied as they are, if present


def make_backup(data_dir: Path, keep: int = 14, now: datetime | None = None) -> Path:
    """Write one backup and delete the oldest beyond `keep`. Returns its path."""
    folder = data_dir / "backups"
    folder.mkdir(mode=0o700, exist_ok=True)
    stamp = (now or datetime.now()).strftime("%Y-%m-%d-%H%M")
    archive = folder / f"{PREFIX}{stamp}.tar.gz"

    with tempfile.TemporaryDirectory(dir=folder) as work:  # same disk, mode 700
        work = Path(work)
        copy_database(data_dir / "assistant.db", work / "assistant.db")
        for name in EXTRA_FILES:
            if (data_dir / name).exists():
                shutil.copy2(data_dir / name, work / name)
        for file in work.iterdir():
            file.chmod(0o600)  # personal data: this user only, also once restored
        partial = work / "backup.tar.gz"
        with tarfile.open(partial, "w:gz") as tar:
            for file in sorted(work.iterdir()):
                if file != partial:
                    tar.add(file, arcname=file.name)
        partial.chmod(0o600)
        partial.replace(archive)  # appears complete or not at all
    remove_old(folder, keep)
    return archive


def copy_database(source: Path, target: Path) -> None:
    """A consistent copy, even while the web server writes (SQLite backup API)."""
    if not source.exists():
        raise FileNotFoundError(f"No database at {source}.")
    src, dst = sqlite3.connect(source), sqlite3.connect(target)
    try:
        src.backup(dst)
        if dst.execute("PRAGMA integrity_check").fetchone()[0] != "ok":
            raise RuntimeError("The copy of the database is damaged: backup stopped.")
    finally:
        src.close()
        dst.close()


def backups(folder: Path) -> list[Path]:
    """The backups, oldest first (the date is in the name)."""
    return sorted(p for p in folder.glob(f"{PREFIX}*.tar.gz") if p.is_file())


def remove_old(folder: Path, keep: int) -> None:
    for old in backups(folder)[:-keep] if keep > 0 else []:
        old.unlink()


ARCHIVE_FILES = {"assistant.db", *EXTRA_FILES}  # all a backup may contain


def restore_backup(archive: Path, data_dir: Path, now: datetime | None = None) -> Path:
    """Put a backup in place of the current data. Returns where the current
    database was kept (assistant.db.before-restore-...), to go back if needed.

    Everything is checked BEFORE the current data is touched: only the
    expected files, no path tricks ("../"), a database that is intact.
    The web server must be stopped (it would keep the old database open).
    """
    with tempfile.TemporaryDirectory(dir=data_dir) as work:
        work = Path(work)
        with tarfile.open(archive) as tar:
            names = set(tar.getnames())
            if not names <= ARCHIVE_FILES or "assistant.db" not in names:
                raise ValueError(f"Not a backup of this app: {sorted(names)}")
            tar.extractall(work, filter="data")  # "data": no absolute paths, no "../"
        check = sqlite3.connect(work / "assistant.db")
        try:
            intact = check.execute("PRAGMA integrity_check").fetchone()[0] == "ok"
        except sqlite3.DatabaseError:  # not even a database
            intact = False
        finally:
            check.close()
        if not intact:
            raise RuntimeError("The database in this backup is damaged: nothing changed.")

        stamp = (now or datetime.now()).strftime("%Y-%m-%d-%H%M%S")
        kept = data_dir / f"assistant.db.before-restore-{stamp}"
        current = data_dir / "assistant.db"
        if current.exists():
            copy_database(current, kept)  # a clean copy, including what the -wal holds
            kept.chmod(0o600)
        for leftover in ("assistant.db-wal", "assistant.db-shm"):
            (data_dir / leftover).unlink(missing_ok=True)  # they belong to the old database
        for file in work.iterdir():
            file.chmod(0o600)
            file.replace(data_dir / file.name)
    return kept
