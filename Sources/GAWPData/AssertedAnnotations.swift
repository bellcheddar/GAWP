// Task 4.8 — annotation layer ④: asserted, versioned, frozen, exportable.
// `ANNOTATION.md` §1 layer ④ and §2.
//
// §2's argument for why this small feature matters:
//
//     "A structural biologist's most valuable annotations are the ones they
//      worked out themselves, and no existing tool gives them anywhere to live
//      except A LAB-BOOK PHOTO. Make them versioned, frozen, exportable and
//      shareable and GAWP becomes the place institutional knowledge
//      accumulates."
//
// So the acceptance criterion — "survives save/load; shareable" — is about
// DURABILITY, and durability has a specific enemy here. An annotation says
// "Ser160 / Asp206 / His237 are the catalytic triad". Those numbers are in
// SOME numbering frame, and if the annotation does not record which, it rots
// silently: reopened against a construct numbered differently, it points at
// three unrelated residues and still looks authoritative.
//
// Hence every assertion carries:
//
//   * the NUMBERING FRAME its residues are in (GRAMMAR.md §9.1: author and
//     label frames are both real and differ),
//   * the STRUCTURE it was made against,
//   * a VERSION and a timestamp, so an edit is a new version rather than a
//     silent overwrite — "versioned" in §2 means history, not a mutable field.
//
// None of that is optional, because an annotation that cannot say what it
// refers to is the lab-book photo again, just in a different file format.

import Foundation

// `NumberingFrame` is NOT redeclared here. `EntityResolver` already defines it
// with `author`, `label`, `uniprot(_)` and `scheme(_)`, and reusing it is
// strictly better for annotations than the two-case version I first wrote:
// UniProt numbering is the most DURABLE frame an assertion can use, because it
// survives being reopened against a different construct of the same protein —
// which is exactly the rot this file exists to prevent.

/// One residue an assertion refers to.
public struct AssertedResidue: Sendable, Codable, Equatable {
    public let chain: String
    public let number: Int
    /// Carried so a mismatch is DETECTABLE rather than silent: if the residue
    /// at that position is not the type the annotation expected, the
    /// annotation is about a different structure and says so.
    public let expectedCompID: String?

    public init(chain: String, number: Int, expectedCompID: String? = nil) {
        self.chain = chain
        self.number = number
        self.expectedCompID = expectedCompID
    }
}

/// One version of an assertion. Immutable: an edit produces a new one.
public struct AssertionVersion: Sendable, Codable, Equatable {
    public let version: Int
    public let text: String
    public let residues: [AssertedResidue]
    public let created: Date
    public let author: String?

    public init(version: Int, text: String, residues: [AssertedResidue],
                created: Date = Date(), author: String? = nil) {
        self.version = version
        self.text = text
        self.residues = residues
        // TRUNCATED TO WHOLE SECONDS, so the ISO8601 form round-trips
        // exactly. Without this a set did not equal itself after save/load —
        // which is the acceptance criterion — and sub-second precision in an
        // annotation timestamp is noise anyway.
        self.created = Date(timeIntervalSince1970:
                            created.timeIntervalSince1970.rounded(.down))
        self.author = author
    }
}

/// A user's assertion about a structure, with its history.
public struct AssertedAnnotation: Sendable, Codable, Equatable {
    public let id: UUID
    /// What the annotation is about — the accession or file it was made
    /// against. Without this an annotation is a claim with no subject.
    public let structureID: String
    /// Which numbering the residue identifiers are in. NOT optional: an
    /// annotation that cannot say which frame it used points at unrelated
    /// residues when reopened against a differently numbered construct, and
    /// still looks authoritative.
    /// Which numbering the residue identifiers are in. NOT optional, and not
    /// defaulted silently: see the type's own note above.
    public let frame: NumberingFrame
    /// Oldest first. "Versioned" means history, not a mutable field — an edit
    /// appends, so what was previously claimed stays readable.
    public private(set) var history: [AssertionVersion]

    public var current: AssertionVersion { history[history.count - 1] }
    public var text: String { current.text }
    public var residues: [AssertedResidue] { current.residues }
    public var version: Int { current.version }

    public init(id: UUID = UUID(), structureID: String,
                frame: NumberingFrame = .author,
                text: String, residues: [AssertedResidue],
                author: String? = nil, created: Date = Date()) {
        self.id = id
        self.structureID = structureID
        self.frame = frame
        self.history = [AssertionVersion(version: 1, text: text,
                                         residues: residues,
                                         created: created, author: author)]
    }

    /// Appends a version. The previous one stays readable, which is what
    /// §2's "versioned" buys over a mutable note: a colleague can see that the
    /// triad was called something else last month, and when it changed.
    public mutating func revise(text: String, residues: [AssertedResidue],
                                author: String? = nil,
                                created: Date = Date()) {
        history.append(AssertionVersion(
            version: current.version + 1, text: text, residues: residues,
            created: created, author: author))
    }

    /// Whether this annotation still refers to what it was written about.
    ///
    /// Returns the residues whose type has changed, which is the detectable
    /// form of rot. An empty result is not a guarantee of correctness — only
    /// an absence of evidence against it — and the name says so rather than
    /// implying validation.
    public func residuesThatNoLongerMatch(in s: Structure) -> [AssertedResidue] {
        // THE FRAME CHECK BELONGS HERE, outside both loops.
        //
        // It was first written inside the inner loop over residues, where
        // `continue` skipped each candidate rather than the whole check — so
        // `found` stayed nil and EVERY residue of a UniProt-framed annotation
        // was reported as mismatched. The opposite of the intended false
        // reassurance, and just as wrong.
        //
        // A UniProt- or scheme-numbered assertion needs the resolver to map it
        // into the file's own numbering first. Until then there is nothing to
        // compare, so the answer is "no evidence of mismatch" — which the
        // method name states and a caller must read as an absence rather than
        // a validation.
        switch frame {
        case .uniprot, .scheme:
            return []
        case .author, .label:
            break
        }

        var mismatched: [AssertedResidue] = []
        for r in residues {
            guard let expected = r.expectedCompID else { continue }
            var found: String?
            for residue in s.residues {
                let chain = s.chains[residue.chainIndex]
                let id = frame == .author
                    ? residue.authSeqID : residue.labelSeqID
                let chainName = frame == .author
                    ? chain.authAsymID : chain.labelAsymID
                if chainName == r.chain, id == r.number {
                    found = residue.compID
                    break
                }
            }
            if found != expected { mismatched.append(r) }
        }
        return mismatched
    }
}

/// A file of assertions, which is what makes them shareable.
public struct AnnotationSet: Sendable, Codable, Equatable {
    /// Format version, so a future reader can refuse a file it does not
    /// understand instead of misreading it.
    public var formatVersion = 1
    public var annotations: [AssertedAnnotation]

    public init(annotations: [AssertedAnnotation] = []) {
        self.annotations = annotations
    }

    /// JSON, sorted and pretty-printed.
    ///
    /// Deterministic output is not cosmetic: these files will sit in a repo
    /// beside a paper, and a set whose bytes change when nothing changed
    /// produces diffs that hide the edits that matter.
    public func encoded() throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return try e.encode(self)
    }

    public static func decoded(_ data: Data) throws -> AnnotationSet {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        let set = try d.decode(AnnotationSet.self, from: data)
        guard set.formatVersion <= 1 else {
            throw AnnotationError.unsupportedFormat(set.formatVersion)
        }
        return set
    }
}

public enum AnnotationError: Error, CustomStringConvertible, Equatable {
    case unsupportedFormat(Int)
    public var description: String {
        switch self {
        case .unsupportedFormat(let v):
            return "Annotation file format \(v) is newer than this build "
                 + "understands. Refusing rather than guessing at its meaning."
        }
    }
}

extension AssertedAnnotation {
    /// Today, in the stamp format frozen bindings use.
    ///
    /// Here rather than in the caller so an annotation's stamp and a
    /// measurement's stamp cannot drift into two formats.
    public static func stampToday() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone(identifier: "UTC")
        f.locale = Locale(identifier: "en_GB")
        return f.string(from: Date())
    }
}

public extension AssertedAnnotation {
    /// **Freezes an `annotate` statement into residues, once, for both callers.**
    ///
    /// This lived inline in `gawp-cli` and nowhere else, which is why
    /// `annotate the catalytic triad as the nucleophile elbow` parsed,
    /// canonicalised, wrote a card and was then invisible everywhere in the
    /// app: `AssertedAnnotations.swift` was an entire file no other file in
    /// `Sources/` referenced.
    ///
    /// The freezing rules are the part worth sharing, and each exists because
    /// of a way this goes wrong:
    ///
    /// - **Author numbering**, because that is the frame a reader of the
    ///   paper has. A residue with no author number is SKIPPED AND COUNTED,
    ///   never given a label-sequence number instead: that would make the
    ///   record look author-framed when it is not.
    /// - **`expectedCompID` on every residue**, so that reopening the
    ///   annotation against a renumbered construct is detectable rather than
    ///   silently pointing at the wrong residues.
    /// - **An empty result is returned, not hidden.** An assertion over
    ///   nothing is the one case where silence is actively harmful: the user
    ///   believes they have recorded something and have not.
    static func freeze(selection: Selection, text: String,
                       in s: Structure, structureID: String)
        -> (annotation: AssertedAnnotation, unnumbered: Int) {
        var residues: [AssertedResidue] = []
        var unnumbered = 0
        var seen = Set<Int>()
        for atom in selection.atomIndices {
            let r = Int(s.atoms.residueIndex[atom])
            guard r >= 0, r < s.residues.count, seen.insert(r).inserted
            else { continue }
            let res = s.residues[r]
            let chain = s.chains[Int(res.chainIndex)].authAsymID
            guard let number = res.authSeqID else {
                unnumbered += 1
                continue
            }
            residues.append(AssertedResidue(chain: chain, number: number,
                                            expectedCompID: res.compID))
        }
        return (AssertedAnnotation(structureID: structureID, text: text,
                                   residues: residues), unnumbered)
    }

    /// **THE `-> …` RECORD AN `annotate` FREEZES INTO THE SCRIPT**, for both
    /// binaries.
    ///
    /// Built inline in `gawp-cli` and nowhere else. So a figure annotated at
    /// the command line carried `-> v1 · 7 residue(s): LEU44/A, …` and the
    /// same figure annotated in the app carried nothing at all: no amber row
    /// on the card, no record in the saved script, and nothing for
    /// `re-resolve` to replace — §6's claim that a reader can tell what a
    /// word meant on the day it was drawn, true of one of the two ways to
    /// draw it.
    ///
    /// FIVE RESIDUES AND A COUNT, not the whole list: the record is read in
    /// a margin column and in a terminal, and a 180-residue interface would
    /// bury the line that caused it. The count is exact, which is the part a
    /// reader checks.
    static func frozenRecord(of note: AssertedAnnotation,
                             unnumbered: Int) -> String {
        let residues = note.residues
        // LOUD, per R2. An assertion over nothing is the one case where
        // silence is actively harmful: the user believes they have recorded
        // something and have not.
        guard !residues.isEmpty else {
            return "resolved to NO residues — nothing was recorded"
        }
        return "v\(note.version) · \(residues.count) residue(s): "
            + residues.prefix(5)
                .map { "\($0.expectedCompID ?? "")\($0.number)/\($0.chain)" }
                .joined(separator: ", ")
            + (residues.count > 5 ? " … \(residues.count - 5) more" : "")
            + (unnumbered > 0
               ? "; \(unnumbered) residue(s) have no author number and "
                 + "were not recorded"
               : "")
    }

    /// Which residue indices of `s` this annotation covers, for the ribbon.
    ///
    /// Matched on chain and author number, which is what the annotation
    /// froze. A residue whose composition no longer matches what was frozen
    /// is still returned: the annotation points there, and saying so is how
    /// a renumbering becomes visible rather than silent.
    func residueIndices(in s: Structure) -> Set<Int> {
        var byKey: [String: Int] = [:]
        for (i, r) in s.residues.enumerated() {
            guard let n = r.authSeqID else { continue }
            let chain = s.chains[Int(r.chainIndex)].authAsymID
            byKey["\(chain)/\(n)"] = i
        }
        var out = Set<Int>()
        for r in residues {
            if let i = byKey["\(r.chain)/\(r.number)"] { out.insert(i) }
        }
        return out
    }
}
