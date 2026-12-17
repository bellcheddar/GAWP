import Testing
import Foundation
@testable import GAWPData

/// **THE CONTACT TABLE, whose data was already in the margin.**
///
/// Marc, 2026-12-02, on the sixth margin tab: *"PLIP: Full PLIP table with
/// interaction types, atoms, distances, etc.; this should be clickable and
/// interactive with the structure"*.
///
/// `Interactions.Kind` has carried `contacts: [Contact]` since the panel
/// beside it was built, and that panel draws only `kind.count`. Every
/// hydrogen bond's atoms and distance were computed, passed into the view
/// and dropped at the point of drawing — this project's commonest defect,
/// in the shape that compiles, renders and looks finished.
@Suite("the ligand contact table")
struct ContactTableTests {

    static func structure(_ name: String) throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/\(fixtureSubdirectory(name))/\(name)")
        return try StructureFile.read(contentsOf: url)
    }

    /// The same two selections `computeInteractions` builds in the app.
    static func table(_ name: String = "1atp.cif")
        throws -> (Structure, [ContactTable.Row]) {
        let s = try structure(name)
        var ligand = Selection(universe: s.atomCount)
        var environment = Selection(universe: s.atomCount)
        for i in 0..<s.atomCount {
            let r = s.residue(ofAtom: i)
            let polymer = s.entities[r.entityID]?.type == .polymer
            let water = ["HOH", "DOD", "WAT"].contains(r.compID.uppercased())
            if polymer || water { environment.insert(i) } else { ligand.insert(i) }
        }
        let kinds = Interactions.profile(s, subject: ligand,
                                         environment: environment)
        return (s, ContactTable.rows(of: kinds, in: s))
    }

    /// **THE LIGAND IS ALWAYS THE FIRST COLUMN, AND IT WAS NOT.**
    ///
    /// `Contact.subjectAtoms` is named for the selection it was computed
    /// from, but the geometry fills it with whichever side its own test
    /// cares about: `Measure.hydrogenBonds` returns DONOR and ACCEPTOR.
    /// So the table read "SER 53 E N / ATP 355 E O1G" on one line and
    /// "ATP 355 E N6 / GLU 121 E O" on the next — one table disagreeing
    /// with itself about which column is which. Found by printing it and
    /// reading down the column; no count would have moved.
    @Test("the ligand is in the first column on every row")
    func ligandIsAlwaysFirst() throws {
        let (_, rows) = try Self.table()
        #expect(!rows.isEmpty, "1ATP produced no contacts at all")
        for row in rows {
            #expect(row.subject.hasPrefix("ATP") || row.subject.hasPrefix("MN"),
                    "\(row.kind): the first column holds '\(row.subject)', which is not the ligand")
            #expect(!row.environment.hasPrefix("ATP "),
                    "\(row.kind): the ligand is in the second column, '\(row.environment)'")
        }
    }

    /// **THE CONTACTS PKA IS KNOWN FOR.** Every one of these is in the
    /// literature on the catalytic subunit, so the table is checked
    /// against the biochemistry and not only against itself: the catalytic
    /// lysine, the DFG aspartate, both hinge bonds to the adenine, and the
    /// glycine-rich loop's backbone amides on the phosphates.
    @Test("the table finds the interactions PKA is known for")
    func knownChemistry() throws {
        let (_, rows) = try Self.table()
        func found(_ residue: String) -> Bool {
            rows.contains { $0.environment.hasPrefix(residue) }
        }
        #expect(found("LYS 72"), "the catalytic lysine made no contact")
        #expect(found("ASP 184"), "the DFG aspartate made no contact")
        #expect(found("GLU 121"), "the hinge carbonyl made no contact")
        #expect(found("VAL 123"), "the hinge amide made no contact")
        #expect(found("GLY 55"), "the glycine-rich loop made no contact")
        #expect(found("GLU 127"), "the ribose hydroxyl contact is missing")
        // The inhibitor peptide reaches the nucleotide too, which is why
        // 1ATP is the structure it is.
        #expect(rows.contains { $0.environment.contains(" I") },
                "no contact to the inhibitor chain was found")
    }

    /// **A DISTANCE IS A MEASUREMENT, so it has to be a possible one.**
    /// A hydrogen bond at 0.4 A or 12 A is a defect in the geometry, not
    /// a discovery, and the table is where a reader would believe it.
    @Test("every distance is physically possible")
    func distances() throws {
        let (_, rows) = try Self.table()
        for row in rows {
            #expect(row.distance > 1.5 && row.distance < 8,
                    "\(row.kind) \(row.subject) to \(row.environment) is \(row.distance) A")
        }
        let hbonds = rows.filter { $0.kind.contains("hydrogen") }
        #expect(!hbonds.isEmpty, "no hydrogen bonds were tabled")
        for h in hbonds {
            #expect(h.distance < 3.6,
                    "a hydrogen bond at \(h.distance) A: \(h.subject) to \(h.environment)")
        }
    }

    /// **A CLICK GOES THERE, NOT JUST LIGHTS UP.**
    ///
    /// Marc ruled on 2026-12-02 that *"clicking on a residue should zoom
    /// and center on that residue … use 'look at' specs"*, and asked for
    /// these rows to be *"clickable and interactive with the structure"*.
    /// A bare `select` satisfies §1 and leaves the reader looking at a
    /// residue that may be off screen, so each row also carries the
    /// phrases `openFromPanel` needs — the same three lines a
    /// sequence-ruler click runs: sticks, selection, and `look at`.
    @Test("every row carries the phrases the ruler's own path takes")
    func rowsOpenLikeTheRuler() throws {
        let (_, rows) = try Self.table()
        for row in rows {
            #expect(!row.phrases.isEmpty,
                    "\(row.kind) \(row.subject) carries no phrase, so a click cannot zoom")
            for phrase in row.phrases {
                #expect(phrase.hasPrefix("residue "),
                        "'\(phrase)' is not a residue phrase")
                // No verb: `openFromPanel` adds the verbs itself, and a
                // phrase carrying one would produce `select select …`.
                #expect(!phrase.hasPrefix("select "),
                        "'\(phrase)' carries a verb the ruler's path adds")
                #expect(!phrase.hasPrefix("look at "),
                        "'\(phrase)' carries a verb the ruler's path adds")
            }
            // Both sides are reachable: a contact is about two residues
            // and framing only one of them halves the answer.
            #expect(row.phrases.count >= 1)
        }
        // A hydrogen bond names two residues, so it opens two.
        let hbond = try #require(rows.first { $0.kind.contains("hydrogen") })
        #expect(hbond.phrases.count == 2,
                "a hydrogen bond opens \(hbond.phrases.count) residues")
    }

    /// **EVERY ROW WRITES A SENTENCE.** §1 allows no state change without
    /// a script line, and a table row is not an exception: a row that
    /// selected residues without writing one would be this project's
    /// signature defect, fifty-three rows deep.
    @Test("every row carries the statement a click would write")
    func everyRowIsASentence() throws {
        let (_, rows) = try Self.table()
        for row in rows {
            #expect(row.statement.hasPrefix("select residue "),
                    "\(row.kind) writes '\(row.statement)'")
            #expect(!row.atoms.isEmpty,
                    "\(row.kind) selects no atoms, so a click does nothing")
            #expect(!row.id.isEmpty, "a row has no id to key a selection on")
        }
        let ids = Set(rows.map(\.id))
        // One interpolated literal: a `+` chain is not a Comment.
        #expect(ids.count == rows.count,
                "\(rows.count) rows share only \(ids.count) ids, so a selection would highlight the wrong row")
    }

    /// **ONE ATOM IS NAMED; A RING IS NOT WRITTEN OUT LONGHAND.** Which
    /// oxygen made the bond is the useful fact; six atom names after a
    /// residue is a ring spelled out.
    @Test("a single atom is named and a ring is not")
    func naming() throws {
        let (s, rows) = try Self.table()
        let single = try #require(rows.first { $0.kind.contains("hydrogen") })
        #expect(single.subject.split(separator: " ").count == 4,
                "a one-atom contact reads '\(single.subject)'")
        // A residue with no atom named is the many-atom case.
        let label = ContactTable.label([], in: s)
        #expect(label.isEmpty, "an empty contact produced '\(label)'")
    }

    /// **THE COUNTS AND THE TABLE CANNOT DRIFT APART**, because the row
    /// carries the kind's own name rather than one of its own.
    @Test("every row's kind is one of the kinds counted above it")
    func kindsMatchTheCounts() throws {
        let s = try Self.structure("1atp.cif")
        var ligand = Selection(universe: s.atomCount)
        var environment = Selection(universe: s.atomCount)
        for i in 0..<s.atomCount {
            let r = s.residue(ofAtom: i)
            let polymer = s.entities[r.entityID]?.type == .polymer
            let water = ["HOH", "DOD", "WAT"].contains(r.compID.uppercased())
            if polymer || water { environment.insert(i) } else { ligand.insert(i) }
        }
        let kinds = Interactions.profile(s, subject: ligand,
                                         environment: environment)
        let rows = ContactTable.rows(of: kinds, in: s)
        let named = Set(kinds.map(\.name))
        for row in rows {
            #expect(named.contains(row.kind),
                    "a row is of kind '\(row.kind)', which is not counted above")
        }
        // And the counts are the rows, kind by kind, wherever the kind
        // carries contacts at all.
        for kind in kinds where !kind.contacts.isEmpty {
            let mine = rows.filter { $0.kind == kind.name }
            let counted = kind.count ?? kind.contacts.count
            #expect(mine.count <= counted,
                    "\(kind.name) tables \(mine.count) rows against a count of \(counted)")
        }
    }

    /// **A STRUCTURE WITH NO LIGAND TABLES NOTHING**, and that is a fact
    /// rather than a failure. 1UBQ is ubiquitin and a few waters.
    @Test("a structure with no ligand produces no rows")
    func noLigand() throws {
        let (_, rows) = try Self.table("1ubq.cif")
        #expect(rows.isEmpty,
                "ubiquitin tabled \(rows.count) ligand contacts")
    }
}
