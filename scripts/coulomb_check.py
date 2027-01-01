"""The Coulomb potential `colour … by electrostatics` draws, worked out
again from the mmCIF with numpy and no GAWP code.

    python3 -I scripts/coulomb_check.py fixtures/cif/1atp.cif

`Tests/GAWPStyleTests/CoulombTests.swift` holds the numbers this prints.
The rules are `Sources/GAWPData/Coulomb.swift`'s, restated: formal charges
from geometry, phi = 332.0637/4 * sum(q/d^2), d no nearer than 3 A, sampled
radius + 1.4 A outward from each atom. The radii are GAWP's table.
"""
import re, sys, numpy as np
cif = open(sys.argv[1]).read()
m = re.search(r"loop_\n((?:_atom_site\.\w+\s*\n)+)((?:(?:ATOM|HETATM).+\n)+)", cif)
cols = [c.strip().split(".")[1] for c in m.group(1).split()]
rows = [l.split() for l in m.group(2).splitlines()]
col = lambda n: cols.index(n)
# first model only
mi = col("pdbx_PDB_model_num"); first = rows[0][mi]; rows = [r for r in rows if r[mi] == first]
P = np.array([[float(r[col("Cartn_x")]), float(r[col("Cartn_y")]), float(r[col("Cartn_z")])] for r in rows])
el = [r[col("type_symbol")].upper() for r in rows]
name = [r[col("label_atom_id")].strip('"') for r in rows]
comp = [r[col("label_comp_id")] for r in rows]
asym = [r[col("label_asym_id")] for r in rows]
auth = [r[col("auth_asym_id")] for r in rows]
seq = [r[col("label_seq_id")] for r in rows]
aseq = [r[col("auth_seq_id")] for r in rows]
alt = [r[col("label_alt_id")] for r in rows]
n = len(rows)
METAL = set("LI BE NA MG AL K CA SC TI V CR MN FE CO NI CU ZN GA RB SR Y ZR NB MO TC RU RH PD AG CD IN SN CS BA LA CE PR ND PM SM EU GD TB DY HO ER TM YB LU HF TA W RE OS IR PT AU HG TL PB BI".split())
D = np.linalg.norm(P[:, None, :] - P[None, :, :], axis=2)
def bonded(a):
    if el[a] in METAL or el[a] == "H": return []
    out = []
    for b in np.nonzero(D[a] < 2.2)[0]:
        if b == a or el[b] in METAL or el[b] == "H": continue
        if alt[a] != "." and alt[b] != "." and alt[a] != alt[b]: continue
        third = el[a] in ("P", "S", "CL", "SE", "BR", "I") or el[b] in ("P", "S", "CL", "SE", "BR", "I")
        if 0.4 < D[a, b] < (2.15 if third else 1.70): out.append(int(b))
    return out
q = np.zeros(n)
for a in range(n):
    if el[a] == "P":
        t = [o for o in bonded(a) if el[o] == "O" and bonded(o) == [a]]
        if len(t) >= 2:
            for o in t: q[o] = -(len(t) - 1) / len(t)
    elif el[a] == "S":
        t = [o for o in bonded(a) if el[o] == "O" and bonded(o) == [a]]
        if len(t) >= 3:
            for o in t: q[o] = -(len(t) - 2) / len(t)
    elif el[a] == "C":
        nb = bonded(a)
        if len(nb) == 3:
            t = [o for o in nb if el[o] == "O" and bonded(o) == [a]]
            if len(t) == 2:
                for o in t: q[o] = -0.5
ION = {"LI":1,"NA":1,"K":1,"RB":1,"CS":1,"MG":2,"CA":2,"SR":2,"BA":2,"MN":2,"FE":2,"CO":2,"NI":2,"CU":2,"ZN":2,"CD":2,"HG":2,"AL":3,"F":-1,"CL":-1,"BR":-1,"I":-1}
from collections import OrderedDict
res = OrderedDict()
for i in range(n): res.setdefault((asym[i], aseq[i], comp[i], seq[i]), []).append(i)
seen_chain = set()
for (a_, s_, c_, ls), idx in res.items():
    if len(idx) == 1 and el[idx[0]] in ION: q[idx[0]] = ION[el[idx[0]]]; continue
    names = {name[i]: i for i in idx}
    if c_ == "LYS" and "NZ" in names: q[names["NZ"]] = 1
    if c_ == "ARG":
        three = [names[x] for x in ("NE", "NH1", "NH2") if x in names]
        for i in three: q[i] = 1 / len(three)
    chain = a_
    if "CA" in names and "N" in names and chain not in seen_chain:
        seen_chain.add(chain)
        if ls in (".", "?", "1") and len(bonded(names["N"])) <= 1: q[names["N"]] = 1
print("charged atoms", int((q != 0).sum()), "net %.3f" % q.sum())
VDW = {"H":1.20,"C":1.70,"N":1.55,"O":1.52,"P":1.80,"S":1.80,"MN":2.05}
RAD = np.array([VDW.get(e, 1.70) for e in el])
heavy = np.array([e != "H" for e in el])
charged = np.nonzero(q != 0)[0]
phi = np.zeros(n)
for i in range(n):
    near = heavy & (D[i] <= 10.0)
    c = P[near].mean(axis=0)
    d = P[i] - c; L = np.linalg.norm(d)
    p = P[i].copy()
    if L > 1e-3:
        p = P[i] + d / L * (RAD[i] + 1.4)
    d2 = np.maximum(((P[charged] - p) ** 2).sum(axis=1), 9.0)
    phi[i] = 332.0637 / 4 * (q[charged] / d2).sum()
print("phi min %.3f max %.3f mean %.3f" % (phi.min(), phi.max(), phi.mean()))
for tag in ("ATP", "MN", "TPO", "SEP"):
    sel = [i for i in range(n) if comp[i] == tag]
    if sel:
        print(tag, "charge %.2f" % q[sel].sum(), "mean phi %.2f" % phi[sel].mean())

want = [("LYS","72","NZ"),("GLU","91","OE1"),("ATP","355","PG"),("ATP","355","O1G"),("MN","351","MN"),("ASP","184","OD1"),("ARG","18","NH1"),("GLY","50","CA")]
for c_, s_, a_ in want:
    hit = [i for i in range(n) if comp[i]==c_ and aseq[i]==s_ and name[i]==a_]
    for i in hit[:2]:
        print("%s %s %s %s  q=%+.4f  phi=%+.4f" % (auth[i], c_, s_, a_, q[i], phi[i]))
