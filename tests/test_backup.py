"""Backups: a consistent, restorable copy; only the last N kept."""

import sqlite3
import tarfile
from datetime import datetime

from assistant.backup import backups, make_backup
from assistant.services.household import open_household, user_data


def test_backup_can_be_restored(tmp_path):
    data_dir = tmp_path / "data"
    data_dir.mkdir()
    conn, me = open_household(data_dir / "assistant.db", {"me@x.com": "Grégory"})
    user_data(conn, me).tasks.add("Payer le loyer", None)  # the app is "running"
    (data_dir / "token.json").write_text("{}")

    archive = make_backup(data_dir)
    assert oct(archive.stat().st_mode & 0o777) == "0o600"
    assert oct(archive.parent.stat().st_mode & 0o777) == "0o700"

    # Restore: extract elsewhere, open the database, find the task.
    restored = tmp_path / "restored"
    with tarfile.open(archive) as tar:
        assert sorted(tar.getnames()) == ["assistant.db", "token.json"]
        assert all(member.mode & 0o077 == 0 for member in tar.getmembers())  # 600 inside too
        tar.extractall(restored, filter="data")
    copy = sqlite3.connect(restored / "assistant.db")
    assert copy.execute("SELECT title FROM tasks").fetchone()[0] == "Payer le loyer"
    assert copy.execute("PRAGMA integrity_check").fetchone()[0] == "ok"


def test_only_the_last_backups_are_kept(tmp_path):
    data_dir = tmp_path / "data"
    data_dir.mkdir()
    open_household(data_dir / "assistant.db", {"me@x.com": "Grégory"})
    for day in range(1, 6):
        make_backup(data_dir, keep=3, now=datetime(2026, 12, day, 3, 30))
    names = [p.name for p in backups(data_dir / "backups")]
    assert names == ["assistant-2026-12-03-0330.tar.gz", "assistant-2026-12-04-0330.tar.gz",
                     "assistant-2026-12-05-0330.tar.gz"]
    assert len(list((data_dir / "backups").iterdir())) == 3  # no temporary file left


def test_restore_puts_the_backup_back_and_keeps_the_current_data(tmp_path):
    from assistant.backup import restore_backup
    data_dir = tmp_path / "data"
    data_dir.mkdir()
    conn, me = open_household(data_dir / "assistant.db", {"me@x.com": "Grégory"})
    tasks = user_data(conn, me).tasks
    tasks.add("Avant la sauvegarde", None)
    archive = make_backup(data_dir)
    tasks.add("Après la sauvegarde", None)  # a change the restore will undo
    conn.close()

    kept = restore_backup(archive, data_dir)
    titles = lambda db: [r[0] for r in sqlite3.connect(db).execute("SELECT title FROM tasks")]
    assert titles(data_dir / "assistant.db") == ["Avant la sauvegarde"]
    assert titles(kept) == ["Avant la sauvegarde", "Après la sauvegarde"]  # can go back
    assert oct((data_dir / "assistant.db").stat().st_mode & 0o777) == "0o600"


def test_restore_refuses_a_strange_or_damaged_archive(tmp_path):
    import io
    import pytest
    from assistant.backup import restore_backup
    data_dir = tmp_path / "data"
    data_dir.mkdir()
    conn, _ = open_household(data_dir / "assistant.db", {"me@x.com": "Grégory"})
    conn.close()  # else SQLite may still write its journal into the file later
    before = (data_dir / "assistant.db").read_bytes()

    def archive_with(name, content):
        path = tmp_path / f"{len(list(tmp_path.iterdir()))}.tar.gz"
        with tarfile.open(path, "w:gz") as tar:
            info = tarfile.TarInfo(name)
            info.size = len(content)
            tar.addfile(info, io.BytesIO(content))
        return path

    with pytest.raises(ValueError, match="Not a backup"):
        restore_backup(archive_with("../.bashrc", b"echo hacked"), data_dir)  # path trick
    with pytest.raises(RuntimeError, match="damaged"):
        restore_backup(archive_with("assistant.db", b"not a database"), data_dir)
    assert (data_dir / "assistant.db").read_bytes() == before  # nothing changed


def test_restore_refuses_while_the_web_server_runs(tmp_path, monkeypatch):
    import socket
    import pytest
    from types import SimpleNamespace as NS
    from assistant import cli
    archive = tmp_path / "backup.tar.gz"
    archive.write_bytes(b"x")
    with socket.socket() as server:  # something listening, like the web interface
        server.bind(("127.0.0.1", 0))
        server.listen()
        cfg = NS(web_port=server.getsockname()[1], data_dir=tmp_path)
        with pytest.raises(SystemExit, match="stop it first"):
            cli.restore(cfg, [str(archive)])


def test_no_answer_means_no(monkeypatch):
    from assistant import cli
    def no_keyboard(prompt):
        raise EOFError
    monkeypatch.setattr("builtins.input", no_keyboard)
    assert cli.confirm_in_terminal("Really?") is False
