import Foundation
import simd
import GAWPData
import GAWPGrammar

/// **WHAT A `mutate` STATEMENT DOES, decided once.**
///
/// The fourth extraction of this shape, after `ComputeDispatch`,
/// `MeasureDispatch` and `CountDispatch` — and the only one where the
/// unwired path produced a figure that LIED ABOUT ITSELF.
///
/// `.mutate` appeared three times in `GAWPApp.swift`, `runnableVerbs`
/// included, and not once in `ExecuteScript.swift`. A figure records its own
/// script so `gawp-cli regenerate` can rebuild it, so a script carrying
/// `mutate residue 45 to tryptophan` produced a **wild-type figure whose
/// provenance record claims a mutant**. Measured rather than assumed:
/// wild-type rendered twice came to 433,903 bytes both times, differing only
/// in the known two-byte wobble, against 433,932 for the mutant — exactly
/// +29, the length of `mutate residue 45 to alanine\n`. Repeating with
/// `tryptophan` gave +32 for a 32-byte statement, and arginine→tryptophan
/// would add atoms to any figure that applied it.
///
/// Every guard below was learned in the app and is carried over rather than
/// rewritten, because a reimplementation of a guard is a guard that has not
/// been tested:
///
/// - **An empty selection is a refusal, not a mutation of nothing.**
/// - **Ten models of one residue are one residue**, 2026-11-28. An
///   ensemble's residues are one per model, so `residue 45 of chain A`
///   resolves to ten and a count-based guard refused with "names 10
///   residues" — a true sentence about the wrong thing. Grouped by what a
///   reader calls a residue: chain, author number, insertion code.
/// - **Every model is mutated**, Marc's ruling of 2026-11-28, each rebuilt
///   at its own backbone. See `Mutation.mutateEveryModel`.
public enum MutationDispatch {

    /// **THE VERBS THAT CHANGE THE STRUCTURE**, and so are replayed from
    /// the file. One list: the app held it in three places and this file
    /// in a fourth, and `rename` and `renumber` (2027-01-01) would have
    /// been the second time a verb was added to some of them.
    public static let verbs: Set<Verb> = [
        .mutate, .align, .unalign, .split, .tile, .combine,
        .rename, .renumber,
    ]

    /// What applying a script's mutations did.
    ///
    /// The structure comes back whether or not anything changed, so a caller
    /// never has to decide which variable to keep. `applied` is empty and
    /// `structure` is the input when a script names no mutation.
    public struct Outcome: Sendable {
        /// The structure after every mutation the script asked for.
        public let structure: Structure
        /// One summary per mutation that happened.
        public let applied: [String]
        /// One reason per mutation that did not, each naming its statement.
        public let refusals: [String]
        /// The reports behind `applied`, for a surface that shows the last.
        public let reports: [Mutation.Report]
        /// The parts of the structure the script moved onto other parts,
        /// in script order, each with the fit that moved it.
        public var fits: [Fit] = []
        /// The objects the script has made and not combined again, as
        /// they stand after its last statement. Empty when nothing was
        /// split. See `Objects`.
        public var objects: [Objects.Part] = []
        /// Whether a `tile` moved them.
        public var tiled = false
        /// The grid's directions when tiled: across, and up. A figure
        /// that says nothing of its view is shown square to them.
        public var face: (across: SIMD3<Float>, up: SIMD3<Float>)?
        /// **What was DONE, not inferred from a count.** A substitution of
        /// the same size changes no atom count, so a caller asking "did the
        /// coordinates move" cannot ask arithmetic.
        public var changed: Bool { !applied.isEmpty }
    }

    /// Apply every `mutate` statement in `statements` to `pristine`, in
    /// order, and report what happened.
    ///
    /// Always from the pristine structure, never from an already-mutated
    /// one, so re-running a script is idempotent and undoing a mutation is
    /// dropping its line.
    /// One part of a structure fitted onto another part of it.
    public struct Fit: Sendable {
        public let statement: Statement
        public let alignment: Alignment
        /// How many atoms the statement moved: the mobile selection's.
        public let moved: Int
        /// What a frozen statement carries: the same words an alignment
        /// of two structures freezes, so one reader reads both.
        public var resolution: String {
            let chains = alignment.chainPairs
                .map { "\($0.mobile)→\($0.reference)" }
                .joined(separator: " ")
            // No word here about whether the two are alike. The pairing
            // is a global alignment scored on identity, and a 20-residue
            // peptide against a 350-residue kinase pairs every one of its
            // residues with an identical letter somewhere, so “identity”
            // reads high exactly when it means least. The RMSD is the
            // honest number and it is the one printed.
            return String(format: "RMSD %.2f Å over ", alignment.rmsd)
                + alignment.countedAtoms
                + (chains.isEmpty ? "" : ", chains \(chains)")
                + " · \(moved) atoms moved"
        }
    }

    /// **`align chain I to chain E`: BOTH SIDES ARE IN ONE STRUCTURE.**
    /// Marc, 2026-12-31. An alignment is otherwise of one loaded structure
    /// to another, by the names they were loaded under, and this sentence
    /// was answered “chain I was never loaded”.
    ///
    /// It is this kind when neither side is the name of something loaded
    /// and both sides select atoms in the structure. Nil otherwise, and
    /// the caller's own answer stands.
    public static func within(_ st: Statement, in s: Structure,
                              loaded: [String])
        -> (mobile: Selection, reference: Selection, said: (String, String))? {
        guard st.verb == .align, let object = st.object,
              let target = st.modifiers
                .first(where: { $0.kind == .toTarget })?.operands.first
        else { return nil }
        let names = Set(loaded.map { $0.lowercased() } + [s.id.lowercased()])
        guard !names.contains(object.text.lowercased()),
              !names.contains(target.lowercased()) else { return nil }
        let engine = SelectionEngine(structure: s)
        func atoms(_ text: String) -> Selection? {
            guard let o = (try? Canon.parse("select \(text)"))?.object,
                  let sel = try? engine.resolve(o), sel.count > 0
            else { return nil }
            return sel
        }
        guard let m = atoms(object.text), let r = atoms(target)
        else { return nil }
        return (m, r, (object.text, target))
    }

    /// The statements that change coordinates, with every `unalign X`
    /// applied to the list and not to the atoms: it takes out the latest
    /// earlier alignment of X within the structure, and the replay from
    /// the file then never makes the move. That is what makes it exact —
    /// an inverse applied to moved coordinates is exact only in the
    /// rotation's arithmetic, and a mutation in between would be lost.
    ///
    /// `released` is each `unalign` that found its alignment.
    public static func effective(_ statements: [Statement],
                                 loaded: [String])
        -> (kept: [Statement], released: [String]) {
        let names = Set(loaded.map { $0.lowercased() })
        var kept: [Statement] = []
        var released: [String] = []
        for st in statements {
            switch st.verb {
            case .mutate, .rename, .renumber:
                kept.append(st)
            case .align:
                guard let o = st.object,
                      !names.contains(o.text.lowercased()) else { continue }
                kept.append(st)
            // **OBJECTS.** A split and a tiling are kept; `combine` takes
            // every one of them out, as `unalign` takes out an alignment,
            // and the replay then never makes the move. See `Objects`.
            case .split where Objects.isSplit(st), .tile:
                kept.append(st)
            case .combine:
                kept.removeAll { $0.verb == .split || $0.verb == .tile }
            case .unalign:
                guard let who = st.object?.text.lowercased(),
                      let i = kept.lastIndex(where: {
                          $0.verb == .align
                              && $0.object?.text.lowercased() == who
                      }) else { continue }
                kept.remove(at: i)
                released.append(st.object?.text ?? who)
            default:
                continue
            }
        }
        // **A RENAMING HOLDS FOR THE WHOLE SCRIPT**, so the renamings go
        // first, in the order said. The app replays every one of these
        // statements before it draws and the tool runs a script top to
        // bottom; were a name to change at its line, `mutate residue 5 of
        // chain I` above a `rename chain I` would work in one binary and
        // not the other, and a `colour chain I` above it would paint
        // nothing in either, since the scene is resolved against the
        // structure as the script leaves it. One rule both can keep:
        // the names a script gives are the names all of it uses.
        func renames(_ st: Statement) -> Bool {
            st.verb == .rename || st.verb == .renumber
        }
        kept = kept.filter(renames) + kept.filter { !renames($0) }
        return (kept, released)
    }

    /// The renamings of a script, which are applied before anything
    /// else in it: see `effective`.
    public static func renamings(in statements: [Statement]) -> [Statement] {
        statements.filter { $0.verb == .rename || $0.verb == .renumber }
    }

    /// Whether `st`, an `unalign`, puts back a part of the structure that
    /// a statement in `earlier` moved — asked of a script that does not
    /// hold `st` yet, which is how both callers have it.
    /// What one `split`, `tile` or `combine` did, coming after `earlier`:
    /// the whole list replayed from the file with it and without it.
    public struct Step: Sendable {
        public let structure: Structure
        /// What the statement says it did. Empty when it was refused.
        public let said: [String]
        public let refused: [String]
        public let objects: [Objects.Part]
        /// The grid's directions if the figure is tiled after this step.
        public var face: (across: SIMD3<Float>, up: SIMD3<Float>)? = nil
    }

    public static func step(_ st: Statement, after earlier: [Statement],
                            from pristine: Structure,
                            loaded: [String] = []) -> Step {
        let before = apply(earlier, to: pristine, loaded: loaded)
        let after = apply(earlier + [st], to: pristine, loaded: loaded)
        if st.verb == .combine {
            guard before.objects.count >= 2 else {
                return Step(structure: after.structure, said: [],
                            refused: ["`combine` NOT APPLIED — nothing "
                                + "has been split, so there is one "
                                + "object already."],
                            objects: after.objects, face: after.face)
            }
            return Step(structure: after.structure,
                        said: ["\(before.objects.count) objects are one "
                            + "again" + (before.tiled
                                ? ", back where the file has them" : "")],
                        refused: [], objects: after.objects, face: after.face)
        }
        return Step(structure: after.structure,
                    said: Array(after.applied.dropFirst(
                        before.applied.count)),
                    refused: Array(after.refusals.dropFirst(
                        before.refusals.count)),
                    objects: after.objects, face: after.face)
    }

    public static func releases(_ st: Statement, after earlier: [Statement],
                                loaded: [String]) -> Bool {
        guard st.verb == .unalign else { return false }
        return effective(earlier + [st], loaded: loaded).released.count
            > effective(earlier, loaded: loaded).released.count
    }

    /// Whether a script has anything in it this function would act on:
    /// a mutation, or an alignment within the structure. An alignment of
    /// two loaded structures is not one, and a script with only those
    /// leaves the coordinates the file's.
    public static func concerns(_ statements: [Statement], in s: Structure,
                                loaded: [String]) -> Bool {
        // A split moves nothing, and is here so that the caller runs the
        // replay and hears what it made.
        effective(statements, loaded: loaded).kept.contains {
            $0.verb == .mutate || $0.verb == .tile || $0.verb == .split
                || $0.verb == .rename || $0.verb == .renumber
                || within($0, in: s, loaded: loaded) != nil
        }
    }

    public static func apply(_ statements: [Statement],
                             to pristine: Structure,
                             loaded: [String] = []) -> Outcome {
        var current = pristine
        var applied: [String] = []
        var refusals: [String] = []
        var reports: [Mutation.Report] = []
        var fits: [Fit] = []
        // The split in force: re-read at each `tile`, not held as atoms,
        // because a mutation between the two changes the atom list.
        var split: Statement?
        var tiled = false
        var face: (across: SIMD3<Float>, up: SIMD3<Float>)?
        func parts(of st: Statement, in s: Structure) -> [Objects.Part] {
            guard let o = st.object,
                  let sel = try? SelectionEngine(structure: s).resolve(o)
            else { return [] }
            return Objects.byChain(sel, in: s)
        }

        for st in effective(statements, loaded: loaded).kept {
            // One structure's chains. Several loaded structures are each
            // placed by an alignment, at draw time; laying THOSE out is
            // not built, and is said here, for both binaries, rather
            // than half done in one.
            if st.verb == .split || st.verb == .tile, loaded.count > 1 {
                refusals.append("`\(st.render())` NOT APPLIED — "
                    + "\(loaded.count) structures are loaded, and objects "
                    + "are the chains of one. Each loaded structure is "
                    + "placed by `align`.")
                continue
            }
            if st.verb == .split {
                let made = parts(of: st, in: current)
                guard made.count >= 2 else {
                    refusals.append("`\(st.render())` NOT APPLIED — "
                        + (made.isEmpty
                           ? "`\(st.object?.text ?? "")` is not in this "
                             + "structure."
                           : "`\(st.object?.text ?? "")` is one chain, "
                             + "\(made[0].phrase), and one chain is "
                             + "already one object."))
                    continue
                }
                split = st
                applied.append(Objects.said(made)
                    + " — each addressed as the chain it is")
                continue
            }
            if st.verb == .tile {
                guard let by = split else {
                    refusals.append("`tile` NOT APPLIED — there is one "
                        + "object, and nothing to lay out beside it. "
                        + "`split atoms by chain` makes an object of "
                        + "each chain.")
                    continue
                }
                let now = parts(of: by, in: current)
                guard !tiled, let grid = Objects.grid(now, in: current)
                else {
                    if tiled {
                        refusals.append("`tile` NOT APPLIED — the objects "
                            + "are already tiled. `combine` puts them "
                            + "back where the file has them.")
                    }
                    continue
                }
                for (part, shift) in zip(now, grid.shifts) {
                    current = current.moving(part.atoms, by: Transform(
                        rotation: Transform.identity.rotation,
                        translation: shift))
                }
                tiled = true
                face = (grid.across, grid.up)
                applied.append("\(now.count) objects on a grid of "
                    + "\(grid.columns) by \(grid.rows), "
                    + String(format: "%.1f Å", grid.pitch)
                    + " centre to centre, across their broadest face")
                continue
            }
            if st.verb == .align {
                guard let w = within(st, in: current, loaded: loaded)
                else { continue }
                // Asked of the residues: a selection that shares atoms
                // with the other has nothing to be fitted onto.
                let m = Set(w.mobile.atomIndices)
                let shared = w.reference.atomIndices.filter(m.contains).count
                guard shared == 0 else {
                    refusals.append("`\(st.render())` NOT APPLIED — "
                        + "`\(w.said.0)` and `\(w.said.1)` share \(shared) "
                        + "atoms, and a thing is not fitted onto itself.")
                    continue
                }
                guard let subset = AtomSelector.forAlignment(st) else {
                    refusals.append("`\(st.render())` NOT APPLIED — "
                        + (AtomSelector.refusal(for: st) ?? "its `by` "
                           + "clause names no atoms to fit over."))
                    continue
                }
                func residues(_ sel: Selection) -> Set<Int> {
                    Set(sel.atomIndices.map {
                        Int(current.atoms.residueIndex[$0])
                    })
                }
                do {
                    let a = try Aligner.align(
                        mobile: current, named: w.said.0,
                        to: current, named: w.said.1,
                        by: subset.selector,
                        mobileResidues: residues(w.mobile),
                        referenceResidues: residues(w.reference))
                    current = current.moving(w.mobile, by: a.transform)
                    let fit = Fit(statement: st, alignment: a,
                                  moved: w.mobile.count)
                    fits.append(fit)
                    applied.append("\(w.said.0) onto \(w.said.1): "
                                   + fit.resolution)
                } catch {
                    refusals.append("`\(st.render())` NOT APPLIED — \(error)")
                }
                continue
            }
            guard let object = st.object,
                  let target = st.modifiers
                    .first(where: { $0.kind == .toTarget })?.operands.first
            else { continue }
            guard let sel = try? SelectionEngine(structure: current)
                    .resolve(object), sel.count > 0 else {
                // A chain a line further up has renamed is the likeliest
                // way to get here from these two verbs.
                var why = "`\(object.text)` is not in this structure."
                if let word = object.text.split(separator: " ").last,
                   let now = current.renamed(fileChain: String(word)) {
                    why = "chain \(word) is chain \(now) by this point in "
                        + "the script."
                }
                refusals.append("`\(st.render())` NOT APPLIED — " + why)
                continue
            }
            // **A NAME, OR A NUMBERING.** Neither moves an atom; both
            // are here because what they change is what every later
            // statement reads. See `Renaming`.
            if st.verb == .rename || st.verb == .renumber {
                var touched = Set<Int>()
                for a in sel.atomIndices {
                    touched.insert(Int(current.atoms.residueIndex[a]))
                }
                do {
                    if st.verb == .rename {
                        let names = Set(touched.map {
                            current.chains[current.residues[$0].chainIndex]
                                .authAsymID
                        })
                        guard names.count == 1, let name = names.first else {
                            refusals.append("`\(st.render())` NOT APPLIED — "
                                + "`\(object.text)` is in \(names.count) "
                                + "chains (\(names.sorted().joined(separator: ", "))), "
                                + "and a renaming is of one. Write one "
                                + "line each.")
                            continue
                        }
                        // The whole of it: a name belongs to a chain.
                        let whole = current.residues.indices.filter {
                            current.chains[current.residues[$0].chainIndex]
                                .authAsymID == name
                                && !current.residues[$0].atoms.isEmpty
                        }
                        guard touched.count == whole.count else {
                            refusals.append("`\(st.render())` NOT APPLIED — "
                                + "`\(object.text)` is \(touched.count) of "
                                + "the \(whole.count) residues of chain "
                                + "\(name), and a name belongs to the whole "
                                + "chain: `rename chain \(name) to chain "
                                + "\(target)`.")
                            continue
                        }
                        let (out, said) = try Renaming.chain(
                            name, to: target, in: current)
                        current = out
                        applied.append(said)
                    } else {
                        guard let start = Int(target) else { continue }
                        let (out, said) = try Renaming.residues(
                            touched, from: start, in: current)
                        current = out
                        applied.append(said)
                    }
                } catch {
                    refusals.append("`\(st.render())` NOT APPLIED — \(error).")
                }
                continue
            }
            var residues = Set<Int>()
            for a in sel.atomIndices {
                residues.insert(Int(current.atoms.residueIndex[a]))
            }
            // Grouped by what a reader calls a residue, so ten models of
            // residue 45 are one group and residues 45 AND 46 are two.
            let named = Set(residues.map { i -> String in
                let res = current.residues[i]
                let chain = current.chains[res.chainIndex].authAsymID
                return "\(chain)/\(res.authSeqID ?? -1)\(res.insCode ?? "")"
            })
            guard named.count == 1, let r = residues.sorted().first else {
                refusals.append("`\(st.render())` NOT APPLIED — "
                                + "`\(object.text)` names \(named.count) "
                                + "residues, and a mutation is one residue. "
                                + "Write one line each.")
                continue
            }
            do {
                let (out, made) = try Mutation.mutateEveryModel(
                    current, residue: r, to: target)
                current = out
                reports.append(contentsOf: made)
                guard let report = made.first else { continue }
                if made.count > 1 {
                    let rotated = made.filter(\.rotated).count
                    let clashing = made.filter { !$0.clashes.isEmpty }.count
                    var said = "\(report.from)\(report.residue) → "
                        + "\(report.to) in each of \(made.count) models"
                    if rotated > 0 {
                        said += " · \(rotated) rotated off the commonest "
                            + "rotamer to avoid a clash"
                    }
                    said += clashing == 0
                        ? " · no clashes in any model"
                        : " · clashes remain in \(clashing) of \(made.count)"
                    applied.append(said)
                } else {
                    applied.append(report.summary)
                }
            } catch let e as Mutation.Refusal {
                refusals.append("`\(st.render())` NOT APPLIED — \(e.reason)")
            } catch {
                refusals.append("`\(st.render())` NOT APPLIED — \(error)")
            }
        }
        var outcome = Outcome(structure: current, applied: applied,
                              refusals: refusals, reports: reports,
                              fits: fits)
        if let split { outcome.objects = parts(of: split, in: current) }
        outcome.tiled = tiled
        outcome.face = face
        return outcome
    }
}
