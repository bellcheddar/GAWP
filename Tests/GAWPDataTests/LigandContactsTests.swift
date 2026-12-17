import Testing
import Foundation
@testable import GAWPData

/// **THE HALOS ON THE LIGAND CARD, ASSERTED AWAY FROM THE CARD.**
///
/// Marc asked for the contacting atoms to be haloed, labelled with the
/// residue they touch, and given a tooltip with the type and the distance.
/// A halo on the wrong atom looks exactly like a halo on the right one, so
/// none of that can be checked by looking; what CAN be checked is that the
/// atom names come back are the ligand's own, that the residue named is one
/// the contact list actually names, and that the numbers in the tooltip are
/// the numbers `Interactions` measured.
@Suite("the ligand card's contact halos")
struct LigandContactsTests {
    static func structure(_ name: String) throws -> Structure {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try MMCIFReader().read(contentsOf: root
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name).cif"))
    }

    /// The profile the app builds: every non-polymer, non-water atom is the
    /// subject, which is what makes the residue filter in `halos` load
    /// bearing rather than decorative.
    static func profile(_ s: Structure) -> [Interactions.Contact] {
        var ligand = Selection(universe: s.atomCount)
        var environment = Selection(universe: s.atomCount)
        for a in 0..<s.atomCount {
            let r = s.residue(ofAtom: a)
            let polymer = s.entities[r.entityID]?.type == .polymer
            let water = ["HOH", "DOD", "WAT"].contains(r.compID.uppercased())
            if polymer || water { environment.insert(a) } else { ligand.insert(a) }
        }
        return Interactions.profile(s, subject: ligand,
                                    environment: environment)
            .flatMap(\.contacts)
    }

    /// Where the ATP of 1ATP is, read from the file rather than written
    /// down here, so the test does not go stale against its own fixture.
    static func atp(_ s: Structure) throws -> (number: Int, chain: String) {
        for r in s.residues where r.compID == "ATP" {
            guard let n = r.authSeqID else { continue }
            let chain = r.chainIndex < s.chains.count
                ? s.chains[r.chainIndex].authAsymID : ""
            return (n, chain)
        }
        Issue.record("1atp has no ATP")
        throw CancellationError()
    }

    @Test("every haloed atom is an atom of the ligand being drawn")
    func halosAreTheLigandsOwn() throws {
        let s = try Self.structure("1atp")
        let where_ = try Self.atp(s)
        let halos = LigandContacts.halos(residue: where_.number,
                                         chain: where_.chain,
                                         contacts: Self.profile(s), in: s)
        #expect(!halos.isEmpty, "ATP in 1ATP makes contacts")

        // The names the card draws come from the dictionary; the names here
        // come from the file. The halo only lands on the right atom because
        // those agree, so that is the thing to assert.
        var atpAtoms: Set<String> = []
        for r in s.residues where r.compID == "ATP" {
            for a in r.atoms { atpAtoms.insert(s.atomName(a)) }
        }
        for halo in halos {
            #expect(atpAtoms.contains(halo.atomName),
                    "\(halo.atomName) is not an atom of the ATP")
        }
    }

    /// **THE FILTER IS THE WHOLE POINT.** 1ATP holds two manganese as well
    /// as the ATP, and the profile covers all three at once; a card drawing
    /// the ATP must not halo an atom of a manganese, nor of the other
    /// ligand when the reader pages to it.
    @Test("only the residue being drawn is haloed")
    func otherLigandsAreNotHaloed() throws {
        let s = try Self.structure("1atp")
        let contacts = Self.profile(s)
        let where_ = try Self.atp(s)
        let halos = LigandContacts.halos(residue: where_.number,
                                         chain: where_.chain,
                                         contacts: contacts, in: s)
        let names = Set(halos.map(\.atomName))
        #expect(!names.contains("MN"), "a manganese was haloed on the ATP card")

        // And a residue number that is not a ligand at all gets nothing,
        // rather than everything.
        let none = LigandContacts.halos(residue: -999, chain: where_.chain,
                                        contacts: contacts, in: s)
        #expect(none.isEmpty)
    }

    /// The tooltip is the only place the type and the distance appear, so
    /// it has to carry both, and the number has to be the measured one.
    @Test("the tooltip states the type and the measured distance")
    func tooltipCarriesTheNumbers() throws {
        let s = try Self.structure("1atp")
        let contacts = Self.profile(s)
        let where_ = try Self.atp(s)
        let halos = LigandContacts.halos(residue: where_.number,
                                         chain: where_.chain,
                                         contacts: contacts, in: s)
        let halo = try #require(halos.first)
        let detail = try #require(halo.contacts.first)

        #expect(halo.tooltip.contains(detail.kind))
        #expect(halo.tooltip.contains(String(format: "%.2f", detail.distance)))
        #expect(halo.tooltip.contains("Å"))
        #expect(halo.tooltip.contains(halo.atomName))

        // The distance is one `Interactions` actually reported for an atom
        // of this ligand, not a number this type worked out for itself.
        let measured = contacts.map(\.distance)
        #expect(measured.contains { abs($0 - detail.distance) < 0.0005 },
                "the tooltip's distance is not one that was measured")
    }

    /// Nearest first, because the card draws the labels in this order and
    /// drops the ones that collide: a stable order decided here is what
    /// stops the captions reshuffling between two draws of one card.
    @Test("halos come back nearest contact first")
    func nearestFirst() throws {
        let s = try Self.structure("1atp")
        let where_ = try Self.atp(s)
        let halos = LigandContacts.halos(residue: where_.number,
                                         chain: where_.chain,
                                         contacts: Self.profile(s), in: s)
        #expect(halos.count > 1)
        for (a, b) in zip(halos, halos.dropFirst()) {
            #expect(a.nearest <= b.nearest)
        }
        // And each atom's own contacts are sorted too.
        for halo in halos {
            for (a, b) in zip(halo.contacts, halo.contacts.dropFirst()) {
                #expect(a.distance <= b.distance)
            }
        }
    }

    /// **THE LABEL PREFERS A RESIDUE TO A WATER.** The waters are in the
    /// environment so that a water bridge has something to bridge through,
    /// which means the nearest thing to a phosphate oxygen is often an HOH.
    /// The card has room for one label per atom and a protein residue is
    /// the one Marc asked for; the water stays in the tooltip.
    @Test("a water never takes the label when a residue is available")
    func waterDoesNotTakeTheLabel() throws {
        let s = try Self.structure("1atp")
        let where_ = try Self.atp(s)
        let halos = LigandContacts.halos(residue: where_.number,
                                         chain: where_.chain,
                                         contacts: Self.profile(s), in: s)
        for halo in halos {
            guard LigandContacts.isWater(halo.label) else { continue }
            #expect(halo.contacts.allSatisfy { LigandContacts.isWater($0.residue) },
                    "\(halo.atomName) is labelled with a water but also contacts a residue")
        }
    }

    /// A ligand with no protein around it — a SMILES typed into the splash
    /// — halos nothing, and that is a fact rather than a failure.
    @Test("no environment means no halos, not an empty-looking failure")
    func aLoneMoleculeHalosNothing() throws {
        let s = try SMILES.structure("CC(=O)Oc1ccccc1C(=O)O")
        let r = try #require(s.residues.first)
        let halos = LigandContacts.halos(residue: r.authSeqID ?? 1,
                                         chain: "", contacts: [], in: s)
        #expect(halos.isEmpty)
    }
}
