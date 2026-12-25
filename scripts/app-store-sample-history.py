#!/usr/bin/env python3
"""Puts sample dictations into an empty VCDR history database, for screenshots."""
import json
import sqlite3
import sys
import uuid
from datetime import datetime, timedelta, timezone

REFERENCE = datetime(2001, 1, 1, tzinfo=timezone.utc)  # Swift's reference date

# (minutes ago, what was said, AI output or None, label)
SAMPLES = [
    (4, "hey are we still on for lunch tomorrow i can book the place near the park", "Hey, are we still on for lunch tomorrow? I can book the place near the park.", "Dictation · Casual"),
    (52, "Remember to water the plants before the weekend.", None, None),
    (130, "hi maria thank you for the notes i will send the new draft by thursday and we can go through it together on friday morning", "Hi Maria,\n\nThank you for the notes. I will send the new draft by Thursday, and we can go through it together on Friday morning.", "Dictation · Formal"),
    (205, "The best part of the trip was the small bakery behind the station. We went there every morning.", None, None),
    (1490, "shopping list olive oil two lemons fresh basil and some good bread", "Shopping list: olive oil, two lemons, fresh basil and some good bread.", "Dictation · Messaging"),
    (1620, "Idea for the talk: start with the question, then show the answer, and only then explain how it works.", None, None),
    (2950, "could you please move our call to three o'clock i have a dentist appointment at two", "Could you please move our call to three o'clock? I have a dentist appointment at two.", "Dictation · Formal"),
]

now = datetime.now(timezone.utc)
with sqlite3.connect(sys.argv[1]) as db:
    for minutes, said, output, label in SAMPLES:
        at = now - timedelta(minutes=minutes)
        stamp = at.strftime("%Y-%m-%dT%H:%M:%S.000Z")
        record = str(uuid.uuid4()).upper()
        payload = {"id": record, "segments": [{"id": str(uuid.uuid4()).upper(), "text": said}],
                   "capturedAt": stamp, "lastUpdated": stamp, "schemaVersion": 1}
        if output:
            payload |= {"output": output, "label": label}
        seconds = (at - REFERENCE).total_seconds()
        db.execute("INSERT INTO conversations VALUES (?, ?, ?, ?, ?, 0, 0)",
                   (record, seconds, seconds, json.dumps(payload).encode(),
                    f"{at.strftime('%Y-%m-%dT%H-%M-%SZ')}_{record}.json"))
