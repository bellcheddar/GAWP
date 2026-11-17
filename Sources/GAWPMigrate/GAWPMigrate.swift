/// PyMOL (.pml) and ChimeraX (.cxc) readers. Also the Phase 3 training-data
/// generator (BUILD.md task 3.4).
public enum GAWPMigrate {
    public static let specVersion = "0.1"

    /// Convert a PyMOL `.pml` script to canonical GAWP.
    public static func fromPymol(_ pml: String) throws -> PymolReader.Result {
        try PymolReader().convert(pml)
    }
}
