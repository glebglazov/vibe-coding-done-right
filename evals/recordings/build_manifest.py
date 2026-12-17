#!/usr/bin/env python3
"""Build a test manifest from the Pinned Recordings of the Recording Store.

Usage:
  ./build_manifest.py -o pinned.jsonl                   # this Mac's store
  ./build_manifest.py -o pinned.jsonl --export ios.zip  # an iPhone's Export All
  ./build_manifest.py -o all.jsonl --all                # every stored recording

Each output line is one recording, in the manifest shape the GigaAM harness
reads (research note gigaam-for-vcdr.md, Appendix A):

  {"id": "vcdr/<entry id>", "wav": "<absolute path>", "ref": "<raw text>",
   "captured_at": "<ISO 8601>", "duration": <seconds>, "pinned": true}

"ref" starts as the History entry's raw text: what the model that ran at the
time heard. It is not ground truth. Correct each "ref" by hand before you
score a model against it.

Sources:
  - The Mac store: ~/Library/Application Support/VCDR/Recordings/, one
    <entry id>.wav per recording, and pinned.json, the list of pinned ids.
    The raw text comes from the History Local Store, history.sqlite3, beside
    it. A recording whose History entry is gone is skipped.
  - An iPhone export: a zip of <entry id>.wav files and manifest.jsonl, one
    {"id", "raw_text", "captured_at", "duration", "pinned"} per line. The
    WAV files are extracted next to the output manifest.

Reads only. Never writes to the app's folders.
"""

import argparse
import json
import sqlite3
import sys
import wave
import zipfile
from datetime import datetime, timedelta, timezone
from pathlib import Path

DEFAULT_ROOT = Path.home() / "Library" / "Application Support" / "VCDR"
RECORDINGS_FOLDER = "Recordings"
PINS_FILE = "pinned.json"
HISTORY_DATABASE = "history.sqlite3"
EXPORT_MANIFEST = "manifest.jsonl"
# The Local Store keeps capture time as seconds since Apple's reference date.
APPLE_REFERENCE_DATE = datetime(2001, 1, 1, tzinfo=timezone.utc)


def raw_text(payload: dict) -> str:
    """The raw text of a History entry, joined as the app's inputText joins it."""
    return "\n".join(s.get("text", "") for s in payload.get("segments", [])).strip()


def history_entries(database: Path) -> dict:
    """Entry id -> (raw text, capture time) for every History entry."""
    uri = f"file:{database}?mode=ro"
    with sqlite3.connect(uri, uri=True) as connection:
        rows = connection.execute("SELECT id, captured_at, payload FROM conversations")
        return {
            entry_id.upper(): (
                raw_text(json.loads(payload)),
                APPLE_REFERENCE_DATE + timedelta(seconds=captured_at),
            )
            for entry_id, captured_at, payload in rows
        }


def wav_duration(path: Path) -> float:
    with wave.open(str(path)) as audio:
        return audio.getnframes() / audio.getframerate()


def line(entry_id: str, wav: Path, ref: str, captured_at: str, duration: float, pinned: bool) -> dict:
    return {
        "id": f"vcdr/{entry_id}",
        "wav": str(wav.resolve()),
        "ref": ref,
        "captured_at": captured_at,
        "duration": round(duration, 3),
        "pinned": pinned,
    }


def from_mac_store(root: Path, include_unpinned: bool) -> list:
    folder = root / RECORDINGS_FOLDER
    pins_path = folder / PINS_FILE
    pins = {p.upper() for p in json.loads(pins_path.read_text())} if pins_path.exists() else set()
    entries = history_entries(root / HISTORY_DATABASE)
    lines = []
    for wav in sorted(folder.glob("*.wav")):
        entry_id = wav.stem.upper()
        pinned = entry_id in pins
        if not (pinned or include_unpinned):
            continue
        if entry_id not in entries:
            print(f"skipped {wav.name}: its History entry is gone", file=sys.stderr)
            continue
        text, captured_at = entries[entry_id]
        lines.append(line(entry_id, wav, text, captured_at.isoformat(), wav_duration(wav), pinned))
    return lines


def from_export(archive: Path, destination: Path, include_unpinned: bool) -> list:
    destination.mkdir(parents=True, exist_ok=True)
    lines = []
    with zipfile.ZipFile(archive) as export:
        for raw in export.read(EXPORT_MANIFEST).decode("utf-8").splitlines():
            if not raw.strip():
                continue
            row = json.loads(raw)
            if not (row["pinned"] or include_unpinned):
                continue
            entry_id = row["id"].upper()
            wav = destination / f"{entry_id}.wav"
            wav.write_bytes(export.read(f"{row['id']}.wav"))
            lines.append(line(entry_id, wav, row["raw_text"], row["captured_at"], row["duration"], row["pinned"]))
    return lines


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("-o", "--output", type=Path, required=True, help="manifest to write")
    parser.add_argument("--root", type=Path, default=DEFAULT_ROOT, help="the Mac app's local storage root")
    parser.add_argument("--export", type=Path, help="an iPhone's Export All zip, read instead of the Mac store")
    parser.add_argument("--all", action="store_true", help="take unpinned recordings too")
    args = parser.parse_args(argv)

    if args.export:
        wav_folder = args.output.parent / f"{args.output.stem}-audio"
        lines = from_export(args.export, wav_folder, args.all)
    else:
        lines = from_mac_store(args.root, args.all)

    args.output.write_text("".join(json.dumps(x, ensure_ascii=False) + "\n" for x in lines))
    minutes = sum(x["duration"] for x in lines) / 60
    print(f"{len(lines)} recordings, {minutes:.1f} min -> {args.output}", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
