"""
scale_up.py - grow the HealthTech clinical extract to a size where a slow design shows.

WHAT IT DOES
    Reads the sample CSVs in ./data and writes a larger copy to ./scaled/x<factor>/data.
    load.sql can then be run from ./scaled/x<factor> without any changes.

HOW IT GROWS THE DATA (and why)
    * Patients, providers, departments and specialties are NOT multiplied.
      The brief describes "forty-odd thousand patients" and "a few hundred providers",
      which the sample already has. Only the activity grows.
    * Encounters are copied (factor - 1) extra times. Each copy keeps the same dates,
      provider, department, specialty, visit type and discharge details as its original,
      so every data problem keeps the same proportion: the empty department before the
      system upgrade, specialty disagreements, reversed and missing discharge dates,
      orphan patient and provider IDs.
    * Each copy is given to a different patient, using one shuffled patient list per copy.
      A patient's whole visit history moves together, so the patterns of repeat visits
      (which drive readmission) are copied rather than invented.
      Patient IDs that do not exist in patients.csv (orphans) are left as they are.
    * Diagnoses, procedures and billing are copied with their encounter, so
      "many diagnoses per encounter" and "0, 1 or 2 bills per encounter" keep their shape.
      Billing rows that point to a missing encounter stay pointing to a missing encounter.
    * Every new ID is the original ID + copy_number * 10,000,000, so copies never collide
      and you can always trace a copy back to its original.
    * Text is copied exactly as written (blank cells, "F" vs "Female", ICD-10 spellings).

DEFAULT FACTOR
    4. The sample has 138,688 encounters; x4 gives about 555,000, which matches the brief's
    "about half a million encounters over two years". Three times the default is 12.

USAGE
    python scale_up.py              # default factor (4)
    python scale_up.py --factor 12  # three times the default
"""

import argparse
import shutil
import sys
from pathlib import Path

import numpy as np
import pandas as pd

DEFAULT_FACTOR = 4
ID_OFFSET = 10_000_000  # added per copy; larger than any ID range in the sample
SEED = 42               # fixed, so everyone running the script gets the same data

UNCHANGED_TABLES = ["specialties", "departments", "providers", "patients"]


def read(src: Path, name: str) -> pd.DataFrame:
    # Read everything as text so values are written back exactly as they came in.
    return pd.read_csv(src / f"{name}.csv", dtype=str, keep_default_na=False)


def shift_ids(col: pd.Series, copy_no: int) -> pd.Series:
    """Add copy_no * ID_OFFSET to every non-blank ID; leave blanks blank."""
    if copy_no == 0:
        return col
    blank = col == ""
    shifted = (pd.to_numeric(col.where(~blank, "0")) + copy_no * ID_OFFSET).astype(str)
    return shifted.where(~blank, "")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--factor", type=int, default=DEFAULT_FACTOR, help="how many times bigger (default 4)")
    parser.add_argument("--src", default="data", help="folder with the sample CSVs (default ./data)")
    parser.add_argument("--out", default=None, help="output folder (default ./scaled/x<factor>)")
    args = parser.parse_args()

    if args.factor < 1:
        print("factor must be 1 or more", file=sys.stderr)
        return 1

    src = Path(args.src)
    out_root = Path(args.out) if args.out else Path("scaled") / f"x{args.factor}"
    out = out_root / "data"
    out.mkdir(parents=True, exist_ok=True)

    # 1. Tables that do not grow: copy as-is.
    for name in UNCHANGED_TABLES:
        shutil.copyfile(src / f"{name}.csv", out / f"{name}.csv")

    patients = read(src, "patients")
    encounters = read(src, "encounters")
    child_tables = {name: read(src, name) for name in ["diagnoses", "procedures", "billing"]}

    known_patients = patients["patient_id"].to_numpy()
    rng = np.random.default_rng(SEED)

    # 2. Encounters: original plus (factor - 1) copies, each copy re-assigned to other patients.
    enc_parts = []
    for k in range(args.factor):
        part = encounters.copy()
        part["encounter_id"] = shift_ids(part["encounter_id"], k)
        if k > 0:
            mapping = dict(zip(known_patients, rng.permutation(known_patients)))
            # Orphan patient IDs (not in patients.csv) are kept unchanged.
            part["patient_id"] = part["patient_id"].map(lambda p: mapping.get(p, p))
        enc_parts.append(part)
    pd.concat(enc_parts).to_csv(out / "encounters.csv", index=False)
    print(f"encounters: {len(encounters):,} -> {len(encounters) * args.factor:,}")

    # 3. Child tables follow their encounter. Orphan encounter IDs stay orphans.
    id_cols = {"diagnoses": "diagnosis_id", "procedures": "procedure_id", "billing": "billing_id"}
    for name, df in child_tables.items():
        parts = []
        for k in range(args.factor):
            part = df.copy()
            part[id_cols[name]] = shift_ids(part[id_cols[name]], k)
            part["encounter_id"] = shift_ids(part["encounter_id"], k)
            parts.append(part)
        pd.concat(parts).to_csv(out / f"{name}.csv", index=False)
        print(f"{name}: {len(df):,} -> {len(df) * args.factor:,}")

    print(f"\nWritten to {out_root}/data. Load it with (from {out_root}):")
    print("    psql ... -v ON_ERROR_STOP=1 -f ../../schema.sql")
    print("    psql ... -v ON_ERROR_STOP=1 -f ../../load.sql")
    return 0


if __name__ == "__main__":
    sys.exit(main())
