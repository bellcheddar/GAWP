import Foundation

/// **WHICH MOTIF A LABELLED POSITION BELONGS TO.**
///
/// Marc, 2026-12-03: *"a kinase should be loaded and coloured using KLIFS
/// motifs by default, each motif in a different colour … do the same for
/// GPCRs using GPCRdb for TM helices"*.
///
/// KLIFS answers per POSITION, not per motif: `I.1`, `g.l.4`, `αC.11`,
/// `DFG.81`. The part before the final number is the motif, and that is the
/// whole of the grouping — but it has to be written down somewhere a test
/// can reach, because getting it wrong silently produces eighty-five
/// one-residue motifs and eighty-five colours, which looks like a feature.
///
/// GPCRdb answers per residue with a segment already named: `TM1`, `ECL2`,
/// `H8`. Nothing to parse, and it is here beside the other one so the two
/// sources produce the same shape for the renderer.
public enum MotifGrouping {

    /// `g.l.4` → `g.l`, `αC.11` → `αC`, `DFG.81` → `DFG`, `I.1` → `I`.
    ///
    /// **THE LAST DOT, NOT THE FIRST.** `g.l.4` has two, and splitting on
    /// the first gives `g` — which would put the glycine-rich loop in the
    /// same group as nothing else and leave `l.4` as a motif of its own.
    public static func motif(ofKlifsLabel label: String) -> String? {
        let text = label.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        guard let dot = text.lastIndex(of: ".") else {
            // A label with no number at all is its own motif.
            return text
        }
        let head = String(text[text.startIndex..<dot])
        let tail = text[text.index(after: dot)...]
        // If what follows the last dot is not a number, the dot was part
        // of the name and the whole label is the motif.
        guard !tail.isEmpty, tail.allSatisfy(\.isNumber) else { return text }
        return head.isEmpty ? nil : head
    }

    /// **READABLE NAMES FOR THE SHORT ONES.** `g.l` is the glycine-rich
    /// loop to somebody who already knows and nothing to anybody else, and
    /// a legend exists for the second reader.
    public static let klifsNames: [String: String] = [
        "g.l": "glycine-rich loop",
        "αC": "αC helix",
        "aC": "αC helix",
        "b.l": "β-sheet linker",
        "hinge": "hinge",
        "linker": "linker",
        "DFG": "DFG motif",
        "GK": "gatekeeper",
        "I": "β1",
        "II": "β2",
        "III": "β3",
        "IV": "β4",
        "V": "β5",
        "VI": "β6",
        "VII": "β7",
        "VIII": "β8",
        "xDFG": "xDFG",
    ]

    /// The motif a KLIFS position names, in words where there are words.
    public static func readable(_ motif: String) -> String {
        klifsNames[motif] ?? motif
    }

    /// **RESIDUE INDEX → MOTIF, from KLIFS positions.**
    ///
    /// `KlifsPosition.residue` is an AUTHOR number and already in this
    /// model's numbering — the table at the top of `DomainAnnotations`
    /// says so, and mapping it again is a mistake this project has made.
    /// So the only lookup is author number to residue index.
    public static func map(klifs positions: [KlifsPosition],
                           in s: Structure,
                           chain: String?) -> [Int: String] {
        var byAuthor: [Int: Int] = [:]
        for (index, r) in s.residues.enumerated() {
            // KLIFS numbers and names by the file, whatever a script
            // has since called things. See `Renaming`.
            guard let number = s.fileSeqID(index) else { continue }
            if let chain, r.chainIndex < s.chains.count,
               s.fileChainID(r.chainIndex) != chain { continue }
            // First wins: an insertion code can repeat a number, and the
            // first is the one KLIFS means.
            if byAuthor[number] == nil { byAuthor[number] = index }
        }
        var out: [Int: String] = [:]
        for p in positions {
            guard let number = p.residue,
                  let index = byAuthor[number],
                  let motif = motif(ofKlifsLabel: p.label) else { continue }
            out[index] = readable(motif)
        }
        return out
    }

    /// **RESIDUE INDEX → SEGMENT, from GPCRdb residues.**
    ///
    /// GPCRdb numbers by the UniProt sequence, so these go through the
    /// same author lookup only when the structure's numbering matches;
    /// the caller supplies the mapping it already used for the chips.
    public static func map(segments: [(residue: Int, segment: String)],
                           in s: Structure) -> [Int: String] {
        var out: [Int: String] = [:]
        for item in segments {
            guard item.residue >= 0, item.residue < s.residues.count,
                  !item.segment.isEmpty else { continue }
            out[item.residue] = item.segment
        }
        return out
    }
}
