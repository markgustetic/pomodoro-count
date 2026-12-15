# Projects: lifetime hours for a body of work

A project is a category that also keeps score over its whole life: total
hours, days worked, a weekly trend, progress toward an optional estimate, and
a finished state with a card that stays. It is a row in the same list as
categories and one-time tasks, so a pomodoro still goes to exactly one place.

## Why

A category answers "did I do my three of Deep work today". Nothing answers
"how long has the thesis taken". The data is nearly there — records are filed
under a category name and never deleted — but History looks back a year at
most, counts pomodoros rather than time, and has no notion of a thing being
done. And one piece is missing outright: a record does not say how long it
was, so hours can only be guessed from whatever the Focus setting is today.

## Decisions already made

These were settled with the maintainer before this was written; they are
recorded so nobody re-derives them.

| Question | Answer |
| --- | --- |
| Project vs category | A row of its own. A pomodoro goes to a category *or* a project, never both. No second label on `Record`. |
| Pomodoros → hours | Each record stores its own minutes from now on. Older records are priced at the current Focus setting. |
| Goals | Optional daily goal (exactly a category's) plus an optional total estimate in hours. |
| Ending | "Finish" takes it off the Focus tab and keeps a card. Reopenable. Plain Remove still exists. Never automatic. |
| Where stats live | A "Projects" grouping in History, beside "By day" and "By category". |
| Stats | Hours, pomodoros, progress to estimate, days worked, date span, weekly trend, pace, projection, today, this week. |
| Ranking | Mixed with categories. Tasks stay on top; no new drag rule. |
| Creation | From Settings. A category converts to a project and back, keeping its history. |

## Scope

In: minutes on `Record` and in the CSV; the project kind on `Category`; the
estimate; conversion; finish, reopen and removal of a finished entry; the
pure stats; the History "Projects" view; the marker on Focus and Settings
rows; one lifetime line in the row's count popover; preview flags; the schema
bump; tests; changelog, README and AGENTS.md.

Out:

- A project label *on top of* a category. One record, one name.
- A per-project pomodoro length, or editing a past record's minutes.
- Backfilling minutes onto existing records. A missing length stays missing
  in the file and is priced at read time — see below.
- Finishing automatically at the estimate. Estimates run over.
- "+ Project" on the Focus tab. Starting a project is a few-times-a-year act
  and belongs with the rest of the setup.
- Projects with categories off. A project is a category row, and the Focus
  tab shows category rows only when categories are enabled — the same
  prerequisite one-time tasks have.
- A fourth tab, and App Intents (`build-app.sh` refuses those; MAR-71).
- Changing the built-in `--preview` demo state or the README screenshots.

## Model

### Minutes on a record

```swift
struct Record {
    ...
    /// How long this pomodoro was, in minutes. nil for a record written
    /// before lengths were kept: its length is not known, and anything
    /// showing hours prices it at the current Focus setting.
    /// Optional so the synthesized decoder treats it as decodeIfPresent.
    var minutes: Int?
}
```

Who writes what:

- **A session that runs out** stores the length it was *started* with.
  `startWork()` captures `settings.workMinutes` into an in-memory
  `sessionMinutes`; `complete()` reads it. Editing Focus mid-session changes
  the next session, not this record — `remaining` already behaves that way.
- **The cup button (`restNow()`)** stores the time actually worked:
  `SessionLength.worked(plannedMinutes:remaining:)`, where `remaining` is
  `endDate.timeIntervalSinceNow` for a running session and `clock.remaining`
  for a paused one, read before either is cleared. It still counts one
  pomodoro, as now. A 50-minute session ended at 30 adds 30 minutes.
- **Manual, hotkey and URL logs** store `settings.workMinutes` at that
  moment. The hardware's real length is unknowable; the Focus setting is the
  user's own statement of what a pomodoro is.

`logFinishedFocusSession(at:)` gains a `minutes:` parameter; its two callers
know the value differently, exactly as they already know `endedAt`
differently.

**Old records stay nil.** No migration stamps them. The file keeps saying
"length unknown", and hours are computed with `record.minutes ??
settings.workMinutes`. The cost is stated plainly: changing Focus re-prices
pomodoros logged before this shipped, and only those. Stamping them at
upgrade would freeze the same guess while making it indistinguishable from a
measurement.

### The project kind

```swift
struct ProjectInfo: Codable, Equatable {
    /// 1...9999, or nil for a project with nothing to measure against.
    var estimateHours: Int?
}

struct Category {
    ...
    /// Set for a project. nil for a standing category and for a task.
    /// Optional, so every existing data.json loads with no projects.
    var project: ProjectInfo? = nil
    var isProject: Bool { project != nil }
}
```

A struct holding one field, rather than a `Bool` and a loose
`estimateHours`: the kind and its data arrive and leave together, so a
category can never carry an estimate it has no use for.

A task is never a project: `expiresOn` and `project` are never both set.
`addTask` sets no project, and `setProject` refuses a task.

A project's start is **derived** — the day of the first record under its
name — not stored. A stored start would have to be invented for a converted
category and could then disagree with the records.

### Finished projects

```swift
struct FinishedProject: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var estimateHours: Int?
    var dailyGoal: Int      // restored on reopen
    var finishedOn: Date
}

// Settings
var finishedProjects: [FinishedProject] = []   // decodeIfPresent ?? []
```

A second list, deliberately, where the tasks design refused one. A task has
to be walked by everything that walks categories; a finished project has to
be walked by *nothing* — not `resolve`, not `todayProgress`, not the advance,
not the goal total. Leaving it in `settings.categories` behind a `finishedOn`
would need a filter at every one of those sites, and the one that was missed
would put a dead project back in the ranking.

Its records are untouched and keep its name, which is the archiving
`removeCategory` already does. Its stats are computed from those records the
same way a live project's are.

### `AppModel+Projects.swift` (new)

- `addCategory(name:dailyGoal:project:)` — the existing method gains a
  defaulted `project: ProjectInfo? = nil`.
- `setProject(id:_:)` — sets or clears `project` on a row. Refuses a task.
  Converting to a project keeps the goal; converting back discards the
  estimate and nothing else.
- `canFinishProject(id:) -> Bool` and `finishProject(id:now:) -> Bool`.
  Refused when the row is not a project, and **while a focus session aimed at
  it is in flight** (`phase == .work`, running or paused): `resolve` sends a
  record for a name no longer in the list to the bucket, so finishing then
  would lose the project its last pomodoro and leave the final total one
  short. Otherwise: one assignment to `settings` that removes the category,
  appends the `FinishedProject`, and clears `targetPinned` if the target was
  this row — the same pin rule `removeCategory` keeps. `realignTarget()` is
  not called; removal does not call it either, and the target name left
  behind resolves to the bucket until the next record or pick.
- `reopenProject(id:) -> Bool` — one assignment: appends a `Category` with
  the saved name, goal and estimate at the **end** of the ranking (it has
  been out of the plan; it does not get to jump the queue) and drops the
  entry. Its records reunite by name, as any re-added name does.
- `removeFinishedProject(id:)` — drops the entry. Records stay, and the name
  becomes an ordinary archived name again.
- `projectStats(...)` — thin over `ProjectStats.compute` (below).

**A finished project's name is reserved.** `isCategoryNameAvailable` and
`isFallbackNameAvailable` both also refuse a name in `finishedProjects`, so
adding, renaming and the bucket's rename all inherit it. Without this, a new
category called "Thesis" would silently absorb a finished thesis's history
and its card would keep growing. The add form's message for this case reads
"That's a finished project — reopen it from History."

`pomodorocount://log?category=Thesis` for a finished project lands in the
bucket: it is not a live category, and a URL may not invent one. No change.

### Schema version

`currentSchemaVersion` goes from 1 to 2. Every new field is additive and a
1.6.0 build reads a v2 file correctly — but it then *saves* without
`minutes`, `project` and `finishedProjects`, and per-record minutes cannot be
reconstructed. The bump makes that older build copy the file to
`data-v2-backup.json` first, which is what the version exists for.
`CategoryMigrationTests.schemaVersionIsUnchanged` is replaced by tests that a
v1 file loads unchanged and that a save writes 2.

## Pure logic

Each is free of SwiftUI and `AppModel`, tested first.

### `SessionLength.worked(plannedMinutes:remaining:) -> Int`

`(planned × 60 − remaining) / 60`, rounded to the nearest minute, clamped to
`1...planned`. One minute at least: the pomodoro counted, so it cannot weigh
nothing.

### `HoursFormat`

`text(minutes:)`: under an hour "45 min"; under 100 hours one decimal with a
trailing ".0" dropped ("31.5 h", "3 h"); from 100 hours whole ("128 h").
`spoken(minutes:)` spells the unit for VoiceOver ("31.5 hours").

### `ProjectEstimate.parse(_:)`

The estimate field's text → `.none` (empty or whitespace), `.hours(Int)`
(1...9999), or `.invalid`. The form's Add state and message hang off it.

### `ProjectStats`

```swift
struct ProjectStats: Equatable {
    var pomodoros: Int
    var minutes: Int
    var daysWorked: Int            // distinct calendar days with a record
    var firstDay: Date?            // start of day; nil with no records
    var lastDay: Date?
    var minutesToday: Int
    var minutesThisWeek: Int       // today and the six days before, as weekCount
    var weeks: [WeekStat]          // oldest first, empty weeks included
    var weeksTruncated: Bool       // true when the life is longer than 26 weeks
    var paceMinutesPerWeek: Int?   // nil with no records
    var outlook: Outlook
}

struct WeekStat: Equatable, Identifiable { let start: Date; let minutes: Int }

enum Outlook: Equatable {
    case noEstimate
    case projected(Date)
    case stalled               // an estimate, work left, none of it recent
    case reached(overMinutes: Int)
}

struct Request {
    let name: String
    let estimateHours: Int?
    let endingAt: Date     // now for a live project, finishedOn for a finished one
}

static func compute(records: [Record], requests: [Request],
                    fallbackMinutes: Int, calendar: Calendar) -> [String: ProjectStats]
```

One pass over `records` for every project asked for, keyed by normalized name
— the Projects view shows several cards and must not walk the history once
per card. `endingAt` is per request because each finished project ended on
its own day. "Today" and "this week" are measured back from `endingAt` too;
a finished card simply does not show them.

- **Weeks** are calendar weeks (`.weekOfYear` in the given calendar) from the
  week of the first record through the week of `endingAt`, zeros included so
  a stall is a visible gap. Only the last 26 are kept.
- **Pace** is minutes per week over a trailing window ending at `endingAt`.
  The window is the project's age in days, clamped to 7...28: a project
  younger than four weeks is averaged over its own life, and never over less
  than a week, so two good days do not project a year of them.
- **Outlook**, with an estimate set: minutes at or past the estimate is
  `.reached(overMinutes:)`; otherwise a pace of zero is `.stalled`; otherwise
  `.projected` — `endingAt` plus `remaining ÷ pace` weeks, rounded up to a
  day.
- A finished card's trend therefore ends where the project did, not today.

### `ProjectReadout`

The strings the card shows, so they are asserted rather than eyeballed:
`progress` ("31.5 h of 80 h", or "31.5 h" with no estimate), `counts`
("38 pomodoros · 14 days"), `recent` ("1.7 h today · 6.5 h this week"),
`span` ("Started Nov 3" / "Nov 3 – Dec 12"), `pace` ("5.2 h a week"),
`outlook` ("At this pace: around Feb 14" / "No recent work" /
"Estimate reached" / "4 h over"), `weekTooltip` ("Week of Nov 3 · 6.5 h"),
and the card's `accessibilityValue`.

## Interface

### Focus tab

A project row is a `CategoryRow` with a `flag` glyph at caption size in
`palette.textDim` before the name, in the slot a task's `sun.max` uses, and
"Project" appended to the row's tooltip. `CategoryProgress` gains
`var isProject = false` (a defaulted `var`, for the reason `isTask` is one),
and `accessibilityValue` appends ", project".

The row does **not** show lifetime hours. `todayProgress` runs on every model
change, and a lifetime total is a pass over all records per project row.
Instead `CategoryCountPopover` takes an optional `lifetime: String?` and shows
it as one caption line ("31.5 h of 80 h") under the counter; the caller
computes it inside the popover closure, so it costs a pass only when the
popover is opened.

### Settings

`AddCategoryForm` in its Settings presentation gains a `SegmentedControl`,
Category | Project, above the name field. Project changes the caption to "New
project", reveals an "Estimate in hours (optional)" field, and Add passes
`ProjectInfo`. An invalid estimate disables Add and says why, as the taken
name does. Task mode is untouched.

`CategorySettingsRow`:

- the marker slot shows `flag` for a project, with the tooltip "Project —
  tracks lifetime hours";
- a new `ellipsis.circle` button sits before Remove, in a fixed-width slot
  that a task row leaves empty — a control present on only some rows is what
  made the name fields ragged last time. It opens `ProjectOptionsPopover`:
  a "Track as a project" switch, the estimate field while it is on, and
  "Finish project" for a project.

The popover takes the category and closures, applies `.themed(palette)`, and
paints its own background — the three things every popover in this panel has
to do.

### History → Projects

`HistoryTab.Grouping` gains `.projects = "Projects"`. The segment is offered
only when categories are on and at least one project or finished project
exists, so History is unchanged for anyone not using this. If the last one
goes while it is selected, the tab falls back to "By day".

The range picker, chart, tiles and export above the switch are untouched: they
describe all pomodoros. Below the switch, in Projects mode, sits `ProjectList`
(new file, `ProjectsView.swift`) — its own `View`, so the History graph's
hover state, which re-evaluates `HistoryTab.body` on every pointer move, does
not recompute project stats.

```
  [By day] [By category] [Projects]

  ┌──────────────────────────────┐
  │ Thesis               31.5 h  │   name · total
  │ ████████░░░░░░░░  of 80 h    │   only with an estimate
  │ 38 pomodoros · 14 days       │
  │ 1.7 h today · 6.5 h this week│
  ├──────────────────────────────┤   expanded on click
  │ ▁▂▅▃▆▂▁▁▄▆  hours per week   │
  │ Started Nov 3 · 5.2 h a week │
  │ At this pace: around Feb 14  │
  │               Finish project │
  └──────────────────────────────┘

  Finished
   Tax return
   12.5 h · Mar 3 – Apr 9
```

- **Active cards** in ranking order. The header is a button that expands the
  card in place; one card is open at a time. Inline, not a popover: the
  detail is part of what the tab is showing, and `PanelTabScroller` already
  measures content that grows.
- **The trend** is one capsule per week. Hovering shows `HoverTooltip` with
  the week and its hours, hit-tested by `SparklineLayout.index` and placed by
  `TooltipPlacement.origin` — the Focus sparkline's arithmetic, reused. Its
  hover state lives in the card. Past 26 weeks the caption reads "last 26
  weeks".
- **Progress bar** drawn from `palette.accent`; past the estimate it is full
  and the text carries the overage. One accent light source per card.
- **Finish project** is a `HoverTextButtonStyle` button, no confirmation —
  Reopen undoes it. While `canFinishProject` is false it is disabled, visibly
  (the styles branch on `ControlState`), with the tooltip "Finish the running
  session first".
- **Finished** rows sit under a caption heading, newest first, each the name
  over one line of total and dates (on one shared line, two dates with years
  would truncate the name). Expanding one shows pomodoros, days worked, the estimate comparison and the
  trend ending at `finishedOn`, with **Reopen** and **Remove**. Remove opens
  `RemoveCategoryConfirmation`, which gains a `message` parameter so it can
  say "Its pomodoros stay in your history. Only this card is removed."
- No pace or projection on a finished card; there is nothing left to project.

### CSV

The header becomes `timestamp,source,category,minutes`. The cell is empty for
a record with no stored length — the export is described as lossless, and a
priced guess in that column would not be.

## What changes for existing features

- **"By category"** needs no change: a project is listed as a category, a
  finished one as an archived name.
- **Auto-advance, the goal total and the end-of-day reminder** already walk
  every category with a daily goal. A project with one joins them; a project
  at goal 0 is tracked and never takes the target on its own.
- **One-time tasks** are unaffected. The task line in the drag rule is the
  only boundary; projects and categories reorder freely below it.
- **Undo and the row's `−`** remove a record, minutes and all. No change.
- **Rename** rewrites records, so a renamed project keeps its lifetime.

## Preview

`--preview` gains `--history-grouping Projects` and `--open-project <name>`
(`PreviewOverrides.historyGrouping`, `.openProject`), because nothing can
click the switch or a card in a headless render. Both compose with `--store`,
which is how a project gets into a render at all: `--seed-store`, hand-edit a
project and some dated records in, render. `--hover-graph <index>` lights a
week on the open card's trend when the index is in range.

## Testing

All in `Tests/PomodoroCountTests`, swift-testing, failing first.

- `SessionLength`: full session, half session, rounding, the one-minute
  floor, `remaining` larger than planned.
- `HoursFormat`: each band and its boundaries; the dropped ".0".
- `ProjectEstimate.parse`: empty, whitespace, 0, 1, 9999, 10000, "abc", "4.5".
- `ProjectStats`: no records; nil minutes priced at the fallback; stored
  minutes ignoring the fallback; days worked across midnight; today and
  trailing week; zero weeks filled; 26-week cap and `weeksTruncated`; pace for
  a project younger than a week, younger than four, and older; each `Outlook`
  case; `endingAt` in the past; several names in one pass; names compared
  normalized.
- `ProjectReadout`: every string above, singulars included.
- Records: `complete()` stores the length Start was pressed with even after
  Focus changes mid-session; `restNow()` stores time worked, running and
  paused; `logExternal` stores the current Focus length.
- Persistence: a v1 file with no `minutes`, `project` or `finishedProjects`
  loads; a save writes schema 2; a round trip keeps all three.
- `AppModel`: `addCategory(project:)`; `setProject` both ways and refusing a
  task; `finishProject` moves the row, keeps records, clears a pin on the
  target, and is refused mid-session (running and paused) and for
  a non-project; a finished name is unavailable to add, rename and the bucket;
  `reopenProject` restores goal and estimate at the end of the ranking;
  `removeFinishedProject` frees the name and keeps records;
  `todayProgress` marks `isProject`.
- CSV: the new header; a stored length; an empty cell for nil.

Rendering: `--preview` against a seeded store, both themes, with a project
open and one finished — marker, card, trend, panel height. Finish, reopen and
the Settings popover are clicked by hand in the real panel.

## Build order

1. **Minutes on records**, with the CSV column and the schema bump. Lands
   first and alone: every pomodoro logged before it has only a guessed length.
2. **The project kind**: model, conversion, add form, Settings popover, row
   markers.
3. **Stats and History**: the pure functions, then the Projects view and the
   count popover's lifetime line, then the preview flags.
4. **Finish and reopen**: the finished list, name reservation, the finished
   section.
5. Changelog, README and AGENTS.md.

## Changelog

Under `[Unreleased]`:

- Added — "**Projects.** Turn a category into a project and it keeps score
  for as long as you work on it: total hours, days worked, a week-by-week
  trend, and — with an estimate — how far along you are and when you'll be
  done at your current pace. Find them under Projects in History. Finish one
  and its card stays; reopen it if it wasn't finished after all."
- Changed — "**Pomodoros remember how long they were.** Each one now records
  its length, so changing your Focus length later doesn't rewrite the hours
  you've already put in. Ones logged before this update are counted at your
  current Focus length. The CSV export gains a `minutes` column."

## What changed during implementation

2026-12-15. Where the shipped feature departs from the text above, and why.
The code and AGENTS.md describe what shipped; this section only marks the
differences.

- **"last 7 days", not "this week".** `ProjectReadout.recent` reads "1.7 h
  today · 6.5 h last 7 days". The figure is the same rolling window as
  History's "This week" tile, but the trend beside it is in calendar weeks,
  and "this week" next to a different number on the last bar read as a
  contradiction.
- **The trend is a fixed grid**, not one capsule per week across the full
  width. Every card draws `ProjectStats.maxWeeks` (26) slots with the weeks
  right-aligned and an empty lead-in for a younger project, so bars are the
  same width on every card and every last slot is the same week; dividing the
  strip by the project's own week count made a four-week project four wide
  slabs. Bars are small rounded rectangles (radius 2), not capsules: a
  capsule's round end ate a third of a short bar. Hit-testing and the forced
  preview hover go through `TrendLayout`, not `SparklineLayout.index`
  directly, and the hover card hangs off the whole card (`TrendTooltipHost`),
  clamped inside its padding.
- **Projections stop at five years.** `Outlook` gained `.farOff`; past
  `ProjectStats.farOffYears` the card says "more than 5 years away" instead
  of a date. The projection divides by the unrounded pace (the rounded one
  turned 0.6 min a week into 1 and named a date years early), and
  `hasRecentWork` lets the card say "under 1 min a week" rather than "0 min
  a week" beside a date.
- **The trend ends at the week of `endingAt`**, not of the last record, so
  one record dated in the future cannot drag the 26-week window past every
  real week. Weeks step by the calendar's own week interval and day windows
  snap to `startOfDay`: in America/Santiago, where DST skips midnight on a
  week's first day, adding a week to that 01:00 start zeroed every later
  bar.
- **Finishing re-aims the target.** The text above says a target left on a
  finished project "resolves to the bucket until the next record or pick". It
  did not correct itself: `realignTarget()` only leaves a *met* target, so it
  stayed on the bucket until midnight, or for good with auto-advance off.
  `finishProject` now aims at `CategoryAdvance.topUnmet` over the remaining
  rows (auto-advance on) or the bucket (off), in its one assignment.
  `removeCategory` had the same flaw and was first left alone as an existing
  feature; the maintainer then asked for it to be fixed too, and the two now
  share `retarget(_:after:)`. Removal can happen mid-session, which finishing
  cannot: that session's pomodoro still goes to the bucket, and the plan
  restarts at the top once it is recorded.
- **Finish is disabled in the options popover while it holds an unsaved
  edit** (`ProjectDraft.isDirty`). Finish acts on the stored values, so an
  estimate typed and then Finish pressed was silently dropped.
- **The Remove confirmation reads** "Only this card is removed. Its pomodoros
  stay in your history, and adding the name back later reunites it with
  them."
- **`ProjectEstimate`'s empty case is `.empty`**, not `.none`: once the value
  is optional, `== .none` means "is nil".
- **Schema backups are timestamped.** This build names a newer-schema copy
  `data-v<N>-<unix seconds>-backup.json` (`StoreBackup`) and, on every load of
  an existing store, renames any fixed-name `data-v<N>-backup.json` an older
  build left, because shipped version-1 builds write `data-v2-backup.json` and
  overwrite it on the next downgrade.
- **Clamps on decode.** `Settings.workMinutes` is floored at 1, since it is
  now stamped into records; `ProjectInfo` and `FinishedProject` clamp a stored
  estimate through `ProjectInfo.clampedEstimate` (below 1 is none, above 9999
  is 9999). `FinishedProject` also defaults a missing id or goal rather than
  failing the whole store.
- **`Tools/seed-projects.py`** turns a `--seed-store` file into one with two
  live projects and a finished one, dated relative to today, and aims the
  target at Alpha because `--preview` never realigns. It refuses any store
  whose first two categories are not Alpha and Bravo, so it cannot replace
  real history.
