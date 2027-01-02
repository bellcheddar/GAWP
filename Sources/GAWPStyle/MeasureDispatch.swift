import Foundation
import GAWPData
import GAWPGrammar

/// WHAT A `measure` STATEMENT MEANS, decided once.
///
/// This lived inside `gawp-cli`, an executable no other target can import —
/// so the CLI could measure and **the app could not measure at all**. The
/// Sheet workspace is a spreadsheet of measurements (`INTERFACE.md` §8) and
/// could not be built while the only code that turns a statement into a
/// number sat somewhere the app cannot see.
///
/// Moved rather than reimplemented, for the reason the app's own engine
/// records at the one place it drifted before: *"This was a second
/// implementation of `SceneRenderer.build`, and the two drifted exactly as
/// two implementations do."* A second measurement path would disagree about
/// what `measure the distance between X and Y` means, and the figure and the
/// table would then print different numbers for the same script line.
///
/// It is also the rule `AppSurfaceTests` already states: the app decides
/// nothing the models already decide. Resolving a measurement is arithmetic
/// over a structure, not a thing a view should know how to do.
public enum LoadDefaults {
    /// Distinct author chains carrying a polymer.
    ///
    /// Author chains, not asym units: a glycoprotein has one asym unit per
    /// sugar, and §5's "multiple chains" means the chains a reader can see.
    public static func polymerChainCount(_ s: Structure) -> Int {
        var ids = Set<String>()
        for r in s.residues where r.isObserved {
            guard let e = s.entities[r.entityID], e.type == .polymer else {
                continue
            }
            let c = r.chainIndex
            guard c >= 0, c < s.chains.count else { continue }
            ids.insert(s.chains[c].authAsymID)
        }
        return max(ids.count, 1)
    }

    /// **WHETHER THE FILE HAS ANYTHING `the small molecules` WOULD SELECT.**
    ///
    /// Marc, 2026-11-29: the small molecules, ligands, co-factors and
    /// crystallisation components load as sticks. The default line is only
    /// emitted when there is something for it to be about — 1UBQ is 660
    /// atoms of ubiquitin and ordered water and nothing else, and a default
    /// `show the small molecules as sticks` there would be a script line
    /// that resolves to NOTHING, which GRAMMAR.md stopped counting as a
    /// success on 2026-11-26.
    ///
    /// **IT ASKS THE SELECTION ENGINE, rather than holding a second opinion.**
    ///
    /// The first version was the same rule written again — non-polymer by
    /// entity type, not water — and it was WRONG on `synth-pred.cif`: it said
    /// yes where the phrase selects nothing, because the engine also requires
    /// the atom to be a HETATM record and a synthetic file sets no such flag.
    /// Two definitions of one set, disagreeing on the first fixture that
    /// could tell them apart, in a predicate whose entire job is to predict
    /// what the other one will do.
    ///
    /// So it resolves the real phrase against the real engine. It costs one
    /// parse per load and it cannot drift.
    public static func hasSmallMolecules(_ s: Structure) -> Bool {
        guard let st = try? Canon.parse("select the small molecules"),
              let object = st.object,
              let hit = try? SelectionEngine(structure: s).resolve(object)
        else { return false }
        return hit.count > 0
    }

    /// **WHETHER THE FILE CARRIES ORDERED WATER.**
    ///
    /// Marc, 2026-12-23: *"the built in DNA example has elements
    /// overlapping the bases"*. 1BNA ships with 80 waters and the splash
    /// writes `load 1bna` alone, so they came up as element-coloured
    /// spheres scattered across the base pairs.
    ///
    /// **THE EVIDENCE THAT HIDING THEM IS THE RIGHT DEFAULT IS IN THIS
    /// REPOSITORY.** `fixtures/demo.gawp` and the store's own
    /// `07-duplex.gawp` both open `load 1bna` / `hide water`, and so does
    /// every figure script written here by hand. A default that every
    /// example immediately overrides is the wrong default.
    public static func hasWater(_ s: Structure) -> Bool {
        guard let st = try? Canon.parse("select the water"),
              let object = st.object,
              let hit = try? SelectionEngine(structure: s).resolve(object)
        else { return false }
        return hit.count > 0
    }

    /// **A LONE ION DRAWN AS STICKS IS DRAWN AS NOTHING.**
    ///
    /// `show the small molecules as sticks` is the opening default and it
    /// claims the ions along with the ligands. Sticks are BONDS, and a
    /// monatomic ion has none — so KcsA's three potassiums, the whole
    /// point of that structure, rendered as empty space. The label was
    /// placed correctly on an atom nobody could see, which is what Marc
    /// reported on 2026-12-14: *"the metal label on K 403 on the built in
    /// example for 1BL8 is displaced and not on the metal"*. It was on
    /// the metal. There was no metal.
    ///
    /// So the metals get their own default, emitted AFTER the sticks line
    /// so it wins, and suppressed by `notOverwriting` the moment an
    /// author says anything about `the metals` themselves.
    /// **WHETHER THE FILE CARRIES A BASE-PAIRED DUPLEX.**
    ///
    /// Marc, 2026-12-23: *"let's add the base-pairing hydrogen bond
    /// interactions by default to DNA structures ... do this when loading
    /// all DNA-containing structures"*.
    ///
    /// The duplex is the one case where the interesting interaction is
    /// between two halves of the POLYMER rather than between a polymer and
    /// a ligand, which is why 1BNA's panel read "no ligand" and drew
    /// nothing: every interaction GAWP computes is keyed on a ligand, and a
    /// bare duplex has none. The base pairs ARE the structure.
    ///
    /// Six nucleotides, not one: a single modified base in a protein
    /// structure, or a lone nucleotide ligand such as the ATP in 1ATP, is
    /// not a duplex and gets no hydrogen-bond line. (The ATP in question
    /// is a small molecule rather than a polymer residue, so it is not
    /// selected here at all — but the floor is what makes that independent
    /// of how any one file declares its entities.)
    public static func hasBasePairs(_ s: Structure) -> Bool {
        guard let st = try? Canon.parse("select the nucleic acid"),
              let object = st.object,
              let hit = try? SelectionEngine(structure: s).resolve(object)
        else { return false }
        // Atoms, not residues: a DNA nucleotide is around 20 atoms, so six
        // of them is comfortably over a hundred.
        return hit.count >= 100
    }

    public static func hasMetals(_ s: Structure) -> Bool {
        guard let st = try? Canon.parse("select the metals"),
              let object = st.object,
              let hit = try? SelectionEngine(structure: s).resolve(object)
        else { return false }
        return hit.count > 0
    }

    /// Runs a `measure` statement against a structure.
    ///
    /// The kind comes from the statement's object — "hydrogen bonds",
    /// "clashes" — and the two subjects from its `between … and …` modifier,
    /// so the script says what is measured and nothing is passed in beside
    /// it.
    /// **`measure contacts within 4 Å of ATP` — THE SCOPE, AS A SENTENCE.**
    ///
    /// Read here rather than inside the dispatch so the note it produces can
    /// be put into the frozen criteria afterwards, which is the half that
    /// matters: the scope changes the count, and a count whose criteria do
    /// not mention it is exactly what §3 decision ② forbids.
    ///
    /// The reading is the literal one: contacts between the named thing and
    /// the atoms within that distance of it. The contact test itself is
    /// unchanged — `within 4 Å` is the NEIGHBOURHOOD, not a van der Waals
    /// tolerance, because that is what the English says and because
    /// redefining the vdW criterion from a distance would give two different
    /// meanings to one number.
    static func scope(of statement: Statement) -> (operands: [String],
                                                   note: String)? {
        guard let m = statement.modifiers
                .first(where: { $0.kind == .withinOf }),
              m.operands.count == 2 else { return nil }
        let (distance, subject) = (m.operands[0], m.operands[1])
        return ([subject, "atoms within \(distance) of \(subject)"],
                "between \(subject) and atoms within \(distance) of it")
    }

    /// **WHAT AN INTERACTION MEASUREMENT IMPLIES: THE RESIDUES.**
    ///
    /// Marc, 2026-12-13: *"interactions should show residues that bond by
    /// default."* Before this, `measure the interactions between the
    /// protein and the ligand` drew thirty-eight dashed lines with their
    /// distances onto a cartoon — lines running from the ligand to a
    /// ribbon, with nothing at the far end to read. PyMOL and PLIP's own
    /// figures both show the partner sidechain, because an interaction
    /// without the residue it is to is a measurement of nothing nameable.
    ///
    /// **A LINE, not renderer state**, the same argument as the ligand
    /// sticks default beside it: it appears in the script, in the margin,
    /// and in the provenance; it replays; and `notOverwriting` means
    /// "unless instructed otherwise" costs nothing to honour.
    ///
    /// The partner is the SECOND operand's neighbourhood, not the first:
    /// `between the protein and the ligand` wants the protein's residues
    /// round the ligand, and `sidechains touching X` is the selection the
    /// Pocket button already submits for exactly this.
    public static func impliedLines(for statement: Statement,
                                    notOverwriting written: [Statement] = [])
        -> [String] {
        guard statement.verb == .measure,
              let subject = statement.object?.text,
              plipKind(subject) != nil
                || subject.contains("interaction")
                // **AND HYDROGEN BONDS**, which is the one Marc named by
                // hand in the menus note — *"'Hydrogen bonds to the
                // ligand' is under 'measure'"* — and which reaches a
                // different branch of the dispatch below than the PLIP
                // kinds do. A default that fired for `salt bridges` and
                // not for `hydrogen bonds` would be arbitrary to anyone
                // using it.
                || subject.contains("hydrogen bond")
        else { return [] }
        var operands = statement.modifiers.flatMap(\.operands)
        if operands.isEmpty, let scoped = scope(of: statement) {
            operands = scoped.operands
        }
        guard operands.count > 1 else { return [] }
        // **`hydrogen bonds to the ligand` IS `between the ligand and atoms
        // not in the ligand`**, and "the residues it is to" are then the
        // ones touching THE LIGAND. Taking the second operand literally
        // wrote `show sidechains touching atoms not in the ligand as
        // sticks`, which the engine refuses — a filter's target cannot
        // carry a clause — so the measurement printed its 29 bonds and the
        // default beside it printed an error. When the far side is only
        // "everything else", the near side is the thing being looked at.
        //
        // **AND WHEN BOTH SIDES ARE "EVERYTHING BUT", THERE IS NO NEAR
        // SIDE**, 2027-01-01. `measure hydrogen bonds between atoms not
        // in water and atoms not in water` is the whole structure against
        // itself: the line above took the first operand, wrote the
        // refused sentence again, and the measurement's 366 bonds came
        // with an error beside them. The one-operand form, `in atoms`,
        // has never implied a line, and this is that form with the water
        // left out.
        func everythingBut(_ operand: String) -> Bool {
            operand.lowercased().hasPrefix("atoms not in ")
        }
        if everythingBut(operands[0]), everythingBut(operands[1]) { return [] }
        let partner = everythingBut(operands[1]) ? operands[0] : operands[1]
        let line = "show sidechains touching \(partner) as sticks"
        // **UNLESS INSTRUCTED OTHERWISE.** Any `show` the author wrote
        // about this partner is theirs, and a default that argues with a
        // written line is not a default.
        let alreadySaid = written.contains {
            $0.verb == .show && ($0.object?.text.contains(partner) ?? false)
        }
        return alreadySaid ? [] : [line]
    }

    @MainActor
    public static func evaluate(_ statement: Statement, in s: Structure,
                                antecedent: String? = nil) -> MeasureResult? {
        guard let r = measure(statement, in: s, antecedent: antecedent) else {
            return nil
        }
        guard let note = scope(of: statement)?.note else { return r }
        return r.scoped(note)
    }

    /// The distance a `measure contacts … within N Å` names, taken off
    /// the operand it was written after. Nil when there is none, or when
    /// the statement is not about contacts: `measure the distance between
    /// the ligand and residues within 4 Å of it` has a `within` that IS
    /// part of a name.
    static func pairCutoff(subject: String,
                           operands: inout [String]) -> Float? {
        guard subject.lowercased().contains("contact"),
              let last = operands.last,
              let r = last.range(
                  of: #" within ([0-9]+(\.[0-9]+)?) ?(Å|angstroms?)$"#,
                  options: .regularExpression)
        else { return nil }
        let number = last[r].dropFirst(" within ".count)
            .prefix { $0.isNumber || $0 == "." }
        guard let value = Float(number), value > 0 else { return nil }
        operands[operands.count - 1] = String(last[..<r.lowerBound])
        return value
    }

    @MainActor
    static func measure(_ statement: Statement,
                         in s: Structure,
                         /// What a pronoun in an operand refers to.
                         ///
                         /// §12.1 measures `between ATP and those
                         /// sidechains`, where "those sidechains" is the
                         /// selection shown on the line above. Without it the
                         /// operand went to the engine as a pronoun, failed,
                         /// and the measurement silently did not happen —
                         /// the §3 frozen record missing from a figure whose
                         /// script claims it.
                         antecedent: String? = nil) -> MeasureResult? {
        let engine = SelectionEngine(structure: s)
        // `between X and Y` NAMES TWO; `in X` NAMES ONE.
        //
        // This read only `.betweenAnd`, so `measure clashes in the protein`
        // arrived with NO operands at all and the measurement silently did
        // not happen. The `in X` form is a `.forTarget` modifier, and it is
        // the natural way to ask for clashes within one thing — which is
        // exactly what `gawp-cli measure 1ubq.cif clashes "the protein"` has
        // always computed: 602 vs 602 atoms, 0 clashes.
        var operands = statement.modifiers
            .first { $0.kind == .betweenAnd }?.operands ?? []
        if operands.isEmpty,
           let target = statement.modifiers
               .first(where: { $0.kind == .forTarget })?.operands.first {
            operands = [target]
        }
        // `within 4 Å of X` names one thing and its neighbourhood, which is
        // two selections. See `scope(of:)` for why the distance scopes the
        // partner rather than the contact test.
        if operands.isEmpty, let scoped = Self.scope(of: statement) {
            operands = scoped.operands
        }
        func resolve(_ text: String) -> Selection? {
            // A pronoun, or a pronoun with its noun: `them`, `those
            // sidechains`. Matched on the FIRST word so `those sidechains`
            // resolves to what was just shown rather than to every sidechain
            // in the structure — which would be a plausible wrong answer,
            // and a much larger one.
            var phrase = text
            let first = text.split(separator: " ").first.map(String.init) ?? ""
            if SceneState.pronouns.contains(first.lowercased()),
               let antecedent {
                phrase = antecedent
            }
            // `the selection` is what is selected, said without a pronoun.
            if ["the selection", "the selected atoms"]
                .contains(text.lowercased()), let antecedent {
                phrase = antecedent
            }
            guard let parsed = try? Canon.parse("show \(phrase)"),
                  let object = parsed.object else { return nil }
            return try? engine.resolve(object)
        }
        let subject = statement.object?.text ?? ""
        // **NAMING NOTHING, WITH ATOMS SELECTED, MEANS THOSE ATOMS**
        // (2027-01-02), for the three measurements that are OF a few
        // atoms. `measure the angle` after three atoms are selected is
        // how the other viewers are used: pick, then ask. With nothing
        // selected the refusal below still says what to name.
        if operands.isEmpty, antecedent != nil,
           ["angle", "dihedral", "torsion", "distance"]
               .contains(where: { subject.contains($0) }) {
            operands = ["it"]
        }
        // **`… within 3.2 Å` IS THE CUTOFF, not part of the second name.**
        // It rode on the last operand — “the protein within 3.2 Å” — which
        // names nothing, so the statement was answered *"GAWP could not
        // resolve two selections"* about two selections it could resolve.
        let cutoff = Self.pairCutoff(subject: subject, operands: &operands)
        let a = operands.count > 0 ? resolve(operands[0]) : nil
        // **AND NAMING NOTHING MEANS THE WHOLE STRUCTURE — Marc,
        // 2026-12-19:** *"Unless an object is specified shouldn't it default
        // to everything? ... a default is better than a refusal, with a note
        // telling the user that a specific object was not named."*
        //
        // `measure the radius of gyration` was refused — and refused with
        // the catch-all below, which told the author GAWP *"could not
        // resolve two selections"* and advised `between X and Y`, for a
        // quantity that takes ONE selection and whose advice then named
        // clashes, contacts and hydrogen bonds. Three wrong things about a
        // sentence that needed no operand at all: `measure the radius of
        // gyration of the protein` had always answered 11.79 Å for 1UBQ.
        //
        // Only the kinds that stand alone. `measure the distance` still
        // refuses, because a distance from everything to everything is not
        // a smaller version of the right answer — it is nothing.
        let defaulted = a == nil && Canon.wholeStructureMeasure(subject)
        let aOrAll: Selection? = defaulted ? resolve("atoms") : a
        /// The note rides on `criteria`, which is where the figure, the
        /// frozen record and the CLI all already read the measurement's own
        /// terms from — so it cannot reach a reader who sees the number
        /// without also seeing what it was measured over.
        func noting(_ r: MeasureResult) -> MeasureResult {
            guard defaulted else { return r }
            return r.adding(criteria: "no object was named, so this is "
                                      + "every atom loaded")
        }
        // ONE SELECTION MEANS WITHIN IT.
        //
        // `measure clashes in the protein` gives a single operand, `b` was
        // nil, and the whole statement returned nil — SILENTLY, because the
        // caller is an `if let`. The subcommand had measured it all along:
        // `gawp-cli measure 1ubq.cif clashes "the protein"` reports
        // "602 vs 602 atoms → 0 clashes", which is right for a 1.8 Å
        // structure.
        //
        // Only for the self-comparable kinds. A DISTANCE from a selection to
        // itself is zero and a BURIED AREA between a thing and itself is
        // meaningless, so those still need two and still refuse.
        let selfComparable = ["clash", "contact", "hydrogen"]
            .contains { subject.contains($0) }
        let b = operands.count > 1 ? resolve(operands[1])
            : (selfComparable ? a : nil)

        switch subject {
        // **THE PLIP KINDS FIRST, because the generic cases below match
        // by substring and would swallow them.**
        //
        // Marc, 2026-12-12: *"displays all PLIP interactions with the
        // ligand."* Before this, `measure hydrophobic contacts between the
        // protein and the ligand` reached `k.contains("contact")`, dropped
        // the word "hydrophobic", and answered **86 contacts · van der
        // Waals contact within 0.5 Å** — the ALL-contacts number, under
        // the name of the kind that was asked for. PLIP's hydrophobic
        // count for that structure is 9. A silently widened measurement
        // reported with its criteria attached is the most convincing wrong
        // answer this file can produce, and the criteria line made it look
        // checked.
        //
        // `measure salt bridges between the protein and the ligand` fell
        // to `default` and was refused with *"GAWP could not resolve two
        // selections"* — for a sentence that names both. The message
        // blamed the phrasing for a feature that was simply absent, which
        // is R2's plausible wrong answer in an error path.
        // **THREE POINTS AND FOUR.** See `Measure.angle`. `dihedral` is
        // tested first because `the dihedral angle` contains both words.
        case let k where k.contains("dihedral") || k.contains("torsion"):
            if operands.count == 4 {
                let four = operands.compactMap(resolve)
                guard four.count == 4 else { return nil }
                return Measure.dihedral(s, four[0], four[1], four[2], four[3])
            }
            guard operands.count == 1, let sel = resolve(operands[0]),
                  sel.count > 0 else { return nil }
            let residues = Set(sel.atomIndices.map {
                Int(s.atoms.residueIndex[$0])
            })
            // **FOUR ATOMS THAT ARE NOT A WHOLE RESIDUE ARE A DIHEDRAL.**
            // A glycine is four atoms and is a residue: it keeps its φ, ψ
            // and ω. Four picked atoms are read along their bonds.
            let wholeResidue = residues.count == 1
                && sel.count == s.atoms.residueIndex
                    .filter { Int($0) == residues.first! }.count
            if sel.count == 4, !wholeResidue {
                guard let chain = Measure.bondedChain(s, sel.atomIndices)
                else { return nil }
                let n = s.atoms.count
                func one(_ i: Int) -> Selection {
                    Selection(universe: n, atoms: [i])
                }
                return Measure.dihedral(s, one(chain[0]), one(chain[1]),
                                        one(chain[2]), one(chain[3]))
                    .adding(criteria: "the four atoms selected, read along "
                        + "their bonds")
            }
            guard residues.count == 1, let r = residues.first else { return nil }
            return Measure.backboneTorsions(s, residue: r)
        case let k where k.contains("angle"):
            // **THREE SELECTED ATOMS, AT THE ONE BONDED TO THE OTHER TWO.**
            // See `Measure.bondedMiddle`.
            if operands.count == 1 {
                guard let sel = resolve(operands[0]), sel.count == 3,
                      let mid = Measure.bondedMiddle(s, sel.atomIndices)
                else { return nil }
                let ends = sel.atomIndices.filter { $0 != mid }
                let n = s.atoms.count
                func one(_ i: Int) -> Selection {
                    Selection(universe: n, atoms: [i])
                }
                return Measure.angle(s, one(ends[0]), one(mid), one(ends[1]))
                    .adding(criteria: "the three atoms selected, at the "
                        + "one bonded to the other two")
            }
            guard operands.count == 3 else { return nil }
            let three = operands.compactMap(resolve)
            guard three.count == 3 else { return nil }
            return Measure.angle(s, three[0], three[1], three[2])
        case let k where Self.plipKind(k) != nil:
            guard let a, let b, let kind = Self.plipKind(k) else { return nil }
            // nil, not a zero result: `Interactions` returns a count of nil
            // for a kind it could not compute, and answering 0 would say
            // the structure has none of them.
            return Measure.interaction(s, named: kind, between: a, and: b)
        case let k where k.contains("hydrogen"):
            guard let a, let b else { return nil }
            return Measure.hydrogenBonds(s, between: a, and: b)
        case let k where k.contains("clash"):
            guard let a, let b else { return nil }
            return Measure.clashes(s, between: a, and: b)
        case let k where k.contains("contact"):
            guard let a, let b else { return nil }
            if let cutoff {
                return Measure.pairsWithin(s, between: a, and: b,
                                           cutoff: cutoff)
            }
            return Measure.contacts(s, between: a, and: b)
        case let k where k.contains("buried"):
            guard let a, let b else { return nil }
            return Measure.buriedArea(s, between: a, and: b)
        case let k where k.contains("distance"):
            // **THE DISTANCE WITHIN ONE SELECTION, WHEN IT IS TWO ATOMS.**
            // `measure the distance between the manganese ions` names one
            // thing, and the thing is a pair: 1ATP has two. The sentence
            // was refused for want of an `and`. It is written `measure
            // the distance in atoms of element MN`, and it is answered
            // only when the selection is exactly two atoms — three has
            // three distances and one has none, and choosing among them
            // would be inventing the question. See `refusal(for:)`.
            if operands.count == 1, let a, b == nil {
                let two = a.atomIndices
                guard two.count == 2 else { return nil }
                let n = s.atoms.count
                return Measure.distance(
                    s, from: Selection(universe: n, atoms: [two[0]]),
                    to: Selection(universe: n, atoms: [two[1]]))
            }
            guard let a, let b else { return nil }
            return Measure.distance(s, from: a, to: b)
        case let k where k.contains("radius of gyration"):
            guard let a = aOrAll else { return nil }
            return noting(Measure.radiusOfGyration(s, of: a))
        // ONE SELECTION, like the radius of gyration beside it. The
        // arithmetic has existed in `Measure` and been tested since the
        // measurement work; this switch simply had no case for it, so every
        // `measure the centre of mass of X` fell to `default` and was
        // refused with a message about two selections.
        case let k where k.contains("centre of mass")
                      || k.contains("center of mass"):
            guard let a = aOrAll else { return nil }
            return noting(Measure.centreOfMassResult(s, of: a))
        // **φ, ψ, ω AND χ, 2026-11-28.** `V1_3.md` §3's open language
        // decision, taken on Marc's "complete the list": the form a
        // structural biologist says, `measure chi 1 of residue 45 of chain
        // A`. The arithmetic and the four atoms come from `Torsion`, which
        // reads `AminoAcidGeometry`'s own table rather than a second
        // definition of which atoms a χ is of.
        // **φ, ψ, ω AND χ, 2026-11-28.** `V1_3.md` §3's open language
        // decision, taken on Marc's "complete the list": the form a
        // structural biologist says, `measure chi 1 of residue 45 of chain
        // A`. The arithmetic and the four atoms come from `Torsion`, which
        // reads `AminoAcidGeometry`'s own table rather than a second
        // definition of which atoms a χ is of.
        case let k where Torsion.Kind.allCases.contains(where: {
            $0.canonical == k
        }):
            guard let kind = Torsion.Kind.allCases.first(where: {
                $0.canonical == k
            }) else { return nil }
            // **ONE RESIDUE, WHICH IS WHAT THE SENTENCE NAMES.** A torsion
            // of forty residues is forty numbers, and answering with the
            // first would be the wrong kind of helpful. Each refusal names
            // the way out, because `residue 45` in a two-chain file is two
            // residues and `of chain E` is how to say which.
            guard let target = statement.modifiers
                    .first(where: { $0.kind == .forTarget })?.operands.first
            else {
                return Measure.torsionRefused(kind, why:
                    "\(k) is of one residue and this sentence names none. "
                    + "Say `measure \(k) of residue 45` — or `of residue 45 "
                    + "of chain E` where there is more than one chain.")
            }
            guard let sel = resolve(target), sel.count > 0 else {
                return Measure.torsionRefused(kind, why:
                    "`\(target)` is not in this structure")
            }
            // The atom table carries its residue's index; `residue(ofAtom:)`
            // returns the Residue itself, and comparing those would make two
            // identical residues in different chains look like one.
            let residues = Set(sel.atomIndices.map {
                Int(s.atoms.residueIndex[$0])
            })
            guard residues.count == 1, let r = residues.first else {
                // **THE EXAMPLE NAMES A CHAIN THIS STRUCTURE HAS.** It read
                // "`of residue 45 of chain E`" — a chain haemoglobin does
                // not have, offered to somebody holding haemoglobin. An
                // example the reader cannot use is a refusal with no way
                // out wearing one.
                let chain = residues.sorted().first.map {
                    s.chains[s.residues[$0].chainIndex].authAsymID
                } ?? "A"
                let number = residues.sorted().first
                    .flatMap { s.residues[$0].authSeqID }
                    .map(String.init) ?? "45"
                return Measure.torsionRefused(kind, why:
                    "`\(target)` names \(residues.count) residues, and \(k) "
                    + "is of one. Say which — `of residue \(number) of chain "
                    + "\(chain)`.")
            }
            return Measure.torsion(s, residue: r, kind: kind)
        default:
            // A measurement GAWP cannot compute is not silently skipped: the
            // line is still written, and the absence of a frozen binding
            // under it is what says so.
            return nil
        }
    }

    /// What to call this structure's polymer in a default statement.
    ///
    /// A pure nucleic-acid structure must not open with a statement about
    /// "the protein", which selects nothing in it. A structure with both —
    /// a protein–DNA complex — takes the protein, because that is what a
    /// reader opens such a file to look at and the nucleic acid is still
    /// shown by the `show` line's own default.
    public static func polymerSubject(_ s: Structure) -> String {
        var protein = false, nucleic = false
        for r in s.residues where r.isObserved {
            guard let e = s.entities[r.entityID], e.type == .polymer,
                  let kind = e.polymerKind else { continue }
            if kind == .polypeptide { protein = true }
            if kind.isNucleicAcid { nucleic = true }
        }
        if protein { return "the protein" }
        return nucleic ? "the nucleic acid" : "the protein"
    }

    /// Whether this is a predicted model, FROM THE FILE.
    ///
    /// The first version guessed from the B-factor range — 0…100 with values
    /// above 90 — and fired on haemoglobin, a 1983 crystal structure, because
    /// B-factors of 60–100 Å² are entirely ordinary in a flexible loop. I had
    /// even written that `exptl.method` "would settle it outright" rather
    /// than reading it.
    ///
    /// AlphaFold and Boltz files carry no `exptl` block at all, so an absent
    /// method counts as predicted: a file that states no experiment was not
    /// an experiment, and a real deposition always states one.
    public static func looksPredicted(_ s: Structure) -> Bool {
        s.method.isPredicted
    }
}

public extension LoadDefaults {

    /// **Why a measurement did not happen, in one sentence, for BOTH
    /// binaries.**
    ///
    /// **THE SPELLINGS OF THE PLIP KINDS, longest first.**
    ///
    /// Longest first because `π-stacking` and `stacking` both name it and
    /// a shorter key must not win over a longer one that also matches.
    /// `hydrophobic` is listed without "contacts" because the noun is
    /// optional — `measure hydrophobic contacts` and `measure the
    /// hydrophobic interactions` are the same request — and it is tested
    /// before the generic `contact` case for exactly that reason.
    static func plipKind(_ k: String) -> MeasureKind? {
        let table: [(String, MeasureKind)] = [
            ("metal coordination", .metalCoordination),
            ("water bridge", .waterBridges),
            ("salt bridge", .saltBridges),
            ("halogen bond", .halogenBonds),
            ("pi-stacking", .piStacking),
            ("π-stacking", .piStacking),
            ("pi stacking", .piStacking),
            ("stacking", .piStacking),
            ("pi-cation", .piCation),
            ("π-cation", .piCation),
            ("pi cation", .piCation),
            ("hydrophobic", .hydrophobic),
            // Last of the specific kinds and before the bare metals and
            // halogens, so `measure the hydrophobic interactions` is
            // hydrophobic rather than everything.
            ("interaction", .interactions),
            ("metal", .metalCoordination),
            ("halogen", .halogenBonds),
        ]
        return table.first { k.contains($0.0) }?.1
    }

    /// `gawp-cli` printed "NOT MEASURED: GAWP could not resolve two
    /// selections for `X`" and the app printed NOTHING -- its dispatch ends
    /// `guard let result = … else { continue }`, so a measurement a user
    /// asked for vanished without a word. The CLI's own comment beside that
    /// message says it best: "A measurement a script asks for and does not
    /// get must say so -- that is the whole subject of §6."
    ///
    /// AND THE OLD MESSAGE WAS OFTEN WRONG. It blamed the selections for
    /// every failure, including `measure the centre of mass of the ligand`
    /// -- a ONE-selection measurement whose arithmetic was implemented and
    /// tested, and which failed only because this dispatch had no case for
    /// it. Being told your phrasing is at fault, when the phrasing is
    /// perfect and the feature is missing, is worse than silence: it sends
    /// the reader to rewrite a correct line.
    static func refusal(for statement: Statement) -> String {
        let noun = statement.object?.text ?? "that"
        let k = noun.lowercased()
        // Kinds the grammar accepts and nothing computes. Named, so the
        // answer is "GAWP cannot do this" rather than "you said it wrong".
        // **AN ANGLE AND A DIHEDRAL ARE COMPUTED SINCE 2026-12-29**, so
        // reaching here with one means the sentence did not name enough
        // points — and the answer says how many it needs, not that the
        // feature is missing. `dihedral` first: `the dihedral angle`
        // contains both words.
        if k.contains("dihedral") || k.contains("torsion") {
            return "`\(statement.render())` NOT MEASURED: a dihedral is "
                 + "four points, or the backbone of one residue. Say "
                 + "`measure the dihedral between A, B, C and D`, or "
                 + "`measure the dihedral of residue 45` for its φ, ψ and ω. "
                 + "Or select four atoms bonded in a row and say "
                 + "`measure the dihedral of it`."
        }
        if k.contains("angle") {
            return "`\(statement.render())` NOT MEASURED: an angle is "
                 + "measured at the middle of three. Say `measure the angle "
                 + "between A, B and C` — each an atom, a residue or anything "
                 + "else a selection can name. Or select three atoms, one "
                 + "of them bonded to the other two, and say "
                 + "`measure the angle of it`."
        }
        for (needle, kind) in [("rmsd", "an RMSD")] where k.contains(needle) {
            return "`\(statement.render())` NOT MEASURED: GAWP does not "
                 + "compute \(kind) yet. The measurements it does compute are "
                 + "distance, angle, dihedral, contacts, clashes, hydrogen "
                 + "bonds, buried area, radius of gyration and centre of mass."
        }
        if k.contains("distance"),
           !statement.modifiers.contains(where: { $0.kind == .betweenAnd }),
           let one = statement.modifiers
               .first(where: { $0.kind == .forTarget })?.operands.first {
            return "`\(statement.render())` NOT MEASURED: a distance within "
                 + "one selection is the distance between its two atoms, "
                 + "and `\(one)` is not exactly two atoms in this "
                 + "structure. Name both ends: `measure the distance "
                 + "between A and B`."
        }
        return "`\(statement.render())` NOT MEASURED: GAWP could not resolve "
             + "two selections for `\(noun)`. `measure \(noun) between X and Y` "
             + "names both; `measure \(noun) in X` measures within one, for "
             + "clashes, contacts and hydrogen bonds."
    }
}
