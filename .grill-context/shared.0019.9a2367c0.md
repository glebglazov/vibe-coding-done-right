---
fragment: 9a2367c0
generation: 0019
branch: vcdr-recordings-keep-recent
---

+ Recording Store
  The opt-in, on-device folder of the most recent recordings, one audio file per History entry, named by the entry's conversation id. It is off by default, it never syncs, and it is not in device backups. Rolling deletion keeps it under a count cap and a size cap.
  avoid: audio cache, recording history, audio archive
  under: Local Storage and Sync

+ Pinned Recording
  A recording in the Recording Store that rolling deletion never removes; the set a model test is run against. It counts toward the size cap but not the count cap, and deleting its History entry still deletes it. The pin is local and never part of the synced History record.
  avoid: starred recording, saved recording, test file
  under: Local Storage and Sync
