# ADR-0032: GigaAM runs through sherpa-onnx, on the Mac only

GigaAM-v4 (Russian and English, MIT) is offered as one more Transcription Model on macOS. It runs as int8 ONNX on the CPU through sherpa-onnx, a third transcription runtime beside FluidAudio and WhisperKit. It is a family of its own that declares no Capability. Parakeet Ultra stays the Default: on Russian speech with English terms, GigaAM left out about a third of the terms in our test, and Parakeet left out 5%.

A local package, `vendor/SherpaOnnx`, pins the two macOS binaries by checksum and wraps the few C calls VCDR makes. sherpa-onnx's own package does not resolve with Xcode 27, because the onnxruntime archive it pins holds broken symlinks. Its Swift wrapper also ends the process when a model does not load. The C library can still end the process on a damaged model or on audio shorter than one frame, so VCDR checks the files' hashes before each load and pads short recordings with silence.

The model takes at most 30 seconds in one call. A longer recording is cut in the middle of the quietest 0.3 seconds within the last 15 seconds of each 28, and the pieces are joined with a space. Nothing is dropped as silence.

## Considered Options

- **A third-party Core ML build on the neural engine.** Rejected: VCDR would own the mel front end and the decoding loop, and one published build matched the original on only 4 of 5 clips.
- **A voice activity detector to cut long recordings.** Rejected: it is one more model, and speech that it takes for silence is lost. sherpa-onnx cannot run GigaAM's own detector.
- **iOS in the same change.** Rejected: iOS records through a live view, so it needs a streaming provider, and no Swift port of GigaAM's streaming mode exists.

## Consequences

- The model holds about 1 GB of memory from its first use until VCDR quits (ADR-0016).
- When sherpa-onnx pins an onnxruntime archive that extracts, its own package becomes possible again, but the local one also skips the iOS and visionOS downloads.
- An older build cannot read the new key. If a Mode pins GigaAM, an older Mac build drops every custom Mode, the same cost as in ADR-0030.
