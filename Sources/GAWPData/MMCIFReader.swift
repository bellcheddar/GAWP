// mmCIF -> Structure.
//
// Every category this reads is optional in practice. Files from refinement
// programs, from the PDB's own "minimal" exports and from AlphaFold all omit
// different things, so the reader degrades rather than throws: a missing
// `pdbx_poly_seq_scheme` costs the unobserved-residue flags, not the load.
// The one hard requirement is `_atom_site`.

import Foundation

public enum MMCIFError: Error, CustomStringConvertible, Equatable {
    case noAtomSite
    case atomSiteMissingCoordinates

    public var description: String {
        switch self {
        case .noAtomSite: "file has no _atom_site category: no coordinates to read"
        case .atomSiteMissingCoordinates:
            "_atom_site is present but lacks Cartn_x/y/z"
        }
    }
}

public struct MMCIFReader {

    public init() {}

    public func read(contentsOf url: URL) throws -> Structure {
        try read(Data(contentsOf: url), id: url.deletingPathExtension().lastPathComponent)
    }

    public func read(_ data: Data, id fallbackID: String = "") throws -> Structure {
        let doc = try CIFDocument.parse(data)
        return try build(doc.first, fallbackID: fallbackID)
    }

    /// Builds a Structure from an already-parsed document. BinaryCIF decodes to
    /// the same document model, so both containers share one build path and
    /// cannot drift apart.
    public func read(_ doc: CIFDocument, fallbackID: String = "") throws -> Structure {
        try build(doc.first, fallbackID: fallbackID)
    }

    public func read(text: String, id fallbackID: String = "") throws -> Structure {
        let doc = try CIFDocument.parse(text)
        return try build(doc.first, fallbackID: fallbackID)
    }

    // MARK: -

    private func build(_ block: CIFDataBlock, fallbackID: String) throws -> Structure {
        guard let site = block["atom_site"], site.rowCount > 0 else {
            throw MMCIFError.noAtomSite
        }
        guard site.column("Cartn_x") != nil,
              site.column("Cartn_y") != nil,
              site.column("Cartn_z") != nil else {
            throw MMCIFError.atomSiteMissingCoordinates
        }

        let id = block["entry"]?.string("id", 0) ?? (block.name.isEmpty ? fallbackID : block.name)
        let title = block["struct"]?.string("title", 0)

        let entities = readEntities(block)
        let components = readComponents(block)
        let (assemblies, operations) = readAssemblies(block)

        // --- atoms, residues and chains in one pass over _atom_site ---
        //
        // Rows are grouped by (model, label_asym_id, label_seq_id/auth_seq_id,
        // ins_code). mmCIF guarantees atoms of one residue are contiguous in
        // practice, but not by dictionary rule, so the grouping key is compared
        // against the previous row rather than assumed.
        var atoms = AtomTable()
        atoms.reserve(site.rowCount)
        var residues: [Residue] = []
        var chains: [Chain] = []
        var names: [String] = []
        var nameIndex: [String: Int32] = [:]
        var models = Set<Int32>()

        func intern(_ n: String) -> Int32 {
            if let i = nameIndex[n] { return i }
            let i = Int32(names.count)
            names.append(n); nameIndex[n] = i
            return i
        }

        struct ResKey: Equatable {
            var model: Int32; var labelAsym: String; var authSeq: Int?
            var labelSeq: Int?; var ins: String?; var comp: String
        }
        struct ChainKey: Equatable { var model: Int32; var labelAsym: String }

        var currentRes: ResKey? = nil
        var resStartAtom = 0
        var currentChain: ChainKey? = nil
        var chainStartRes = 0
        var chainAuthAsym = ""
        var chainEntity = ""

        func closeResidue(_ k: ResKey, endAtom: Int) {
            residues.append(Residue(
                compID: k.comp, authSeqID: k.authSeq, labelSeqID: k.labelSeq,
                insCode: k.ins, chainIndex: chains.count, entityID: chainEntity,
                isObserved: true, atoms: resStartAtom..<endAtom))
        }
        func closeChain(endRes: Int) {
            guard let c = currentChain else { return }
            chains.append(Chain(authAsymID: chainAuthAsym, labelAsymID: c.labelAsym,
                                entityID: chainEntity, residues: chainStartRes..<endRes))
        }

        for r in 0..<site.rowCount {
            let model = Int32(site.int("pdbx_PDB_model_num", r) ?? 1)
            models.insert(model)

            let labelAsym = site.string("label_asym_id", r) ?? ""
            let authAsym = site.string("auth_asym_id", r) ?? labelAsym
            let comp = site.string("label_comp_id", r)
                ?? site.string("auth_comp_id", r) ?? "UNK"
            let authSeq = site.int("auth_seq_id", r)
            let labelSeq = site.int("label_seq_id", r)
            let ins = site.string("pdbx_PDB_ins_code", r)
            let entityID = site.string("label_entity_id", r) ?? ""

            let ck = ChainKey(model: model, labelAsym: labelAsym)
            if ck != currentChain {
                if let cr = currentRes { closeResidue(cr, endAtom: atoms.count); currentRes = nil }
                closeChain(endRes: residues.count)
                currentChain = ck
                chainStartRes = residues.count
                chainAuthAsym = authAsym
                chainEntity = entityID
            }

            let rk = ResKey(model: model, labelAsym: labelAsym, authSeq: authSeq,
                            labelSeq: labelSeq, ins: ins, comp: comp)
            if rk != currentRes {
                if let cr = currentRes { closeResidue(cr, endAtom: atoms.count) }
                currentRes = rk
                resStartAtom = atoms.count
            }

            // An altloc of "." means "no alternate", which is not the same as an
            // altloc literally named ".".
            let alt = site.value("label_alt_id", r)
            let altByte: UInt8 = {
                guard let s = alt?.string, let c = s.unicodeScalars.first, c.isASCII
                else { return 0 }
                return UInt8(c.value)
            }()

            let name = site.string("label_atom_id", r) ?? site.string("auth_atom_id", r) ?? ""
            atoms.x.append(site.float("Cartn_x", r) ?? 0)
            atoms.y.append(site.float("Cartn_y", r) ?? 0)
            atoms.z.append(site.float("Cartn_z", r) ?? 0)
            atoms.occupancy.append(site.float("occupancy", r) ?? 1)
            atoms.bFactor.append(site.float("B_iso_or_equiv", r) ?? 0)
            atoms.elementZ.append(Element.number(site.string("type_symbol", r)))
            atoms.altLoc.append(altByte)
            atoms.nameID.append(intern(name))
            atoms.residueIndex.append(Int32(residues.count))
            atoms.serial.append(Int32(site.int("id", r) ?? r + 1))
            atoms.modelNumber.append(model)
            atoms.isHetatm.append((site.string("group_PDB", r) ?? "ATOM") == "HETATM")
        }
        if let cr = currentRes { closeResidue(cr, endAtom: atoms.count) }
        closeChain(endRes: residues.count)

        // --- unobserved residues ---
        //
        // Splicing gaps into the residue list renumbers it, and the atom table
        // holds residue INDICES, so the remap must be applied to the atoms or
        // every atom silently points at its neighbour's residue.
        let (merged, remap) = merge(observed: residues, chains: &chains,
                                    scheme: block["pdbx_poly_seq_scheme"])
        residues = merged
        if let remap {
            for i in 0..<atoms.count {
                atoms.residueIndex[i] = remap[Int(atoms.residueIndex[i])]
            }
        }

        var structure = Structure(
            id: id, title: title, atoms: atoms, residues: residues, chains: chains,
            entities: entities, components: components, assemblies: assemblies,
            operations: operations, atomNames: names,
            modelNumbers: models.sorted())
        // `exptl.method` — one line in the file, and the difference between
        // knowing how a model was made and guessing from its B-factors.
        structure.method = ExperimentalMethod(
            cif: block["exptl"]?.string("method", 0))
        // **A PREDICTION IS RECOGNISED BY WHAT IT CARRIES, not by what it
        // lacks.** The absence of an `exptl` block used to mean "predicted",
        // which is true of AlphaFold and of every stripped or
        // pipeline-produced CIF as well -- so a crystal structure whose
        // `exptl` category had been removed opened coloured by pLDDT, with
        // an AlphaFold confidence legend over its own B-factors.
        //
        // These are the ModelArchive quality categories. CHECKED AGAINST A
        // REAL AFDB FILE rather than from memory: AF-Q9NPD8.cif carries
        // `_ma_qa_metric`, `_ma_qa_metric_global`, `_ma_qa_metric_local`,
        // `_ma_model_list` and `_ma_data`, and states no `_exptl` at all.
        // Positive evidence, so a file carrying them is a prediction however
        // its `exptl` block reads; a file carrying neither is UNKNOWN.
        if structure.method == .unknown || structure.method == .other {
            let predicted = ["ma_qa_metric", "ma_qa_metric_global",
                             "ma_qa_metric_local", "ma_model_list"]
            if predicted.contains(where: { block[$0] != nil }) {
                structure.method = .predicted
            }
        }
        // **THE CELL AND THE SPACE GROUP, which nothing read.**
        //
        // `SYMMETRY_MAPS.md` §1.1 lists crystallographic symmetry among the
        // three sources, and its whole input was being dropped on the floor:
        // `operations` holds `pdbx_struct_oper_list`, which is the ASSEMBLY
        // operators, and `_cell` and `_symmetry` were never touched.
        //
        // Read as the file states them, with no derived operators — every
        // committed crystal fixture gives a cell and a group NAME and none
        // gives its operators, so expanding a name into operators is a table
        // GAWP would have to carry, and writing one from memory is the
        // plausible-wrong-answer R2 forbids where it matters most.
        //
        // **ALL SIX OR NOTHING.** A partial cell is worse than none: it
        // would read as a cell and be wrong in one axis, and §3's rule is
        // that a measurement carries its criteria — half a cell carries a
        // false one.
        // `CIFCategory` gives `float`; the cell is kept as `Double` because
        // it is arithmetic input rather than a coordinate, and widening a
        // Float the file wrote is lossless.
        if let c = block["cell"],
           let a = c.float("length_a", 0),
           let b = c.float("length_b", 0),
           let cc = c.float("length_c", 0),
           let al = c.float("angle_alpha", 0),
           let be = c.float("angle_beta", 0),
           let ga = c.float("angle_gamma", 0) {
            structure.cell = UnitCell(a: Double(a), b: Double(b),
                                      c: Double(cc), alpha: Double(al),
                                      beta: Double(be), gamma: Double(ga))
        }
        // The `?` mmCIF writes for "not stated" is a value, not a name, and
        // storing it would put a question mark in the badge.
        if let g = block["symmetry"]?.string("space_group_name_H-M", 0),
           g != "?", g != ".", !g.isEmpty {
            structure.spaceGroupName = g.trimmingCharacters(in: .whitespaces)
        }
        // **THE SITE RECORDS, which nothing read either.** `_struct_site` is
        // the depositor's own answer to "what is the binding site", and GAWP
        // had only its own distance sweep. See `DepositedSites`.
        // **THE HEADER, read from categories this reader used to walk
        // past.** See `PDBHeader`: a `var` with a nil default for the same
        // reason `method` and `depositedSites` are, so every other way of
        // building a `Structure` keeps working and simply has none.
        structure.header = PDBHeader.read(block)
        structure.depositedSites = DepositedSites.read(
            block, residues: structure.residues, chains: structure.chains)

        // **THE UNIPROT MAPPING THE FILE ALREADY CARRIES.** Read here for
        // the same reason as the motifs below: every mmCIF load funnels
        // through this function, and wiring it at a caller would be this
        // project's commonest defect by construction. See
        // `Structure.fileMapping` and `SiftsMapping.fromStructRef`.
        structure.fileMapping = Self.readStructRef(block, pdbID: structure.id)

        // **THE SEQUENCE-COMPUTED MOTIFS, AT THE ONE PLACE EVERY LOAD
        // REACHES.** `FamilyMotifs` needs no network, so it belongs on the
        // build path rather than beside a fetch: every reader funnels
        // through here or through `PDBReader`, and wiring it at a caller
        // would be this project's commonest defect by construction —
        // `gawp-cli` alone loads structures at eight call sites, three of
        // which bypass `StructureFile.read`.
        //
        // A network source still wins: `MotifPrecedence` ranks `KLIFS` and
        // `GPCRdb` above these, and the app overwrites `motifs` with the
        // winner when a fetch lands. This is the answer when nothing was
        // asked, which is every CLI run and every air-gapped session.
        if let (family, map) = FamilyMotifs.assignment(in: structure) {
            let split = MotifRegions.split(map, in: structure)
            structure.motifs = split.regions.isEmpty ? nil : split.regions
            structure.sites = split.sites.isEmpty ? nil : split.sites
            // **REGIONS OR SITES.** This read `!split.regions.isEmpty`,
            // and every family that existed then answered in runs of
            // three or more, so it was right on all four. The
            // charge-relay triad is three residues that are not
            // adjacent: `MotifRegions.split` sends all three to `sites`,
            // correctly, and this line then left `motifSource` nil. The
            // selection engine still answered, because it resolves
            // against motifs MERGED with sites — so the family was
            // selectable, and nameless. No chip row, no legend title,
            // and `ComputedFamilies.isComputed(nil)` false.
            //
            // One assumption — that a family answers in regions — in
            // THREE places: the engine had it right, the panel did not,
            // and neither did this. Found by a test that asserted the
            // source name rather than the residues.
            if !split.regions.isEmpty || !split.sites.isEmpty {
                structure.motifSource = family
            }
        }
        return structure
    }

    // MARK: - categories

    /// `_struct_ref` + `_struct_ref_seq` → the file's own UniProt mapping.
    ///
    /// **THE TWO CATEGORIES ARE A JOIN AND HAVE TO BE READ AS ONE.**
    /// `_struct_ref` says which database and which accession; only
    /// `_struct_ref_seq` says which residues. Reading either alone gives an
    /// accession with no ranges or ranges with no idea which database they
    /// are in — and `db_name` is `PDB`, `NOR` and `GB` as often as `UNP`,
    /// so ranges taken without the join can be keyed on a PDB id.
    ///
    /// `ref_id` is the join column. A file with a single reference writes
    /// both categories in the bare tag/value form rather than a `loop_`,
    /// which `CIFDataBlock` already presents as a one-row category, so
    /// nothing here needs to care which form it was.
    static func readStructRef(_ b: CIFDataBlock, pdbID: String)
        -> SiftsMapping? {
        guard let r = b["struct_ref"], let q = b["struct_ref_seq"] else {
            return nil
        }
        var refs: [(id: String, db: String?, code: String?,
                    accession: String?, entity: String?)] = []
        for i in 0..<r.rowCount {
            refs.append((id: r.string("id", i) ?? "\(i + 1)",
                         db: r.string("db_name", i),
                         code: r.string("db_code", i),
                         accession: r.string("pdbx_db_accession", i),
                         entity: r.string("entity_id", i)))
        }
        var segs: [(refID: String?, chain: String?,
                    labelStart: Int?, labelEnd: Int?,
                    authorStart: Int?, authorEnd: Int?,
                    dbStart: Int?, dbEnd: Int?)] = []
        for i in 0..<q.rowCount {
            segs.append((refID: q.string("ref_id", i),
                         chain: q.string("pdbx_strand_id", i),
                         // `seq_align_beg` is the index into the entity's own
                         // sequence, which IS `label_seq_id`. The mapping is
                         // held in the label frame for the reason
                         // `SiftsSegment` gives: author numbers are absent
                         // for unobserved residues and need not be ordered.
                         labelStart: q.int("seq_align_beg", i),
                         labelEnd: q.int("seq_align_end", i),
                         authorStart: q.int("pdbx_auth_seq_align_beg", i),
                         authorEnd: q.int("pdbx_auth_seq_align_end", i),
                         dbStart: q.int("db_align_beg", i),
                         dbEnd: q.int("db_align_end", i)))
        }
        return SiftsMapping.fromStructRef(refs: refs, segs: segs,
                                          pdbID: pdbID)
    }

    private func readEntities(_ b: CIFDataBlock) -> [String: StructureEntity] {
        var seqs: [String: String] = [:]
        var kinds: [String: PolymerKind] = [:]
        if let p = b["entity_poly"] {
            for r in 0..<p.rowCount {
                guard let e = p.string("entity_id", r) else { continue }
                if let s = p.string("pdbx_seq_one_letter_code_can", r)
                    ?? p.string("pdbx_seq_one_letter_code", r) {
                    seqs[e] = s.filter { !$0.isWhitespace }
                }
                // The same row already being read for its sequence states
                // the polymer kind, and it was being discarded.
                kinds[e] = PolymerKind(cif: p.string("type", r))
            }
        }
        var out: [String: StructureEntity] = [:]
        guard let e = b["entity"] else { return out }
        for r in 0..<e.rowCount {
            guard let id = e.string("id", r) else { continue }
            out[id] = StructureEntity(id: id,
                             type: EntityType(cif: e.string("type", r)),
                             description: e.string("pdbx_description", r),
                             sequence: seqs[id],
                             polymerKind: kinds[id])
        }
        return out
    }

    private func readComponents(_ b: CIFDataBlock) -> [String: ComponentRef] {
        var out: [String: ComponentRef] = [:]
        guard let c = b["chem_comp"] else { return out }
        for r in 0..<c.rowCount {
            guard let id = c.string("id", r) else { continue }
            out[id] = ComponentRef(
                id: id, type: c.string("type", r),
                name: c.string("name", r),
                formula: c.string("formula", r),
                // The entry's own weight. See `ComponentRef.formulaWeight`:
                // stated in every file that names a component and read by
                // nothing until the ligand card.
                formulaWeight: c.value("formula_weight", r)?.double)
        }
        return out
    }

    private func readAssemblies(_ b: CIFDataBlock)
        -> ([Assembly], [String: SymmetryOperation]) {
        var ops: [String: SymmetryOperation] = [:]
        if let o = b["pdbx_struct_oper_list"] {
            for r in 0..<o.rowCount {
                guard let id = o.string("id", r) else { continue }
                var m = [Float](repeating: 0, count: 12)
                var ok = true
                for i in 0..<3 {
                    for j in 0..<3 {
                        guard let v = o.float("matrix[\(i+1)][\(j+1)]", r) else { ok = false; break }
                        m[i * 4 + j] = v
                    }
                    if let t = o.float("vector[\(i+1)]", r) { m[i * 4 + 3] = t }
                }
                ops[id] = SymmetryOperation(id: id, type: o.string("type", r),
                                            matrix: ok ? m : SymmetryOperation.identity.matrix)
            }
        }
        var gens: [String: [AssemblyGen]] = [:]
        if let g = b["pdbx_struct_assembly_gen"] {
            for r in 0..<g.rowCount {
                guard let aid = g.string("assembly_id", r) else { continue }
                let asyms = (g.string("asym_id_list", r) ?? "")
                    .split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }
                gens[aid, default: []].append(
                    AssemblyGen(asymIDs: asyms,
                                operExpression: g.string("oper_expression", r) ?? "1"))
            }
        }
        var out: [Assembly] = []
        if let a = b["pdbx_struct_assembly"] {
            for r in 0..<a.rowCount {
                guard let id = a.string("id", r) else { continue }
                out.append(Assembly(id: id, details: a.string("details", r),
                                    oligomericCount: a.int("oligomeric_count", r),
                                    gens: gens[id] ?? []))
            }
        } else if !gens.isEmpty {
            // Some files carry _gen without the parent category.
            for (id, g) in gens.sorted(by: { $0.key < $1.key }) {
                out.append(Assembly(id: id, details: nil, oligomericCount: nil, gens: g))
            }
        }
        return (out, ops)
    }

    // MARK: - unobserved residues

    /// Splices sequence-declared but unobserved residues into the residue list.
    ///
    /// `pdbx_poly_seq_scheme` lists every residue of every polymer entity and
    /// sets `pdb_mon_id` to `?` where nothing was modelled. That is the only
    /// place the information appears, and it is the difference between "this
    /// loop is disordered" and "this construct lacks these residues" — a
    /// distinction `ANNOTATION.md`'s model-honesty layer depends on.
    /// Returns the new residue list and, when it differs from the input, a map
    /// from old residue index to new.
    private func merge(observed: [Residue], chains: inout [Chain],
                       scheme: CIFCategory?) -> ([Residue], [Int32]?) {
        guard let s = scheme, s.rowCount > 0 else { return (observed, nil) }

        // Gather the scheme's declared residues per label chain, in order.
        var declared: [String: [(seq: Int, comp: String, authSeq: Int?, ins: String?)]] = [:]
        for r in 0..<s.rowCount {
            guard let asym = s.string("asym_id", r), let seq = s.int("seq_id", r) else { continue }
            let comp = s.string("mon_id", r) ?? "UNK"
            let modelled = s.value("pdb_mon_id", r)?.string != nil
            if modelled { continue }   // present in `observed` already
            declared[asym, default: []].append(
                (seq, comp, s.int("auth_seq_num", r) ?? s.int("pdb_seq_num", r),
                 s.string("pdb_ins_code", r)))
        }
        guard !declared.isEmpty else { return (observed, nil) }

        // Rebuild residues chain by chain, inserting gaps at their sequence
        // positions, and rewrite each chain's residue range as we go.
        var out: [Residue] = []
        out.reserveCapacity(observed.count + declared.values.reduce(0) { $0 + $1.count })
        var newChains: [Chain] = []
        newChains.reserveCapacity(chains.count)
        var remap = [Int32](repeating: 0, count: observed.count)

        for (ci, chain) in chains.enumerated() {
            let start = out.count
            var gaps = declared[chain.labelAsymID] ?? []
            gaps.sort { $0.seq < $1.seq }
            var gi = 0
            let members = observed[chain.residues]

            func flushGaps(before seq: Int?) {
                while gi < gaps.count, seq == nil || gaps[gi].seq < seq! {
                    let g = gaps[gi]; gi += 1
                    out.append(Residue(
                        compID: g.comp, authSeqID: g.authSeq, labelSeqID: g.seq,
                        insCode: g.ins, chainIndex: ci, entityID: chain.entityID,
                        isObserved: false, atoms: 0..<0))
                }
            }
            for (offset, r) in members.enumerated() {
                flushGaps(before: r.labelSeqID)
                remap[chain.residues.lowerBound + offset] = Int32(out.count)
                out.append(Residue(
                    compID: r.compID, authSeqID: r.authSeqID, labelSeqID: r.labelSeqID,
                    insCode: r.insCode, chainIndex: ci, entityID: r.entityID,
                    isObserved: r.isObserved, atoms: r.atoms))
            }
            flushGaps(before: nil)
            newChains.append(Chain(authAsymID: chain.authAsymID,
                                   labelAsymID: chain.labelAsymID,
                                   entityID: chain.entityID,
                                   residues: start..<out.count))
        }
        chains = newChains
        return (out, remap)
    }
}

/// Reads a structure file whatever format it is in.
///
/// IN THE MODEL, NOT THE APP. `MMCIFReader.read(contentsOf:)` handles text
/// mmCIF and nothing else; `BinaryCIFReader` has always handled `.bcif` and
/// produced the same `Structure`. Nothing dispatched between them, so a
/// `.bcif` — a format the app's Info.plist *declared support for* — came back
/// as "could not be read", blaming a perfectly good file.
///
/// The dispatch lives here rather than in the app for the reason
/// `AppSurfaceTests` already insists on: the app decides nothing the models
/// already decide. It also makes the choice testable, which it could not be
/// inside an executable target that no test can import.
public enum StructureFile {

    /// Extensions this can read, as the Info.plist should declare them.
    ///
    /// Stated once, so a document type and a reader cannot drift apart. There
    /// is deliberately no `pdb`: GAWP has no legacy-PDB reader, and the
    /// `fixtures/pdb/` directory holds mmCIF — the name is the entry source,
    /// not the format.
    /// **LEGACY PDB IS HERE TOO, and that is Marc's correction.**
    ///
    /// This read `["cif", "mmcif", "bcif"]` while the app's empty state
    /// offered `.pdb` and the support page listed it, so a dropped `.pdb`
    /// answered "could not be read". His instruction: *"this is currently
    /// the standard alongside the new mmCIF, so make sure it is fully
    /// supported throughout."* The PDB has served mmCIF as its primary
    /// format since 2014 and every crystallographer's directory is still
    /// full of `.pdb`.
    ///
    /// `.ent` is the same format under the name the PDB's own archive uses.
    public static let readableExtensions =
        ["cif", "mmcif", "bcif"] + PDBReader.readableExtensions

    /// Reads `url`, choosing the reader by extension.
    ///
    /// Binary CIF is detected by extension rather than by sniffing the first
    /// bytes, because a MessagePack map and a text CIF are told apart reliably
    /// by either and the extension is what the file chooser and the Finder
    /// already agree on.
    public static func read(contentsOf url: URL) throws -> Structure {
        let ext = url.pathExtension.lowercased()
        if ext == "bcif" {
            return try BinaryCIFReader().read(contentsOf: url)
        }
        if PDBReader.readableExtensions.contains(ext) {
            return try PDBReader.read(contentsOf: url)
        }
        return try MMCIFReader().read(contentsOf: url)
    }
}
