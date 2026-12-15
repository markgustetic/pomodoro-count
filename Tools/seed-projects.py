#!/usr/bin/env python3
"""Turn a --seed-store file into one with projects, for --preview.

    Tools/spm run PomodoroCount --seed-store .build/preview/projects.json
    Tools/seed-projects.py .build/preview/projects.json
    Tools/spm run PomodoroCount --preview .build/preview/projects.png \\
        --store .build/preview/projects.json

Projects cannot be reached from the built-in demo state, and a project's card
is only worth looking at with weeks of history behind it. Dates are relative
to now, so the store never goes stale: Alpha always has ten weeks of uneven
work ending today, and Tax return always finished about six months ago.

Writes the app's own JSON shape by hand, which StoreSeed.swift warns against
for *tests* — a fixture drifts silently. This is not a test: nothing asserts
on it, and a drifted key shows up as a card with no hours in the render it
exists to produce.

Refuses any store whose first two categories are not Alpha and Bravo, the
--seed-store shape, before writing anything: it replaces every record, so
pointed at a real data.json by mistake it would wipe the history.

Aims the session target at Alpha, stamped today. --preview renders the store
as-is and never realigns, so without it the bucket is the target, a state a
real launch would not be in.
"""
import datetime as dt
import json
import sys
import uuid

if len(sys.argv) != 2:
    sys.exit("usage: Tools/seed-projects.py <store.json>")
path = sys.argv[1]
with open(path) as f:
    store = json.load(f)

names = [c.get("name") for c in store.get("settings", {}).get("categories", [])]
if names[:2] != ["Alpha", "Bravo"]:
    sys.exit(f"{path} does not look like a --seed-store file (its first two "
             f"categories are {names[:2]}, not ['Alpha', 'Bravo']); refusing "
             "to replace its records.")

now = dt.datetime.now(dt.timezone.utc).replace(microsecond=0)


def stamp(days_ago):
    return (now - dt.timedelta(days=days_ago)).strftime("%Y-%m-%dT%H:%M:%SZ")


def record(days_ago, category, minutes=50):
    return {"id": str(uuid.uuid4()).upper(), "at": stamp(days_ago),
            "source": "manual", "category": category, "minutes": minutes}


records = []
# Alpha: a project with an estimate. Ten weeks, oldest first, two of them idle
# so the trend has gaps to show.
for week, sessions in enumerate([3, 5, 0, 2, 6, 4, 0, 1, 5, 4]):
    for session in range(sessions):
        records.append(record((9 - week) * 7 + 1 + session % 5, "Alpha"))
records += [record(0, "Alpha"), record(0, "Alpha", minutes=30)]
# Bravo: a project with no estimate and not much history.
records += [record(days, "Bravo", minutes=25) for days in (12, 11, 4, 1)]
# Tax return: finished. Its records carry no length, as old ones don't.
for days in (200, 199, 195, 190, 188, 181, 180):
    old = record(days, "Tax return")
    del old["minutes"]
    records.append(old)

categories = store["settings"]["categories"]
categories[0]["project"] = {"estimateHours": 80}
categories[0]["dailyGoal"] = 3
categories[1]["project"] = {}
store["settings"]["finishedProjects"] = [{
    "id": str(uuid.uuid4()).upper(), "name": "Tax return",
    "estimateHours": 5, "dailyGoal": 1, "finishedOn": stamp(180),
}]
store["settings"]["sessionTargetName"] = "Alpha"
store["settings"]["targetAimedOn"] = stamp(0)
store["records"] = records

with open(path, "w") as f:
    json.dump(store, f, indent=2)
print(f"Seeded projects into {path}: {len(records)} records")
