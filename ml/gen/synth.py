#!/usr/bin/env python3
"""Target-first synthetic generator for the GAWP translator (LLM.md §4①).

Canonical statements are sampled from grammar templates FIRST, then paraphrased
into freeform English. That direction makes every label correct by construction —
an invalid target is impossible.

Phase 1 uses rule-based paraphrases (abbreviations, legacy PyMOL vocabulary,
en-US spellings, telegraph shorthand), which is enough for a throughput
measurement and a base-vs-instruct comparison. Phase 3 replaces the paraphraser
with a frontier model for real diversity.
"""
from __future__ import annotations
import argparse, json, random, subprocess, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CLI = ROOT / ".build" / "debug" / "gawp-cli"

# Grounded identifiers so the model never learns to invent residue numbering
# (LLM.md §4②).
ACCESSIONS = ["1abc", "7xyz", "4hhb", "1ubq", "3eml", "6lu7", "2rh1", "5p21"]
LIGANDS = ["ATP", "ADP", "GTP", "NAD", "HEM", "SAH", "STI", "FAD"]
CHAINS = list("ABCDEFGH")
STRUCTS = ["the mutant", "wild type", "the apo form", "the predictions", "the simulation"]
PROPS = ["B-factor", "pLDDT", "PAE", "ipTM", "conservation", "RMSF", "occupancy"]
STYLES = ["cartoon", "sticks", "spheres", "surface", "ribbon", "lines", "mesh",
          "ball and stick", "worm", "trace", "dots", "tube"]
HUES = ["red", "orange", "yellow", "lime", "green", "teal", "cyan", "blue",
        "indigo", "violet", "magenta", "pink"]
STEPS = ["pale", "light", "deep", "dark"]
FLAGS = ["buried", "exposed", "charged", "polar", "hydrophobic", "aromatic",
         "conserved", "variable", "flexible", "rigid", "clashing"]
ENTITIES = ["residues", "atoms", "sidechains", "water", "hydrogens", "metals",
            "helices", "sheets", "loops"]

R = random.Random(20261117)

def colour() -> str:
    if R.random() < 0.3:
        return f"{R.choice(STEPS)} {R.choice(HUES)}"
    if R.random() < 0.1:
        return f"grey {R.choice([10,20,30,50,70,80,90])}%"
    return R.choice(HUES)

def dist() -> str:
    return f"{R.choice(['3', '3.5', '4', '4.5', '5', '6', '8', '10'])} Å"

def templates() -> list[str]:
    """Each returns one canonical statement."""
    t = []
    t.append(f"load {R.choice(ACCESSIONS)}")
    t.append(f"load {R.choice(ACCESSIONS)} as {R.choice(STRUCTS)}")
    t.append(f"show the protein as {R.choice(STYLES)}")
    t.append(f"show the protein as cartoon in {colour()}")
    t.append(f"show the protein as cartoon in {colour()}, {R.choice([30,40,50,60,70,80])}% transparent")
    t.append(f"show {R.choice(LIGANDS)} as sticks with {R.choice(HUES)} carbons")
    t.append(f"show chain {R.choice(CHAINS)} as {R.choice(STYLES)}")
    t.append(f"show chains {R.choice(CHAINS)} and {R.choice(CHAINS)} as cartoon")
    t.append(f"hide water")
    t.append(f"hide water more than {dist()} from the ligand")
    t.append(f"hide hydrogens")
    t.append(f"select {R.choice(ENTITIES)} within {dist()} of {R.choice(LIGANDS)}")
    t.append(f"select {R.choice(FLAGS)} residues in chain {R.choice(CHAINS)}")
    t.append(f"select {R.choice(FLAGS)} residues not {R.choice(FLAGS)}")
    t.append(f"select residues from {R.randint(1,200)} to {R.randint(201,400)}")
    t.append(f"select residues with {R.choice(PROPS)} {R.choice(['above','below'])} {R.randint(10,90)}")
    t.append(f"colour {R.choice(ENTITIES)} by {R.choice(PROPS)}")
    t.append(f"colour the protein in {colour()}")
    t.append(f"colour chain {R.choice(CHAINS)} in {colour()}")
    t.append(f"show sidechains within {dist()} of {R.choice(LIGANDS)} as sticks with {R.choice(HUES)} carbons")
    t.append(f"measure hydrogen bonds between {R.choice(LIGANDS)} and chain {R.choice(CHAINS)}")
    t.append(f"measure contacts between chain {R.choice(CHAINS)} and chain {R.choice(CHAINS)}")
    t.append(f"align {R.choice(STRUCTS)} to {R.choice(STRUCTS)} by their CA atoms")
    t.append(f"look at {R.choice(LIGANDS)}")
    t.append(f"export at {R.choice(['800x600','1200x900','1600x1200','2400x1800'])}")
    t.append(f"label chain {R.choice(CHAINS)} with their names")
    t.append(f"show {R.choice(ENTITIES)} of {R.choice(STRUCTS)} as {R.choice(STYLES)}")
    t.append(f"select residues of {R.choice(STRUCTS)} that moved more than {dist()} from wild type")
    t.append(f"hide predictions with ipTM below 0.{R.randint(5,9)}")
    t.append(f"show the top {R.randint(3,10)} predictions by ipTM as cartoon")
    t.append(f"select residues touching chain {R.choice(CHAINS)}")
    t.append(f"spin about Y for {R.randint(2,10)} seconds")
    return t

# ---- paraphrasers: canonical -> freeform input ----

VERB_SHORT = {"hide": ["h", "hide"], "show": ["s", "show", "display"],
              "select": ["sel", "select", "pick"], "colour": ["col", "color", "colour"],
              "measure": ["m", "measure"], "label": ["l", "label"],
              "export": ["export", "render", "save"], "look at": ["look at", "orient", "zoom"]}
ENTITY_SHORT = {"water": ["wat", "waters", "h2o", "water"],
                "hydrogens": ["hydro", "hydrogens", "h"],
                "the ligand": ["lig", "the ligand", "ligand"],
                "the protein": ["prot", "the protein", "polymer", "protein"],
                "sidechains": ["sc", "sidechains", "side chains"],
                "residues": ["res", "residues", "resi"]}

def paraphrase(canon: str) -> list[str]:
    outs = {canon}

    # verb shortening
    for full, alts in VERB_SHORT.items():
        if canon.startswith(full + " "):
            for a in alts:
                outs.add(a + canon[len(full):])

    # entity shortening
    for full, alts in ENTITY_SHORT.items():
        if full in canon:
            for a in alts:
                outs.add(canon.replace(full, a, 1))

    # units and distance shorthand
    if " Å" in canon:
        outs.add(canon.replace(" Å", "A"))
        outs.add(canon.replace(" Å", " angstroms"))
        outs.add(canon.replace(" Å", " ang"))
    if "more than" in canon and " from " in canon:
        outs.add(canon.replace("more than ", ">").replace(" Å from ", " of "))
    if "within" in canon:
        outs.add(canon.replace("within ", "<").replace(" Å of ", " of "))

    # en-US spellings
    if "colour" in canon or "grey" in canon:
        outs.add(canon.replace("colour", "color").replace("grey", "gray"))

    # legacy style names
    outs.add(canon.replace("as worm", "as putty").replace("as spheres", "as cpk"))

    outs.discard(canon)
    picked = sorted(outs)
    R.shuffle(picked)
    return picked[:3]

SYSTEM = ("Translate the request into one canonical GAWP statement. "
          "Output only the statement.")

def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--n", type=int, default=20_000)
    ap.add_argument("--out", default=str(ROOT / "ml" / "data" / "smoke"))
    ap.add_argument("--validate", action="store_true", default=True)
    a = ap.parse_args()

    pairs: list[tuple[str, str]] = []
    seen = set()
    while len(pairs) < a.n:
        for canon in templates():
            for freeform in paraphrase(canon) or [canon]:
                k = (freeform, canon)
                if k in seen:
                    continue
                seen.add(k)
                pairs.append(k)
            # keep a share of already-canonical inputs so the model learns identity
            if R.random() < 0.25 and (canon, canon) not in seen:
                seen.add((canon, canon))
                pairs.append((canon, canon))
            if len(pairs) >= a.n:
                break
    pairs = pairs[: a.n]

    # Prove every label is canonical (R6 / LLM.md §4①).
    if a.validate:
        if not CLI.exists():
            print(f"gawp-cli not built at {CLI}", file=sys.stderr)
            return 2
        targets = "\n".join(sorted({c for _, c in pairs}))
        r = subprocess.run([str(CLI), "validate"], input=targets,
                           capture_output=True, text=True)
        print(r.stdout.strip().splitlines()[-1] if r.stdout else "", file=sys.stderr)
        if r.returncode != 0:
            print("label validation FAILED — refusing to write a corpus with bad "
                  "targets:\n" + r.stdout[:2000], file=sys.stderr)
            return 1

    R.shuffle(pairs)
    cut = int(len(pairs) * 0.95)

    # Two corpora, because the two Phase 1 candidates are deployed differently:
    # the instruct model gets its chat template, the base model gets plain
    # prompt/completion. Confound noted in LLM.md §3.
    chat = Path(a.out); chat.mkdir(parents=True, exist_ok=True)
    pc = Path(str(a.out) + "-pc"); pc.mkdir(parents=True, exist_ok=True)

    for name, chunk in (("train", pairs[:cut]), ("valid", pairs[cut:])):
        with (chat / f"{name}.jsonl").open("w") as f:
            for freeform, canon in chunk:
                f.write(json.dumps({
                    "messages": [
                        {"role": "system", "content": SYSTEM},
                        {"role": "user", "content": freeform},
                        {"role": "assistant", "content": canon},
                    ]
                }) + "\n")
        with (pc / f"{name}.jsonl").open("w") as f:
            for freeform, canon in chunk:
                f.write(json.dumps({
                    "prompt": f"### Request\n{freeform}\n### Statement\n",
                    "completion": canon,
                }) + "\n")
        print(f"{name}: {len(chunk)} -> {chat}/ and {pc}/", file=sys.stderr)
    return 0

if __name__ == "__main__":
    sys.exit(main())
