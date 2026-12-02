import Foundation

/// **WHAT THE ENTRY SAYS ABOUT ITSELF, which GAWP has never read.**
///
/// Marc, 2026-12-02, listing the six functions of the new margin panel:
/// *"PDB header: PDB header text formatted nicely"*, and, of the chatbot,
/// *"Who is the author of this protein?"*.
///
/// Neither could be answered. `Structure` carries the id, the title, the
/// experimental method, the cell and the deposited sites, and **nothing
/// else from the header**: not the depositors, not the deposition date, not
/// the resolution, not the keywords, not the primary citation. All of it is
/// sitting in the file already in memory, in categories `MMCIFReader`
/// walks past.
///
/// **EVERY FIELD IS OPTIONAL AND NIL MEANS THE FILE DID NOT SAY.** R2: a
/// header that invented a resolution for an NMR ensemble, or a deposition
/// date for a predicted model, would be the plausible wrong answer in the
/// one panel a reader goes to for provenance. `?` and `.` both come back as
/// nil from `CIFValue.string`, so a null in the file and an absent item are
/// the same answer here — which is correct: neither states a value.
///
/// **DATES ARE THE FILE'S OWN TEXT**, `1993-01-08`, unparsed and
/// unformatted. A `Date` would need a calendar and a locale to come back out
/// again, and an entry's deposition date is a string the wwPDB writes, not a
/// moment anyone needs arithmetic on.
///
/// One implementation covers mmCIF and BinaryCIF, because `BinaryCIF` builds
/// the same `CIFDataBlock` and hands it to the same reader. A PDB-format
/// file has its own records and is not read here; `PDBReader` builds a
/// `Structure` with `header` nil, and the panel says so rather than showing
/// an empty table.
public struct PDBHeader: Sendable, Equatable {

    /// The entry's primary citation — `_citation` with `id` of `primary`.
    public struct Citation: Sendable, Equatable {
        public let title: String?
        public let journal: String?
        public let volume: String?
        public let firstPage: String?
        public let lastPage: String?
        public let year: Int?
        public let pubmed: String?
        public let doi: String?
        /// `_citation_author`, in the file's own `ordinal` order.
        public let authors: [String]

        public init(title: String?, journal: String?, volume: String?,
                    firstPage: String?, lastPage: String?, year: Int?,
                    pubmed: String?, doi: String?, authors: [String]) {
            self.title = title
            self.journal = journal
            self.volume = volume
            self.firstPage = firstPage
            self.lastPage = lastPage
            self.year = year
            self.pubmed = pubmed
            self.doi = doi
            self.authors = authors
        }

        /// `J.Biol.Chem. 268, 1-10 (1993)`, with every part the file states
        /// and no placeholder for the parts it does not. Nil when there is
        /// nothing but a title.
        public var reference: String? {
            guard let journal else { return nil }
            var out = journal
            if let volume { out += " \(volume)" }
            if let firstPage {
                out += volume == nil ? " " : ", "
                out += firstPage
                if let lastPage, lastPage != firstPage { out += "–\(lastPage)" }
            }
            if let year { out += " (\(year))" }
            return out
        }
    }

    public let entryID: String?
    public let title: String?
    /// `_struct_keywords.pdbx_keywords` — the classification line, which is
    /// what a PDB header's first line carries.
    public let classification: String?
    /// `_struct_keywords.text` — the depositor's own keyword list. Often the
    /// same string as the classification, and the panel should not print it
    /// twice; `keywordsDifferFromClassification` answers that.
    public let keywords: String?
    /// `_exptl.method`, in the file's own words — `X-RAY DIFFRACTION`.
    /// `Structure.method` is the same fact typed; this is what it said.
    public let method: String?
    /// `_refine.ls_d_res_high`, in ångströms.
    public let resolution: Float?
    public let rWork: Float?
    public let rFree: Float?
    /// `_pdbx_database_status.recvd_initial_deposition_date`, as written.
    public let depositionDate: String?
    /// The latest `_pdbx_audit_revision_history.revision_date`, as written.
    public let revisionDate: String?
    /// `_audit_author.name`, in `pdbx_ordinal` order. These are the people
    /// who deposited the entry, which is what "who is the author" means of a
    /// structure; the paper's authors are on the citation.
    public let depositors: [String]
    public let citation: Citation?

    public init(entryID: String?, title: String?, classification: String?,
                keywords: String?, method: String?, resolution: Float?,
                rWork: Float?, rFree: Float?, depositionDate: String?,
                revisionDate: String?, depositors: [String],
                citation: Citation?) {
        self.entryID = entryID
        self.title = title
        self.classification = classification
        self.keywords = keywords
        self.method = method
        self.resolution = resolution
        self.rWork = rWork
        self.rFree = rFree
        self.depositionDate = depositionDate
        self.revisionDate = revisionDate
        self.depositors = depositors
        self.citation = citation
    }

    /// True when the depositor's keyword list says something the
    /// classification does not, so a panel can print one line or two.
    public var keywordsDifferFromClassification: Bool {
        guard let keywords else { return false }
        guard let classification else { return true }
        return keywords.caseInsensitiveCompare(classification) != .orderedSame
    }

    /// Whether the file said anything at all. False for a predicted model,
    /// which has no header in this sense, and for a PDB-format file.
    public var isEmpty: Bool {
        title == nil && classification == nil && method == nil
            && resolution == nil && depositionDate == nil
            && depositors.isEmpty && citation == nil
    }

    // MARK: - reading

    public static func read(_ block: CIFDataBlock) -> PDBHeader {
        let refine = block["refine"]
        let status = block["pdbx_database_status"]
        let words = block["struct_keywords"]
        return PDBHeader(
            entryID: block["entry"]?.string("id", 0),
            title: block["struct"]?.string("title", 0).map(tidy),
            classification: words?.string("pdbx_keywords", 0).map(tidy),
            keywords: words?.string("text", 0).map(tidy),
            method: block["exptl"]?.string("method", 0).map(tidy),
            // **THE HIGH-RESOLUTION LIMIT, which is the number people mean.**
            // `ls_d_res_low` is the other end of the shell and is never what
            // "a 2.2 Å structure" refers to.
            resolution: refine?.float("ls_d_res_high", 0),
            rWork: refine?.float("ls_R_factor_R_work", 0)
                ?? refine?.float("ls_R_factor_obs", 0),
            rFree: refine?.float("ls_R_factor_R_free", 0),
            depositionDate: status?
                .string("recvd_initial_deposition_date", 0).map(tidy),
            revisionDate: latestRevision(block),
            depositors: ordered(block["audit_author"],
                                name: "name", by: "pdbx_ordinal"),
            citation: citation(block))
    }

    /// **ONE LINE, WHATEVER THE FILE DID TO IT.** A `;`-delimited mmCIF text
    /// field keeps its newlines and its leading spaces, so a long title
    /// arrives broken across three lines with ragged indentation. Collapsed
    /// here rather than at each of the places that show it.
    private static func tidy(_ s: String) -> String {
        s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Rows of a loop, ordered by an integer column when the file gives one.
    ///
    /// **ORDERED, because author order is the fact.** mmCIF loops are not
    /// promised to be in ordinal order, and a depositor list in the wrong
    /// order names the wrong first author — which is the one thing anybody
    /// reads a depositor list for.
    private static func ordered(_ category: CIFCategory?,
                                name: String, by ordinal: String) -> [String] {
        guard let category, category.rowCount > 0 else { return [] }
        let rows = (0..<category.rowCount).compactMap { row -> (Int, String)? in
            guard let text = category.string(name, row)?.trimmingCharacters(
                    in: .whitespacesAndNewlines), !text.isEmpty else {
                return nil
            }
            return (category.int(ordinal, row) ?? row, text)
        }
        return rows.sorted { $0.0 < $1.0 }.map(\.1)
    }

    /// The most recent `revision_date`. Compared as STRINGS, which is exact
    /// for `yyyy-mm-dd` and needs no calendar; anything that is not that
    /// shape sorts somewhere harmless rather than throwing.
    private static func latestRevision(_ block: CIFDataBlock) -> String? {
        guard let h = block["pdbx_audit_revision_history"], h.rowCount > 0
        else { return nil }
        return (0..<h.rowCount)
            .compactMap { h.string("revision_date", $0) }
            .max()
    }

    /// The PRIMARY citation, not the first row.
    ///
    /// An entry can cite several papers — the structure's own and the ones
    /// its methods came from — and `_citation.id` of `primary` is the one
    /// that is about this entry. Taking row 0 is right most of the time and
    /// wrong exactly where it matters, on an entry that lists its software
    /// references first.
    private static func citation(_ block: CIFDataBlock) -> Citation? {
        guard let c = block["citation"], c.rowCount > 0 else { return nil }
        let row = (0..<c.rowCount).first {
            c.string("id", $0)?.caseInsensitiveCompare("primary")
                == .orderedSame
        } ?? 0
        let id = c.string("id", row)
        let authors = ordered(
            block["citation_author"].map { table in
                filtered(table, citation: id)
            }, name: "name", by: "ordinal")
        let title = c.string("title", row).map(tidy)
        let journal = c.string("journal_abbrev", row).map(tidy)
        // A citation row that says nothing is not a citation. An entry with
        // `_citation` present and every item null is commoner than it
        // sounds, and an empty panel section reads as a missing feature.
        if title == nil && journal == nil && authors.isEmpty { return nil }
        return Citation(
            title: title,
            journal: journal,
            volume: c.string("journal_volume", row),
            firstPage: c.string("page_first", row),
            lastPage: c.string("page_last", row),
            year: c.int("year", row),
            pubmed: c.string("pdbx_database_id_PubMed", row),
            doi: c.string("pdbx_database_id_DOI", row),
            authors: authors)
    }

    /// The `_citation_author` rows belonging to one citation id. Every row
    /// when the file names no id, which is what a single-citation entry
    /// looks like.
    private static func filtered(_ table: CIFCategory,
                                 citation id: String?) -> CIFCategory {
        guard let id, table.column("citation_id") != nil else { return table }
        let keep = (0..<table.rowCount).filter {
            table.string("citation_id", $0) == id
        }
        guard keep.count < table.rowCount else { return table }
        var columns: [String: [CIFValue]] = [:]
        for item in table.items {
            guard let whole = table.column(item) else { continue }
            columns[item] = keep.compactMap {
                $0 < whole.count ? whole[$0] : nil
            }
        }
        return CIFCategory(name: table.name, columns: columns,
                           rowCount: keep.count)
    }
}
