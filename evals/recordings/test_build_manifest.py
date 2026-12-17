#!/usr/bin/env python3
"""Show that the manifest holds the pinned recordings with their raw text.

A Mac store and an iPhone export are built in a temp folder the way the apps
write them, so nothing here reads the real store.

Run: ./test_build_manifest.py
"""

import json
import sqlite3
import sys
import tempfile
import traceback
import wave
import zipfile
from pathlib import Path

from build_manifest import main

PINNED = "6F1C2A34-1111-4E4E-9A9A-000000000001"
UNPINNED = "6F1C2A34-2222-4E4E-9A9A-000000000002"
ORPHAN = "6F1C2A34-3333-4E4E-9A9A-000000000003"
SAMPLE_RATE = 16_000


def write_wav(path: Path, seconds: float) -> None:
    with wave.open(str(path), "wb") as audio:
        audio.setnchannels(1)
        audio.setsampwidth(2)
        audio.setframerate(SAMPLE_RATE)
        audio.writeframes(b"\0\0" * int(seconds * SAMPLE_RATE))


def mac_store(root: Path) -> None:
    folder = root / "Recordings"
    folder.mkdir(parents=True)
    for entry_id, seconds in [(PINNED, 2), (UNPINNED, 1), (ORPHAN, 1)]:
        write_wav(folder / f"{entry_id}.wav", seconds)
    (folder / "pinned.json").write_text(json.dumps([PINNED, ORPHAN]))
    with sqlite3.connect(root / "history.sqlite3") as db:
        db.execute("CREATE TABLE conversations (id TEXT, captured_at REAL, payload BLOB)")
        for entry_id in [PINNED, UNPINNED]:
            payload = {"id": entry_id, "segments": [{"text": "сделай deploy "}, {"text": "на staging"}]}
            db.execute("INSERT INTO conversations VALUES (?, ?, ?)", (entry_id, 787_000_000.0, json.dumps(payload)))


def read(path: Path) -> list:
    return [json.loads(l) for l in path.read_text().splitlines()]


def test_mac_store_gives_pinned_recordings_with_raw_text(tmp: Path) -> None:
    mac_store(tmp / "VCDR")
    out = tmp / "pinned.jsonl"
    main(["-o", str(out), "--root", str(tmp / "VCDR")])
    lines = read(out)
    assert [x["id"] for x in lines] == [f"vcdr/{PINNED}"], lines
    assert lines[0]["ref"] == "сделай deploy \nна staging", lines[0]["ref"]
    assert lines[0]["duration"] == 2.0
    assert lines[0]["captured_at"].startswith("2025-12-09"), lines[0]["captured_at"]
    assert Path(lines[0]["wav"]).is_file()


def test_all_takes_unpinned_and_skips_recordings_without_history(tmp: Path) -> None:
    mac_store(tmp / "VCDR")
    out = tmp / "all.jsonl"
    main(["-o", str(out), "--root", str(tmp / "VCDR"), "--all"])
    assert sorted(x["id"] for x in read(out)) == sorted([f"vcdr/{PINNED}", f"vcdr/{UNPINNED}"])


def test_iphone_export_is_read_from_its_zip(tmp: Path) -> None:
    write_wav(tmp / "a.wav", 1.5)
    archive = tmp / "export.zip"
    rows = [
        {"id": PINNED, "raw_text": "проверь Tailscale", "captured_at": "2026-12-17T09:10:00Z", "duration": 1.5, "pinned": True},
        {"id": UNPINNED, "raw_text": "нет", "captured_at": "2026-12-17T09:11:00Z", "duration": 1.5, "pinned": False},
    ]
    with zipfile.ZipFile(archive, "w") as export:
        export.writestr("manifest.jsonl", "".join(json.dumps(r, ensure_ascii=False) + "\n" for r in rows))
        for row in rows:
            export.write(tmp / "a.wav", f"{row['id']}.wav")
    out = tmp / "ios.jsonl"
    main(["-o", str(out), "--export", str(archive)])
    lines = read(out)
    assert [x["ref"] for x in lines] == ["проверь Tailscale"], lines
    assert Path(lines[0]["wav"]).parent.name == "ios-audio"
    assert Path(lines[0]["wav"]).is_file()


if __name__ == "__main__":
    failed = 0
    for name, test in list(globals().items()):
        if not name.startswith("test_"):
            continue
        with tempfile.TemporaryDirectory() as tmp:
            try:
                test(Path(tmp))
                print(f"ok   {name}")
            except Exception:
                failed += 1
                print(f"FAIL {name}")
                traceback.print_exc()
    sys.exit(1 if failed else 0)
