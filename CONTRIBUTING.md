# Contributing

Thanks for taking a look. This is a small, deliberately focused app — a menu bar
counter for pomodoros finished on external hardware. Contributions that keep it
small are very welcome.

## Getting set up

You need the Swift toolchain, which comes with either Xcode or the Command Line
Tools (`xcode-select --install`).

```bash
git clone https://github.com/markgustetic/pomodoro-count.git
cd pomodoro-count
just            # list every recipe
just dev        # run straight from source, on a scratch store
just test       # run the test suite
just install    # build and install into /Applications
```

[`just`](https://github.com/casey/just) is optional (`brew install just`); every
recipe is a short shell command you can also run by hand.

### One wrinkle with tests

swift-testing and XCTest ship with **full Xcode**, not the Command Line Tools.
`just test` handles this: if your active toolchain is the CLT it borrows Xcode
for that one command via `DEVELOPER_DIR`, which needs no `sudo`. If you have
only the Command Line Tools installed, everything except `just test` still works.

## Making a change

1. Branch off `main`.
2. Write a test. The suite lives in `Tests/PomodoroCountTests/` and is fast
   (well under a second) — there is no excuse not to.
3. Make sure `just test` passes and the app still builds (`just build`).
4. Open a pull request. CI runs the tests and a bundle build on every PR.

### What makes a good change here

- **Fixing something that's wrong** — always welcome.
- **Small, self-contained features** that fit the app's one job. If it needs a
  new tab, a new dependency, or a preferences window, please open an issue to
  talk it through first.
- **Not** a rewrite, a new architecture, or a dependency that could be twenty
  lines of AppKit.

### Dependencies

There is exactly one: [Sparkle](https://sparkle-project.org), which handles
updates. It earns its place — macOS ships no updater, and a hand-rolled one
means implementing signature verification for downloaded executables, which is
precisely the code you do not want to write yourself.

That's the bar for a second one. Please open an issue before adding anything.

### Licensing your contribution

By opening a pull request you agree that your contribution is licensed under
this project's [MIT licence](LICENSE), and that the maintainer may also release
it under different terms in future — including as part of a closed-source or
commercially licensed version of the app.

No paperwork, no CLA to sign; opening the PR is the agreement. Sign your commits
off with `git commit -s` if you would like that on the record explicitly.

Why ask at all for a menu bar pomodoro counter: relicensing needs the permission
of everyone who holds copyright in the code. Today that is one person, so it is
a one-file decision. The moment a contribution lands without this understanding
it becomes a conversation with every past contributor, or their code coming back
out. Saying it up front costs nothing and keeps the choice cheap. Nothing here
takes anything away from you — your contribution stays MIT for everyone,
permanently, exactly as it would have been.

## Style

Match the surrounding code. Some conventions worth knowing:

- Comments explain *why*, not *what*. If a workaround is non-obvious — see
  `MenuBarPanel.dismiss()` — say what breaks without it.
- Views are small `private var` chunks of `RootView` rather than a deep tree of
  files.
- Colours come from `Palette` so both themes stay in sync. Don't hardcode one.
- Anything touching `AppModel` is `@MainActor`.

## Project layout

| Path | Purpose |
|------|---------|
| `Sources/PomodoroCount/Model.swift` | Data model, timer engine, persistence |
| `Sources/PomodoroCount/Store.swift` | The `data.json` read/write, schema versioning, backups |
| `Sources/PomodoroCount/PomodoroCountApp.swift` | App entry, flag handling, `MenuBarExtra`, panel dismissal |
| `Sources/PomodoroCount/SingleInstance.swift` | Hands a second copy's launch to the app already running |
| `Sources/PomodoroCount/RootView.swift` | The panel shell (Focus / History / Settings) |
| `Sources/PomodoroCount/CategoryRows.swift` | Category rows — aiming the session target, the `±` counter |
| `Sources/PomodoroCount/HistoryTab.swift`, `Heatmap.swift`, `HoverTooltip.swift` | History charts, Year heatmap, the hover card |
| `Sources/PomodoroCount/SettingsTab.swift`, `CategoryEditor.swift` | Settings, and adding / removing / reordering categories |
| `Sources/PomodoroCount/Theme.swift` | `Palette` — every colour in both themes |
| `Sources/PomodoroCount/Styles.swift` | Shared button and control styles |
| `Sources/PomodoroCount/StatusIcon.swift` | Menu bar icon + text rendering |
| `Sources/PomodoroCount/HotKey.swift` | Global hotkey (Carbon `RegisterEventHotKey`) |
| `Sources/PomodoroCount/ShortcutRecorder.swift` | Click-to-record shortcut control |
| `Sources/PomodoroCount/PreviewRenderer.swift` | `--preview` headless panel render |
| `Tests/PomodoroCountTests/` | The test suite |
| `Tools/make-icon.swift` | Draws the app icon (`Resources/AppIcon.icns`) |
| `build-app.sh` | Compiles, assembles and signs the `.app` bundle |
| `Tools/spm` | `swift build`/`run`/`test` with the SDK named to the linker — use it instead of calling `swift` directly |
| `packaging/homebrew/`, `packaging/sparkle/`, `packaging/signing/` | Cask template, updater keys, Developer ID setup |

Not every file is listed. The pattern worth knowing is that decision logic gets
pulled out of the SwiftUI views into small pure types — `TargetPick`,
`CountAdjust`, `CategoryAdvance`, `Reorder`, `HistoryReadout`, `HeatmapLayout` —
so it can be unit-tested without a view. New behaviour should follow that shape;
`AGENTS.md` lists the full set.

## Testing UI behaviour

Logic is covered by the test suite. The panel itself is a `MenuBarExtra`, which
no test framework drives well — for that, `just preview` renders all three tabs
to a PNG without needing a menu bar, which catches layout problems quickly. CI
runs the same render on every PR as a crash check.

Bare `just preview` renders a fixed set of demo categories. To see a state that
demo data can't reach — an archived category, a pinned session target, a list
long enough to hit the scroller's height cap — seed a store, edit the JSON, and
render against it:

```bash
Tools/spm run PomodoroCount --seed-store /tmp/s.json   # known categories, then exit
just preview /tmp/s.json                               # render it after editing
```

The seed step has no recipe of its own because `--seed-store` writes and
exits; it goes through `Tools/spm` rather than a bare `swift run` so it shares
one build with everything else (the wrapper's header says what it adds, and
why a bare build is a different app); `just dev /tmp/s.json` then runs the app itself against that store. Bare
`just dev` uses a scratch store under `.build/dev-store`, never your real
history — the installed app is usually running on that file, and two processes
saving one `data.json` overwrite each other. A
`--store` path that doesn't exist is an error rather than a silent fall back to
the demo data — that distinction matters, because three renders against three
different stores coming back identical looks like an answer.

The renderer hosts the view in an offscreen window and draws the real AppKit
hierarchy rather than using SwiftUI's `ImageRenderer`, which cannot rasterize
NSView-backed controls — with `ImageRenderer` the switches and steppers came out
as yellow placeholder blocks and the History day-list vanished entirely. If you
add a control that renders oddly in a preview, suspect that boundary first.

One honest limitation: the offscreen window is never key, so controls draw in
their inactive state. Switches look grey in a preview and accent-tinted in the
running app. That's the renderer, not your change.

## Releasing

Maintainers only:

1. Update `VERSION` and add a `CHANGELOG.md` section for it.
2. Merge to `main`; CI checks the two agree.
3. Run `just release`. It re-checks those, runs the tests, tags `vX.Y.Z`, and
   pushes the tag. The release workflow then builds the app, signs it with the
   project's Developer ID, sends it to Apple for notarization, staples the
   ticket, zips and checksums the result, publishes the GitHub Release, and
   updates the Homebrew cask.

A tag build **fails** if the signing secrets are missing rather than quietly
publishing an unsigned app — the README promises a signed one, and a release
that silently isn't is worse than a release that doesn't happen. To build
without signing on purpose, dispatch the workflow instead of pushing a tag.
The same goes for the Sparkle private key: without it a tag build would publish
no `appcast.xml`, and since installed copies read the feed from the *latest*
release, that would break update checks for everyone.
`packaging/signing/README.md` covers the one-time Apple-side setup.
