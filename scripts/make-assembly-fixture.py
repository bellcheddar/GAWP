#!/usr/bin/env python3
"""Write `fixtures/cif/dimer2f.cif`: a structure whose assembly GENERATES a copy.

**EVERY COMMITTED FIXTURE HAD AN IDENTITY-ONLY ASSEMBLY**, which
`SceneRenderer`'s own comment says in as many words:

    For the committed fixtures — all monomers with identity-only
    assemblies — those are the same thing, which is exactly why it went
    unnoticed.

So two things could not be exercised by any test. `SceneRenderer.build`
instances a non-identity assembly and nothing ever made it do so; and the
selection engine's answer for `the biological assembly` has a branch for
"already drawn, N generated copies" that no fixture could reach. Both are
guards that cannot fail, and R7 forbids fetching a real capsid to fix it.

**SO THE FIXTURE IS GENERATED, AND GENERATED FROM A COMMITTED ONE.** The
atoms are 1CRN's — a real 46-residue crystal structure already in the tree —
and what is added is the assembly record a homodimer would carry: two
operators, the identity and a 2-fold about z, with `oper_expression "(1,2)"`
over the one asym id. Reading it must therefore give 1CRN's atoms exactly,
and expanding its assembly must give two instances, one of them not the
identity. A fixture whose atoms cannot be compared against anything proves
only that the reader does not crash.

The 2-fold is about z through the origin — `-x,-y,z` — which is a real
crystallographic operator and keeps the arithmetic checkable by hand: the
copy's x and y are negated and its z is unchanged.
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SRC = ROOT / "fixtures" / "cif" / "1crn.cif"
OUT = ROOT / "fixtures" / "cif" / "dimer2f.cif"

ASSEMBLY = """#
# Added by scripts/make-assembly-fixture.py. See that script for why this
# fixture exists: no committed structure had an assembly that generates a
# copy, so the instancing path and the "already drawn" refusal branch had
# nothing to exercise them.
#
_pdbx_struct_assembly.id                   1
_pdbx_struct_assembly.details              author_defined_assembly
_pdbx_struct_assembly.method_details       ?
_pdbx_struct_assembly.oligomeric_details   dimeric
_pdbx_struct_assembly.oligomeric_count     2
#
_pdbx_struct_assembly_gen.assembly_id       1
_pdbx_struct_assembly_gen.oper_expression   "(1,2)"
_pdbx_struct_assembly_gen.asym_id_list      A
#
loop_
_pdbx_struct_oper_list.id
_pdbx_struct_oper_list.type
_pdbx_struct_oper_list.name
_pdbx_struct_oper_list.symmetry_operation
_pdbx_struct_oper_list.matrix[1][1]
_pdbx_struct_oper_list.matrix[1][2]
_pdbx_struct_oper_list.matrix[1][3]
_pdbx_struct_oper_list.vector[1]
_pdbx_struct_oper_list.matrix[2][1]
_pdbx_struct_oper_list.matrix[2][2]
_pdbx_struct_oper_list.matrix[2][3]
_pdbx_struct_oper_list.vector[2]
_pdbx_struct_oper_list.matrix[3][1]
_pdbx_struct_oper_list.matrix[3][2]
_pdbx_struct_oper_list.matrix[3][3]
_pdbx_struct_oper_list.vector[3]
1 'identity operation'         1_555 x,y,z
  1.0000000000 0.0000000000 0.0000000000 0.0000000000
  0.0000000000 1.0000000000 0.0000000000 0.0000000000
  0.0000000000 0.0000000000 1.0000000000 0.0000000000
2 'crystal symmetry operation' 2_555 -x,-y,z
  -1.0000000000 0.0000000000 0.0000000000 0.0000000000
  0.0000000000 -1.0000000000 0.0000000000 0.0000000000
  0.0000000000 0.0000000000 1.0000000000 0.0000000000
#
"""


def main():
    if not SRC.exists():
        sys.exit(f"missing {SRC}")
    text = SRC.read_text(encoding="utf-8")
    # The entry id, so the fixture names itself rather than claiming to be
    # 1CRN — a fixture that lies about its accession is a fixture that will
    # be compared against the wrong thing.
    text = re.sub(r"^data_\S+", "data_DIMER2F", text, count=1, flags=re.M)
    text = text.replace("_entry.id   1CRN", "_entry.id   DIMER2F")
    text = text.replace("_entry.id 1CRN", "_entry.id DIMER2F")
    # Before the atom_site loop, so the reader meets the assembly records in
    # the order a deposited file has them.
    marker = "loop_\n_atom_site."
    i = text.find(marker)
    if i < 0:
        sys.exit("no atom_site loop in the source fixture")
    out = text[:i] + ASSEMBLY + text[i:]
    OUT.write_text(out, encoding="utf-8")
    print(f"wrote {OUT.relative_to(ROOT)} ({len(out)} bytes)")


if __name__ == "__main__":
    main()
