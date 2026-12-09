// The C++ side of the door in `gawp_rdkit.h`. Nothing above this file knows
// that RDKit is C++, and nothing below it knows that Swift exists.

#include "include/gawp_rdkit.h"

#include <GraphMol/GraphMol.h>
#include <GraphMol/RWMol.h>
#include <GraphMol/SmilesParse/SmilesParse.h>
#include <GraphMol/SmilesParse/SmilesWrite.h>
#include <GraphMol/Depictor/RDDepictor.h>
#include <GraphMol/DistGeomHelpers/Embedder.h>
#include <GraphMol/ForceFieldHelpers/MMFF/MMFF.h>
#include <GraphMol/Descriptors/MolDescriptors.h>
#include <GraphMol/MolOps.h>
#include <GraphMol/PeriodicTable.h>
#include <RDGeneral/versions.h>

#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

namespace {

char *dup(const std::string &s) {
    char *out = static_cast<char *>(std::malloc(s.size() + 1));
    if (!out) { return nullptr; }
    std::memcpy(out, s.c_str(), s.size() + 1);
    return out;
}

template <typename T> T *alloc(int32_t n) {
    if (n <= 0) { return nullptr; }
    return static_cast<T *>(std::calloc(static_cast<size_t>(n), sizeof(T)));
}

GawpMol *blank() {
    return static_cast<GawpMol *>(std::calloc(1, sizeof(GawpMol)));
}

GawpMol *failed(const char *why) {
    GawpMol *m = blank();
    if (m) { m->error = dup(why ? why : "RDKit refused it and said nothing"); }
    return m;
}

GawpBondOrder orderOf(const RDKit::Bond *b) {
    if (b->getIsAromatic()) { return 4; }
    switch (b->getBondType()) {
        case RDKit::Bond::SINGLE:   return 1;
        case RDKit::Bond::DOUBLE:   return 2;
        case RDKit::Bond::TRIPLE:   return 3;
        case RDKit::Bond::AROMATIC: return 4;
        default:                    return 0;
    }
}

// **THE FLAT DRAWING IS SCALED TO ONE BOND**, because that is the unit GAWP
// measures crowding in and draws the card in. RDKit works in its own units,
// which are near 1.5; a card that assumed them would be half the size it
// meant to be on every ligand.
void fillFlat(const RDKit::ROMol &mol, GawpMol *out) {
    const RDKit::Conformer &c = mol.getConformer();
    double bond = 0.0; int n = 0;
    for (const auto b : mol.bonds()) {
        bond += (c.getAtomPos(b->getBeginAtomIdx())
                 - c.getAtomPos(b->getEndAtomIdx())).length();
        ++n;
    }
    if (n == 0 || bond <= 1e-9) { bond = 1.0; } else { bond /= n; }
    for (unsigned i = 0; i < mol.getNumAtoms(); ++i) {
        const auto &p = c.getAtomPos(i);
        out->x2[i] = static_cast<float>(p.x / bond);
        out->y2[i] = static_cast<float>(p.y / bond);
    }
}

void fillGraph(const RDKit::ROMol &mol, GawpMol *out) {
    const int32_t na = static_cast<int32_t>(mol.getNumAtoms());
    const int32_t nb = static_cast<int32_t>(mol.getNumBonds());
    out->atomCount = na;
    out->elementZ = alloc<uint8_t>(na);
    out->charge = alloc<int32_t>(na);
    out->aromatic = alloc<uint8_t>(na);
    out->hydrogens = alloc<int32_t>(na);
    out->x2 = alloc<float>(na);
    out->y2 = alloc<float>(na);
    out->bondCount = nb;
    out->bondA = alloc<int32_t>(nb);
    out->bondB = alloc<int32_t>(nb);
    out->bondOrder = alloc<GawpBondOrder>(nb);
    out->bondAromatic = alloc<uint8_t>(nb);
    for (unsigned i = 0; i < mol.getNumAtoms(); ++i) {
        const auto *a = mol.getAtomWithIdx(i);
        out->elementZ[i] = static_cast<uint8_t>(a->getAtomicNum());
        out->charge[i] = a->getFormalCharge();
        out->aromatic[i] = a->getIsAromatic() ? 1 : 0;
        out->hydrogens[i] = a->getTotalNumHs(/*includeNeighbors=*/true);
    }
    for (unsigned i = 0; i < mol.getNumBonds(); ++i) {
        const auto *b = mol.getBondWithIdx(i);
        out->bondA[i] = static_cast<int32_t>(b->getBeginAtomIdx());
        out->bondB[i] = static_cast<int32_t>(b->getEndAtomIdx());
        out->bondOrder[i] = orderOf(b);
        out->bondAromatic[i] = b->getIsAromatic() ? 1 : 0;
    }
}

// **EMBEDDED WITH HYDROGENS AND REPORTED WITHOUT THEM.** Geometry wants the
// hydrogens — a carbon with three heavy neighbours and one implicit H is
// not planar, and MMFF cannot know that without the H to push. The caller
// wants heavy-atom indices that match the flat drawing, so the hydrogens
// come back in their own arrays, each naming the atom it hangs off.
bool embed(const RDKit::ROMol &flat, GawpMol *out, uint32_t seed,
           std::string &why) {
    RDKit::RWMol work(flat);
    RDKit::MolOps::addHs(work);
    RDKit::DGeomHelpers::EmbedParameters ps(RDKit::DGeomHelpers::ETKDGv3);
    // **MASKED TO 31 BITS, because RDKit refuses a negative seed**:
    // *"random seed must either be positive, zero, or negative one"*. The
    // caller hashes the SMILES to get a repeatable seed, and roughly half
    // of all strings hash above INT_MAX — `CCO` did not and `OCC` did, so
    // one spelling of ethanol built and the other was refused.
    ps.randomSeed = static_cast<int>(seed & 0x7fffffffu);
    const int cid = RDKit::DGeomHelpers::EmbedMolecule(work, ps);
    if (cid < 0) {
        why = "the molecule parsed, but no three-dimensional arrangement of "
              "it could be found";
        return false;
    }
    try {
        RDKit::MMFF::MMFFOptimizeMolecule(work, 400);
    } catch (...) {
        // An unoptimised embedding is still a figure. ETKDG's own output is
        // chemically reasonable; MMFF only tidies it.
    }
    const RDKit::Conformer &c = work.getConformer(cid);
    const int32_t heavy = out->atomCount;
    out->x3 = alloc<float>(heavy);
    out->y3 = alloc<float>(heavy);
    out->z3 = alloc<float>(heavy);
    int32_t hs = 0;
    for (unsigned i = 0; i < work.getNumAtoms(); ++i) {
        if (work.getAtomWithIdx(i)->getAtomicNum() == 1) { ++hs; }
    }
    out->hydrogenCount = hs;
    out->hx = alloc<float>(hs);
    out->hy = alloc<float>(hs);
    out->hz = alloc<float>(hs);
    out->hParent = alloc<int32_t>(hs);
    int32_t h = 0;
    for (unsigned i = 0; i < work.getNumAtoms(); ++i) {
        const auto &p = c.getAtomPos(i);
        const auto *a = work.getAtomWithIdx(i);
        if (a->getAtomicNum() == 1) {
            if (h >= hs) { continue; }
            out->hx[h] = static_cast<float>(p.x);
            out->hy[h] = static_cast<float>(p.y);
            out->hz[h] = static_cast<float>(p.z);
            // addHs appends, so a hydrogen's single neighbour is one of the
            // original heavy atoms and its index is unchanged.
            out->hParent[h] = -1;
            for (const auto nbr : work.atomNeighbors(a)) {
                out->hParent[h] = static_cast<int32_t>(nbr->getIdx());
            }
            ++h;
        } else if (static_cast<int32_t>(i) < heavy) {
            out->x3[i] = static_cast<float>(p.x);
            out->y3[i] = static_cast<float>(p.y);
            out->z3[i] = static_cast<float>(p.z);
        }
    }
    return true;
}

}  // namespace

extern "C" {

GawpMol *gawp_mol_from_smiles(const char *smiles, int embed3D, uint32_t seed) {
    if (!smiles || !*smiles) {
        return failed("there is no SMILES string here to read");
    }
    try {
        std::unique_ptr<RDKit::RWMol> mol(RDKit::SmilesToMol(smiles));
        if (!mol) {
            return failed("that is not a SMILES string RDKit can read");
        }
        GawpMol *out = blank();
        if (!out) { return nullptr; }
        fillGraph(*mol, out);
        RDDepict::compute2DCoords(*mol);
        fillFlat(*mol, out);
        out->canonicalSmiles = dup(RDKit::MolToSmiles(*mol));
        out->formula = dup(RDKit::Descriptors::calcMolFormula(*mol));
        out->weight = RDKit::Descriptors::calcExactMW(*mol);
        if (embed3D) {
            std::string why;
            if (!embed(*mol, out, seed, why)) { out->error = dup(why); }
        }
        return out;
    } catch (const std::exception &e) {
        return failed(e.what());
    } catch (...) {
        return failed("RDKit refused that SMILES and did not say why");
    }
}

GawpMol *gawp_mol_layout(int32_t atomCount, const uint8_t *elementZ,
                         const int32_t *charge, const int32_t *hydrogens,
                         int32_t bondCount, const int32_t *bondA,
                         const int32_t *bondB,
                         const GawpBondOrder *bondOrder) {
    if (atomCount <= 0 || !elementZ) {
        return failed("there are no atoms here to lay out");
    }
    try {
        RDKit::RWMol mol;
        for (int32_t i = 0; i < atomCount; ++i) {
            RDKit::Atom a(static_cast<int>(elementZ[i]));
            if (charge) { a.setFormalCharge(charge[i]); }
            if (hydrogens) {
                a.setNoImplicit(true);
                a.setNumExplicitHs(hydrogens[i]);
            }
            mol.addAtom(&a, true, false);
        }
        for (int32_t i = 0; i < bondCount; ++i) {
            if (!bondA || !bondB) { break; }
            const int32_t a = bondA[i], b = bondB[i];
            if (a < 0 || b < 0 || a >= atomCount || b >= atomCount || a == b) {
                continue;  // A dictionary entry naming an atom it does not
                           // have is its problem, not a reason to draw none.
            }
            RDKit::Bond::BondType t = RDKit::Bond::SINGLE;
            if (bondOrder) {
                switch (bondOrder[i]) {
                    case 2: t = RDKit::Bond::DOUBLE; break;
                    case 3: t = RDKit::Bond::TRIPLE; break;
                    case 4: t = RDKit::Bond::AROMATIC; break;
                    default: t = RDKit::Bond::SINGLE; break;
                }
            }
            mol.addBond(static_cast<unsigned>(a), static_cast<unsigned>(b), t);
            if (bondOrder && bondOrder[i] == 4) {
                mol.getBondWithIdx(mol.getNumBonds() - 1)->setIsAromatic(true);
                mol.getAtomWithIdx(a)->setIsAromatic(true);
                mol.getAtomWithIdx(b)->setIsAromatic(true);
            }
        }
        // **SANITISED LENIENTLY.** A dictionary entry may be a fragment, a
        // radical, or a metal RDKit will not assign a valence to, and
        // refusing to draw it is worse than drawing it without a perceived
        // ring system. Kekulisation is the part that throws, and the one
        // the drawing can do without.
        unsigned failedOp = 0;
        RDKit::MolOps::sanitizeMol(
            mol, failedOp,
            RDKit::MolOps::SANITIZE_ALL
                ^ RDKit::MolOps::SANITIZE_KEKULIZE
                ^ RDKit::MolOps::SANITIZE_PROPERTIES);
        GawpMol *out = blank();
        if (!out) { return nullptr; }
        fillGraph(mol, out);
        RDDepict::compute2DCoords(mol);
        fillFlat(mol, out);
        return out;
    } catch (const std::exception &e) {
        return failed(e.what());
    } catch (...) {
        return failed("RDKit could not lay that graph out");
    }
}

void gawp_mol_free(GawpMol *mol) {
    if (!mol) { return; }
    std::free(mol->elementZ);   std::free(mol->charge);
    std::free(mol->aromatic);   std::free(mol->hydrogens);
    std::free(mol->x2);         std::free(mol->y2);
    std::free(mol->x3);         std::free(mol->y3);  std::free(mol->z3);
    std::free(mol->bondA);      std::free(mol->bondB);
    std::free(mol->bondOrder);  std::free(mol->bondAromatic);
    std::free(mol->hx);         std::free(mol->hy);  std::free(mol->hz);
    std::free(mol->hParent);
    std::free(mol->canonicalSmiles);
    std::free(mol->formula);    std::free(mol->error);
    std::free(mol);
}

const char *gawp_rdkit_version(void) { return RDKit::rdkitVersion; }

}  // extern "C"
