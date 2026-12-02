# A Shortcut start announces itself with one alert on the card

When a Shortcut run reaches Capturing, Mic Presence sends one card update with an alert: title "VCDR", body "Recording", and the default sound. iOS can then show the card as a banner, so the user knows that the recording started. This amends [ADR-0007](0007-mic-presence-renders-recording-run-progress.md) and [ADR-0008](0008-shortcut-start-and-stop-are-separate-intents.md). Before this change, the card changed in silence, and only the Shortcuts "ran" pop-up told the user that something happened.

## Context

On iPad, a Shortcut in Control Center runs `If Is Recording → Stop Recording → Copy to Clipboard`, `Otherwise → Start Recording`. The card started on every run and was in Notification Center, but it did not always come up as a banner. Most times the user saw only the Shortcuts pop-up and could not tell that the recording had started.

- VCDR never asked iOS for an alert. Every request and every update of the card was silent.
- ActivityKit shows a Live Activity as a banner on a device with no Dynamic Island, such as an iPad, only when the device is unlocked, the app is not in use, and the update has an `AlertConfiguration` ([`Activity.update(_:alertConfiguration:)`](https://developer.apple.com/documentation/activitykit/activity/update(_:alertconfiguration:))). A request alone does not promise a banner.
- Why some starts showed a banner and others did not is not confirmed. Two candidates: a warm "Ready to record" card that VCDR only updates, and the Shortcuts pop-up that takes the banner space.

## Decision

- **An alert on the card (D1).** VCDR sends the announcement as an ActivityKit update with an `AlertConfiguration`. No local notification and no Shortcut step.
- **At Capturing, with the default sound (D2).** The alert comes when the microphone records, not at Arming. A start that fails before Capturing does not announce. The default sound tells the user that the recording started when they do not look at the screen.
- **Shortcut runs only (D3).** A keyboard run has its own surface in the keyboard, and an app run has the app. `RecordingRunOrigin.announcesCapturing` is true only for `shortcut`.
- **One alert per run.** The card announces on entry to Capturing. A renew of the card and the move to Finalizing stay silent.
- **No Control Center control (D4).** VCDR does not ship a `ControlWidget`. The user keeps their own Shortcut.

## Considered options

- **A local notification at Capturing.** Rejected: a second item next to the card, and it needs notification permission.
- **A Shortcut "Show Notification" step.** Rejected: every user must change their Shortcut, and the step runs before VCDR knows that Capturing started.
- **Announce at Arming.** Rejected: the alert would say "Recording" before the microphone records, and also for a start that then fails.
- **Announce for every Run Origin.** Rejected: a keyboard run and an app run already show the start on their own surface, and a sound on every dictation is noise.
- **A VCDR control in Control Center.** Rejected by the user for now. It does not replace the Shortcut, which also copies the text.

## Consequences

- iOS decides whether to show the banner. When the user is in VCDR, or the device is locked, the alert only plays the sound and updates the card.
- The sound plays when the microphone already records. It can go into the recording. Check this on a device.
- Verify on a device: 10 Shortcut starts with Hot-Session Timeout on Never, and 10 with a warm timeout. Each start must show the banner.
