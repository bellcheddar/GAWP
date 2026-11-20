import Foundation

/// Where style sheets are found.
///
/// The same declarative distribution model as connectors
/// (`DATASOURCES.md` §1.5) and annotation packs (`ANNOTATION.md` §5):
/// a directory of manifests, resolved by name, with nothing fetched.
///
/// **NOTHING IS DOWNLOADED.** A style sheet arriving over the network would
/// be a figure's appearance changing because a server changed, which is the
/// opposite of a figure you can regenerate. A sheet is a file a lab commits
/// and shares like any other.
public enum StyleSheetStore {

    /// Directories searched, in order.
    ///
    /// The working directory first so a paper's own `styles/` wins over
    /// anything shipped — a lab's house style should not be shadowed by one
    /// GAWP happens to carry.
    public static func searchPaths(bundle: URL? = nil) -> [URL] {
        var out = [URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                     .appendingPathComponent("styles")]
        if let bundle { out.append(bundle.appendingPathComponent("styles")) }
        return out
    }

    /// The sheet name inside `the Elora style`.
    ///
    /// The object arrives as the author wrote it, because a sheet's name is
    /// whatever a lab called their look and the grammar does not own it. The
    /// article and the trailing noun are scaffolding, not part of the name.
    public static func nameOf(_ object: String) -> String {
        var s = object.trimmingCharacters(in: .whitespaces)
        for prefix in ["the ", "The "] where s.hasPrefix(prefix) {
            s = String(s.dropFirst(prefix.count))
        }
        for suffix in [" style", " Style"] where s.hasSuffix(suffix) {
            s = String(s.dropLast(suffix.count))
        }
        return s.trimmingCharacters(in: .whitespaces)
    }

    /// Finds a sheet by name, case-insensitively.
    ///
    /// Case-insensitive because a lab writes `use the elora style` in a hurry
    /// and a figure failing over capitalisation teaches nothing.
    public static func find(_ name: String, bundle: URL? = nil) -> StyleSheet? {
        let fm = FileManager.default
        let wanted = name.lowercased()
        for dir in searchPaths(bundle: bundle) {
            guard let files = try? fm.contentsOfDirectory(atPath: dir.path)
            else { continue }
            for file in files where file.hasSuffix(".json") {
                let url = dir.appendingPathComponent(file)
                guard let data = try? Data(contentsOf: url),
                      let sheet = try? JSONDecoder()
                        .decode(StyleSheet.self, from: data)
                else { continue }
                if sheet.name.lowercased() == wanted
                    || sheet.id.lowercased() == wanted {
                    return sheet
                }
            }
        }
        return nil
    }
}
