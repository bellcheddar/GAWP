#!/usr/bin/env python3
"""Write `fixtures/ccd/ref/*.cif` and the reference values they are pinned to.

**WHY THESE EXIST.** `CrippenLogP` sums Wildman and Crippen's per-atom
contributions (J. Chem. Inf. Comput. Sci. 1999, 39, 868-873). A table of 68
atom types has 68 ways to be subtly wrong, and a wrong row still produces a
number: measured on 2026-12-02, dasatinib typed every atom and summed to
3.584 against a published 3.314. Nothing refused.

So the typing is pinned to a reference implementation over molecules chosen
to isolate one environment each -- a plain chain, an aromatic ring, an
aromatic nitrogen, a carbonyl, an amide, a halogen, a thiophene sulfur. A
single wrong row then shows up as one molecule disagreeing rather than as a
small error spread over all of them.

**R7 FORBIDS A NETWORK FETCH IN TESTS**, and this needs none: the molecules
are built from SMILES written here and the reference values come from RDKit
on this machine. The .cif files are committed; this script re-derives them.

Run: python3 scripts/make-crippen-fixtures.py
"""
import json
import pathlib

from rdkit import Chem
from rdkit.Chem import Crippen, rdMolDescriptors

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "fixtures" / "ccd" / "ref"

# Each entry isolates an environment the table has a row for. The id is what
# the .cif is named and what the test looks up.
MOLECULES = [
    ("MET", "methane",        "C"),
    ("ETA", "ethane",         "CC"),
    ("BUT", "butane",         "CCCC"),
    ("HEX", "hexane",         "CCCCCC"),
    ("ETL", "ethanol",        "CCO"),
    ("BNZ", "benzene",        "c1ccccc1"),
    ("PHN", "phenol",         "Oc1ccccc1"),
    ("PYR", "pyridine",       "c1ccncc1"),
    ("ANI", "aniline",        "Nc1ccccc1"),
    ("ACT", "acetone",        "CC(C)=O"),
    ("AAC", "acetic acid",    "CC(=O)O"),
    ("AAM", "acetamide",      "CC(N)=O"),
    ("CLB", "chlorobenzene",  "Clc1ccccc1"),
    ("THP", "thiophene",      "c1ccsc1"),
    ("CFF", "caffeine",       "Cn1cnc2c1c(=O)n(C)c(=O)n2C"),
    ("ASP", "aspirin",        "CC(=O)Oc1ccccc1C(=O)O"),
    ("TOL", "toluene",        "Cc1ccccc1"),
    ("NMA", "N-methylacetamide", "CNC(C)=O"),
    # Added 2026-12-02 after ATP, held out, disagreed by 1.43: nothing
    # above exercises a phosphate or a plain dialkyl ether, and both rows
    # were wrong. A held-out molecule naming the gap is the point of
    # holding one out.
    ("DME", "dimethyl ether",   "COC"),
    ("DEE", "diethyl ether",    "CCOCC"),
    ("MPH", "methyl phosphate", "COP(=O)(O)O"),
    ("PPI", "pyrophosphate",    "OP(=O)(O)OP(=O)(O)O"),
    ("THF", "tetrahydrofuran",  "C1CCOC1"),
    ("ACN", "acetonitrile",     "CC#N"),
    ("ETE", "ethene",           "C=C"),
    ("PRL", "pyrrole",          "c1cc[nH]c1"),
    ("IMI", "imidazole",        "c1cnc[nH]1"),
    ("FUR", "furan",            "c1ccoc1"),
    ("BZA", "benzoic acid",     "OC(=O)c1ccccc1"),
    ("NIB", "nitrobenzene",     "[O-][N+](=O)c1ccccc1"),
    ("MSU", "methyl sulfide",   "CSC"),
    ("BRB", "bromobenzene",     "Brc1ccccc1"),
    ("FLB", "fluorobenzene",    "Fc1ccccc1"),
    # Added after ATP, held out, was 0.26 out: its anomeric carbon is a
    # METHINE on an aromatic nitrogen, and nothing above has a carbon on a
    # ring bearing anything other than three hydrogens.
    ("EBZ", "ethylbenzene",     "CCc1ccccc1"),
    ("CUM", "cumene",           "CC(C)c1ccccc1"),
    ("TBB", "tert-butylbenzene","CC(C)(C)c1ccccc1"),
    ("NEP", "N-ethylpyrrole",   "CCn1cccc1"),
]

ORDER = {Chem.BondType.SINGLE: "SING", Chem.BondType.DOUBLE: "DOUB",
         Chem.BondType.TRIPLE: "TRIP", Chem.BondType.AROMATIC: "AROM"}


def write_cif(code, name, mol):
    """The subset of the dictionary's format `ChemComponent` reads.

    Written in the dictionary's own shape -- Kekule bond orders with a
    separate aromatic flag -- because that is what a real CCD entry looks
    like and the whole point is to exercise the same reader.
    """
    Chem.Kekulize(mol, clearAromaticFlags=False)
    lines = [f"data_{code}", f"_chem_comp.id {code}",
             f"_chem_comp.name '{name}'",
             f"_chem_comp.formula '{rdMolDescriptors.CalcMolFormula(mol)}'",
             "loop_",
             "_chem_comp_atom.comp_id", "_chem_comp_atom.atom_id",
             "_chem_comp_atom.type_symbol", "_chem_comp_atom.charge",
             "_chem_comp_atom.pdbx_aromatic_flag"]
    names = []
    counts = {}
    for atom in mol.GetAtoms():
        sym = atom.GetSymbol()
        counts[sym] = counts.get(sym, 0) + 1
        names.append(f"{sym}{counts[sym]}")
        lines.append(f"{code} {names[-1]} {sym.upper()} "
                     f"{atom.GetFormalCharge()} "
                     f"{'Y' if atom.GetIsAromatic() else 'N'}")
    lines += ["loop_", "_chem_comp_bond.comp_id",
              "_chem_comp_bond.atom_id_1", "_chem_comp_bond.atom_id_2",
              "_chem_comp_bond.value_order",
              "_chem_comp_bond.pdbx_aromatic_flag"]
    for bond in mol.GetBonds():
        a, b = bond.GetBeginAtomIdx(), bond.GetEndAtomIdx()
        lines.append(f"{code} {names[a]} {names[b]} "
                     f"{ORDER[bond.GetBondType()]} "
                     f"{'Y' if bond.GetIsAromatic() else 'N'}")
    return "\n".join(lines) + "\n"


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    expected = {}
    for code, name, smiles in MOLECULES:
        mol = Chem.AddHs(Chem.MolFromSmiles(smiles))
        expected[code] = {
            "name": name,
            "smiles": smiles,
            "clogp": round(Crippen.MolLogP(mol), 4),
            "tpsa": round(rdMolDescriptors.CalcTPSA(mol), 4),
        }
        (OUT / f"{code}.cif").write_text(write_cif(code, name, mol))
    (OUT / "expected.json").write_text(
        json.dumps(expected, indent=2, sort_keys=True) + "\n")
    print(f"wrote {len(MOLECULES)} components and expected.json to {OUT}")


if __name__ == "__main__":
    main()
