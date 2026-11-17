import Foundation

/// The GRAMMAR.md §12 regression corpus, embedded so the grammar tests need no
/// resource bundle. `fixtures/*.gawp` on disk carry the same text and are checked
/// by the CLI smoke test (BUILD.md task 1.15).
enum Corpus {
    static let figure3 = """
    # gawp 0.1 · locale en-GB
    # GRAMMAR.md §12.1 — ligand-site figure
    load 1abc
    show the protein as cartoon in light grey, 60% transparent
    show ATP as sticks with yellow carbons
    show sidechains within 4.5 Å of ATP as sticks with cyan carbons
       -> 7 residues · A/Lys72 Asp86 Glu91 Phe146 Leu18 Val25 Thr183
    measure hydrogen bonds between ATP and those sidechains
    look at ATP
    export at 1200x900
    """

    static let comparison = """
    # gawp 0.1 · locale en-GB
    load 7xyz as the mutant
    load 1abc as wild type
    align the mutant to wild type by their CA atoms
       -> RMSD 1.24 Å over 243 atoms, chains A->A B->C [frozen]
    show both as cartoon, 70% transparent
    colour wild type in light grey
    colour the mutant in light pink
    show residues of the mutant that moved more than 2 Å from wild type as sticks
       -> 6 residues · A/Phe146 Leu18 Val25 Thr183 Lys72 Asp86
    label them with their names
    look at the ligand of the mutant
    export at 1200x900
    """

    static let triage = """
    # gawp 0.1 · locale en-GB
    load boltz_run_7/*.cif as the predictions
       -> 512 structures, 5 seeds each
    align the predictions to 1abc
    hide predictions with ipTM below 0.7
       -> 43 remain
    show the top 5 predictions by ipTM as cartoon
    colour them by PAE
    label them with ipTM
    look at the interface
    """

    static let petaseMD = """
    # gawp 0.1 · locale en-GB
    load petase.pdb with petase_md.xtc as the simulation
       -> 10,000 frames
    colour residues by RMSF over the trajectory
    show residues that moved more than 3 Å over the trajectory as sticks
       -> 11 residues · A/Ser160 Asp206 His237 [frozen]
    select frames when the pocket is open
       -> 2,847 frames [frozen, pocket-CNN v1.2]
    call those the open frames
    compute the average structure over the open frames
    call that the open state
    compare the open state to frame 1 by RMSD
    """

    static let all: [(name: String, text: String)] = [
        ("figure3", figure3), ("comparison", comparison),
        ("triage", triage), ("petaseMD", petaseMD),
    ]
}
