#!/usr/bin/env python3
"""Write `fixtures/pdb/1ubq.pdb` from the committed mmCIF of the same entry.

**R7 FORBIDS A NETWORK FETCH IN TESTS AND FIXTURES ARE COMMITTED**, so the
PDB fixture is derived from `fixtures/cif/1ubq.cif` rather than downloaded.
Deriving it is also what makes it checkable: the two files describe the same
660 atoms, so `PDBReaderTests` can assert that reading the PDB gives what
reading the mmCIF gives, atom for atom. A fixture nothing can be compared
against proves only that the reader does not crash.

IT IS WRITTEN IN REAL PDB COLUMNS, not an approximation: the atom name is
right-justified or left-justified by the same rule the PDB uses (a two-letter
element starts in column 13, everything else in column 14), the element is in
columns 77-78, and waters are HETATM with a TER between the polymer and them.
Those are exactly the places a fixed-column reader goes wrong, so a fixture
that skipped them would not test the thing it exists to test.
"""
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent


def read_cif_atoms(path):
    """The `_atom_site` loop, as a list of dicts."""
    lines = path.read_text().split("\n")
    i = 0
    while i < len(lines):
        if lines[i].strip() == "loop_":
            tags, j = [], i + 1
            while j < len(lines) and lines[j].strip().startswith("_"):
                tags.append(lines[j].strip())
                j += 1
            if tags and tags[0].startswith("_atom_site."):
                rows = []
                while j < len(lines) and lines[j].strip() not in ("#", "loop_", ""):
                    parts = lines[j].split()
                    if len(parts) == len(tags):
                        rows.append(dict(zip(
                            [t.split(".", 1)[1] for t in tags], parts)))
                    j += 1
                return rows
            i = j
        else:
            i += 1
    raise SystemExit("no _atom_site loop found")


def pdb_atom_name(name, element):
    """Columns 13-16, by the PDB's own rule.

    A one-letter element starts the name in column 14 and a two-letter one in
    column 13 — which is why `CA` the calcium and `CA` the carbon alpha sit in
    different columns, and why a reader that strips whitespace cannot tell
    them apart. The fixture has to get this right or it does not exercise the
    reader's element handling.
    """
    name = name.strip('"')
    if len(element) == 2:
        return f"{name:<4}"
    return f" {name:<3}" if len(name) < 4 else name


def main():
    rows = read_cif_atoms(ROOT / "fixtures/cif/1ubq.cif")
    out = [
        "HEADER    CHROMOSOMAL PROTEIN                     02-JAN-87   1UBQ",
        "TITLE     STRUCTURE OF UBIQUITIN REFINED AT 1.8 ANGSTROMS RESOLUTION",
        "EXPDTA    X-RAY DIFFRACTION",
        "CRYST1   50.840   42.770   28.950  90.00  90.00  90.00 P 21 21 21   4",
    ]
    serial = 0
    previous_group = None
    for r in rows:
        group = r.get("group_PDB", "ATOM")
        # A TER between the polymer and the waters, which is where a real
        # entry puts one and where a reader must close the chain.
        if previous_group == "ATOM" and group == "HETATM":
            serial += 1
            out.append(f"TER   {serial:>5}      {rows[0].get('label_comp_id','')}"
                       f" A{'':>4}")
        serial += 1
        element = r.get("type_symbol", "C").strip()
        name = pdb_atom_name(r.get("label_atom_id", ""), element)
        alt = r.get("label_alt_id", ".")
        alt = " " if alt in (".", "?") else alt
        ins = r.get("pdbx_PDB_ins_code", "?")
        ins = " " if ins in (".", "?") else ins
        out.append(
            f"{group:<6}{serial:>5} {name}{alt}"
            f"{r.get('label_comp_id',''):>3} {r.get('auth_asym_id','A'):>1}"
            f"{int(r.get('auth_seq_id', 0)):>4}{ins}   "
            f"{float(r['Cartn_x']):>8.3f}{float(r['Cartn_y']):>8.3f}"
            f"{float(r['Cartn_z']):>8.3f}"
            f"{float(r.get('occupancy', 1)):>6.2f}"
            f"{float(r.get('B_iso_or_equiv', 0)):>6.2f}"
            f"{'':>10}{element:>2}")
        previous_group = group
    out.append("END")
    dest = ROOT / "fixtures/pdb/1ubq.pdb"
    dest.write_text("\n".join(out) + "\n")
    print(f"{dest}: {serial} records from {len(rows)} atoms")


if __name__ == "__main__":
    sys.exit(main())
