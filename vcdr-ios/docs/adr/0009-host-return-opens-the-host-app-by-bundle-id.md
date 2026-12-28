# Host Return opens the Host App by its bundle ID

> **Superseded by [ADR-0012](0012-host-return-opens-a-url-that-the-keyboard-names.md):** App Review rejected the private API. VCDR now opens the Host App by a URL from a catalog, in all builds.

After a Deep-Link Fallback start, VCDR does a Host Return: when the Recording Run is Capturing, VCDR brings the Host App to the front by its bundle ID. iOS then resumes the Host App on the screen the user left, because an open by bundle ID is not a navigation. VCDR learns the bundle ID from the private `_UIRemoteKeyboards.currentState.sourceBundleIdentifier` and opens the app with the private `LSApplicationWorkspace openApplicationWithBundleID:`. These are private APIs. VCDR Mobile goes to the App Store with them, as an accepted review risk (see [App Store release](#app-store-release)).

## Context

Wispr Flow does a Host Return. On iPadOS 27.2 its keyboard puts the Host App's bundle ID in its link, and about 1 second later the app asks lsd to open that bundle ID with no URL. Muxify came back on its terminal screen, with no touch in between. Wispr's return also fails sometimes, so it is a best effort, not a guarantee.

## Decision

- VCDR watches `sourceBundleIdentifier` from launch, because the value is there only for a short time. A host seen more than 5 seconds before the record link is not this link's host.
- VCDR leaves only when the run is Capturing, because an audio start can fail in the background. If there is no host, or the run is still Arming at the 2.5-second deadline, the user stays in VCDR with recording running and the swipe-back hint.
- VCDR checks each private step with `responds(to:)` before it calls it. If a step is missing, there is no Host Return.
- The keyboard and the record URL do not change.
- A Diagnostics switch turns Host Return off, so the recording page can be seen.

## App Store release

Added on 2026-12-07, when VCDR Mobile became an App Store app. Host Return stays in the Release build.

- App Store Review Guideline 2.5.1 allows public APIs only, so App Review can reject the build for Host Return. We accept this risk. Other dictation keyboards on the App Store return to the Host App, so a return is not a cause for rejection by itself.
- The `responds(to:)` checks also protect the App Store build: if a later iOS removes a private step, VCDR does not crash, and the user swipes back as before.
- If App Review rejects the build for this reason, Host Return goes out of the App Store build only. The Diagnostics switch and the swipe-back hint already give the behavior without it.

## Considered Options

- **Open a URL from a catalog of Host Apps.** The return worked, but `muxify://` made expo-router go to Muxify's home screen. A URL is a navigation, so it resumes only apps whose URL does nothing, and each app needs a catalog entry.
- **Follow the system "◀ App" back link** with `UIApplication._systemNavigationAction`. The action was always nil while the link was on screen.
- **Name the host in the keyboard.** KeyboardKit's path (`_UIKeyboardArbiterClient.automaticSharedArbiterClient`) is missing in the extension on iPadOS 27.2, and KeyboardKit's `resolveHostApplicationBundleId` returns nil. The keyboard knows only the host's process ID (`_hostProcessIdentifier`), and RunningBoard refuses to name a process for the keyboard (`Client not entitled`).

## Consequences

- Host Return works for every Host App, with no list of apps.
- The app learns the host about 0.8 seconds after launch, so the user is back about 1 second after the tap, the same time as Wispr Flow.
- iOS shows no "◀ VCDR" link in the Host App after the return.
- Measured on iPadOS 27.2 with Muxify. Not measured on iOS 26.x.
