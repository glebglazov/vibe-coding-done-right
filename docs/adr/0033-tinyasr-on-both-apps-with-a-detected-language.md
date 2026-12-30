# ADR-0033: TinyASR on both apps, with a language detected from the recording

Telegram's TinyASR (English, Russian and Ukrainian, Apache 2.0) is offered as one more Transcription Model, on the Mac first and then on the iPhone. It is a 39 MB download that runs on the CPU. It is a family of its own that takes a Language Hint and the Dictionary's Spelling Hints. Parakeet Ultra stays the Default. TinyASR replaces GigaAM (ADR-0032) after it passes on real dictations. Until then the Mac offers both.

**The library.** TinyASR publishes Rust source and no Apple build. `scripts/build-tinyasr` builds an xcframework from one pinned commit, and `vendor/TinyASR` links it by checksum from a pre-release of this repository. A build of VCDR needs no Rust. It is a pre-release because the site's download button opens the latest normal release.

**The language.** TinyASR recognizes in one language that it must be given, and in the wrong one it writes wrong words with no error. On Detect, its language detector picks Russian or English from the audio of this recording. This amends ADR-0019. Nothing outside the recording is used, and the answer is not stored. Ukrainian must be chosen, because with it in the list the detector took 13 of 100 Russian clips for Ukrainian.

**Skipped speech.** On long English pieces TinyASR can jump over several seconds of clear speech. In our test it lost 23 and 33 words in a row. Both of its decodings do it, at different places, so choosing the other one does not help. Each word carries its time, so the package looks for 1.5 seconds or more between two words and recognizes that stretch again by itself. In the test this brought back both holes, and no other set of recordings got worse.

**Short words.** The voice detector needs a moment to settle, so a recording of one short word can come back empty. When a recording gives no text, the package recognizes it once more with a second of silence in front.

**The live view on the iPhone.** TinyASR streams by itself, so a live session hands it each buffer and shows what it returns (ADR-0022 has the other two routes). It runs in its low CPU mode on two threads. On Detect, the text starts after three seconds of speech, because the language detector needs that much. The audio before that is kept and recognized first.

## Considered Options

- **The simpler greedy decoding.** Rejected: it ignores the Dictionary, and it skips speech too.
- **The guard proposed in TinyASR's issue 91.** Rejected: it guards a decoding that this model does not use, so it never runs.
- **The Rust source in VCDR's build.** Rejected: each machine that builds VCDR would need Rust and five targets.

## Consequences

- TinyASR listens through a voice detector. Speech that the detector takes for silence is lost, which ADR-0032 avoided for GigaAM.
- One short word alone may be heard in the wrong language: a synthetic "Yes" came out as "Яс" on Detect. Choosing the language avoids it.
- It keeps at most 32 words or pairs of words from the Dictionary and does not say which, so the settings screen names the limits and gives no count.
- An older build cannot read the new key. If a Mode pins TinyASR, an older Mac build drops every custom Mode, the same cost as in ADR-0030.
