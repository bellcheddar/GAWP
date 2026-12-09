/* **RDKIT, THROUGH A C DOOR.**

   GAWP needs four things from RDKit and no more: a SMILES turned into a
   graph, a flat drawing of that graph, a three-dimensional embedding of it,
   and the same flat drawing for a graph that came from the chemical
   component dictionary instead of a string. This header is that, in C, so
   that Swift imports it without C++ interop and so the whole surface is
   small enough to read in one sitting.

   EVERY FUNCTION HERE CATCHES. RDKit reports by throwing, and an exception
   crossing into Swift terminates the process. A failure arrives as a
   molecule with `error` set and nothing else filled in.

   Indices are the caller's: atom `i` has element `elementZ[i]`, sits at
   (`x2[i]`, `y2[i]`) on the card and (`x3[i]`, `y3[i]`, `z3[i]`) in the
   viewport, and `bondA`/`bondB` index the same array. Hydrogens are kept
   out of that numbering — a flat drawing does not show them and the
   dictionary counts them per atom — but their POSITIONS are returned
   separately, because a three-dimensional figure may want them.  */

#ifndef GAWP_RDKIT_H
#define GAWP_RDKIT_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* 1, 2, 3 as themselves; 4 is aromatic; 0 is a bond RDKit gave an order
   GAWP has no name for, which is drawn as a single line. */
typedef uint8_t GawpBondOrder;

typedef struct {
    int32_t atomCount;
    uint8_t *elementZ;      /* atomic number, 1...118                      */
    int32_t *charge;        /* formal charge                               */
    uint8_t *aromatic;      /* 1 when the atom is in an aromatic system    */
    int32_t *hydrogens;     /* hydrogens on this atom, implicit + explicit */
    float *x2, *y2;         /* the flat drawing, in bond lengths           */
    float *x3, *y3, *z3;    /* the embedding, in angstroms                 */

    int32_t bondCount;
    int32_t *bondA, *bondB; /* indices into the atom arrays                */
    GawpBondOrder *bondOrder;
    uint8_t *bondAromatic;

    /* Hydrogen positions, for a figure that shows them. `hParent` is the
       heavy atom each one hangs off, as an index into the atom arrays. */
    int32_t hydrogenCount;
    float *hx, *hy, *hz;
    int32_t *hParent;

    char *canonicalSmiles;  /* NULL when the embedding was all that ran    */
    char *formula;
    double weight;

    /* NULL on success. On failure every array above is NULL and every
       count is zero; the string says what RDKit objected to, ready to show
       a reader who typed the SMILES. */
    char *error;
} GawpMol;

/* A SMILES string to a molecule, with a flat drawing always and an
   embedding when `embed3D` is non-zero. Embedding is ETKDGv3 followed by
   MMFF, which is the slow part: tens of milliseconds for a ligand, and
   it is skipped for the ligand card, which only draws.

   `seed` makes the embedding repeatable. The same string and seed give the
   same coordinates, which is what lets a figure be rebuilt from its script.

   Returns NULL only if memory ran out. Everything else arrives as a
   molecule with `error` set. Free it with `gawp_mol_free`. */
GawpMol *gawp_mol_from_smiles(const char *smiles, int embed3D, uint32_t seed);

/* The same flat drawing, for a graph GAWP already has: the chemical
   component dictionary's atoms and bonds. This is what replaces GAWP's own
   placement on the ligand card. No embedding — the dictionary carries ideal
   coordinates already.

   `elementZ`, `charge` and `hydrogens` are `atomCount` long; `bondA`,
   `bondB` and `bondOrder` are `bondCount` long, with 4 for aromatic. */
GawpMol *gawp_mol_layout(int32_t atomCount, const uint8_t *elementZ,
                         const int32_t *charge, const int32_t *hydrogens,
                         int32_t bondCount, const int32_t *bondA,
                         const int32_t *bondB, const GawpBondOrder *bondOrder);

void gawp_mol_free(GawpMol *mol);

/* The RDKit version this was built against, for the about box and for a
   figure's provenance: a drawing made by a different version is a different
   drawing. */
const char *gawp_rdkit_version(void);

#ifdef __cplusplus
}
#endif

#endif
