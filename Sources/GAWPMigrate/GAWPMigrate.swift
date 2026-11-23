/// PyMOL (.pml) and ChimeraX (.cxc) readers. Also the Phase 3 training-data
/// generator (BUILD.md task 3.4).
public enum GAWPMigrate {
    public static let specVersion = "0.1"

    /// Convert a PyMOL `.pml` script to canonical GAWP.
    public static func fromPymol(_ pml: String) throws -> PymolReader.Result {
        try PymolReader().convert(pml)
    }

    /// Convert a ChimeraX `.cxc` command file to canonical GAWP.
    ///
    /// **THE DOC COMMENT ABOVE PROMISED THIS SINCE PHASE 3** and only the
    /// PyMOL reader existed, so the App Store description's claim about
    /// "the PyMOL and ChimeraX command files you have already written" was
    /// false — a `.cxc` went to the PyMOL reader, which skipped every line
    /// and returned an empty script. Found by auditing the published listing
    /// against the code.
    public static func fromChimeraX(_ cxc: String) throws
        -> ChimeraXReader.Result {
        try ChimeraXReader().convert(cxc)
    }
}
