"""The pairs `measure contacts between the ligand and the protein within
N A` counts, worked out again from the mmCIF with numpy and no GAWP code.

    python3 -I scripts/contact_pairs_check.py fixtures/cif/1atp.cif 3.2 4.0 0.5

`Tests/GAWPStyleTests/ContactCutoffTests.swift` holds the numbers.
"""
import re, sys, numpy as np
cif = open(sys.argv[1]).read()
m = re.search(r"loop_\n((?:_atom_site\.\w+\s*\n)+)((?:(?:ATOM|HETATM).+\n)+)", cif)
cols = [c.strip().split(".")[1] for c in m.group(1).split()]
rows = [l.split() for l in m.group(2).splitlines()]
ix, iy, iz = [cols.index("Cartn_" + a) for a in "xyz"]
ic = cols.index("label_comp_id")
P = np.array([[float(r[ix]), float(r[iy]), float(r[iz])] for r in rows])
AA = set("ALA ARG ASN ASP CYS GLN GLU GLY HIS ILE LEU LYS MET PHE PRO SER THR TRP TYR VAL SEP TPO".split())
lig = np.array([r[ic] == "ATP" for r in rows])
prot = np.array([r[ic] in AA for r in rows])
D = np.linalg.norm(P[lig][:, None, :] - P[prot][None, :, :], axis=2)
for c in sys.argv[2:]:
    print("pairs within %s A: %d" % (c, int((D <= float(c)).sum())))
