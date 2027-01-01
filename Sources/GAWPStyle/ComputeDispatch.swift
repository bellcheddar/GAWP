import Foundation
import GAWPData
import GAWPGrammar

/// **WHAT A `compute` STATEMENT MEANS, decided once.**
///
/// This lived inside `gawp-cli`, an executable no other target can import,
/// so the CLI could compute SASA, secondary structure and Ramachandran
/// statistics and **the app could not compute anything at all**. `compute`
/// was not even in the app's `runnableVerbs`, so the app at least said so
/// rather than going silent — but the capability was sitting in `GAWPData`,
/// which the app already links, one dispatch away.
///
/// Moved rather than reimplemented, for the reason `LoadDefaults` records
/// beside the same move for `measure`: two implementations of what a
/// statement means drift exactly as two implementations do, and then the
/// figure and the terminal print different numbers for the same line.
///
/// The arithmetic below is the CLI's, unchanged, including the two things it
/// learned the hard way:
///
/// - **`for the protein` PARSES AS A DURATION.** The parser gives `for X`
///   the kind `.forDuration`, the same one `spin for 2 seconds` gets, so
///   reading only `.forTarget` finds nothing and reports "over everything"
///   while the user has named a scope. The NUMBER was right and the scope was
///   silently the whole structure, which is the most quotable kind of wrong.
///   Both kinds are read here.
/// - **`DSSP.assign(s).codes` is the per-residue array**, and the value it
///   is reached through is not itself a collection.
public enum ComputeDispatch {

    /// One computed answer, with the method that produced it.
    ///
    /// The method travels WITH the number because §9's model honesty is
    /// about exactly this: 4873 Å² means nothing without "Shrake–Rupley,
    /// 1.4 Å probe" beside it, and a reader copying the number into a paper
    /// is copying a claim about a method they cannot see.
    public struct Result: Sendable, Equatable {
        /// The headline, e.g. `SASA 4873 Å² over everything`.
        public let summary: String
        /// The method, e.g. `Shrake–Rupley, 1.4 Å probe (water)`.
        public let method: String
        /// The scope the user named, or nil for the whole structure.
        public let scope: String?

        public var line: String {
            method.isEmpty ? summary : "\(summary) · \(method)"
        }
    }

    /// Why a `compute` statement produced nothing, in the user's terms.
    public static func unsupported(_ rendered: String, kind: String) -> String {
        "\(rendered) NOT RUN — v1 computes SASA, volume, secondary structure, "
        + "Ramachandran and hydrogens from a `compute` statement; contacts, "
        + "clashes and hydrogen bonds come from `measure`, which freezes its "
        + "criteria into the script. `\(kind)` is none of those."
    }

    /// Runs one `compute` statement, or returns nil when v1 has no answer.
    public static func evaluate(_ statement: Statement,
                                in s: Structure) -> Result? {
        guard statement.verb == .compute else { return nil }
        var kind = (statement.object?.text ?? "").lowercased()
        // BOTH MODIFIER KINDS. See the note above: `for <noun>` arrives as
        // `.forDuration`, so reading `.forTarget` alone loses the scope.
        var forNoun = statement.modifiers
            .first { $0.kind == .forTarget || $0.kind == .forDuration }?
            .operands.first
        // **AND `of X`, WHICH IS HOW IT IS USUALLY SAID.** `compute SASA of
        // the ligand` has no modifier at all: the scope is inside the
        // object, as `SASA of the ligand`. So the third spelling of one
        // scope did what the note above says the second one used to —
        // printed the whole structure's 15,573 Å² for the ligand, for
        // chain E and for everything, with "over everything" beside it.
        // Found 2026-12-29 by the coverage check asking for a number that
        // changes when the sentence does.
        if forNoun == nil, let of = kind.range(of: " of ") {
            let original = statement.object?.text ?? ""
            forNoun = String(original[of.upperBound...])
            kind = String(kind[..<of.lowerBound])
        }
        let engine = SelectionEngine(structure: s)
        let sel: Selection? = forNoun.flatMap { noun in
            (try? Canon.parse("select \(noun)"))
                .flatMap(\.object)
                .flatMap { try? engine.resolve($0) }
        }
        let scopeText = forNoun ?? "everything"
        // **A SCOPE THAT NAMES NOTHING IS NOT THE WHOLE STRUCTURE.** With
        // `sel` nil every branch below falls back to all atoms and prints
        // the scope's NAME beside that number: `SASA 15573 Å² over the
        // foo`. R2's plausible wrong answer, with a label on it.
        if let forNoun, sel == nil || sel?.count == 0 {
            return Result(
                summary: "\(statement.render()) NOT RUN — `\(forNoun)` "
                    + "selects no atoms in this structure, so there is "
                    + "nothing to compute it over",
                method: "no scope, so no number",
                scope: forNoun)
        }

        switch kind {
        // **THE VOLUME IS WHAT THE MOLECULAR SURFACE ENCLOSES.** Before
        // `the surface area` below, so that `the surface volume` is a
        // volume. `MolecularVolume` says which surface and how it is
        // counted; the van der Waals figure is given beside it because
        // the two are both called "the volume" and differ by a fifth.
        case let k where k.contains("volume"):
            let atoms = sel.map { picked in
                (0..<s.atomCount).filter(picked.contains)
            } ?? Array(0..<s.atomCount)
            guard let v = MolecularVolume.compute(s, atoms: atoms) else {
                return nil
            }
            return Result(
                summary: "volume \(String(format: "%.0f", v.excluded)) Å³ "
                    + "inside the molecular surface of \(scopeText)",
                method: "solvent-excluded, \(String(format: "%.1f", v.probe)) "
                    + "Å probe, counted on a "
                    + "\(String(format: "%.2f", v.spacing)) Å grid; "
                    + "\(String(format: "%.0f", v.vanDerWaals)) Å³ inside "
                    + "the van der Waals spheres",
                scope: forNoun)
        // `the surface area` is SASA too: it is what the phrase means to
        // the people who say it, and the method line says which area.
        case let k where k.contains("sasa") || k.contains("accessib")
            || k.contains("surface area"):
            let area = ShrakeRupley.compute(s)
            let total = sel.map { picked in
                (0..<s.atomCount).filter(picked.contains)
                    .reduce(Float(0)) { $0 + area.perAtom[$1] }
            } ?? area.total
            return Result(
                summary: "SASA \(String(format: "%.0f", total)) Å² over \(scopeText)",
                method: "Shrake–Rupley, 1.4 Å probe (water)",
                scope: forNoun)
        case let k where k.contains("secondary"):
            let codes = DSSP.assign(s).codes
            let h = codes.filter { $0 == .alphaHelix }.count
            let e = codes.filter { $0 == .betaStrand }.count
            return Result(
                summary: "secondary structure over \(scopeText) · \(h) helix, "
                    + "\(e) strand, \(codes.count - h - e) other",
                method: "DSSP, hydrogen-bond energy",
                scope: forNoun)
        case let k where k.contains("hydrogen"):
            // **PLACED, NOT ADDED.** This reports where riding hydrogens
            // would go; it does not edit the structure, because a figure
            // whose coordinates changed without a `load` behind them is one
            // the script cannot regenerate.
            //
            // The two counts are reported APART. A hydrogen on an atom with
            // enough heavy neighbours is determined by geometry; one on a
            // hydroxyl, thiol, methyl or terminal amine is a torsion nobody
            // has measured. A reader doing hydrogen-bond geometry has to
            // know which is which, and a single total hides exactly that.
            let h = HydrogenPlacement.place(s)
            guard !h.hydrogens.isEmpty else {
                return Result(
                    summary: "no hydrogens to place over \(scopeText) — every "
                        + "atom that takes one already has one",
                    method: HydrogenPlacement.basis, scope: forNoun)
            }
            // **AND IT SAYS THEY ARE NOT IN THE FIGURE, 2026-11-28.**
            //
            // The comment above has said "placed, not added" since this was
            // written, and the REPORT did not: it ended at the counts, so a
            // user who typed `add hydrogens` — which canonicalises here —
            // read a sentence about 598 hydrogens and could reasonably
            // believe the structure now had them. Saying so is the whole of
            // R2 in one clause.
            return Result(
                summary: "\(h.hydrogens.count) hydrogens over \(scopeText) · "
                    + "\(h.determined) determined by geometry, "
                    + "\(h.rotatable) rotatable at a default torsion · "
                    + "computed, NOT added to the structure: the figure and "
                    + "an exported file still have the atoms the file came "
                    + "with",
                method: HydrogenPlacement.basis,
                scope: forNoun)
        case let k where k.contains("ramachandran"):
            let r = Ramachandran.summarise(Ramachandran.analyse(s))
            return Result(
                summary: "Ramachandran over \(scopeText) · \(r.favoured) "
                    + "favoured, \(r.allowed) allowed, \(r.outliers) outlier "
                    + "of \(r.total)",
                method: "",
                scope: forNoun)
        default:
            return nil
        }
    }
}
