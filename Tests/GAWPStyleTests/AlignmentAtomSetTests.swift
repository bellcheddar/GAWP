// AlignmentAtomSetTests.swift — `by their ATOMS` reaches the superposition.
//
// **THE GUARD THAT WAS MISSING, AND WHY IT HAD TO BE A NUMBER.**
// `AlignmentTests.backboneSelector` has exercised `Aligner.align(by:)`
// directly since task 1.11, and it passed the whole time the SENTENCE's
// clause was unread: the engine honoured the selector and no caller handed
// it one. A test of the engine cannot see that, and neither could the
// coverage harness — the sentence parses, its object resolves, so it scores
// as WORKS in the only band that would have reported it.
//
// So these assert the thing that was actually wrong: three subsets of one
// pair of structures give three DIFFERENT atom counts and three DIFFERENT
// RMSDs. Any regression to `by selector: AtomSelector = .caAtoms` collapses
// them back to one number, which is exactly the shape of the defect.
import Testing
import Foundation
import GAWPData
import GAWPGrammar
@testable import GAWPStyle

private func fixture(_ name: String) throws -> Structure {
    var dir = URL(fileURLWithPath: #filePath)
    dir.deleteLastPathComponent(); dir.deleteLastPathComponent()
    dir.deleteLastPathComponent()
    return try MMCIFReader().read(
        contentsOf: dir.appendingPathComponent("fixtures/cif/\(name)"))
}

@Suite("align by their atoms")
struct AlignmentAtomSetTests {

    @Test("every spelling the grammar accepts names a real selector")
    func spellingsAreSelectors() {
        #expect(!GrammarVocabulary.atomSets.isEmpty,
                "the atom-set vocabulary is empty, so every `by their …` refuses")
        for canonical in GrammarVocabulary.atomSets {
            #expect(AtomSelector(rawValue: canonical) != nil,
                    "`\(canonical)` is in the grammar's table and is not a case of AtomSelector, so the clause would refuse a spelling the vocabulary claims to accept")
        }
        #expect(Set(GrammarVocabulary.atomSets)
                == Set(["CA atoms", "backbone atoms", "all atoms"]),
                "the three subsets a superposition can use changed: \(GrammarVocabulary.atomSets)")
    }

    @Test("the clause is read off a parsed statement, for both verbs")
    func clauseIsRead() throws {
        for verb in ["align", "compare"] {
            let plain = try Canon.parse("\(verb) 1crn to 1ubq")
            let got = AtomSelector.forAlignment(plain)
            #expect(got?.selector == .caAtoms && got?.wasSaid == false,
                    "`\(verb) 1crn to 1ubq` did not default to CA, and say so: \(String(describing: got))")
            for (said, want) in [("CA atoms", AtomSelector.caAtoms),
                                 ("alpha carbons", .caAtoms),
                                 ("backbone atoms", .backboneAtoms),
                                 ("main chain atoms", .backboneAtoms),
                                 ("all atoms", .allAtoms)] {
                let st = try Canon.parse("\(verb) 1crn to 1ubq by their \(said)")
                let read = AtomSelector.forAlignment(st)
                #expect(read?.selector == want && read?.wasSaid == true,
                        "`\(verb) … by their \(said)` read as \(String(describing: read)), wanted \(want) as said")
            }
        }
    }

    @Test("a subset the aligner has no answer for is refused, not defaulted")
    func unknownSubsetRefused() throws {
        for said in ["side chain atoms", "heavy atoms", "names", "bananas"] {
            let st = try Canon.parse("align 1crn to 1ubq by their \(said)")
            #expect(AtomSelector.forAlignment(st) == nil,
                    "`by their \(said)` resolved to a subset instead of refusing")
            let why = UnknownClause.refusal(for: st)
            #expect(why != nil,
                    "`by their \(said)` was not refused by the rule BOTH binaries read, so one of them would align on CA and report a number for atoms nobody asked for")
            let text = why ?? ""
            #expect(text.contains("CA atoms") && text.contains("backbone atoms"),
                    "the refusal does not propose the subsets that do work: \(text)")
        }
        // The three that work must NOT be refused — the inverted check, since
        // a rule that refuses everything would pass every assertion above.
        for said in ["CA atoms", "backbone atoms", "all atoms"] {
            let st = try Canon.parse("align 1crn to 1ubq by their \(said)")
            #expect(UnknownClause.refusal(for: st) == nil,
                    "`by their \(said)` is one of the three and was refused")
        }
    }

    @Test("the three subsets give three different superpositions")
    func subsetsDiffer() throws {
        let mobile = try fixture("1ubi.cif")
        let reference = try fixture("1ubq.cif")
        var counts: [AtomSelector: Int] = [:]
        var rmsds: [AtomSelector: Float] = [:]
        for s in [AtomSelector.caAtoms, .backboneAtoms, .allAtoms] {
            let a = try Aligner.align(mobile: mobile, to: reference, by: s,
                                      frozen: "2026-12-22")
            counts[s] = a.atomPairCount
            rmsds[s] = a.rmsd
            #expect(a.selector == s,
                    "the alignment recorded \(a.selector) for a \(s) request")
        }
        let ca = counts[.caAtoms] ?? 0
        let bb = counts[.backboneAtoms] ?? 0
        let all = counts[.allAtoms] ?? 0
        #expect(ca < bb && bb < all,
                "the atom counts do not grow with the subset — CA \(ca), backbone \(bb), all \(all); equal counts are what a selector that never reaches the aligner looks like")
        #expect(Set([rmsds[.caAtoms], rmsds[.backboneAtoms], rmsds[.allAtoms]]).count == 3,
                "two of the three subsets gave the same RMSD: \(rmsds)")
    }

    @Test("the echo names the atoms it counted")
    func echoNamesTheBasis() throws {
        let mobile = try fixture("1ubi.cif")
        let reference = try fixture("1ubq.cif")
        let ca = try Aligner.align(mobile: mobile, to: reference, by: .caAtoms,
                                   frozen: "2026-12-22")
        let bb = try Aligner.align(mobile: mobile, to: reference,
                                   by: .backboneAtoms, frozen: "2026-12-22")
        let all = try Aligner.align(mobile: mobile, to: reference, by: .allAtoms,
                                    frozen: "2026-12-22")
        #expect(ca.countedAtoms == "\(ca.atomPairCount) CA atoms",
                "the CA echo reads `\(ca.countedAtoms)`")
        #expect(bb.countedAtoms == "\(bb.atomPairCount) backbone atoms",
                "the backbone echo reads `\(bb.countedAtoms)`")
        // `all atoms` drops the qualifier: "over 327 all atoms" is not English
        // and an unqualified count already means every atom in correspondence,
        // which is the spec's own `over 243 atoms`.
        #expect(all.countedAtoms == "\(all.atomPairCount) atoms",
                "the all-atom echo reads `\(all.countedAtoms)`")
        #expect(ca.countedAtoms != bb.countedAtoms,
                "two subsets echo the same phrase, which is what a caption that cannot say what it measured looks like")
    }
}
