# Host Return opens the Host App by a URL

App Review rejected VCDR for `LSApplicationWorkspace`, and asked us to remove all references to non-public API. So VCDR no longer opens the Host App by its bundle ID. The keyboard puts the Host App's bundle ID in the record link, and VCDR opens that app's URL from a catalog with the public `UIApplication.open`. VivaDicta, a dictation keyboard on the App Store, returns the same way. This replaces [ADR-0009](0009-host-return-opens-the-host-app-by-bundle-id.md) in all builds.

## Decision

- The keyboard asks KeyboardKit for the Host App's bundle ID (`resolveHostApplicationBundleId`). It asks when it appears, to wake the lookup, and again at the tap, because the first answer can name the previous app.
- The tap waits at most 0.3 seconds for the name. If the first ask already ended with no name, the tap does not wait.
- `HostReturnURLs` holds the catalog. Its entries come from VivaDicta (MIT License). It has custom schemes only: a universal link opens Safari when the user chose Safari for that site.
- An app whose URL is known to leave the user's screen is not in the catalog: Safari, Claude, Orca and Muxify.
- VCDR leaves only when the run is Capturing, as before. With no name, no catalog entry, or no Capturing in 2.5 seconds, the user stays in VCDR with recording running and the swipe-back hint.
- The Diagnostics switch stays.

## Considered Options

- **Keep the private API out of the App Store build only**, as ADR-0009 planned. Two builds with two behaviors mean that we test one and ship the other.
- **Keep `_UIRemoteKeyboards` to name the host.** It worked on iPadOS 27.2, but it is private API too, and App Review asked us to remove all of it.
- **Remove Host Return.** The swipe-back hint works in all apps. But a return in the apps that allow it is better than none.

## Consequences

- Host Return works for fewer apps. Muxify, for which ADR-0009 was measured, has no return until it has a URL that keeps its screen.
- KeyboardKit gave no name on iPadOS 27.2 when we measured it for ADR-0009. If that is still so, there is no Host Return on that version, and every cold start needs the swipe back.
- KeyboardKit 10.9.7 has private names in its own binary (`_UIKeyboardArbiterClient`, `_hostProcessIdentifier`), and its lookup uses them. They were in the rejected build too, and App Review did not name them. KeyboardKit 11 moves them to a separate plugin, so an upgrade without the plugin removes them, and removes the Host App's name with them.
