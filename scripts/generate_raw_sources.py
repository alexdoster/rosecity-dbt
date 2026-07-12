"""
Generates the messy "raw EHR extract" seed files under seeds/raw/ and the
external raw_encounters source under data_raw/, sampled from the real Rose
City / TOC synthetic dataset. Deliberately reintroduces the kind of mess a
real Epic Clarity extract has: inconsistent casing, mixed null tokens,
mixed date formats, string-formatted currency, duplicate rows from
re-extracts, and a few bad-data rows. This is what the staging layer exists
to clean up.

Run once from the dbt/ folder:
  ~/Projects-Local/rose-city-clinics/venv/bin/python scripts/generate_raw_sources.py
(venv lives outside Google Drive — symlinks don't sync; rebuild per machine
from requirements.txt)
Not part of the dbt DAG — this is a one-time data-prep step, kept in the
repo so the "how was the raw data made" question has an honest answer.
"""
import csv
import random
from pathlib import Path

random.seed(42)

SRC = Path("/Users/aShiny0bject/Google Drive/Projects/The Oregon Clinic/Database/CSV")
OUT_SEEDS = Path(__file__).parent.parent / "seeds" / "raw"
OUT_DATA = Path(__file__).parent.parent / "data_raw"
OUT_SEEDS.mkdir(parents=True, exist_ok=True)
OUT_DATA.mkdir(parents=True, exist_ok=True)


def read_csv(name):
    with open(SRC / name, newline="", encoding="utf-8") as f:
        return list(csv.DictReader(f))


def messy_bool(v, style):
    truthy = v in ("1", "true", "True")
    if style == 0:
        return "1" if truthy else "0"
    if style == 1:
        return "Y" if truthy else "N"
    return "true" if truthy else "false"


def messy_date(iso_date, style):
    y, m, d = iso_date.split("-")
    if style == 0:
        return iso_date
    if style == 1:
        return f"{m}/{d}/{y}"
    months = ["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"]
    return f"{months[int(m)-1]} {int(d)}, {y}"


def null_token(style):
    return {0: "", 1: "NULL", 2: "N/A", 3: "null"}[style]


# ── specialties: small, mostly clean source, add light mess ──────────────
specialties = read_csv("dim_specialty.csv")
rows = []
for r in specialties:
    name = r["specialty_name"]
    if random.random() < 0.25:
        name = f"  {name}  "
    if random.random() < 0.15:
        name = name.upper()
    rows.append({"specialty_id": r["specialty_id"], "specialty_name": name})
# duplicate row simulating a re-extract with different casing
dup = specialties[3]
rows.append({"specialty_id": dup["specialty_id"], "specialty_name": dup["specialty_name"].lower()})

with open(OUT_SEEDS / "raw_specialties.csv", "w", newline="") as f:
    w = csv.DictWriter(f, fieldnames=["specialty_id", "specialty_name"])
    w.writeheader()
    w.writerows(rows)

# ── locations: mixed booleans, casing, one dup ────────────────────────────
locations = read_csv("dim_location.csv")
rows = []
for i, r in enumerate(locations):
    region = r["region"]
    if random.random() < 0.3:
        region = region.lower()
    rows.append({
        "location_id": r["location_id"],
        "location_name": r["location_name"],
        "city": r["city"],
        "region": region,
        "clinic_type": r["clinic_type"],
        "is_hospital_based": messy_bool(r["is_hospital_based"], i % 3),
    })
dup = locations[7]
rows.append({
    "location_id": dup["location_id"],
    "location_name": dup["location_name"].upper(),
    "city": dup["city"],
    "region": dup["region"],
    "clinic_type": dup["clinic_type"],
    "is_hospital_based": messy_bool(dup["is_hospital_based"], 1),
})

with open(OUT_SEEDS / "raw_locations.csv", "w", newline="") as f:
    w = csv.DictWriter(f, fieldnames=["location_id","location_name","city","region","clinic_type","is_hospital_based"])
    w.writeheader()
    w.writerows(rows)

# ── providers: sample 60, two extract versions for the SCD2 snapshot ─────
providers_all = read_csv("dim_provider.csv")
sample = random.sample(providers_all, 60)
fieldnames = ["npi","provider_name","specialty_id","credential","fte","is_active","hire_date","primary_location_id"]

def make_provider_row(r, i, changed=None):
    changed = changed or {}
    name = changed.get("provider_name", r["provider_name"])
    if i % 4 == 0:
        name = name.upper()
    elif i % 4 == 1:
        name = name.lower()
    credential = changed.get("credential", r["credential"])
    # Deterministic on i (not random.random()) so the same providers are
    # missing credential in both extract1 and extract2 — otherwise this
    # flakiness gets picked up as spurious "changes" by the SCD2 snapshot,
    # muddying the 6 deliberate roster changes the demo is built around.
    if "credential" not in changed and i % 11 == 3:
        credential = null_token(i % 4)
    return {
        "npi": r["npi"],
        "provider_name": name,
        "specialty_id": changed.get("specialty_id", r["specialty_id"]) + (" " if i % 10 == 0 else ""),
        "credential": credential,
        "fte": f' {changed.get("fte", r["fte"])}' if i % 6 == 0 else changed.get("fte", r["fte"]),
        "is_active": messy_bool(changed.get("is_active", r["is_active"]), i % 3),
        "hire_date": messy_date(r["hire_date"], i % 3),
        "primary_location_id": changed.get("primary_location_id", r["primary_location_id"]),
    }

v1_rows = [make_provider_row(r, i) for i, r in enumerate(sample)]
# exact-duplicate row simulating a repeated extract
v1_rows.append(dict(v1_rows[5]))

with open(OUT_SEEDS / "raw_providers_extract1.csv", "w", newline="") as f:
    w = csv.DictWriter(f, fieldnames=fieldnames)
    w.writeheader()
    w.writerows(v1_rows)

# extract 2: a handful of real changes for the snapshot to catch
v2_rows = []
changed_npis = random.sample([r["npi"] for r in sample], 6)
for i, r in enumerate(sample):
    changes = {}
    if r["npi"] == changed_npis[0]:
        changes["specialty_id"] = "SP" + f"{(int(r['specialty_id'][2:]) % 30) + 1:03d}"  # promotion/transfer
    if r["npi"] == changed_npis[1]:
        changes["primary_location_id"] = random.choice(locations)["location_id"]
    if r["npi"] == changed_npis[2]:
        changes["is_active"] = "0"  # termination
    if r["npi"] == changed_npis[3]:
        changes["fte"] = "1.0"
    if r["npi"] == changed_npis[4]:
        changes["credential"] = "DO"
    if r["npi"] == changed_npis[5]:
        changes["primary_location_id"] = random.choice(locations)["location_id"]
        changes["fte"] = "0.8"
    v2_rows.append(make_provider_row(r, i, changes))

with open(OUT_SEEDS / "raw_providers_extract2.csv", "w", newline="") as f:
    w = csv.DictWriter(f, fieldnames=fieldnames)
    w.writeheader()
    w.writerows(v2_rows)

print(f"Changed NPIs for extract 2 (for README/demo narration): {changed_npis}")

# ── encounters: ~5,000-row external extract sample, two extract batches ──
encounters = read_csv("fact_encounter.csv")
sample_enc = random.sample(encounters, 5000)
batch_dates = ["2026-06-01", "2026-06-08"]

rows = []
for i, r in enumerate(sample_enc):
    batch = batch_dates[0] if i < 4500 else batch_dates[1]
    enc_type = r["encounter_type"]
    style = i % 3
    if style == 1:
        enc_type = enc_type.upper()
    elif style == 2:
        enc_type = enc_type.lower()
    charge = r["charge_amount"]
    if i % 5 == 0:
        charge = f"${float(charge):,.2f}"
    service_date = messy_date(r["service_date"], i % 3)
    units = r["units"]
    if i % 400 == 0:
        units = str(-abs(int(float(units))))  # inject a bad-data row: negative units
    wrvu = r["wrvu"]
    if i % 150 == 0:
        wrvu = null_token(i % 4)
    rows.append({
        "encounter_id": r["encounter_id"],
        "service_date": service_date,
        "patient_id": r["patient_id"],
        "npi": r["npi"],
        "location_id": r["location_id"],
        "specialty_id": r["specialty_id"],
        "service_line_id": r["service_line_id"],
        "payer_id": r["payer_id"],
        "encounter_type": enc_type,
        "cpt_code": r["cpt_code"],
        "units": units,
        "wrvu": wrvu,
        "charge_amount": charge,
        "extract_batch_date": batch,
    })

# a few duplicate encounter_ids re-appearing in the second batch, simulating
# a re-sent record — staging/incremental logic needs to dedupe on latest batch
for r in random.sample(rows[:4500], 8):
    dup = dict(r)
    dup["extract_batch_date"] = batch_dates[1]
    rows.append(dup)

fieldnames_enc = ["encounter_id","service_date","patient_id","npi","location_id","specialty_id",
                   "service_line_id","payer_id","encounter_type","cpt_code","units","wrvu",
                   "charge_amount","extract_batch_date"]
with open(OUT_DATA / "raw_encounters.csv", "w", newline="") as f:
    w = csv.DictWriter(f, fieldnames=fieldnames_enc)
    w.writeheader()
    w.writerows(rows)

print(f"Wrote {len(rows)} encounter rows across batches {batch_dates}")
print("Done.")
