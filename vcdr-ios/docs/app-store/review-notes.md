# App Review notes (draft)

Paste the text under "Notes" into App Store Connect › App Review Information › Notes.
Before the first submission, check each statement against the build you submit.

## Notes

VCDR is a dictation app with a custom keyboard. Speech becomes text on the device,
with a downloaded speech model. No account is needed.

How to test:

1. Open VCDR and let it download a speech model (Settings › Transcription).
2. The first launch explains the keyboard and Full Access. "Not now" closes it: the
   setup is optional, and Settings › Keyboard Setup opens it again.
3. Start a recording, say a sentence, and stop it. The text appears.
4. Turn on the keyboard and Full Access: iOS Settings › Apps › VCDR › Keyboards.
5. In any app with a text field, switch to the VCDR keyboard and tap Start.

Why the keyboard asks for Full Access: the keyboard does not record. It sends start
and stop commands to the VCDR app through the App Group, and the app records. iOS opens
the App Group to a keyboard only with Full Access. Without Full Access, the keyboard
types with its letter keys and says to open the VCDR app, which explains Full Access.

Why the app uses background audio: the user can keep the microphone session ready
after a dictation, so the next start from the keyboard records at once, without a
switch to the app. This is off by default: the session ends when each recording
stops. The user turns it on in Settings › Mic Session › Keep Mic Warm For. While the
session is ready, a Live Activity shows it, and iOS shows its microphone indicator.

When the session is not ready, a start from the keyboard opens the VCDR app, which is
the keyboard's own containing app. After the recording starts, VCDR opens the URL
of the app the user typed in, when that app has one. In other apps, the user swipes
back, and VCDR shows how.

AI text processing is optional and off by default. It needs the user's own API key
for Anthropic, OpenAI, Google Gemini or OpenRouter, and the user's permission on the
provider's screen before VCDR sends it any text. On devices with Apple Intelligence,
VCDR can use Apple's on-device model instead. All other features work without AI.

Privacy policy: https://vcdr.glebglazov.me/privacy.html

## Risks we know of

- Background audio (2.5.4): the guideline names audio playback. Our use is recording
  that the user starts, with the system indicator and a Live Activity on screen.
- Private API (2.5.1): App Review rejected `LSApplicationWorkspace`, and VCDR's own
  code has no private API now. KeyboardKit still has private names in its binary. See
  [ADR-0012](../adr/0012-host-return-opens-a-url-that-the-keyboard-names.md).
