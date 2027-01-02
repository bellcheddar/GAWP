/// GRAMMAR.md §4 — the closed verb set. `work on` is deliberately absent: it is
/// input-only and expanded away by the canonicaliser (§7.3).
public enum Verb: String, CaseIterable, Sendable, Equatable {
    case load, show, hide, colour, select, call, measure, align, unalign
    case compare, label, lookAt, spin, compute, export, reResolve
    /// `sharpen the map by −50 Å²` and `slice the map through ATP`
    /// (SYMMETRY_MAPS.md §2.3, "Further verbs").
    case sharpen, slice
    // STYLE.md §11's grammar delta states it outright: `verbs += "use"
    // style-sheet`. Twentieth verb, added the same way `sharpen` and `slice`
    // came from SYMMETRY_MAPS.md and `annotate` from ANNOTATION.md — the
    // count is corrected in GRAMMAR.md's decision log rather than a spec's
    // own example being left unparseable (R1).
    case use
    /// `annotate the catalytic triad as "the nucleophile elbow"`
    /// (ANNOTATION.md §2, layer ④).
    ///
    /// Layer ④ is the one that has nowhere else to live: *"a structural
    /// biologist's most valuable annotations are the ones they worked out
    /// themselves, and no existing tool gives them anywhere to live except a
    /// lab-book photo."* Making it a VERB rather than a side panel is what
    /// makes it versioned, frozen and exportable — because §1 then carries it
    /// in the script with everything else.
    case annotate
    /// **THE CAMERA, SAYABLE.** `turn the view 90 degrees about y`.
    ///
    /// Marc ruled on this on 2026-11-25, answering a question the grammar
    /// had never been asked: measured first, there was **no `view` verb in
    /// the language at all** — `view from the front`, `set the view to
    /// front` and `orbit the view by 30 degrees` were all refused, and only
    /// `look at NOUN` and `spin` recorded anything about the camera. So a
    /// saved script reproduced every part of a figure EXCEPT the
    /// orientation the author was looking at, which for a binding-site
    /// figure is the figure. §1 promises a script that regenerates the
    /// picture; for orientation it could not keep that promise.
    ///
    /// **NOT `spin`.** `spin` animates — §4 gives it `[for N seconds]` —
    /// and a one-off rotation that borrowed the animation verb would make
    /// `spin about y` mean two different things depending on whether a
    /// duration followed. One new verb is cheaper to read than one
    /// overloaded one.
    case turn
    /// **THE CAMERA'S CENTRE AND ITS SCALE, SAYABLE.** `pan the view to
    /// 12.3 4.5 -6.7` and `zoom the view to 19.8 angstroms`.
    ///
    /// Added 2026-11-26 on Marc's instruction, closing the gap
    /// `INTERFACE.md` had recorded rather than fixed: *"a pan and a zoom are
    /// still exempt, because the language has no sentence for either …
    /// a figure's centring and scale still do not travel in its script"*.
    /// The visible symptom was that a zoom was silently discarded by the
    /// next statement, because `applyCamera` rebuilds the camera from the
    /// script and the script did not know the zoom had happened.
    ///
    /// ABSOLUTE, like `turn`'s net angle and for the same reason: a
    /// relative `pan by` would accumulate one line per gesture, and
    /// replaying a script would land somewhere else.
    case pan
    case zoom
    /// **SEPARATE OBJECTS, 2027-01-01.** Marc's decision of that day, on
    /// the eight corpus sentences that split a structure by chain, tile
    /// what was split and combine it again: build objects, as the other
    /// programs have, each a thing with its own place.
    ///
    /// `split atoms by chain` makes an object of each chain in what it
    /// names. `tile` gives each object a place of its own on a grid.
    /// `combine` makes them one again, where the file has them. An object
    /// is still addressed by what it is — `chain E` — so no name is made
    /// that a later line could depend on and a deleted line could orphan
    /// (§7.3).
    case split
    case tile
    case combine
    /// **THE DEPTH SLAB, 2026-12-17.** `clip the view to 12 angstroms` — the
    /// front-to-back thickness of what is drawn, centred on the camera's
    /// target.
    ///
    /// Marc's first item of the day asked for *"translation, zoom, clipping,
    /// and better navigation overall"*. Translation and zoom already had
    /// sentences; clipping had no state at all, because `nearPlane` and
    /// `farPlane` are derived from the framed extent and `zoom(factor:)`
    /// rewrites both.
    ///
    /// ABSOLUTE, like `pan` and `zoom` and for their reason: a relative
    /// `clip by` would accumulate a line per scroll notch, and replaying a
    /// script would end at a different thickness.
    ///
    /// **NO POSITION, because `pan the view to x y z` already is one.** The
    /// slab is centred on the target, so moving the target along the view
    /// axis moves the slab through the molecule. See `Camera.Slab` for why
    /// an `offset` was written and then removed.
    ///
    /// **AND `look at` CLEARS IT** — Marc's ruling `slabOnLookAt: "clear"`.
    /// That is a deletion of this line, not a second statement: §1 makes
    /// removing a state a deletion, and a `clip` line left in the script
    /// after a re-frame would put the new subject behind a plane.
    case clip
    /// `save the view as closed`, recalled by `use the closed view`.
    ///
    /// Recall deliberately reuses `use`, which already names a thing the
    /// author made: `use the Elora style`. A second new verb for recall
    /// would have been a word for something the language could already say.
    case save
    /// **`count the waters`, `how many chains are there` — A QUESTION, NOT A
    /// STATEMENT ABOUT THE FIGURE.**
    ///
    /// Marc chose it from fable's E.7 list on 2026-11-27: *"the kind of
    /// thing you ask a viewer twenty times a day"*. Until today the only
    /// way to get a number out of GAWP was to select something and read the
    /// halo's own count off the margin, which means changing the figure to
    /// ask a question about it.
    ///
    /// **IT IS NOT WRITTEN INTO THE SCRIPT**, and that is the one design
    /// decision in it. §1 forbids a visible state change without a
    /// statement; a count changes nothing, and a figure's script is a
    /// recipe for the figure. A question asked about the figure is not part
    /// of it, and twenty questions would otherwise leave twenty lines that
    /// redraw nothing on reload. `CommandLayer.run` answers it and does not
    /// apply it — see `Card.body.note`.
    ///
    /// It parses, renders and round-trips like any other statement, so a
    /// `.gawp` file MAY carry one: `gawp-cli run` then reports the number,
    /// which is how a script documents its own figure.
    case count
    /// **`mutate residue 45 of chain A to alanine` — THE ONE VERB THAT
    /// CHANGES COORDINATES.**
    ///
    /// Marc picked it off fable's E.7 list on 2026-11-27 and ruled on how:
    /// ideal geometry at the commonest rotamer, rotated to avoid a clash.
    ///
    /// Everything else in the language leaves the file's atoms alone —
    /// `compute hydrogens` says so outright: *"placed, not added, because a
    /// figure whose coordinates changed without a `load` behind it is one
    /// the script cannot regenerate"*. A mutation is allowed to because it
    /// HAS a statement behind it, and the construction is deterministic, so
    /// replaying the script gives the same atoms. A mutation that was not
    /// deterministic would break §1's bargain rather than use it.
    ///
    /// See `Mutation` for what it is not: no minimisation, no backbone
    /// change, no repacking of the neighbours.
    case mutate

    /// **A CHAIN CALLED SOMETHING ELSE**, 2027-01-01: `rename chain I to
    /// chain P`. And **ITS RESIDUES NUMBERED FROM SOMEWHERE ELSE**:
    /// `renumber chain I from 1`.
    ///
    /// Neither moves an atom. They are verbs, and statements in the
    /// script, for `mutate`'s reason: what a reader types to reach a
    /// residue, what a label prints and what an exported file carries
    /// all change, and a figure whose script did not say so could not be
    /// rebuilt from it. They are replayed from the file with the other
    /// statements that change the structure (`MutationDispatch`), so a
    /// renaming holds for the whole script and not from its line down.
    ///
    /// What the file is known by elsewhere does not change: see
    /// `Renaming` in GAWPData.
    case rename
    case renumber

    /// **VERBS WHOSE OBJECT IS NOT A SET OF ATOMS**, so resolving it as a
    /// selection and reporting the result is answering a question nobody
    /// asked.
    ///
    /// **THIS EXISTED AS THREE COPIES AND THEY DID NOT AGREE.** The list
    /// lived in `UnappliedStatements.forEmptyResolution`, in the app's
    /// `explainEmptyResult` and in `atomsAffected`, and its own comment said
    /// "the two must agree — which is an argument for this function existing
    /// rather than a third copy being written later". A third copy was
    /// written later, and then the camera's four verbs were added to none of
    /// them.
    ///
    /// Measured in the app on 2026-11-27, with every one of these working:
    ///
    ///     turn the view 90 degrees about y   changed nothing: 'the view' is
    ///                                        not an atom selection
    ///     pan the view to 1 2 3              `pan` is not applied in the
    ///                                        viewport — it runs in a script
    ///     zoom the view to 48 angstroms      (both of the above)
    ///     save the view as closed            changed nothing: …
    ///
    /// Four camera statements, five false reports, in the one place the user
    /// reads. The figure was right and the app said it was not — which is
    /// R2's "plausible wrong answer" pointed at the reader instead of the
    /// data, and the inverse of the defect the reporter exists to catch.
    ///
    /// `compute` and `measure` name a KIND, `load` a file, `use` a style
    /// sheet, `annotate` a label's target, the four camera verbs the camera,
    /// and `count` asks a question whose answer of zero is an answer. The
    /// rest take a selection and must keep being reported.
    public var objectIsNotAnAtomSelection: Bool {
        switch self {
        case .compute, .measure, .use, .load, .align, .unalign, .compare,
             .export, .spin, .reResolve,
             // `clip` names the camera, not a selection — the fifth camera
             // verb and the same answer as the other four.
             .turn, .save, .pan, .zoom, .clip,
             // `tile` and `combine` name no atoms: they act on the
             // objects a `split` made. `split` does name atoms.
             .tile, .combine,
             // **`rename` AND `renumber` NAME ATOMS, BY THEIR OLD NAME.**
             // A renaming holds for the whole script, so by the time this
             // is asked `chain I` is chain P and resolving the statement's
             // own object reports a dead end in the one line that cannot
             // have one. `MutationDispatch` says what each did, and says
             // so when it named nothing.
             .rename, .renumber,
             .count:
            return true
        case .show, .hide, .colour, .select, .label, .call, .lookAt,
             .sharpen, .slice, .annotate,
             // **`mutate` NAMES A RESIDUE**, so it is a selection and must
             // keep being reported: `mutate residue 999 of chain A to
             // alanine` resolving to nothing is exactly the dead end the
             // reporter exists for, and a mutation that silently touched no
             // atoms would be the worst of them.
             .mutate,
             // `split the ligand by chain` naming nothing is a dead end
             // too.
             .split:
            return false
        }
    }

    public var canonical: String {

        switch self {
        case .lookAt: return "look at"
        case .count: return "count"
        case .mutate: return "mutate"
        case .reResolve: return "re-resolve"
        default: return rawValue
        }
    }
}

public enum Entity: String, Sendable, Equatable, CaseIterable {
    case atoms, residues, chains, sidechains, backbone
    case protein, ligand, water, hydrogens, metals
    /// **EVERY HETATM RECORD**, which nothing could say before.
    ///
    /// PyMOL's `hetatm` and ChimeraX's `~protein & ~nucleic` both mean this,
    /// and GAWP had no word for it: `the ligand` deliberately excludes
    /// water, metals and the crystallisation additives, so `hide
    /// heteroatoms` — a sentence that clears everything but the polymer in
    /// one line — had to be written as three. Fable found the gap in the
    /// noun table; `hide heteroatoms` was parsing as the literal name
    /// "heteroatoms" and selecting nothing.
    case heteroatoms = "heteroatoms"
    /// **EVERY NON-POLYMER COMPONENT EXCEPT WATER**, which is what a
    /// structural biologist means by "the small molecules".
    ///
    /// Marc, 2026-11-29: *"All small molecules, ligands, co-factors and
    /// crystallization components should load as sticks by default unless
    /// instructed otherwise."* That set had no word in this grammar and
    /// could not be said in one line:
    ///
    ///   * `heteroatoms` is every HETATM, which INCLUDES the water — and a
    ///     hundred ordered waters drawn as sticks is a white hedge where the
    ///     figure was;
    ///   * `the ligand` deliberately excludes water, metals AND the
    ///     crystallisation additives, so it is a third of what he asked for.
    ///
    /// So this is `heteroatoms` minus the solvent: the ligand, the
    /// co-factors, the ions and the glycerol-and-sulfate chemistry that came
    /// out of the drop. It is the set a default style wants, because it is
    /// everything the polymer styles cannot draw and the reader still needs
    /// to see.
    case smallMolecules = "the small molecules"
    /// **A §6 FROZEN TERM, not a synonym for `the ligand`.**
    ///
    /// It was a synonym until 2026-11-26, which is right in a one-ligand
    /// figure and wrong in exactly the structures anyone says the word
    /// about: on a kinase with ATP bound it selected the ATP, and ATP is
    /// not a cofactor by PDBe's published list. No viewer defines the word
    /// — PyMOL, ChimeraX and Mol* were all checked — so the resolver
    /// matches the structure's own ligands against that list, resolves when
    /// exactly one matches, and PROPOSES the candidates when several do
    /// rather than picking one. §6 then requires the answer to be frozen
    /// into the script, so a published figure does not change meaning when
    /// the database is updated.
    case cofactor = "the cofactor"
    /// DNA or RNA. `GRAMMAR.md` §5 listed no nucleic-acid entity at all, so
    /// the grammar could not say "the DNA" — and `the protein` matched any
    /// polymer, which meant it matched the DNA instead. A viewer that cannot
    /// name nucleic acid cannot make a figure of a protein–DNA complex, which
    /// is a large share of structural biology. Added to §5 and recorded in
    /// §14, the way `FORMAT` was.
    case nucleicAcid = "the nucleic acid"
    /// **THE FOUR NOUNS OF 2026-12-18** — Marc's ruling `nouns: all-four`,
    /// on the gap the vocabulary matrix found: a structural biologist had
    /// no word for the bases, the sugars, the glycans or the lipids, and
    /// each phrase parsed as a NAME (the way `call that the rim` makes one)
    /// and then refused at resolution with *nothing in this structure is
    /// called 'the bases'*. Loud, and in the right place — which is why
    /// this was a language decision rather than a defect.
    ///
    /// **EACH RESOLVES MECHANICALLY**, which is the condition the ruling
    /// was chosen on: none of the four needs a judgement call at
    /// resolution, so none of them is a §6 vague term and none needs a
    /// freeze.
    ///
    ///   * `the bases` and `the sugars` split a nucleotide by ATOM NAME.
    ///     The sugar's atoms are the primed ones (`C1'`…`O4'`), the
    ///     phosphate's are `P` and `OP1`/`OP2`, and the base is what is
    ///     left. That partition is the nucleotide's own chemistry and is
    ///     exact, not a heuristic.
    ///   * `the glycans` reads the PDB's own per-component marking:
    ///     `_chem_comp.type` says `D-saccharide, beta linking` for NAG and
    ///     `D-saccharide, alpha linking` for GLC, in the file. Branched
    ///     entities and saccharide polymers count too, so a glycan reaches
    ///     this noun however the depositor modelled it.
    ///   * `the lipids` is the one with no marking in the file at all —
    ///     the PDB classes CLR and PLM as `non-polymer`, exactly like a
    ///     drug — so it is a NAMED LIST, and its limit is stated where the
    ///     list is.
    ///
    /// Articled, like `the disulfides` and `the small molecules`: a named
    /// set of a kind of thing carries the article in this grammar, and the
    /// bare hierarchy words (`atoms`, `residues`, `chains`) do not.
    case bases = "the bases"
    case sugars = "the sugars"
    case glycans = "the glycans"
    case lipids = "the lipids"
    case helices, sheets, loops, interface, pocket
    /// **THE HOLLOWS INSIDE THE POLYMER**, 2027-01-01: the residues that
    /// line a place a 1.4 Å probe fits in and cannot leave. `find the
    /// cavities in the protein` was a selection of a thing CALLED "the
    /// cavities", and `the pocket` with nothing bound declined for want
    /// of this. See `Cavities` in GAWPData, which says what is and is
    /// not one: a groove open to the outside is not.
    case cavities = "the cavities"
    /// **THE CRYSTAL COPIES AROUND THIS ONE** — `SYMMETRY_MAPS.md` §1.3.
    ///
    /// **NOT AN ATOM SELECTION, and that is the whole of its design.** §1.2
    /// is explicit that instances are an orthogonal axis rather than a third
    /// hierarchy level: a mate is a transform plus a label, never a new
    /// structure and never atoms of its own. So `select the symmetry mates`
    /// is refused by name and `show the symmetry mates` sets a scene
    /// property, exactly as `colour the background in …` does.
    ///
    /// §1.5 says what the word is for, and it is not showing mates as an end
    /// in itself: "is this interface real?" and "is my ligand at a crystal
    /// contact?" are the two daily questions, and both start from seeing
    /// which copies come near this one.
    case symmetryMates = "the symmetry mates"
    /// **DISULPHIDE BRIDGES**, found by geometry.
    ///
    /// `select the disulfides` parsed as a literal name before today and
    /// selected nothing. PyMOL has `ss`-style selectors for secondary
    /// structure but no disulphide keyword either; ChimeraX has
    /// `disulfide`. A crystallographer asks for them constantly — they are
    /// the first thing you check in a new fold — and GAWP could not say the
    /// word.
    case disulfides = "the disulfides"
    /// **THE ATOMS A HYDROGEN BOND IS MADE WITH, AND THE CARBOXYLATES**,
    /// 2026-12-31. PyMOL has `donors` and `acceptors` and the reader
    /// already turned them into these words; nothing resolved them, and
    /// as literal names they could not stand on the right of an `and`
    /// (“select the donors and the acceptors”).
    case donors = "the donors"
    case acceptors = "the acceptors"
    case carboxylates = "the carboxylates"
    /// **THE CHAIN ENDS.** `the N terminus` and `the C terminus`, which
    /// every figure of a construct labels and which had no spelling.
    case nTerminus = "the N terminus"
    case cTerminus = "the C terminus"
    case structures, predictions, models, frames, seeds, classes, both
    /// A volume. SYMMETRY_MAPS.md §2.3 writes `show the map within 2 Å of ATP`
    /// and `colour the map by local resolution`, so `the map` has to be a noun
    /// that accepts filters and property ramps — which only an entity can be.
    /// As a bare literal it could take neither.
    case map
    /// **THE DIFFERENCE MAP IS A DIFFERENT MAP, 2026-12-12.**
    ///
    /// `show the difference map` used to canonicalise to `show the map`:
    /// `("the difference map", .map)` in `Vocabulary` mapped the phrase to
    /// the bare entity, so the word was DROPPED and the user was shown the
    /// 2mFo-DFc map without being told. Asking for the one map that shows
    /// what the model fails to explain, and silently getting the one that
    /// shows what it does, is the worst shape a wrong answer can take.
    ///
    /// The comment that justified it cited `SYMMETRY_MAPS.md` §2.2
    /// decision 2 — "the difference is detected from the data, not
    /// asserted by the user". **That misreads the decision.** Decision 2
    /// is about applying signed paired contours AUTOMATICALLY once a
    /// difference map is in play, and §2.2's own worked example is
    /// `show the difference map at 3 sigma -> +3σ green, −3σ red`. The
    /// spec always expected the user to be able to name it.
    ///
    /// Two entities rather than a modifier because they ARE two things:
    /// different coefficients, different default contour, different
    /// convention for colour, and — now that GAWP fetches them — different
    /// files. Marc's own table (2026-12-12) lists them as separate rows.
    case differenceMap = "the difference map"
    /// **The Ramachandran plot, as a noun.**
    ///
    /// Marc asked for it on 2026-11-23: "Add the ramachandran to grammar and
    /// as an overlay on the workspace". Added as an ENTITY rather than as a
    /// 21st verb, following `the map` exactly — §4's verb list is closed and
    /// a plot is a thing you show, not a new thing you do. `show the
    /// ramachandran` and `hide the ramachandran` then come free, and so does
    /// `colour the ramachandran by …` if a ramp is ever wanted.
    ///
    /// It is NOT a selection of atoms, and the selection engine says so
    /// rather than returning an empty one: a plot has no atoms, and an empty
    /// selection would make `show the ramachandran` draw nothing and report
    /// success.
    case ramachandran
    /// **The crystal's cell, as a noun.** `show the unit cell`, `hide the
    /// unit cell`.
    ///
    /// An entity for the same reason `the map` and `the ramachandran` are:
    /// it is a thing you do something to, so one verb covers it. And NOT an
    /// atom selection — twelve edges computed from a, b, c, α, β and γ are
    /// not atoms, and an empty selection would make `show the unit cell`
    /// draw nothing and report success.
    ///
    /// **IT USED TO BE A SYMMETRY NOUN, and was refused as one.** `the unit
    /// cell` sat in a list with `symmetry` and `symmetry copies` and was
    /// declined on the grounds that GAWP "does not place the copies yet" —
    /// a message that had outlived its limitation twice. Mates are placed:
    /// `show the symmetry mates` returns 8 for 1ATP. And the box never
    /// needed them; that refusal printed the cell's own six parameters back
    /// to the reader while declining to draw them.
    case unitCell
    /// **The camera, as a noun.** `turn the view 90 degrees about y`,
    /// `save the view as closed`.
    ///
    /// A noun rather than a second camera verb, following `the map` and `the
    /// ramachandran` exactly: the view is a thing you do something to, and
    /// making it an entity means one verb (`turn`) and one naming verb
    /// (`save`) cover it instead of a family.
    ///
    /// **NOT AN ATOM SELECTION**, and the engine says so rather than
    /// returning an empty one — the same ruling `the ramachandran` got, for
    /// the same reason: an empty selection is indistinguishable from
    /// "nothing matched", so `show the view` would draw nothing and report
    /// success.
    case view
    /// **`save the session as yesterday` — THE WHOLE SESSION, AS A FILE.**
    ///
    /// Marc picked it off fable's E.7 list on 2026-11-27 as the biggest
    /// single gap: *"right now closing GAWP loses the figure"*. He was
    /// right — ⌘S was bound to Export Figure and nothing wrote the script
    /// anywhere.
    ///
    /// A noun rather than a verb, for the same reason `the map` and `the
    /// ramachandran` are nouns: §4's verb list is closed, `save` already
    /// exists for `save the view as closed`, and the thing being saved is
    /// the only part that is new. It is NOT an atom selection, and the
    /// engine refuses it rather than returning an empty one — an empty
    /// selection is indistinguishable from "nothing matched", which is
    /// INTERFACE.md §0's PyMOL tell 7.
    case session = "the session"
    /// **The figure's ground, as a noun.** `colour the background white`.
    ///
    /// This closes GRAMMAR.md's open item of 2026-11-24, which recorded the
    /// problem exactly: `STYLE.md` §7 makes the ground the figure's own
    /// property and `gawp-cli render` takes `--ground`, but `run` had to
    /// REFUSE the flag, because a figure made on black would regenerate
    /// white and the script would not say otherwise. `colour the background
    /// black` parsed and resolved to nothing, `the background` being no
    /// noun §5 defined.
    ///
    /// The entry offered two spellings and asked for a ruling: `export on
    /// black`, "which already parses as `export on in black` and is
    /// nonsense", or "a `set` verb §4 does not have". Marc chose neither on
    /// 2026-11-25 and chose the third: the ground is a COLOUR, and the
    /// language already has a verb for colours. `set the background to
    /// white` is accepted and canonicalises to `colour the background in
    /// white`, so Fable's spelling types and §4's verb list is unchanged by
    /// it.
    ///
    /// Not an atom selection either, for the reason above.
    case background

    public var canonical: String {
        switch self {
        case .protein: return "the protein"
        /// **THE TWO SINGULAR ENTITIES GAWP WROTE WITHOUT AN ARTICLE**, until
        /// Marc's ruling of 2026-12-18 (`article: articled`).
        ///
        /// `select water` and `select the water` both parsed and each was
        /// written back AS TYPED, so one meaning had two spellings in every
        /// script, every diff and the corpus the model trains on. The rule
        /// that decides which is canonical is not new: the row of
        /// 2026-11-26 settled it for `measure`, where the article "is now
        /// part of the canonical form for the singular-noun kinds … and
        /// absent for the plural and acronym ones, matching §3's own
        /// examples". `water` and `backbone` are the only singular entities
        /// that were on the wrong side of it — every other one (`the
        /// protein`, `the ligand`, `the cofactor`, `the nucleic acid`)
        /// already carried it, which is what made these two look like an
        /// exception rather than a rule.
        ///
        /// **THE PLURALS ARE DELIBERATELY UNTOUCHED.** `hide atoms` is
        /// §12.1's second canonical line as of 2026-12-17, `PymolReader`
        /// emits it, and `show the atoms` is not a sentence anybody writes.
        /// Both spellings still PARSE either way; only what GAWP writes
        /// changed, so scripts already on disk load exactly as before.
        case .water: return "the water"
        case .backbone: return "the backbone"
        case .ligand: return "the ligand"
        case .heteroatoms: return "heteroatoms"
        case .disulfides: return "the disulfides"
        case .donors: return "the donors"
        case .acceptors: return "the acceptors"
        case .carboxylates: return "the carboxylates"
        case .nTerminus: return "the N terminus"
        case .cTerminus: return "the C terminus"
        case .cofactor: return "the cofactor"
        case .interface: return "the interface"
        case .pocket: return "the pocket"
        case .cavities: return "the cavities"
        case .map: return "the map"
        case .differenceMap: return "the difference map"
        case .ramachandran: return "the ramachandran"
        case .unitCell: return "the unit cell"
        case .view: return "the view"
        case .session: return "the session"
        case .background: return "the background"
        default: return rawValue
        }
    }

    /// Singular form, used when a noun phrase names one thing (`chain A`).
    public var singular: String {
        switch self {
        case .atoms: return "atom"
        case .residues: return "residue"
        case .chains: return "chain"
        case .helices: return "helix"
        case .sheets: return "sheet"
        case .loops: return "loop"
        case .structures: return "structure"
        case .predictions: return "prediction"
        case .models: return "model"
        case .frames: return "frame"
        case .metals: return "metal"
        default: return canonical
        }
    }
}

/// A keyword-led filter. GRAMMAR.md §5.1.
///
/// `canonical` carries this filter's rendered form so round-trip is exact, while
/// `kind` and `operands` give the selection engine (task 1.10) what it needs.
public struct Filter: Equatable, Sendable {
    /// **WHEN THE TARGET IS A PHRASE AND NOT A NAME.**
    ///
    /// `within 4 Å of the ligand` names a thing; `within 4 Å of hydrophobic
    /// residues` describes one. The operand has always been a STRING handed
    /// to the resolver's name lookup, so the second came back "nothing in
    /// this structure is called 'hydrophobic residues'" — true, and useless,
    /// about a phrase that is not a name at all. Marc asked for exactly that
    /// sentence on 2026-11-26.
    ///
    /// Set only for the phrase form. `operands` still carries the canonical
    /// text either way, so a statement round-trips through its own renderer
    /// without this field being consulted.
    public var targetPhrase: NounPhrase?

    /// `CaseIterable` so a test can enumerate the cases instead of listing
    /// them by hand. My first version of that test typed the list out and
    /// got two names wrong (`property` for `withProperty`, `moved` for
    /// `thatMoved`) and missed `without` entirely — the same drift the
    /// vocabulary tables are shared to avoid.
    public enum Kind: String, Sendable, CaseIterable {
        case inScope, range, named, within, beyond, touching, withProperty
        /// **A RADIUS WITH NO TARGET** — `show the symmetry mates within 5 Å`.
        ///
        /// `SYMMETRY_MAPS.md` §1.3 writes that sentence and the grammar had
        /// only `within N Å of X`, so the spec's own example did not parse
        /// and the radius was the 5 Å default. Marc chose to add the filter
        /// on 2026-11-28 rather than amend the spec to require a target.
        ///
        /// It is only meaningful for a noun that already implies what the
        /// distance is measured FROM — the crystal copies are near the
        /// asymmetric unit, there being nothing else for them to be near.
        /// On any other noun it is refused by name rather than guessed at,
        /// because "within 5 Å" of nothing in particular is not a selection
        /// anyone can check.
        case withinRadius
        case ofStructure, thatMoved, mutatedFrom, presentIn, missingFrom
        case equivalent, atMember, flag, when, byProperty
        /// `sidechains without hydrogens` — GRAMMAR.md §5.4 names `without
        /// hydrogens` as a legal unary negation alongside `not buried`.
        case without
        /// `select the carbons`, `show sulfur atoms` — every atom of one
        /// element. A different question from `named CB`, which is the
        /// atom's name INSIDE its residue, and one the language could not
        /// ask at all until 2026-11-26.
        case ofElement
    }
    public var kind: Kind
    public var negated: Bool
    public var canonical: String
    public var operands: [String]

    public func render() -> String {
        // A single-residue range renders as the bare number, because that is
        // the form GRAMMAR.md §9.1 writes: `show residue 238 of the mutant`.
        // Internally it stays a `from N to N` range so there is one
        // representation to reason about, but `from 238 to 238` is not what
        // anyone types or wants to read back.
        if kind == .range, operands.count == 2, operands[0] == operands[1] {
            return negated ? "not " + operands[0] : operands[0]
        }
        return negated ? "not " + canonical : canonical
    }
}

public struct CountSpec: Equatable, Sendable {
    public var superlative: String?   // "the top", "the best", "the first"
    public var number: Int?
}

public struct NounPhrase: Equatable, Sendable {
    public var count: CountSpec?
    public var entity: Entity
    /// Whether the author wrote the plural form; rendering preserves it.
    public var plural: Bool = true
    /// Whether a definite article was written (`the predictions` vs `predictions`).
    /// Both appear in GRAMMAR.md §12, so the author's choice is preserved.
    public var definite: Bool = false
    public var list: [String] = []
    public var listIsUnion: Bool = false
    /// Flag filters written adjectivally before the entity ("hydrophobic residues").
    public var adjectives: [Filter] = []
    /// Keyword-led filters following the entity.
    public var postFilters: [Filter] = []

    /// All filters, in reading order. Juxtaposition means AND (GRAMMAR.md §5.2).
    public var filters: [Filter] { adjectives + postFilters }
}

public indirect enum ObjectPhrase: Equatable, Sendable {
    case noun(NounPhrase)
    case reference(String)
    /// **A NAME, AND SINCE 2026-12-18 ITS FILTERS** — Marc's ruling
    /// `scope: literal-filters`.
    ///
    /// Every noun-phrase form of the scope worked and a bare component code
    /// did not: `show the ligand of 2rh1 as sticks` was fine and `show CAU
    /// of 2rh1 as sticks` came back *Expected end of statement, found "of"*.
    /// That refusal FOLLOWED THE SPEC — §5 reads `noun-phrase := [count]
    /// entity list? filter*`, so filters attach to noun phrases and a named
    /// selection is not one — which is why it took a ruling rather than a
    /// repair, and why I filed it as a repair first and was wrong.
    ///
    /// The filters ride on the name instead of the name being promoted to
    /// an entity, because the alternative was to let the PARSER decide from
    /// a word's SHAPE what kind of thing it is: a three-letter code would
    /// have become a component noun, and a selection a user had named `CAU`
    /// with `call that CAU` would have stopped being findable.
    ///
    /// Defaulted, so the hundreds of existing `.literal(name)` constructions
    /// are unchanged — but every PATTERN MATCH had to be told, which is the
    /// point of making it an associated value rather than a side table: a
    /// consumer that ignores the filters cannot compile.
    case literal(String, filters: [Filter] = [])
    /// **A MOLECULE TYPED OUT RATHER THAN NAMED.**
    ///
    ///     load smiles CC(=O)Oc1ccccc1C(=O)O
    ///
    /// Its own case and not a `literal`, because the two are resolved
    /// differently and a resolver that read one as the other would go
    /// looking for a four-character accession called
    /// `CC(=O)Oc1ccccc1C(=O)O` and report that the PDB does not have it.
    /// GRAMMAR.md §9.1's rule, applied: when two things are fetched from
    /// different places, the sentence says which.
    ///
    /// The lexer splits on whitespace alone, so `()[]=#@+-/\%` and the
    /// digits all survive into one chunk and nothing here needs quoting.
    case smiles(String)
    /// **TWO OR MORE NOUN PHRASES, JOINED BY `and`.**
    ///
    /// GRAMMAR.md §588 carried this as an open item for the author from
    /// 2026-11-19: §9's own worked example —
    ///
    ///     show residue 238 of the mutant and the equivalent residue of wild type
    ///
    /// could not parse, because §5 gives `noun-phrase := [count] entity
    /// list? filter*` with **no conjunction of noun phrases**. The
    /// `equivalent` filter it needs was built; the `and` joining two clauses
    /// sat outside the grammar by one production. Marc authorised the
    /// addition on 2026-11-23.
    ///
    /// **IT BINDS AT THE NOUN PHRASE, NEVER AT THE FILTER.** §5.2 is explicit
    /// that `and`/`or` never joins filters, so
    ///
    ///     select residues from 44 to 50 of chain A and chain B
    ///
    /// is the union of "residues 44 to 50 of chain A" with "chain B" —
    /// NOT "of chain A and chain B". That reading is forced by §5.2 and is
    /// not a choice made here; a user who wants the other meaning writes two
    /// statements, which is also what makes the figure's script say which
    /// they meant.
    case conjunction([ObjectPhrase])

    public var nounPhrase: NounPhrase? {
        if case .noun(let n) = self { return n }
        return nil
    }
    /// The parts of a conjunction, or this phrase alone.
    ///
    /// Callers that resolve or inspect an object want "every phrase in it",
    /// and writing that as a switch at each site is how one of them ends up
    /// handling only the first.
    public var parts: [ObjectPhrase] {
        if case .conjunction(let list) = self { return list }
        return [self]
    }
    /// **THE COUNT, IF THIS OBJECT IS A NOUN PHRASE THAT CARRIES ONE.**
    ///
    /// A count is what separates `show the top 5 predictions by ipTM` — a
    /// RANKING — from `show the protein by b-factor`, a colouring. Only a
    /// noun phrase can carry one: a reference (`the site`) and a literal
    /// (`CAU of 2rh1`) name a thing already chosen, so there is nothing to
    /// take the top of. `Canon.parse` reads this to decide whether a `by`
    /// will decide a colour.
    public var nounCount: CountSpec? {
        if case .noun(let n) = self { return n.count }
        return nil
    }

    public var text: String {
        switch self {
        case .noun(let n): return Renderer.noun(n)
        case .reference(let r): return r
        case .literal(let r, let filters):
            // The name, then its filters in reading order — the same shape
            // `Renderer.noun` writes, so `CAU of 2rh1` round-trips through
            // the parser that made it.
            return ([r] + filters.map { $0.render() }).joined(separator: " ")
        // Renders back as it was typed, so the journal's line reloads the
        // same molecule. See `Session.apply`.
        case .smiles(let s): return "smiles \(s)"
        case .conjunction(let list):
            return list.map(\.text).joined(separator: " and ")
        }
    }
}

/// Modifiers and verb arguments. Same pragmatic shape as `Filter`.
public struct Modifier: Equatable, Sendable {
    /// `CaseIterable` for the same reason as `Filter.Kind`.
    public enum Kind: String, Sendable, CaseIterable {
        case asStyle, inColour, byProperty, withDecoration, atSize
        case transparency, toTarget, byAtoms, betweenAnd, asName, withFile
        case fromDirection, aboutAxis, forDuration, overFrames, atMember, forTarget
        /// `slice the map through ATP` (SYMMETRY_MAPS.md §2.3).
        case throughPoint
        /// `pan the view to 12.3 4.5 -6.7` — the camera's target, in the
        /// structure's own coordinates, so a script reproduces the centring
        /// exactly rather than approximately.
        case toPoint
        /// `zoom the view to 19.8 angstroms` — the camera's distance from
        /// that target.
        case toDistance
        /// `zoom the view by 0.8` — a camera distance MULTIPLIED, which is
        /// the one relative camera move GAWP's sentences can say.
        ///
        /// **THIS RELAXES A STATED PRINCIPLE, AND THE REASON IS NARROW.**
        /// `Errors.relativeCameraMove` says camera statements are absolute
        /// "because a figure's script has to reproduce the figure, and a
        /// relative step only means something if you know where the camera
        /// already was". In a SCRIPT you do know: everything above the line
        /// is deterministic from `load` onward, so a factor reproduces the
        /// figure exactly. The principle's purpose is kept; its letter is
        /// not. What stays refused is `pan left`, which has no agreed step
        /// at all — a factor is a definite number and a direction is not.
        ///
        /// Marc ruled on 2026-12-19 that `zoom in` should resolve rather
        /// than refuse, under the default-not-refusal rule of 2026-12-17.
        /// The COMMAND BAR keeps writing the absolute `zoom the view to N
        /// angstroms`, because where a live camera exists the absolute is
        /// strictly the more specified statement and `BUILD.md` §6 breaks
        /// ties that way. A file has no camera at parse time, so a file
        /// gets the factor.
        case byFactor
        /// `pan the view by 5 angstroms along x` — a signed distance and
        /// one of the SCREEN's axes. Read by `ViewStatements`, which both
        /// binaries call, and by nothing else. Not `alongAxis`, which is
        /// `look along the z axis` and is the STRUCTURE's axis.
        case byDistanceAlong
        /// `show the difference map at 3 sigma` (SYMMETRY_MAPS.md §2.2).
        case atSigma
        /// `turn the view 90 degrees about y` — the angle of one rotation.
        /// Separate from `forDuration` on purpose: `spin for 2 seconds` is a
        /// time and this is an arc, and the executor must not read one as
        /// the other.
        case byAngle
        /// `export the figure at 300 dpi`.
        ///
        /// Separate from `atSize`, which carries `1200x900`. Both are
        /// written `at N`, and a print resolution and a pixel count are not
        /// interchangeable: 300 dpi means nothing without a physical width,
        /// which the journal preset supplies. Reading one as the other would
        /// have exported a 300-pixel-wide figure and reported success.
        case atResolution
        /// `measure contacts within 4 Å of ATP` — the scope of a
        /// measurement, as a distance rather than as a structure.
        ///
        /// `forTarget` already carries `measure clashes in the mutant`,
        /// where the operand names a STRUCTURE. A distance scope is a
        /// different thing to resolve and the executor must not confuse
        /// them, so it is a kind of its own rather than a `forTarget` whose
        /// operand happens to have two parts.
        case withinOf
        /// `look along the x axis` — an absolute orientation in the
        /// coordinates' own frame.
        ///
        /// NOT `fromDirection`, which is the six faces and is relative to
        /// what the camera is already showing ("the top" means the top of
        /// what you are looking at). An axis is absolute: `look along the z
        /// axis` means the depositors' +Z, whatever the view. Two ideas, two
        /// kinds — sharing one would have made `along the x axis` turn the
        /// camera by a quarter turn from wherever it happened to be.
        case alongAxis
    }
    public var kind: Kind
    public var canonical: String
    public var operands: [String]
    /// Rendered with a leading comma (STYLE.md transparency idiom).
    public var commaPrefixed: Bool = false
}

public struct Statement: Equatable, Sendable {
    /// **`supplied` IS NOT PART OF WHAT A STATEMENT MEANS**, so it is not
    /// part of equality. `turn the view 180 degrees about y` typed in full
    /// and `rotate 180 degrees` completed by the rule above are the same
    /// instruction and must compare equal — §14 records that
    /// `CanonicalRoundTripTests` compares ASTs, and a note about HOW a
    /// sentence was read would have made two identical instructions differ.
    public static func == (a: Statement, b: Statement) -> Bool {
        a.verb == b.verb && a.verbPhrase == b.verbPhrase
            && a.object == b.object && a.modifiers == b.modifiers
            && a.bindings == b.bindings
            && a.trailingComment == b.trailingComment
    }

    public var verb: Verb
    /// Overrides `verb.canonical` on render for the two-word `call that` /
    /// `call those` forms (GRAMMAR.md §4).
    public var verbPhrase: String?
    public var object: ObjectPhrase?
    public var modifiers: [Modifier] = []
    public var bindings: [FreezeBinding] = []
    public var trailingComment: String?

    /// **CONVENTIONS GAWP FILLED IN, so it can say that it did.**
    ///
    /// Marc's ruling of 2026-12-18, `default-not-refusal`: a sentence that
    /// leaves out something the field already agrees on should WORK and say
    /// what was assumed, not be refused. `rotate 180 degrees` names no axis
    /// and `zoom` names no object; both used to canonicalise to themselves
    /// and then hit a `continue` in `ViewStatements`, which is the silently
    /// dropped statement of 2026-12-17 in another costume.
    ///
    /// The default is recorded in the CANONICAL FORM — `turn the view 180
    /// degrees about y` — so §1's claim that the script is the state holds
    /// and the figure replays exactly. This field is the note that goes
    /// with it, so the user learns the axis was not theirs. One list rather
    /// than a message per verb, because "the same rule written out per call
    /// site" is the defect this repository finds most often.
    public var supplied: [String] = []

    public var isFrozen: Bool { !bindings.isEmpty }

    public func render(locale: ScriptLocale = .enGB) -> String {
        Renderer.statement(self, locale: locale)
    }
}
