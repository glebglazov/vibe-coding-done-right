---
fragment: A41C7E90
generation: 0012
branch: vcdr-ios-ftue-full-access
---

+ Keyboard Setup
  The steps that take a user to START in the VCDR keyboard: turn on the keyboard, then allow Full Access. The app explains them in a sheet that opens by itself once, and in a card that shows at each visit until both switches are on. iOS holds the state of the switches, and Keyboard Setup reads it at each visit. The user can always skip it, because recording in the app does not need the keyboard.
  avoid: onboarding, FTUE, permission wizard
  under: Keyboard And App Reachability

+ Full Access
  The iOS switch "Allow Full Access" for the VCDR keyboard. The keyboard needs it to write commands to the Keyboard Channel, not to record: the app records. Without it, the keyboard still types with its letter keys.
  avoid: full-keyboard access, open access, keyboard permission
  under: Keyboard And App Reachability
