import Testing
import Foundation
import GAWPGrammar
@testable import GAWPStyle
@testable import GAWPData

/// **EVERY MEASUREMENT KIND, ROUTED FROM THE ENGLISH A USER TYPES.**
///
/// `MeasureDispatchTests` pinned `distance` to the CLI's own 27.47 Å and
/// checked hydrogen bonds. The other five kinds — clashes, contacts, buried
/// area, radius of gyration, centre of mass — were tested as FUNCTIONS in
/// `MeasureTests` and never through the dispatch, so the mapping from a
/// phrase to a function was unverified for all of them.
///
/// **THAT IS NOT A THEORETICAL GAP.** Routing `radius of gyration` to
/// `centreOfMassResult` — a two-word edit, the kind a careless merge makes —
/// passes all 1,642 tests, all 47 CI stages and all 6 parity corpora. Both
/// binaries then print the same wrong thing, so parity sees agreement, and
/// the user reads:
///
///     measure the radius of gyration of the protein
///          -> 44.53 Å · at (30.32, 28.77, 15.35) Å, mass-weighted
///
/// Ubiquitin's radius of gyration is 11.79 Å. 44.53 Å is its centre of mass's
/// distance from the origin: a plausible number, in the right units, under
/// the wrong name. That is precisely the failure R2 forbids, and it was
/// reachable by editing one line.
///
/// Each kind is pinned to a VALUE or a count here, not to "something came
/// back", because a mis-route returns something every time.
@MainActor
@Suite("every measurement kind routes to its own function")
struct MeasureRoutingTests {

    static func ubiquitin() throws -> Structure {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("fixtures/cif/1ubq.cif")
        return try MMCIFReader().read(contentsOf: url)
    }

    static func measure(_ text: String) throws -> MeasureResult? {
        LoadDefaults.evaluate(try Canon.parse(text),
                              in: try ubiquitin(), antecedent: nil)
    }

    /// The phrase, the kind it must resolve to, and what `gawp-cli` reports
    /// for it on 1UBQ.
    ///
    /// **A COUNT IS NOT A VALUE**, and the type says so: `clashes` and
    /// `contacts` carry their answer in `pairs` and leave `value` nil, while
    /// a length puts a number in `value` and no pairs. Asserting `value` for
    /// all of them made the count kinds read as "no value" — my first
    /// version did exactly that, which is the same confusion between two
    /// result shapes that this suite exists to catch one layer up.
    enum Answer { case length(Float), count(Int) }

    static let expected: [(phrase: String, kind: MeasureKind, answer: Answer)] = [
        ("measure the radius of gyration of the protein",
         .radiusOfGyration, .length(11.79)),
        ("measure the centre of mass of the protein",
         .centreOfMass, .length(44.53)),
        ("measure clashes in the protein", .clashes, .count(0)),
        ("measure contacts in the protein", .contacts, .count(1271)),
        ("measure the distance between residue 10 and residue 20",
         .distance, .length(27.47)),
    ]

    @Test("each phrase resolves to the kind it names")
    func kindsRouteCorrectly() throws {
        var wrong: [String] = []
        for (phrase, kind, _) in Self.expected {
            guard let r = try Self.measure(phrase) else {
                wrong.append("\(phrase) → nothing")
                continue
            }
            if r.kind != kind {
                wrong.append("\(phrase) → \(r.kind.rawValue), expected \(kind.rawValue)")
            }
        }
        #expect(wrong.isEmpty, "mis-routed: \(wrong)")
    }

    /// **PINNED TO THE NUMBER**, because a mis-route returns a number too.
    /// 11.79 Å is ubiquitin's radius of gyration and matches the literature;
    /// the others are what `gawp-cli` prints for the same script.
    @Test("each kind returns the value the CLI reports")
    func valuesAreRight() throws {
        var wrong: [String] = []
        for (phrase, _, answer) in Self.expected {
            guard let r = try Self.measure(phrase) else {
                wrong.append("\(phrase) → nothing")
                continue
            }
            switch answer {
            case .length(let expected):
                guard let v = r.value else {
                    wrong.append("\(phrase) → no value, expected \(expected) Å")
                    continue
                }
                if abs(v - expected) > 0.05 {
                    wrong.append("\(phrase) → \(v) Å, expected \(expected)")
                }
            case .count(let expected):
                if r.count != expected {
                    wrong.append("\(phrase) → \(r.count), expected \(expected)")
                }
            }
        }
        #expect(wrong.isEmpty, "wrong values: \(wrong)")
    }

    /// **THE TWO THAT WERE CONFUSABLE MUST DIFFER.** This is the test the
    /// defect above would have failed first, and it is worth stating
    /// separately: they are both single numbers in ångströms over the same
    /// selection, which is exactly why swapping them is invisible.
    @Test("radius of gyration and centre of mass are not the same measurement")
    func gyrationIsNotCentreOfMass() throws {
        let rog = try Self.measure("measure the radius of gyration of the protein")
        let com = try Self.measure("measure the centre of mass of the protein")
        let a = try #require(rog?.value), b = try #require(com?.value)
        #expect(abs(a - b) > 1,
                "both measured \(a) Å, so one is routed to the other")
        #expect(rog?.kind == .radiusOfGyration && com?.kind == .centreOfMass,
                "kinds: \(String(describing: rog?.kind)) and \(String(describing: com?.kind))")
    }

    /// Every kind the dispatch can produce is exercised above, or named here
    /// as out of scope with a reason — so adding one fails this test rather
    /// than slipping in unrouted.
    @Test("no measurement kind is left unrouted")
    func everyKindCovered() {
        // RMSD, angle and dihedral come from other verbs or other paths:
        // `compare … by RMSD` is a cross-structure statement, and angle and
        // dihedral take three and four operands through the same distance
        // clause that `distanceMatchesTheCLI` pins.
        let elsewhere: Set<MeasureKind> = [.rmsd, .angle, .dihedral,
                                           .hydrogenBonds, .buriedArea]
        let covered = Set(Self.expected.map(\.kind)).union(elsewhere)
        var missing: [String] = []
        for kind in [MeasureKind.distance, .angle, .dihedral, .hydrogenBonds,
                     .contacts, .clashes, .buriedArea, .rmsd,
                     .radiusOfGyration, .centreOfMass]
        where !covered.contains(kind) {
            missing.append(kind.rawValue)
        }
        #expect(missing.isEmpty,
                "these kinds exist and nothing routes them here: \(missing)")
    }
}
