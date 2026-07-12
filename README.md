# Rose City Clinics — dbt Analytics Pipeline

A small, real dbt project: messy raw EHR-style extracts → cleaned staging
models → a Kimball star schema, with an SCD Type 2 snapshot and an
incremental fact table. Built as a portfolio piece to demonstrate the
modern-stack (dbt/Snowflake-shaped) patterns behind years of production
Power BI / Epic Clarity work — same underlying skills, different tooling.

Sibling project: `../demo/` is a browser-based AI analytics tool over the
same data model. This repo is the pipeline that would build it in
production; the demo's data currently comes from a clean pre-built extract
rather than this pipeline's output, since the two serve different
audiences (see "Why two repos" below).

## Data model

```mermaid
flowchart LR
    subgraph raw["raw extracts (messy)"]
        r1[raw_specialties]
        r2[raw_locations]
        r3[raw_providers_extract1]
        r4[raw_providers_extract2]
        r5[(raw_encounters<br/>external file source)]
    end

    subgraph staging["staging (cleaned, typed)"]
        s1[stg_specialties]
        s2[stg_locations]
        s3[stg_providers]
        s4[stg_providers_snapshot_source]
        s5[stg_encounters]
    end

    subgraph marts["marts (star schema)"]
        d1[dim_specialty]
        d2[dim_location]
        d3[dim_provider]
        f1[fact_encounter]
    end

    snap[(provider_snapshot<br/>SCD Type 2)]

    r1 --> s1 --> d1
    r2 --> s2 --> d2
    r3 --> s3 --> d3
    r3 & r4 -.->|"--vars provider_extract"| s4 --> snap
    r5 --> s5 --> f1
    d1 -.join.-> d3
    d2 -.join.-> d3
```

14 dimension/fact tables' worth of source data exists in the sibling
`../demo/` project; this pipeline deliberately rebuilds only the slice
needed to demonstrate every technique cleanly (providers, locations,
specialties, encounters) rather than a sprawling 1:1 port. Small and
polished beats comprehensive — see "Why this is scoped the way it is"
below.

## What each layer demonstrates

**Raw layer** (`seeds/raw/`, `data_raw/`) — Deliberately messy, generated
from real Rose City reference data by `scripts/generate_raw_sources.py`
(seeded/deterministic, so it's reproducible). The mess is realistic, not
random: inconsistent name casing, three different date formats in the same
column, mixed boolean tokens (`1`/`Y`/`true`), mixed null tokens
(`''`/`NULL`/`N/A`), currency strings (`"$1,234.56"`), an exact-duplicate
row from a repeated extract, and a handful of genuinely bad data rows
(negative units). Small reference data (specialties, locations, providers)
is loaded as dbt **seeds**; the ~4,500-row encounter extract is deliberately
**not** a seed — seeds are for small reference data, not fact volumes, so
it's wired up as an external file **source** instead (`meta.external_location`
in `models/staging/_staging__sources.yml`), the same pattern used to point
at a landed file in a warehouse stage in production.

**Staging layer** (`models/staging/`) — One `stg_` model per source,
doing exactly one job: clean and type, nothing else. Notable decisions,
each commented in the SQL where it happens:
- `stg_specialties` resolves a duplicate-casing row by picking the more
  frequent casing per `specialty_id`, **not** a blind `initcap()` — some
  specialty names (`OBGYN`, `ENT`) are legitimately all-caps, and
  title-casing them would corrupt real data. `stg_locations` and
  `stg_providers` don't have that problem, so they do use title-casing
  (via a small custom macro, `macros/title_case.sql` — DuckDB has no
  built-in `initcap()`).
- `stg_providers` coalesces three `hire_date` formats with
  `try_strptime()`, which returns `NULL` on a format mismatch instead of
  erroring, so each format attempt falls through cleanly to the next.
- `stg_encounters` de-duplicates re-sent `encounter_id`s by keeping the
  latest `extract_batch_date` per id — a real re-extract should win over
  the stale one.
- Negative-units rows are **not** silently dropped or clamped anywhere in
  staging. That's a data-quality signal, not a formatting problem, and
  hiding it would mask a real extract issue. It surfaces instead as a
  warn-severity test at the mart layer (see Tests below).

**Marts layer** (`models/marts/`) — `dim_specialty`, `dim_location`,
`dim_provider` (current-state only — see the snapshot for history), and
`fact_encounter`. `dim_provider` uses `dbt_utils.generate_surrogate_key`
for a `provider_key` separate from the natural key (`npi`) — standard
Kimball practice so downstream models aren't coupled to the source
system's identifier scheme.

**SCD Type 2 snapshot** (`snapshots/provider_snapshot.sql`) — Tracks
`specialty_id`, `primary_location_id`, `is_active`, `fte`, and `credential`
history on the provider roster using dbt's `check` strategy. Built and
verified with a real two-run demo (not just written and trusted): ran once
against a first extract, then again after 6 deliberate roster changes were
introduced in a second simulated extract (1 specialty transfer, 2 location
moves, 1 termination, 1 FTE change, 1 credential correction). The resulting
snapshot table shows exactly 6 providers with 2-row history and 54 with 1
— no more, no less. Reproduce with:

```bash
dbt run --select stg_providers_snapshot_source --vars '{provider_extract: raw_providers_extract1}'
dbt snapshot
dbt run --select stg_providers_snapshot_source --vars '{provider_extract: raw_providers_extract2}'
dbt snapshot
```

**Incremental fact** (`models/marts/fact_encounter.sql`) — Materialized
incremental, keyed on `encounter_id`, watermarked on `extract_batch_date`,
using a `merge` strategy. Also verified with a real two-run demo, not just
configured and trusted: first run loads the initial 4,500-row batch
(`data_raw/raw_encounters.csv`); swapping in
`data_raw/raw_encounters_full.csv` (batch 2, including 8 re-sent
`encounter_id`s from batch 1) and re-running picks up exactly the ~500 new
rows via the watermark filter, and correctly **updates** the 8 re-sent
rows in place via the merge rather than duplicating them — confirmed by
row count (4,492 + 508 = 5,000, not 5,008). Reproduce with:

```bash
cp data_raw/raw_encounters_full.csv data_raw/raw_encounters.csv
dbt run --select fact_encounter
```

**Tests** (26 total) — `not_null`/`unique` on every natural key at both
staging and mart layers, `relationships` tests tying encounters and
providers back to their dimensions, an `accepted_values` test on
`encounter_type`, and one `dbt_utils.accepted_range` test on `units` set
to **warn** severity rather than error — it catches the negative-units
data-quality issue on every run without blocking the build, which is the
right call for "flag it" data vs. "fix it or fail" data.

## Why this is scoped the way it is

This project is aimed at two audiences: resume/ATS keyword screens that
gate on "dbt experience" before a human ever reads further, and the
inevitable "tell me about your dbt experience" interview question. Neither
audience benefits from a sprawling fake-company buildout — a small,
correct, well-documented pipeline that demonstrates seeds vs. sources,
staging discipline, Kimball surrogate keys, SCD2, incremental+merge, and
test severity levels covers what actually gets asked. Comprehensive was a
non-goal on purpose.

## Why two repos (this one and `../demo/`)

Same fictional health system, two different jobs. This repo is the
data-engineering artifact — it's what an interviewer or a dbt-experience
resume line points to. `../demo/` is the product artifact — a working
browser demo meant to be clicked, not read. Splitting them means each can
be judged on its own terms (build correctness here, product polish there)
and the demo's Cloudflare Worker/API-key surface never needs write access
to this pipeline or vice versa.

## Running it yourself

Requires Python 3.11+ (system Python on macOS is usually too old for
current dbt — this project's venv lives outside Google Drive at
`~/Projects-Local/rose-city-clinics/venv`, since venv symlinks don't
survive Drive sync).

```bash
# one-time setup
python3.12 -m venv ~/Projects-Local/rose-city-clinics/venv
~/Projects-Local/rose-city-clinics/venv/bin/pip install -r requirements.txt

# from this folder
export DBT_PROFILES_DIR=.
~/Projects-Local/rose-city-clinics/venv/bin/dbt deps
~/Projects-Local/rose-city-clinics/venv/bin/dbt seed
~/Projects-Local/rose-city-clinics/venv/bin/dbt run
~/Projects-Local/rose-city-clinics/venv/bin/dbt test
~/Projects-Local/rose-city-clinics/venv/bin/dbt snapshot   # see the SCD2 two-run demo above for full history
~/Projects-Local/rose-city-clinics/venv/bin/dbt docs generate && dbt docs serve
```

`profiles.yml` targets a local DuckDB file (`rosecity.duckdb`, gitignored)
— no warehouse account needed to run this. `scripts/generate_raw_sources.py`
regenerates all raw seed/source files from scratch if you want to see how
the messy data was produced (seeded with `random.seed(42)`, fully
reproducible).
