# Verify VCDR

The facts that an agent needs to check a change. The skills read it. VCDR ships in four parts, `ios`, `mac`, `server`
and `site`, and `scripts/ship-parts.ini` tells which folders belong to each. GitHub runs no CI.

## Light check

`make test-scripts` and the tests of the part that you change: `make test-server` and `make test-site` take some
seconds. `make test-mac` and `make test-ios` build an app first, so run them when a step of the work is done.

## Checks of a landing

`python3 -I scripts/pick-checks` prints them, from the files that the branch changed. They are the minimum: add a check
that can also see the change.

- `make local-check` runs the tests that the change needs, and posts the result to the commit. Run it after the push.
  It refuses a branch that does not have the newest `master`, so rebase first.
- `UNMAPPED` is a file that no check sees. Find in "What nothing covers" how to look at it.
- `vcdr-server/prompts.go` and `vcdr-server/handler.go` are `UNMAPPED` too, because a deploy of the server changes the
  apps that people have: `PromptFetcher` takes the Dictation prompt from the server, and the app uses it in place of
  its own. When you change the prompt, run the evals in `evals/dictation_prompts` (they ask a real model, so ask the
  user first), and compare it with the copy in `BuiltInPrompts.swift` of both apps.

## Suites

| Command | What it covers |
|---|---|
| `make test-ios` | The logic of the iOS app and of `Shared`, in the real app on a simulator: capture, history, sync, prompts, settings, models |
| `make test-mac` | The logic of the Mac app and of `Shared`: capture, hotkeys, paste, history, sync, styles, settings, models |
| `make test-server` | `gofmt`, `go vet`, and the handlers, the authentication and the prompts of the server |
| `make test-site` | The links between the files of the site, and what Sparkle needs in the appcast |
| `make test-scripts` | `scripts/pick-checks` |
| `make test-evals` | The scripts in `evals/dictation_prompts` and `evals/recordings`, with no model |
| `make build-ios` | The Release build of the app, the keyboard and the widgets for a device |
| `make build-mac` | The Release build of the Mac app |
| `make build-server` | The server compiles to a program |

- `SIMULATOR_UDID=<id>` gives `make test-ios` a simulator of your own, so that no other run disturbs it.
- The iOS tests start the app itself. On a simulator with no model, it can start to download one, and it asks the
  server for its prompts.
- The Mac tests overwrite the clipboard. They need no permission and no Apple account, and they leave the VCDR that you
  use open. A test that needs a second microphone skips itself.

## What nothing covers

- The screens of both apps. The UI tests of the iOS app only start it, and the scheme skips them. Look at a changed
  screen, and say in the PR what you saw.
- The keyboard and the widgets, which only compile. Use them on a device.
- Real dictation: the microphone, the speech models, the AI providers, and the paste into another app.
- iCloud sync between two devices, the real keychain, and the upgrade from a version that people have.
- That the prompt of the server and the copy in each app are the same.
- `build-release.sh` and `scripts/ios-testflight`: signing, notarization, the DMG and the upload. `UPLOAD=0 make
  testflight` and `./build-release.sh --version <x.y.z> --skip-notarization` build a package that goes to nobody. Both
  need an Apple team.
- The `Dockerfile`, the nginx settings and the Kamal settings of the server and of the site.
- `evals/dictionary_notes`, `mcp`, `.sbx`, and the scripts that make the screenshots and TinyASR.

## Full run

`make full-run PART=<part>`, with `ios`, `mac`, `server` or `site`. It runs the tests of the part and its Release build,
goes on after a failure, and ends with one line: the part passed or FAILED. Above it, each app suite has its counts and
the path of its log. An app needs Xcode. `ios` needs a simulator too: `make full-run PART=ios SIMULATOR_UDID=<id>`.

It does not report itself: the `green-main` skill writes the status `good-to-ship/<part>` and the issue with
`scripts/good_to_ship.py`. The mark of a part stays on later commits until one changes a folder or a link of that part.

## Before a release

`python3 -I scripts/release_risks.py --part <part>` shows what you risk with this commit. It decides nothing.

- `ios`: `make testflight` shows it and asks before the upload. Right after a landing, `make testflight LANDING=<PR>`
  does neither: the PR tells the risks under "What we release".
- `mac`: `./build-release.sh` shows it and asks before the build.
- `server` and `site`: no command here deploys them and asks. Run the report first, then `kamal deploy` in `vcdr-server`
  or `vcdr-site`. `./build-release.sh --publish` also deploys the site, with all that is on the commit, so look at the
  report of `site` before it too.

With no terminal, show the report to the person who decides, and set `RISKS=seen` only after their yes.

## Lands alone

`pick-checks` prints `LANDS-ALONE` for the code that changes stored data: the database schemas, the move of record files
to iCloud, and the keychain. It does not see the moves of older data in files that also do other work, such as
`FileHistoryStore.swift`, `AppSettings.swift`, `ProviderKeyStore.swift` and `SharedConstants.swift`: a change of such a
move lands alone too. A new form of the record files in iCloud lands alone too, because a device with an older
app reads them.

## Merge

"Rebase and merge": `gh pr merge --rebase`. Each commit of the branch stays on `master`, so each one is a change that
works.
