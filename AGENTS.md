# Pomodoro Count — agent guide

A macOS menu bar app that counts the pomodoros you finish *somewhere else* —
external hardware first, built-in timer second. Swift Package Manager, SwiftUI
with deliberate AppKit reach-ins, macOS 14+.

## Commands

```bash
just test        # full suite (swift-testing; borrows Xcode's toolchain if the CLT is active)
just build       # release .app into ./build (build-app.sh: compile, bundle, icon, ad-hoc sign)
just install     # build, replace /Applications copy, relaunch
just dev         # run from source, no bundle, on a scratch store (.build/dev-store); `just dev <path>` for another
just preview     # render the whole panel (all three tabs) to a PNG, headless
just uitest      # both UI bundles: reorder dynamics, then XCUITest against the real menu bar item
just uitest-dynamics  # only the harness-driven reorder tests — unattended, no Automation Mode prompt
just release     # tag VERSION and push the tag; CI publishes
```

`just uitest` needs xcodegen and a full Xcode, and its XCUITest half asks a
person at the keyboard to grant Automation Mode. The `DynamicsTests` bundle is
split out precisely so it doesn't: it drives `--reorder-window` with posted
CGEvents and the Accessibility API, which is not XCUITest, so it runs
unattended — but it does move the real pointer, so leave the machine alone
while it runs. **CI runs only the XCUITest half** (`-only-testing:UITests`):
GitHub's runner has no Accessibility permission, so the dynamics cases all fail
there with an empty AX tree. Those four are a local gate, not a CI one.

Single suite: `Tools/spm test --filter ReorderTests` (prefix `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` if the active toolchain is the Command Line Tools — `just test` does this dance for you).

**Compile through `Tools/spm`, never a bare `swift build`/`run`/`test`.** It is
`swift <subcommand>` plus the flags that name the SDK to the link step. Without
them SwiftPM's default build system (Swift 6.4 on) stamps the binary's
`LC_BUILD_VERSION` with `sdk 14.0` — the deployment target — and macOS reads
that stamp to decide which AppKit and SwiftUI behaviours the app gets. Measured
on macOS 27.2: an `sdk 14.0` build never resizes its panel after the first
opening, so Settings is clipped at both ends with the tab picker out of reach;
the same binary with only the stamp rewritten resizes on every tab. It also
draws controls in the older style, so a bare build is a visibly different app
from the bundle. `build-app.sh` refuses to bundle a binary whose stamp is not
the SDK's version; every `just` recipe already goes through the wrapper. Check
any binary with `otool -l <binary> | grep -A4 LC_BUILD_VERSION`. A panel whose
height never changes between tabs is this until proven otherwise.

Debug flags on the binary. They do **not** all compose, so the list is by flag
rather than by bullet:

- `--store <path>` — redirect persistence. Always use a scratch store for
  experiments. Composes with a normal run, with `--preview`, and with
  `--reorder-window` — the override is set before the harness builds its model,
  so the harness reads it. Only `--seed-store` ignores it, because that flag
  writes to its own argument.
- `--seed-store <path>` — write a store with known categories and exit. Writes
  to its own argument, not to `--store`.
- `--preview <png> [--hover] [--armed-break] [--theme Synthwave]
  [--history-range Week|Month|Year] [--hover-graph <index>] [--store <path>]`
  — render the whole panel headlessly and exit. The overrides are applied
  *after* the model is built, so each composes with `--store` as well as with
  the built-in demo state.
- `--reorder-window` — hosts the panel UI in a plain window (see the harness
  rule below).

**To preview a specific app state,** seed a store, hand-edit the JSON, and
render it: `--seed-store s.json`, edit, then `--preview out.png --store s.json`.
Without `--store` the render shows hardcoded demo categories, and several states
are unreachable that way — a pinned session target, an archived category, a
category list long enough to exercise `PanelTabScroller`'s height cap. A
`--store` path that does not exist is an error, never a silent fallback to the
demo data: `--preview` ignoring `--store` outright is a bug this project has
already had once, and it cost more than a crash would have, because three
renders against three different stores came back byte-identical and looked like
an answer. The store is read through a copy, so a render never writes back to
the file it was pointed at — which matters because `--armed-break` completes a
whole focus session and `AppModel` persists on `didSet`.

The maintainer's workflow: commit and push each finished step, then
`just install` so the running app matches the commit.

## The panel is the architecture

The UI lives in a `MenuBarExtra` `.window` panel — a **non-activating
`NSPanel`** — and most non-obvious decisions in this codebase trace back to
that one fact:

- **AppKit drag sessions never start in it.** `List.onMove` and
  `.draggable`/`.dropDestination` are structurally dead here (both were tried;
  rows simply don't move). Reordering is a hand-built `DragGesture` measured in
  a **named coordinate space on the list container** — never `.local`, whose
  frame the gesture's own effects move (that feedback loop was the historical
  reorder stutter; `docs/superpowers/specs/2026-07-28-category-reorder-design.md`
  has the full post-mortem).
- **The panel dismisses when it loses key status.** Alerts and
  `confirmationDialog` would close the very panel they're confirming in, so
  dialogs are popovers (`AddCategoryForm`, `RemoveCategoryConfirmation`). A
  popover is its own window: it inherits the environment but not the
  appearance, so it must apply `.themed(palette)` itself.
- **`@EnvironmentObject` does not reliably reach popover content** and fails
  by crashing. Popover content takes the model (or closures) as parameters.
- **The panel sizes to its content's *ideal* height**, and a bare
  `ScrollView`'s ideal is next to nothing — tabs wrapped in one collapsed the
  panel to 255pt. Long tabs sit in `PanelTabScroller` (PanelMetrics.swift),
  which measures content and pins height to `min(content, screen cap)`.
- **"Is the panel open?" is a question about the window, not the button.**
  `NSStatusBarButton.state` goes `.on` only when SwiftUI itself handled the
  click; a panel raised any other way leaves it `.off` while the panel is up,
  and it has also been observed `.on` with the panel shut. `MenuBarPanel`
  answers from `NSApp.windows` instead — a *visible* window that isn't the
  status bar window. Visible, not present: SwiftUI keeps the panel's window
  around after the first opening and merely hides it, so existence answers
  "has it ever been opened". Both readings are measured; the button one cost a
  `presentIfClosed` that closed the panel it was asked to show.
- **"The panel just opened" is a question about the window too.** `onAppear`
  on the panel's root fires for the first opening only on macOS 27 — SwiftUI
  keeps the content alive along with the window — so anything that must happen
  per opening hangs off `MenuBarPanel.onEveryOpening`, which watches the panel
  become key. Clearing delivered banners is the one caller, and it silently ran
  once per launch while it lived in `onAppear`.
- **Opening and closing the panel from code goes through `MenuBarPanel.Route`.**
  Up to macOS 26 that means clicking the status item's button, which runs
  SwiftUI's own toggle. On macOS 27 the button has no action: SwiftUI answers
  AppKit's *expanded interface session* instead, and a programmatic click only
  sticks the button's state on. Closing is the public
  `expandedInterfaceSession.cancel()`; opening has no public call, so it uses
  the private `_requestExpandedInterfaceSession`, looked up by name. If an OS
  update makes `present()` go quiet, that selector is the first thing to check.
- **A second copy of the app hands its launch to the first and quits**
  (`SingleInstance`). Clicking a notification does not talk to the running app
  — it asks Launch Services to open the *bundle ID*, and with several copies
  registered (installed, `build/`, DerivedData) it may well start a different
  one. Two instances share one `data.json` and overwrite each other. The
  election orders on `(launchDate, pid)`, which is total on purpose: ordering
  on the date alone lets two copies that start together both stand down, which
  leaves no app at all. A missing launch date reads as `.distantPast`, never a
  dropped roster entry — dropping one silently switches the guard off. The
  newcomer must exit *promptly*, without waiting to confirm anything: while it
  lives it holds the activation it launched with, and the panel it just asked
  for loses key status and dismisses. The waiting belongs on the other side,
  where `showPanelOnceAlone` polls until it is the only copy left.
  "Promptly" means one step into AppKit's launch, not zero: the newcomer runs
  a bare `NSApplication` (`Courier` — no scene, no `AppModel`, it must never
  open the store) as far as `applicationDidFinishLaunching`, because that is
  the first moment it can know what it was launched *for*. A launch's URLs
  reach `application(_:open:)` before that callback (measured on 27.2), so a
  copy started to open `pomodorocount://log` forwards the URL
  (`openURLsNotification`, payload in `object`) and asks for no panel; exiting
  from `main` dropped the pomodoro and opened a panel instead. Reproduce with
  two bundled copies on a scratch store: `open -n -a <copy A> --args --store
  <scratch>`, then `open -a <copy B> "pomodorocount://log"` — and quit the
  installed app first, or it is the elder and takes the handoff.
- **Synthetic mouse events cannot drive the panel's gestures** (clicks work,
  gestures never fire — XCUITest and raw CGEvent streams alike). The
  `--reorder-window` harness exists for automated gesture work, with one rule,
  documented on `ReorderHarness`: *reproducing a failure there is evidence;
  reproducing a success is not.* Drag-start in the real panel can only be
  verified by hand. Headless verification recipe: drive the harness (or read
  the real panel's state) through the Accessibility API — element frames and
  `accessibilityValue`s — plus posted CGEvents.

## Model and persistence

- `AppModel` is the one `ObservableObject` almost everything observes.
  `records` and `settings` save to disk on `didSet`; a burst of related
  changes brackets itself in `suspendSaves()`/`resumeSaves()` (resume on the
  cancelled path too — an unbalanced suspend silently stops all persistence).
- The 0.5s countdown lives in `SessionClock`, split from `AppModel` so ticks
  invalidate only the two views that display seconds (the big countdown, the
  menu bar label). Do not add `@Published` fast-tickers to `AppModel`.
- One JSON file (`data.json`), schema-versioned. `Settings` decodes
  **field-by-field with defaults** so old files always load — new fields must
  follow that pattern. A newer-schema file and an unreadable file are both
  backed up before the next save can overwrite them; history must never be
  silently lost. "Unreadable" covers two failures: bytes that won't decode
  (copied aside), and a file that is there but whose *read* failed (moved
  aside — a rename needs no read access). Only file-not-found means a new
  install (`AppModel.isMissingFile`); `try?` on the read once made every
  failure look like one. If the move fails too, `unreadStoreNeedsRescue`
  stops `save()` writing until a later attempt succeeds.
- Categories are keyed by **normalized name**, archived rather than deleted
  (records keep their labels; re-adding a name reunites it with its history).
  The fallback bucket always exists. Order is array order in
  `settings.categories`.
- `pomodorocount://log[?category=Name]` logs externally; a URL may not invent
  categories — unknown names land in the bucket.
- A timer record is dated **when the session ended, not when the app noticed**
  (`AppModel.sessionEnd(scheduled:now:)`). The countdown is a wall-clock end
  date checked on a tick, and a sleeping Mac does not tick, so a session that
  ran out overnight is only found on wake. `complete()` reads `endDate` before
  clearing it and stamps the record with that, clamped to now; the cup stamps
  the press. Anything that reports on a just-finished session must not assume
  it counts toward today — the completion banner branches on exactly that.
- **A timer firing is not evidence its hour has arrived** — the same sleeping
  Mac again. The end-of-day reminder keeps its fire date in `nudgeDue` and
  `settleNudge(now:)` compares it with the clock, from the timer *and* from
  every wake: due earlier today delivers late, due on an earlier day is
  dropped (`NudgeDue`). Anything else scheduled by wall-clock hour should take
  the same shape rather than trusting the callback.
- Every record-appending path also calls `realignTarget()` — append first, so
  the record credits the target it ran against, then realign. It holds two
  automatic triggers: a met target hands off to the **highest-ranked** category
  with a goal left (the list is a priority ranking, not a rotation), and a
  `settings.targetAimedOn` stamp from an earlier day restarts the plan at the
  top. Both are suppressed while a focus session is actually running, so an
  external log can't re-aim a session Start already pointed elsewhere, and both
  are gated by `settings.autoAdvanceTarget`. `settings.targetPinned` suppresses
  the first on its own: it is set by `pickTarget(_:)` only when the user aims at
  a category that is *already met*, which is the one reading of that pick, and
  it is what makes a deliberate overshoot last longer than one pomodoro.
  Record-*removing* paths (`undoLast`, `unlogToday`) deliberately do not
  realign: the advance is forward-only, and a correction must not move the
  target out from under a Start already pressed.
- A one-time task is a `Category` with `expiresOn` set — the start of the day
  it was added — kept in the same `settings.categories` array, inserted at
  index 0 (`AppModel+Tasks.swift`). There is no second list on purpose:
  everything that walks categories treats a task as one. `expireTasks()` runs
  on every `handleDayChange` *before* `realignTarget()`, so a target left on a
  gone task is re-aimed by the existing start-of-day rule, and from `load()`
  for models built without a launch. Both it and `addTask`'s aim skip a focus
  session that is actually running, for the same reason `realignTarget()`
  does. `moveCategory` refuses any move that would put a task below a
  standing category or a category above a task. The drag goes through
  `dragCategory(from:towards:)` instead, which stops the row at that line and
  **returns the index the row actually ended on** — the gesture must take its
  `currentIndex` from that, never from the slot it asked for. Assuming the
  request succeeded is how a refused move once left the gesture steering a
  different row and reordering it.
- `Phase` has **four** cases, and `.breakReady` is a state of its own, not a
  flavour of idle: a finished session's break is armed at its configured length
  waiting to be started or skipped. Anything that switches on phase must handle
  it — the compiler catches the `switch`es, not the `if phase == .idle` checks.
  Its length reads `nextBreakIsLong` (nothing has started, so that is the only
  truthful source); once the break is *running*, `currentBreakIsLong` is, because
  `startBreak()` has already zeroed `focusSessionsThisCycle`. A calendar-day
  change is the third way a break ends: `handleDayChange` clears it and
  restarts the long-break cycle, with two exemptions. A break armed on the new
  day itself survives — `breakEnteredOn` is the stamp that tells the two apart.
  And a break *still counting down* when the date changes keeps running
  (`isCountingDown(at:)`: running, with time left as of the moment of asking):
  it was merely in progress at midnight, not left overnight, though its cycle
  restarts like idle's. `isRunning` alone can't make that call — it stays true
  for a countdown that ran out during a sleep until the first tick after wake. The cycle
  also restarts on a day change found at `.idle`
  (`DayRollover.Action.restartCycle`: no timer to stop, just the counter), but
  deliberately not at `.work` — the wake that reports the new day is the same
  one that lets an overdue session fire, and leaving the counter alone is what
  makes both orderings land the session on the same nth of the cycle.
- `suspendSaves()` has three call sites (a drag reorder, and the two
  record-append-plus-realign pairs above) and **counts depth**, because the
  hotkey and the URL scheme fire the latter two mid-drag; only the outermost
  resume writes. So each suspend needs its own resume. A spare resume is fine
  (the count clamps at zero), a missing one is not — and unlike the old `Bool`
  a count can't heal itself, which is why the drag resumes on view teardown as
  well as on end and cancel.

## Theming

Every color routes through `Palette` (Theme.swift) — including error red.
AppKit-backed controls (switches, steppers, text fields) can't be restyled,
only told which appearance to draw via the palette's `chrome`; that's why
Synthwave forces `.dark`. Raw `Color.red`/`.primary`/borderless button styles
have each burned this codebase before; the WHY comments at the call sites say
how.

Two rules the palette exists to enforce, both learned the hard way:

- **A button style must branch on `ControlState`, not on pressed/hovering.**
  The three styles each read `@Environment(\.isEnabled)` and finish with
  `.dimmed(state, palette)`, so `.disabled(…)` is visible; before that, a dead
  button looked live and swallowed the press. Disabled outranks hover — a
  disabled control must not brighten under the pointer, and must stay dark under
  `PreviewOverrides.forceHover`.
- **Don't put two neon light sources in one card.** Synthwave's tints are
  bright enough that a filled button matching the text above it makes the pair
  bloom into one shape. `ButtonTint.electricCyan` sits deliberately deeper than
  `idleColor` for that reason, and a white label needs the gradient's *midpoint*
  to clear ~4.5:1 — the top stop is what fails first.

## Signing

`build-app.sh` is the only place that calls `codesign --sign`. It takes
`CODESIGN_IDENTITY` (default `-`, ad-hoc); a real identity also gets
`--options runtime --timestamp`, both of which notarization requires. The
release workflow imports the certificate, reads the identity back out of the
keychain, and hands it to the script — it does no signing of its own, and
`--deep` appears only in `codesign --verify`, never in signing.

Local builds stay ad-hoc; **releases are signed and notarized, and a tag build
fails outright without the signing secrets** rather than publishing an unsigned
app that README.md and the cask both promise is signed. A tag build likewise
fails without `SPARKLE_PRIVATE_KEY`: the feed URL is
`releases/latest/download/appcast.xml`, so one release published without an
appcast 404s the update check of every existing install. `workflow_dispatch`
stays permissive — that is how to rehearse the pipeline or cut an unsigned build
deliberately, and it is why the release-notes footer branches on `HAS_SIGNING`
rather than asserting.

`build-app.sh` also **refuses to build if anything in `Sources/` imports
`AppIntents` while the bundle has no `Metadata.appintents`.** Xcode emits that
file by running `appintentsmetadataprocessor`; this SwiftPM build does not, and
without it Shortcuts and Spotlight cannot see an intent that otherwise compiles,
links and signs perfectly — measured, not assumed. Don't delete the check to get
a build through; the metadata step it is asking for is sketched in Linear MAR-71.

The nested walk is an **explicit list** of Sparkle's four inner binaries, and a
missing one fails the build. It replaced a `find -maxdepth 3` that never reached
`Versions/*/XPCServices`, so both XPC services silently kept the ad-hoc signature
Sparkle ships — invisible while everything was ad-hoc, fatal under a Developer
ID. A Sparkle upgrade that moves them should break here, not at Apple.

Sparkle accepts an update whose **EdDSA key** matches *or* whose **code signing
identity** matches — one may change per release, never both. Changing both
strands every existing install permanently. One-time Apple-side setup is in
`packaging/signing/README.md`.

## Conventions

- **Comments record WHY, and stay.** Decisions that look odd carry their
  reasoning in place (often "measured, not assumed"). Don't re-litigate a
  commented decision without new evidence; don't strip the comments.
- **Tested logic is extracted from SwiftUI.** `Reorder.destination`,
  `HeatmapLayout.cells`, `HeatmapLayout.metrics`, `HeatmapLayout.hitTest`,
  `HeatmapLayout.center(of:)`, `PanelMetrics.tabHeightCap(visibleHeight:)`,
  `CategoryAdvance.next(after:in:pinned:)`, `CountAdjust.newestTodayIndex`,
  `StatusIcon.glyph(phase:running:)`, `HistoryReadout.tooltip`,
  `TooltipPlacement.origin`, `DayRollover.action(phase:breakEnteredOn:newDay:countingDown:)`,
  `TargetPick.action(isAlreadyTarget:pinned:autoAdvance:)`,
  `TaskExpiry.surviving(_:today:)`, `TaskExpiry.moveKeepsTasksOnTop(_:from:to:)`
  `TaskExpiry.reachableDestination(_:from:towards:)`,
  `NudgeDue.action(due:now:)`,
  `SingleInstance.request(for:)`, `SingleInstance.urls(fromPayload:)` and
  `Shortcut.canBeGlobal(keyCode:carbonModifiers:)`
  are pure and unit-tested; views are thin over them. Follow that shape: new
  behavior gets a failing test first, in `Tests/PomodoroCountTests`
  (swift-testing, not XCTest). The glyph is the clearest case for why: it was
  lifted out of the drawing routine so that a phase arriving without its own
  glyph rule fails a test, instead of waiting for someone to notice the wrong
  icon in the menu bar.
- Commit subjects are short imperative sentences that tell the story
  ("Measure the drag in the list's own coordinate space"), bodies explain the
  why; CHANGELOG.md (Keep a Changelog) gets an entry for user-visible changes,
  and `just release` refuses to tag without one.
- The four CI jobs (tests, bundle+preview smoke, UI reachability, version/
  changelog consistency) must stay green; the UI job's name is deliberate —
  it proves the panel opens, not that dragging works.
