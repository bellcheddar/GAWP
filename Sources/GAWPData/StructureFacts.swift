import Foundation

/// **WHAT GAWP CAN ANSWER ABOUT A STRUCTURE, AND WHERE EACH ANSWER CAME
/// FROM.**
///
/// Marc, 2026-12-02, on the margin panel's first tab: *"provide chatbot-like
/// capabilities so that the users can interrogate the structure, with
/// questions like \"give me a list of all cysteines?\", \"What is the
/// function of this protein?\", \"Who is the author of this protein?\",
/// \"What is the molecular weight of this protein?\" … the PDB header, PDB,
/// UniProt, Pfam, and sequence will be the main data sources"*.
///
/// **EVERY FACT CARRIES ITS SOURCE, AND THAT IS THE POINT.** A chat panel
/// that cannot say where an answer came from is a panel that will one day
/// answer from nowhere, fluently, and be believed. R2 says never return a
/// plausible wrong answer; for a question-answering surface that means a
/// fact is only a fact if something on this machine can be named as having
/// said it. `Fact.source` is not decoration — nothing enters this index
/// without one, so "answer only what you can cite" is enforced by the type
/// rather than remembered by the caller.
///
/// **IT IS A LOOKUP, NOT A GENERATOR.** Nothing here composes prose. The
/// function sentence is UniProt's own words with its evidence tags removed;
/// the title is the depositors' own; the counts are counted. A question this
/// index cannot match returns nothing, loudly, and the caller says which
/// source would have been needed — see `missing(for:)`.
public struct StructureFacts: Sendable, Equatable {

    /// **WHO SAID SO.** Rendered beside the answer in the panel, so a
    /// reader can disagree with the right party.
    public enum Source: Sendable, Equatable, Hashable {
        /// Counted or measured from the coordinates in front of us.
        case coordinates
        /// The deposited header: the depositors' own words.
        case header
        /// UniProt, under this accession.
        case uniprot(String)
        /// **KLIFS, which knows about kinases and nothing else.**
        /// Keyed by its own structure id, so the citation leads back to
        /// the record the answer came from.
        case klifs(Int)

        /// **PFAM, UNDER ITS OWN FAMILY ACCESSION.**
        ///
        /// `PfamDomain.accession` is the FAMILY — `PF00001` is the
        /// rhodopsin-family 7TM receptor — and the first version labelled
        /// it "Pfam, for UniProt PF00001", which names the wrong database
        /// for the identifier it prints. A citation to the wrong source is
        /// the worst defect available in a file whose purpose is that an
        /// answer traces to whoever said it: the number was right and the
        /// trail led somewhere that does not exist.
        case pfam(String)
        /// The chemical component dictionary entry for this code.
        case dictionary(String)

        public var label: String {
            switch self {
            case .coordinates: "this structure's coordinates"
            case .header: "the deposited header"
            case .uniprot(let a): "UniProt \(a)"
            case .pfam(let a): a.isEmpty ? "Pfam" : "Pfam \(a)"
            case .klifs(let id): "KLIFS structure \(id)"
            case .dictionary(let c): "the chemical component dictionary, \(c)"
            }
        }
    }

    /// One answer, and the question-words that reach it.
    public struct Fact: Sendable, Equatable {
        /// A short stable name — `title`, `function`, `authors`, `weight`.
        public let key: String
        /// What the panel prints. UniProt's or the depositors' own words
        /// where the fact is theirs.
        public let value: String
        public let source: Source
        /// Lowercase words that, appearing in a question, point at this
        /// fact. Matching is on these and never on a guess.
        public let terms: [String]

        public init(key: String, value: String, source: Source,
                    terms: [String]) {
            self.key = key
            self.value = value
            self.source = source
            self.terms = terms
        }
    }

    public let facts: [Fact]
    /// Sources that were NOT available when this index was built, named so
    /// a refusal can say which one to fetch rather than "I don't know".
    public let absent: [String]
    /// **SOURCES STILL ARRIVING, which is a different fact from absent.**
    ///
    /// Asked three seconds after a load, the panel answered *"not loaded
    /// at all: a UniProt entry"* about a fetch that was in flight and
    /// landed a moment later. True of that instant and misleading as an
    /// answer: a reader told a source is missing stops asking, and this
    /// one was about to arrive. R2 is not only about wrong numbers — a
    /// refusal that misdescribes WHY is a plausible wrong answer too.
    public let pending: [String]

    public init(facts: [Fact], absent: [String], pending: [String] = []) {
        self.facts = facts
        self.absent = absent
        self.pending = pending
    }

    public func fact(_ key: String) -> Fact? {
        facts.first { $0.key == key }
    }

    // MARK: - building

    /// **ASSEMBLED FROM WHATEVER IS IN FRONT OF US, AND HONEST ABOUT THE
    /// REST.** The header and the UniProt entry are optional because they
    /// genuinely are: a file dragged in from a folder has no header fetch
    /// behind it, and a structure with no SIFTS mapping has no accession.
    /// What is missing is recorded in `absent` rather than quietly
    /// producing a smaller index that looks complete.
    public static func build(structure: Structure,
                             header: PDBHeader? = nil,
                             uniprot: UniProtEntry? = nil,
                             pfam: [PfamDomain] = [],
                             /// The KLIFS record, for a kinase.
                             klifs: KlifsStructure? = nil,
                             /// Sources whose fetch is in flight. Named
                             /// so a refusal can say "still arriving"
                             /// rather than "not loaded".
                             pending: [String] = []) -> StructureFacts {
        var facts: [Fact] = []
        var absent: [String] = []

        // ---- from the coordinates ------------------------------------

        // **THE FILE ALREADY SAYS WHAT IS A POLYMER; ASK IT.**
        //
        // Marc, 2026-12-02: *"chains traditionally includes protein only
        // and waters, ligands etc are excluded"* — which is right, and the
        // first version implemented it by listing the peptide linkage
        // strings. That list answered "no polymer chains" for 1BNA, a DNA
        // duplex, and "0 polymer residues, 80 waters" for a structure that
        // is 24 nucleotides in two chains. A hand-written list of linkage
        // names is a guess about a vocabulary somebody else maintains, and
        // it will be wrong again for RNA, for a saccharide, and for the
        // next type added.
        //
        // mmCIF declares the answer: an entity is `polymer`, `non-polymer`,
        // `water`, `branched` or `macrolide`, and GAWP has read that into
        // `EntityType` since Phase 1. A chain is a chain of a polymer
        // entity. The waters and the ligands fall out by their own
        // declaration rather than by my failing to list them.
        func isPolymer(_ r: Residue) -> Bool {
            structure.entities[r.entityID]?.type == .polymer
        }
        let waters = structure.residues.filter { $0.compID == "HOH" }
        let polymer = structure.residues.filter(isPolymer)
        let hetero = structure.residues.filter {
            !isPolymer($0) && $0.compID != "HOH"
        }

        // **THE CHAINS A READER MEANS ARE THE AUTHOR'S.**
        //
        // `structure.chains` is the mmCIF label asymmetry: 1ATP has SEVEN
        // of those and TWO that anyone would name — E, the catalytic
        // subunit, and I, the inhibitor peptide. The other five are the
        // waters and the ligands, each given its own label chain by the
        // format. Answering "7" to "how many chains" is not a rounding
        // error, it is the wrong question answered confidently, and it
        // also fed the peptide-bond count below.
        //
        // Polymer chains are named; the rest are counted separately so
        // nothing is hidden.
        var polymerChains: [String: Int] = [:]
        for r in polymer {
            guard r.chainIndex < structure.chains.count else { continue }
            polymerChains[structure.chains[r.chainIndex].authAsymID,
                          default: 0] += 1
        }
        let chainNames = polymerChains.keys.sorted()
        facts.append(Fact(
            key: "chains",
            value: chainNames.isEmpty
                ? "no polymer chains"
                : "\(chainNames.count) (\(chainNames.joined(separator: ", ")))",
            source: .coordinates,
            // **"CHAIN" ALONE IS NOT A QUESTION ABOUT THE CHAIN COUNT.**
            // It appears in "the longest chain", "chain E's sequence" and
            // "which chain binds ATP", and carrying it here made the
            // count win all three. The plural and the phrases stay.
            terms: ["chains", "how many chains", "number of chains",
                    "subunits"]))
        facts.append(Fact(
            key: "residues",
            value: "\(polymer.count) polymer residues, \(waters.count) waters",
            source: .coordinates,
            // Likewise "residue" and "residues": nearly every question
            // about a structure contains one of them.
            terms: ["how many residues", "residue count", "number of residues",
                    "water", "waters", "how many waters"]))
        facts.append(Fact(
            key: "atoms",
            value: "\(structure.atoms.count)",
            source: .coordinates,
            terms: ["atom", "atoms", "how many atoms"]))

        // **THE WEIGHT IS THE POLYMER'S, AND THE ANSWER SAYS SO.**
        //
        // Marc's question is *"What is the molecular weight of this
        // protein?"*. Summing every component in the file answers a
        // different question: a structure with 400 waters and a sulfate
        // from the crystallisation drop would come back several kilodaltons
        // heavy, and the number would look perfectly reasonable. The
        // polymer is weighed and the waters and heteroatoms are reported
        // separately rather than folded in.
        var polymerWeight = 0.0
        var unweighed = Set<String>()
        for r in polymer {
            if let w = structure.components[r.compID]?.formulaWeight {
                polymerWeight += w
            } else {
                unweighed.insert(r.compID)
            }
        }
        // **ONE WATER PER BACKBONE BOND, COUNTED PER CHAIN.**
        //
        // Omitting the condensation entirely overstates a 400-residue
        // protein by about 7 kDa — roughly 15%, presented to one decimal
        // place. But subtracting `polymer.count - structure.chains.count`
        // is wrong too, and wrong in the subtler direction: 1ATP's seven
        // LABEL chains include five that hold no polymer at all, so that
        // form counted 363 bonds where there are 368 and overstated the
        // weight by 90 Da. A chain of n residues has n − 1 bonds, and only
        // chains that hold residues have any.
        let bonds = polymerChains.values.reduce(0) { $0 + max(0, $1 - 1) }
        let water = 18.01528

        // **AN ATOM'S NAME IS A LOOKUP, NOT AN INDEX.**
        //
        // `Structure.atomNames` is a NAME TABLE — the distinct names in
        // the file, once each — and `atoms.nameID[i]` is atom i's index
        // into it. Reading `atomNames[i]` directly asks "what is the i-th
        // distinct name", which is a different question with a plausible
        // answer. Both the 5'-phosphate test and the phosphate count did
        // exactly that; the first still gave the right verdict on 1BNA and
        // 1EHZ by coincidence, so the duplex weight matching the published
        // 7292.8 Da was luck. The second was off by a factor of 76.
        func atomName(_ i: Int) -> String? {
            guard i >= 0, i < structure.atoms.nameID.count else { return nil }
            let slot = Int(structure.atoms.nameID[i])
            guard slot >= 0, slot < structure.atomNames.count else { return nil }
            return structure.atomNames[slot]
        }

        // **A 5' END THAT IS NOT PHOSPHORYLATED, DETECTED RATHER THAN
        // ASSUMED.**
        //
        // The dictionary entries for DA, DC, DG and DT are nucleoside-5'-
        // MONOphosphates, and most deposited DNA has a free 5'-hydroxyl.
        // Weighing 1BNA from the dictionary alone came out 160.0 Da heavy
        // — exactly two HPO3, one per chain, on a 7.3 kDa duplex, so a 2%
        // error with nothing on the page to suggest it.
        //
        // The file lists its atoms, so this is a measurement and not an
        // assumption: if a chain's first residue carries no phosphorus,
        // that chain has no 5' phosphate.
        let hpo3 = 79.9799
        var terminalPhosphate = 0.0
        var firstOfChain: [String: Residue] = [:]
        for r in polymer {
            guard r.chainIndex < structure.chains.count else { continue }
            let chain = structure.chains[r.chainIndex].authAsymID
            if firstOfChain[chain] == nil { firstOfChain[chain] = r }
        }
        for (_, r) in firstOfChain {
            guard structure.entities[r.entityID]?.polymerKind != .polypeptide,
                  structure.components[r.compID]?.formula?.contains("P") == true
            else { continue }
            let names = r.atoms.compactMap(atomName)
            if !names.contains("P") { terminalPhosphate += hpo3 }
        }

        let assembled = polymerWeight - Double(bonds) * water
            - terminalPhosphate
        if unweighed.isEmpty, polymerWeight > 0 {
            facts.append(Fact(
                key: "weight",
                value: {
                    // "peptide-bond waters" is the wrong noun for a
                    // phosphodiester, and a DNA structure reading it
                    // would be right to distrust the number beside it.
                    let kinds = Set(polymer.compactMap {
                        structure.entities[$0.entityID]?.polymerKind })
                    let bondName = kinds == [.polypeptide]
                        ? "peptide-bond" : "backbone"
                    // "in 1 chains" is the kind of thing a reader
                    // notices before they notice the number.
                    let chainWord = chainNames.count == 1 ? "chain" : "chains"
                    var line = String(
                        format: "%.1f Da for the polymer (%d residues in "
                              + "%d \(chainWord), less %d \(bondName) waters",
                        assembled, polymer.count, chainNames.count, bonds)
                    if terminalPhosphate > 0 {
                        line += String(format: ", less %.1f Da for the "
                                       + "unphosphorylated 5' ends",
                                       terminalPhosphate)
                    }
                    return line + ")"
                }(),
                source: .coordinates,
                terms: ["weight", "molecular weight", "mass", "kda",
                        "dalton", "daltons", "mw", "how heavy"]))
        } else if !unweighed.isEmpty {
            // **R2: NO NUMBER RATHER THAN A SHORT ONE.** A residue whose
            // dictionary entry states no formula cannot be weighed, and
            // dropping it silently returns a total that is simply too
            // small, with nothing to show it.
            absent.append("a weight for \(unweighed.sorted().joined(separator: ", "))")
        }

        // **THE COMPOSITION, which answers "list all the cysteines".**
        var byKind: [String: Int] = [:]
        for r in polymer { byKind[r.compID, default: 0] += 1 }
        for (code, n) in byKind.sorted(by: { $0.key < $1.key }) {
            let name = structure.components[code]?.name?.lowercased()
            facts.append(Fact(
                key: "residue.\(code)",
                value: "\(n)",
                source: .coordinates,
                terms: [code.lowercased(), name].compactMap { $0 }))
        }

        if !hetero.isEmpty {
            let codes = Set(hetero.map(\.compID)).sorted()
            facts.append(Fact(
                key: "ligands",
                value: codes.joined(separator: ", "),
                source: .coordinates,
                terms: ["ligand", "ligands", "cofactor", "cofactors",
                        "heteroatom", "bound", "what is bound"]))
        }

        // **THE GENERIC QUESTIONS, NOT ONLY THE FOUR THAT WERE ASKED.**
        //
        // Marc, 2026-12-02: *"make sure the chatbot is extended to include
        // similar generic questions and not just my specific examples"*.
        // Everything below is computed from what is already loaded — no
        // new fetch, no new reader — and each still carries its source.
        // The test for including a fact is whether a structural biologist
        // would reasonably ask it of a structure on screen.

        // What kind of polymer this is, which decides what the other
        // answers even mean.
        let kinds = Set(polymer.compactMap {
            structure.entities[$0.entityID]?.polymerKind
        })
        if !kinds.isEmpty {
            let named = kinds.map { kind -> String in
                switch kind {
                case .polypeptide: "protein"
                case .dna: "DNA"
                case .rna: "RNA"
                case .hybrid: "a DNA/RNA hybrid"
                case .saccharide: "a sugar"
                case .other: "a polymer of an unnamed kind"
                }
            }.sorted()
            facts.append(Fact(
                key: "kind", value: named.joined(separator: " and "),
                source: .coordinates,
                // **"KIND" ALONE IS NOT A QUESTION ABOUT THE MOLECULE.**
                // "What kind of experiment was this" answered "protein":
                // the term matched, the answer was confident, and the
                // question was about the METHOD. Worse now that a model
                // routes the misses, because a wrong keyword match
                // answers before the model is ever asked — so a term
                // generic in English costs more than one merely shared
                // between two facts.
                terms: ["dna", "rna", "nucleic", "type of molecule",
                        "kind of molecule", "what kind of molecule",
                        "is this protein", "is this dna", "is this rna"]))
        }

        // The longest chain, which is what "how big is it" usually means.
        if let longest = polymerChains.max(by: { $0.value < $1.value }) {
            facts.append(Fact(
                key: "longest.chain",
                value: "chain \(longest.key), \(longest.value) residues",
                source: .coordinates,
                terms: ["longest", "largest chain", "biggest chain",
                        "how long", "how big"]))
        }

        // **RESIDUES IN THE SEQUENCE BUT NOT IN THE MAP.** Disorder is
        // the single most common reason a figure is missing a loop, and
        // a reader who cannot see the gap will believe the model.
        let unobserved = structure.residues.filter {
            isPolymer($0) && !$0.isObserved
        }
        if !unobserved.isEmpty {
            facts.append(Fact(
                key: "unobserved",
                value: "\(unobserved.count) polymer residues are in the "
                     + "sequence but not modelled",
                source: .coordinates,
                terms: ["disordered", "missing", "unobserved", "gap",
                        "gaps", "not modelled", "disorder"]))
        }

        // Models: an NMR ensemble is twenty answers to every question.
        // **"ONE" IS AN ANSWER.** Emitting this only for an ensemble made
        // "how many models" refuse on every crystal structure, which is
        // most of them — a question the panel could answer from one line
        // of arithmetic, declined for no stated reason.
        let models = Set(structure.modelNumbers).count
        facts.append(Fact(
            key: "models",
            value: models == 1 ? "1" : "\(models) in the ensemble",
            source: .coordinates,
            terms: ["model", "models", "ensemble", "conformer",
                    "conformers", "how many models"]))

        // The average B, over the polymer only: waters and a heavy-atom
        // soak would otherwise drag it somewhere meaningless.
        var bSum = 0.0, bCount = 0
        for r in polymer {
            for i in r.atoms where i < structure.atoms.bFactor.count {
                bSum += Double(structure.atoms.bFactor[i]); bCount += 1
            }
        }
        if bCount > 0, bSum > 0 {
            facts.append(Fact(
                key: "bfactor",
                value: String(format: "%.1f A^2 mean over the polymer",
                              bSum / Double(bCount)),
                source: .coordinates,
                terms: ["b-factor", "bfactor", "b factor", "temperature",
                        "adp", "how mobile", "flexible"]))
        }

        // **CHARGE FROM COMPOSITION, and stated as what it is.** This is
        // the formal charge of the ionisable side chains at neutral pH,
        // not a pI and not a titration: ASP and GLU negative, LYS and ARG
        // positive, histidine left out because it is the one that
        // genuinely depends on its environment.
        if kinds.contains(.polypeptide) {
            let negative = (byKind["ASP"] ?? 0) + (byKind["GLU"] ?? 0)
            let positive = (byKind["LYS"] ?? 0) + (byKind["ARG"] ?? 0)
            let net = positive - negative
            let sign = net > 0 ? "+" : ""
            facts.append(Fact(
                key: "charge",
                value: "\(sign)\(net) from \(positive) Lys/Arg against "
                     + "\(negative) Asp/Glu, histidine excluded",
                source: .coordinates,
                terms: ["charge", "charged", "net charge", "acidic",
                        "basic", "pi", "isoelectric"]))

            let aromatic = (byKind["PHE"] ?? 0) + (byKind["TYR"] ?? 0)
                + (byKind["TRP"] ?? 0) + (byKind["HIS"] ?? 0)
            facts.append(Fact(
                key: "aromatic",
                value: "\(aromatic) (Phe, Tyr, Trp, His)",
                source: .coordinates,
                terms: ["aromatic", "aromatics", "ring", "rings"]))
        } else if kinds.contains(.dna) || kinds.contains(.rna)
                    || kinds.contains(.hybrid) {
            // **A NUCLEIC ACID HAS A NET CHARGE, AND REFUSING TO SAY SO
            // IS ONLY HALF HONEST.**
            //
            // "Lys and Arg against Asp and Glu" is meaningless for RNA, so
            // the first version simply emitted nothing and tRNA refused
            // the question. But a nucleic acid's charge is the easiest in
            // structural biology — one per backbone phosphate — and the
            // file lists every phosphorus. Counted, not assumed: a 5' end
            // without a phosphate contributes nothing, which is the same
            // measurement the weight above already makes.
            var phosphates = 0
            for r in polymer {
                for i in r.atoms where atomName(i) == "P" { phosphates += 1 }
            }
            if phosphates > 0 {
                facts.append(Fact(
                    key: "charge",
                    value: "-\(phosphates), one per backbone phosphate",
                    source: .coordinates,
                    terms: ["charge", "charged", "net charge", "acidic",
                            "negative", "phosphate", "phosphates"]))
            }
        }

        // The crystal, for anyone who wants to know what was measured.
        if let group = structure.spaceGroupName, !group.isEmpty {
            facts.append(Fact(
                key: "spacegroup", value: group, source: .coordinates,
                terms: ["space group", "spacegroup", "symmetry", "crystal"]))
        }
        if let cell = structure.cell {
            facts.append(Fact(
                key: "cell",
                value: String(format: "%.2f %.2f %.2f A, %.1f %.1f %.1f deg",
                              cell.a, cell.b, cell.c,
                              cell.alpha, cell.beta, cell.gamma),
                source: .coordinates,
                terms: ["unit cell", "cell", "dimensions", "axes"]))
        }
        if structure.assemblies.count > 0 {
            facts.append(Fact(
                key: "assemblies",
                value: "\(structure.assemblies.count) deposited assembly "
                     + "definition\(structure.assemblies.count == 1 ? "" : "s")",
                source: .coordinates,
                terms: ["assembly", "assemblies", "biological unit",
                        "dimer", "oligomer", "oligomeric"]))
        }

        // **THE TITLE IS THE HEADER'S, AND CITING IT TO THE COORDINATES
        // IS A FALSE CITATION.**
        //
        // `structure.title` is set by `MMCIFReader` from the very header
        // block `PDBHeader` reads, so the first version emitted the same
        // sentence twice — once "via this structure's coordinates" and
        // once "via the deposited header". The duplication was untidy;
        // the attribution was wrong, and in a file whose whole purpose is
        // that an answer can be traced to who said it, a wrong source is
        // the worst defect available.
        //
        // It is emitted once, below, with the header preferred. The
        // coordinates are named only when there is no header to name —
        // which is the honest case for a file read without one.
        if header == nil, let t = structure.title, !t.isEmpty {
            facts.append(Fact(
                key: "title", value: t, source: .coordinates,
                terms: ["title", "name of this structure"]))
        }

        // ---- from the deposited header -------------------------------

        if let header {
            if let t = header.title, !t.isEmpty {
                facts.append(Fact(key: "title", value: t,
                                  source: .header,
                                  terms: ["title", "about", "what is this",
                                          "name of this structure"]))
            }
            if !header.depositors.isEmpty {
                facts.append(Fact(
                    key: "authors",
                    value: header.depositors.joined(separator: ", "),
                    source: .header,
                    // "deposited" is the DATE's word. Carrying it here
                    // made "when was it deposited" answer with a list of
                    // names, which is a confident answer to a question
                    // nobody asked.
                    terms: ["author", "authors", "depositor", "depositors",
                            "who deposited", "who solved", "solved by"]))
            }
            if let c = header.citation {
                var line = c.title ?? "a citation with no title"
                if let j = c.journal { line += " — \(j)" }
                if let y = c.year { line += " (\(y))" }
                facts.append(Fact(key: "citation", value: line,
                                  source: .header,
                                  terms: ["paper", "citation", "published",
                                          "reference", "journal", "doi"]))
            }
            if let r = header.resolution {
                facts.append(Fact(
                    key: "resolution",
                    value: String(format: "%.2f A", r),
                    source: .header,
                    terms: ["resolution", "how good", "angstrom"]))
            }
            if let m = header.method, !m.isEmpty {
                facts.append(Fact(key: "method", value: m, source: .header,
                                  terms: ["method", "technique", "how was",
                                          "crystallography", "cryo-em", "nmr"]))
            }
            if let d = header.depositionDate {
                facts.append(Fact(key: "deposited", value: d, source: .header,
                                  terms: ["deposited", "when", "date",
                                          "year", "how old"]))
            }
            // **R-WORK ALONE IS NEWS, NOT A REASON TO SAY NOTHING.**
            //
            // The first version required both and otherwise emitted
            // nothing, reasoning that R-work unaccompanied is the oldest
            // way to oversell a structure. That is true of a depositor
            // quoting it and false of a panel reporting it: 1ATP was
            // deposited in 1993, carries R-work 0.177 and an explicit `?`
            // for R-free, and the guard turned that into silence — the
            // panel refused a question it held most of the answer to, and
            // gave no reason.
            //
            // A missing R-free is itself a fact a crystallographer wants:
            // it dates the refinement and says the model was never tested
            // against held-out reflections. So it is reported, named.
            if header.rWork != nil || header.rFree != nil {
                var parts: [String] = []
                if let w = header.rWork {
                    parts.append(String(format: "R-work %.3f", w))
                }
                if let f = header.rFree {
                    parts.append(String(format: "R-free %.3f", f))
                } else {
                    parts.append("no R-free reported, so nothing here was "
                                 + "held out of the refinement")
                }
                facts.append(Fact(
                    key: "rfactors",
                    value: parts.joined(separator: ", "),
                    source: .header,
                    terms: ["r-free", "rfree", "r free", "r-work", "rwork",
                            "r factor", "r-factor", "refinement", "refined"]))
            }
            if let c = header.classification, !c.isEmpty {
                facts.append(Fact(key: "classification", value: c,
                                  source: .header,
                                  terms: ["classification", "class",
                                          "what sort", "category"]))
            }
            if let k = header.keywords, !k.isEmpty {
                facts.append(Fact(key: "header.keywords", value: k,
                                  source: .header,
                                  terms: ["keyword", "keywords", "tagged"]))
            }
            if let e = header.entryID, !e.isEmpty {
                facts.append(Fact(key: "entry", value: e, source: .header,
                                  terms: ["pdb id", "entry", "accession code",
                                          "pdb code", "id"]))
            }
        } else {
            absent.append("the deposited header, for the authors, the "
                          + "citation, the method and the resolution")
        }

        // ---- from UniProt --------------------------------------------

        if let u = uniprot {
            if let f = u.function {
                facts.append(Fact(key: "function", value: f,
                                  source: .uniprot(u.accession),
                                  terms: ["function", "does", "do", "role",
                                          "what does it do", "purpose"]))
            } else {
                absent.append("a function: UniProt \(u.accession) records none")
            }
            if let o = u.organism {
                facts.append(Fact(key: "organism", value: o,
                                  source: .uniprot(u.accession),
                                  // Not a bare "from": it appears in
                                  // "which chain is the ligand from"
                                  // and most other questions besides.
                                  terms: ["organism", "species",
                                          "what organism", "where from",
                                          "which species"]))
            }
            if let g = u.gene {
                facts.append(Fact(key: "gene", value: g,
                                  source: .uniprot(u.accession),
                                  terms: ["gene", "gene name", "symbol"]))
            }
            if let n = u.proteinName {
                facts.append(Fact(key: "protein", value: n,
                                  source: .uniprot(u.accession),
                                  terms: ["protein name", "called",
                                          "what protein", "what is it"]))
            }
            if !u.keywords.isEmpty {
                facts.append(Fact(
                    key: "keywords",
                    value: u.keywords.joined(separator: ", "),
                    source: .uniprot(u.accession),
                    terms: ["keyword", "keywords", "classified", "category"]))
            }
            if let l = u.length {
                facts.append(Fact(
                    key: "canonical.length", value: "\(l) residues",
                    source: .uniprot(u.accession),
                    terms: ["full length", "canonical", "whole protein"]))
            }
        } else {
            absent.append("a UniProt entry, for the function, the organism "
                          + "and the gene")
        }

        // ---- from Pfam ------------------------------------------------

        // **MARC NAMED PFAM AS A SOURCE AND IT WAS NOT ONE.**
        //
        // *"the PDB header, PDB, UniProt, Pfam, and sequence will be the
        // main data sources"*. The app has fetched Pfam since Phase 2,
        // turned the domains into chips for the annotations panel, and
        // dropped them — the same thing it did with the UniProt entry,
        // two sources running at once.
        if !pfam.isEmpty {
            let accession = pfam.first?.accession ?? ""
            let names = pfam.map(\.name)
            facts.append(Fact(
                key: "domains",
                value: names.joined(separator: ", "),
                source: .pfam(accession),
                terms: ["domain", "domains", "pfam", "family", "fold",
                        "architecture"]))
        }

        // ---- from KLIFS ------------------------------------------------

        // **THE THIRD THING FETCHED AND DROPPED.** `klifsChips` parses a
        // `KlifsStructure`, makes chips from it and discards the record —
        // exactly what the UniProt entry and the Pfam domains were doing,
        // three sources deep in one function. What it carries is the
        // sentence a kinase person reads before anything else: which
        // kinase, and whether the DFG motif is in or out.
        if let klifs {
            facts.append(Fact(
                key: "kinase", value: klifs.kinase,
                source: .klifs(klifs.structureID),
                terms: ["kinase", "which kinase", "what kinase"]))
            // **AND THE MOTIFS THEMSELVES, which the figure is coloured
            // by and the chat could not name.**
            //
            // Asked *"what motifs does this kinase have"* on 1ATP, the
            // router matched `kinase` and answered `PKACa` — a different
            // question answered correctly, which is the failure this
            // design accepts. It is only acceptable while the right
            // answer does not exist; by 2026-12-04 GAWP held nineteen
            // KLIFS motifs for that entry, coloured the figure by them
            // and printed a key listing all of them, and still could not
            // say what they were.
            //
            // Read from `structure.motifs` rather than re-derived, so the
            // sentence names exactly the motifs the figure is painted in.
            if let motifs = structure.motifs, !motifs.isEmpty {
                var order: [String] = []
                for r in 0..<structure.residues.count {
                    guard let m = motifs[r] else { continue }
                    if !order.contains(m) { order.append(m) }
                }
                facts.append(Fact(
                    key: "motifs",
                    value: "\(order.count): " + order.joined(separator: ", "),
                    source: .klifs(klifs.structureID),
                    terms: ["motif", "motifs", "klifs", "pocket",
                            "which motifs", "what motifs", "regions",
                            "subpockets", "glycine-rich loop", "hinge",
                            "gatekeeper"]))
            }
            if let dfg = klifs.dfg, !dfg.isEmpty {
                facts.append(Fact(
                    key: "dfg", value: "DFG-\(dfg)",
                    source: .klifs(klifs.structureID),
                    terms: ["dfg", "dfg motif", "activation loop",
                            "conformation", "active", "inactive"]))
            }
            if let helix = klifs.alphaCHelix, !helix.isEmpty {
                facts.append(Fact(
                    key: "alphaC", value: "\u{03B1}C-\(helix)",
                    source: .klifs(klifs.structureID),
                    terms: ["alphac", "helix c", "ac helix", "c-helix"]))
            }
        }

        // ---- the sequence ---------------------------------------------

        // Marc's last named source. One fact per polymer chain, because
        // "the sequence" of a two-chain structure is two answers and
        // joining them would invent a chain that does not exist.
        for chain in chainNames {
            guard let residue = polymer.first(where: {
                $0.chainIndex < structure.chains.count
                    && structure.chains[$0.chainIndex].authAsymID == chain
            }), let text = structure.entities[residue.entityID]?.sequence,
                !text.isEmpty else { continue }
            facts.append(Fact(
                key: "sequence.\(chain)",
                value: readable(text, chain: chain),
                source: .coordinates,
                terms: ["sequence", "sequence of chain \(chain.lowercased())",
                        "residues of chain \(chain.lowercased())"]))
        }

        // **A FAMILY COMPUTED FROM THE COORDINATES IS A FACT, and the
        // prose surface was the one place it never reached.**
        //
        // There is already a `motifs` fact — and it is nested inside the
        // KLIFS block, sourced `.klifs(id)`, so it exists only when a
        // database answered. It reads `structure.motifs`, which the five
        // computed families fill at load with no network at all, and
        // could never be reached by any of them. Measured on 2026-12-06:
        // `ask 4cha.cif "what motifs does this have"` answered *nothing
        // loaded answers that* on a structure whose figure was coloured,
        // whose legend was titled, whose panel carried a row and whose
        // `select the catalytic triad` returned the right six residues.
        //
        // The fourth surface, and the fourth time one assumption — that a
        // family comes from a database, or answers in regions — was made
        // in a place that had no business making it.
        //
        // `.coordinates` already reads *"this structure's coordinates"*,
        // which is exactly true here and needs no new case. Sites as well
        // as regions, the way the selection engine has read them since
        // the §2 work.
        if let family = structure.motifSource,
           ComputedFamilies.isComputed(family) {
            let assigned = (structure.motifs ?? [:])
                .merging(structure.sites ?? [:]) { a, _ in a }
            var order: [String] = []
            for r in 0..<structure.residues.count {
                guard let m = assigned[r] else { continue }
                if !order.contains(m) { order.append(m) }
            }
            if !order.isEmpty {
                facts.append(Fact(
                    key: "family",
                    value: family + (ComputedFamilies.provenance(family)
                        .map { " · \($0)" } ?? ""),
                    source: .coordinates,
                    terms: ["family", "what family", "which family",
                            "fold", "what is this"]))
                facts.append(Fact(
                    key: "motifs.computed",
                    value: "\(order.count): " + order.joined(separator: ", "),
                    source: .coordinates,
                    terms: ["motif", "motifs", "which motifs",
                            "what motifs", "regions", "sites",
                            "catalytic triad", "triad", "cdr", "cdrs",
                            "g box", "g boxes", "selectivity filter",
                            "nr box"]))
            }
        }

        // A source that is still arriving is not absent, so it is taken
        // out of that list and reported as what it is.
        let stillComing = Set(pending.map { $0.lowercased() })
        let reallyAbsent = absent.filter { line in
            !stillComing.contains(where: { line.lowercased().contains($0) })
        }
        return StructureFacts(facts: facts, absent: reallyAbsent,
                              pending: pending)
    }

    /// **A SEQUENCE A READER CAN READ.**
    ///
    /// 6VXX's chain A is 1,273 residues, and answering "what is the
    /// sequence" with all of them puts 1,316 characters in a chat bubble
    /// 256 points wide — a wall of letters that pushes every other answer
    /// off the panel and that nobody reads in that form anyway.
    ///
    /// GAWP already has the surface for this: the sequence panel, with
    /// its ruler, its secondary structure and its B-factor row. So a long
    /// chain gets its length, its ends, and a pointer to where the whole
    /// thing is shown properly. A short one — a peptide, an inhibitor —
    /// is given in full, because for twenty residues the full answer IS
    /// the readable one.
    static let fullyShown = 80

    static func readable(_ text: String, chain: String) -> String {
        guard text.count > fullyShown else { return text }
        let head = text.prefix(30), tail = text.suffix(10)
        return "\(text.count) residues in chain \(chain), "
             + "\(head)…\(tail) — the sequence panel shows it in full, "
             + "with the ruler"
    }

    // MARK: - answering

    /// An answer and what it rests on.
    public struct Answer: Sendable, Equatable {
        public let fact: Fact
        /// How many of the question's words pointed here. A reader never
        /// sees it; it decides between two facts that both matched.
        public let strength: Int

        public init(fact: Fact, strength: Int) {
            self.fact = fact
            self.strength = strength
        }

        /// What the panel prints: the answer, then who said it.
        public var sentence: String {
            "\(fact.value)  — \(fact.source.label)"
        }
    }

    /// **THE WORDS THAT CARRY NO QUESTION.** Matching on them finds a fact
    /// for every sentence ever typed, which is the failure mode this whole
    /// file exists to avoid.
    static let ignored: Set<String> = [
        // `when`, `who` and `where` are NOT filler in this domain: they
        // are the only thing distinguishing "when was it deposited" from
        // "who deposited it", and discarding both made the first answer
        // with the second's list of names.
        "what", "which", "why", "how", "is", "are",
        "the", "this", "that", "a", "an", "of", "in", "for", "to", "and",
        "me", "my", "it", "its", "please", "tell", "give", "show", "list",
        "about", "can", "you", "i", "was", "were", "has", "have", "does",
        "do", "all", "any", "there", "here", "structure", "protein",
    ]

    /// **MATCH, OR SAY NOTHING.** No fuzzy fallback, no nearest fact, no
    /// best effort: a question whose words reach nothing returns nil and
    /// the caller refuses out loud. An index that always finds something
    /// is an index that is sometimes wrong and never says so.
    public func answer(_ question: String) -> Answer? {
        let asked = Set(question.lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init))
            .subtracting(Self.ignored)
        guard !asked.isEmpty else { return nil }
        // **"CYSTEINES" IS A QUESTION ABOUT CYSTEINE.** Marc's own example
        // is *"give me a list of all cysteines?"* and the fact is keyed on
        // the dictionary's singular, so the first version of this matched
        // nothing and refused — correctly by its own rule and uselessly in
        // fact. A trailing `s` is dropped as an ALTERNATIVE, never a
        // replacement: "waters" and "water" are both real terms here, and
        // so are "ps" and "p" in another index.
        let singular = Set(asked.compactMap { word -> String? in
            word.count > 3 && word.hasSuffix("s")
                ? String(word.dropLast()) : nil
        })
        let reachable = asked.union(singular)

        let lowered = question.lowercased()
        // How many facts carry each term, computed once per question.
        var frequency: [String: Int] = [:]
        for f in facts { for t in f.terms { frequency[t, default: 0] += 1 } }

        var best: Answer?
        for fact in facts {
            var strength = 0
            for term in fact.terms {
                // **A PHRASE IS ANYTHING THAT IS NOT ONE BARE WORD**, and
                // that includes a hyphen. Testing only for a space meant
                // `r-free` and `b-factor` were treated as single words,
                // compared against a question tokenised into `r`, `free`,
                // `b` and `factor` — so they could never match, and
                // "what is the r-free" was refused by a panel holding the
                // answer. Both are now phrase-matched against the raw
                // question.
                let isPhrase = term.contains(where: { !$0.isLetter && !$0.isNumber })
                var base = 0
                if isPhrase {
                    if lowered.contains(term) { base = 3 }
                } else if asked.contains(term) {
                    base = 2
                } else if reachable.contains(term) {
                    // Reached only by dropping a plural `s`, so it counts
                    // for less than a word the reader actually typed.
                    base = 1
                }
                guard base > 0 else { continue }
                // **A WORD CARRIED BY ONE FACT MEANS MORE THAN A WORD
                // CARRIED BY SIX.** Without this, "how many aromatic
                // residues" answered "370 polymer residues, 103 waters":
                // `aromatic` and `residues` scored alike and the earlier
                // fact won. That is the exact failure this file exists to
                // prevent — a different question answered confidently.
                let carriers = frequency[term] ?? 1
                strength += base * (carriers == 1 ? 3 : carriers == 2 ? 2 : 1)
            }
            guard strength > 0 else { continue }
            if strength > (best?.strength ?? 0) {
                best = Answer(fact: fact, strength: strength)
            }
        }
        return best
    }

    /// **WHAT A REFUSAL SHOULD SAY, AND WHAT IT MUST NOT IMPLY.**
    ///
    /// The first version answered *"what colour is the sky"* with "still
    /// to fetch: a UniProt entry, for the function, the organism and the
    /// gene" — which reads as a promise that fetching UniProt would answer
    /// it. A refusal that points at an irrelevant remedy is worse than a
    /// blank one: it sends someone to do work that cannot help, and when
    /// that work is done the question still fails, now mysteriously.
    ///
    /// So the two facts are stated separately and neither is dressed as
    /// the other: this panel does not compose answers, and these sources
    /// are not loaded.
    public func missing(for question: String) -> String {
        var line = "nothing loaded answers that. This panel reports only "
                 + "what a named source states and will not compose an "
                 + "answer; \(facts.count) facts are loaded"
        let kinds = Set(facts.map(\.source.label)).sorted()
        if !kinds.isEmpty {
            line += ", from \(kinds.joined(separator: " and "))"
        }
        line += "."
        // **STILL ARRIVING IS NOT MISSING.** Said first, because it is
        // the one a reader should act on by waiting rather than by
        // giving up.
        if !pending.isEmpty {
            line += " Still arriving: " + pending.joined(separator: ", ")
                  + " — ask again in a moment."
        }
        if !absent.isEmpty {
            // Stated as a separate fact about this session, NOT as an
            // answer to the question that was asked.
            line += " Separately, not loaded at all: "
                  + absent.joined(separator: "; ") + "."
        }
        return line
    }
}
