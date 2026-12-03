import Foundation

/// **THE wwPDB VALIDATION REPORT, per residue.**
///
/// Marc, 2026-12-02, on the margin panel's third tab: *"for experimental
/// structures, this will display RSRZ vs residue"*.
///
/// **THE API GIVES FLAGS; THE REPORT GIVES VALUES, and that is why this
/// reads the XML.** PDBe's `residuewise_outlier_summary` says WHICH
/// residues are RSRZ outliers — measured on 1ATP, a list of `outlier_types`
/// per residue, one of which is `RSRZ` — and not what any residue's RSRZ
/// is. A plot built from that is a scatter of ticks where a reader expects
/// a trace. The validation report carries the number on every modelled
/// residue: 354 of them on 1ATP, running −1.556 to 2.592.
///
/// It carries more than RSRZ, and all of it is per residue and otherwise
/// unobtainable from a coordinate file: **RSCC**, which `STYLE.md` lists as
/// a colour property and which nothing could supply; the real-space R
/// itself; the occupancy-weighted average B; and the Ramachandran and
/// rotamer verdicts the wwPDB reached, which are a second opinion on the
/// ones GAWP computes.
public struct ValidationReport: Sendable, Equatable {

    /// One modelled residue, as the report describes it.
    public struct Residue: Sendable, Equatable {
        /// `chain` is the AUTHOR chain, which is what `residue 45 of chain
        /// A` means and what every other surface here uses.
        public let chain: String
        public let number: Int
        public let name: String
        public let insertionCode: String
        /// Real-space R-factor Z-score. **Nil where the report states
        /// none**, which is every residue outside the density — a nil and
        /// a zero are different facts and a plot must not draw them alike.
        public let rsrz: Float?
        /// Real-space correlation coefficient.
        public let rscc: Float?
        /// Real-space R.
        public let rsr: Float?
        /// Occupancy-weighted average B.
        public let averageB: Float?
        /// The report's own Ramachandran verdict — `Favored`, `Allowed`,
        /// `OUTLIER` — which is a second opinion on the one GAWP computes.
        public let ramachandran: String?
        public let rotamer: String?

        public init(chain: String, number: Int, name: String,
                    insertionCode: String, rsrz: Float?, rscc: Float?,
                    rsr: Float?, averageB: Float?, ramachandran: String?,
                    rotamer: String?) {
            self.chain = chain
            self.number = number
            self.name = name
            self.insertionCode = insertionCode
            self.rsrz = rsrz
            self.rscc = rscc
            self.rsr = rsr
            self.averageB = averageB
            self.ramachandran = ramachandran
            self.rotamer = rotamer
        }
    }

    public let entryID: String?
    public let residues: [Residue]

    public init(entryID: String?, residues: [Residue]) {
        self.entryID = entryID
        self.residues = residues
    }

    /// Residues carrying an RSRZ, in the report's order. The plot's data.
    public var rsrzTrace: [Residue] { residues.filter { $0.rsrz != nil } }

    /// **THE wwPDB'S OWN THRESHOLD.** A residue is an RSRZ outlier above
    /// 2, which is the number the report's own summary counts and the one
    /// a reader will have seen on the entry's PDB page.
    public static let rsrzOutlier: Float = 2

    public var outlierCount: Int {
        residues.filter { ($0.rsrz ?? 0) > Self.rsrzOutlier }.count
    }

    /// Looked up the way the rest of GAWP names a residue.
    public func residue(chain: String, number: Int) -> Residue? {
        residues.first { $0.chain == chain && $0.number == number }
    }

    // MARK: - reading

    public enum Failure: Error, CustomStringConvertible, Equatable {
        case notXML
        case noResidues

        public var description: String {
            switch self {
            case .notXML: "this file is not a validation report"
            case .noResidues:
                "this report describes no modelled residue, which is what a "
                    + "report for an entry with no density looks like"
            }
        }
    }

    public static func read(_ data: Data) throws -> ValidationReport {
        let reader = Reader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        guard parser.parse() else { throw Failure.notXML }
        guard !reader.residues.isEmpty else { throw Failure.noResidues }
        return ValidationReport(entryID: reader.entryID,
                                residues: reader.residues)
    }

    /// **ATTRIBUTES ONLY, which is all this format uses.** Every value is
    /// on a `ModelledSubgroup` element; there is no character data to
    /// gather, so the delegate needs one method.
    private final class Reader: NSObject, XMLParserDelegate {
        var residues: [Residue] = []
        var entryID: String?

        func parser(_ parser: XMLParser, didStartElement element: String,
                    namespaceURI: String?, qualifiedName: String?,
                    attributes: [String: String]) {
            if element == "Entry", entryID == nil {
                entryID = attributes["pdbid"]
                return
            }
            guard element == "ModelledSubgroup" else { return }
            // **MODEL 1 ONLY.** An NMR ensemble repeats every residue once
            // per model, and a trace that plotted all of them would draw
            // twenty overlapping curves and call it one.
            if let model = attributes["model"], model != "1" { return }
            guard let chain = attributes["chain"],
                  let number = attributes["resnum"].flatMap(Int.init)
            else { return }
            func float(_ key: String) -> Float? {
                attributes[key].flatMap(Float.init)
            }
            residues.append(Residue(
                chain: chain,
                number: number,
                name: attributes["resname"] ?? "",
                insertionCode: (attributes["icode"] ?? " ")
                    .trimmingCharacters(in: .whitespaces),
                rsrz: float("rsrz"),
                rscc: float("rscc"),
                rsr: float("rsr"),
                averageB: float("owab"),
                ramachandran: attributes["rama"],
                rotamer: attributes["rota"]))
        }
    }
}
