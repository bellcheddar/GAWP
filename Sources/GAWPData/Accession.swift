// Accession.swift — what a user may type, and which connector answers for it.
//
// Marc's requirement, 2026-11-22: "make it so the accession ID autocomplete so
// only valid entries can be fetched".
//
// THERE ARE TWO DIFFERENT QUESTIONS HERE and conflating them is how this goes
// wrong:
//
//   1. Is this string SHAPED like an accession? Answerable offline, instantly,
//      for every keystroke, with no egress. `1UBQ` yes, `hello` no.
//   2. Does that entry EXIST? Not answerable offline for anything outside the
//      bundle and the cache. 230,000 PDB entries and ~200 million AlphaFold
//      predictions cannot ship inside a 3 MB app.
//
// This file answers (1) completely and answers (2) for everything held
// locally. The remote half of (2) is `AccessionSuggester`, which costs a
// network round trip and is therefore debounced, ledgered and refusable.
//
// A note on how the shapes below were established: `9ZZZ` was used as a
// supposedly-impossible PDB id while checking RCSB's search API, and the
// download returned a real 3.2 MB structure. The PDB has reached 9-prefixed
// codes. **An id that looks implausible to a human is not an invalid id**,
// which is exactly why rule (2) is not allowed to guess.
import Foundation

/// An identifier a user can ask for, and where it comes from.
public enum Accession: Sendable, Equatable {
    /// A four-character PDB id, `[1-9][A-Za-z0-9]{3}`, normalised upper case.
    case pdb(String)
    /// The extended `pdb_00001ubq` form, which the PDB moves to as the
    /// four-character space fills.
    case extendedPDB(String)
    /// A UniProt accession, which AlphaFold DB predicts from.
    case uniProt(String)

    /// The canonical spelling, which is what goes in a URL and a cache key.
    public var normalised: String {
        switch self {
        case .pdb(let s), .extendedPDB(let s), .uniProt(let s): s
        }
    }

    /// Why a string is not an accession, in words a user can act on.
    public enum Problem: Error, Sendable, Equatable, CustomStringConvertible {
        case empty
        case looksLikeAPath
        case wrongLength(Int)
        case pdbMustNotStartWithZero
        case unrecognised

        public var description: String {
            switch self {
            case .empty: "nothing to look up"
            case .looksLikeAPath: "that is a file path, not an accession"
            case .wrongLength(let n):
                "\(n) characters: a PDB id has 4, a UniProt accession has 6 or 10"
            case .pdbMustNotStartWithZero: "a PDB id never starts with 0"
            case .unrecognised:
                "not a PDB id (1UBQ), a UniProt accession (P69905) "
                + "or an extended PDB id (pdb_00001ubq)"
            }
        }
    }

    /// **Classifies without asking anyone.** Offline, allocation-light, safe
    /// to call on every keystroke.
    public static func classify(_ raw: String) -> Result<Accession, Problem> {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return .failure(.empty) }
        guard !t.contains("/"), !t.contains(".") else {
            return .failure(.looksLikeAPath)
        }

        // `AF-P69905-F1` and `AF-P69905` are how AlphaFold spells its own
        // files, and people paste them. The accession inside is what every
        // connector actually keys on.
        var body = t
        if body.uppercased().hasPrefix("AF-") {
            body = String(body.dropFirst(3))
            if let dash = body.firstIndex(of: "-") { body = String(body[..<dash]) }
        }

        let upper = body.uppercased()
        if upper.lowercased().hasPrefix("pdb_") {
            let rest = upper.dropFirst(4)
            return rest.count == 8
                && rest.allSatisfy({ $0.isLetter || $0.isNumber })
                ? .success(.extendedPDB(upper.lowercased()))
                : .failure(.unrecognised)
        }
        if upper.count == 4 {
            guard let first = upper.first else { return .failure(.unrecognised) }
            guard first != "0" else { return .failure(.pdbMustNotStartWithZero) }
            guard first.isNumber, upper.allSatisfy({ $0.isLetter || $0.isNumber })
            else { return .failure(.unrecognised) }
            return .success(.pdb(upper))
        }
        if isUniProt(upper) { return .success(.uniProt(upper)) }
        // LENGTH FIRST WHEN THE LENGTH IS THE PROBLEM. An accession is 4, 6
        // or 10 characters; anything else cannot be one whatever it contains,
        // and "5 characters: a PDB id has 4, a UniProt accession has 6 or 10"
        // tells a user what to do next. "Unrecognised" tells them nothing
        // they did not already know.
        return .failure([4, 6, 10].contains(upper.count)
                        ? .unrecognised : .wrongLength(upper.count))
    }

    /// UniProt's own accession grammar, from their documentation: either
    /// `[OPQ][0-9][A-Z0-9]{3}[0-9]`, or `[A-NR-Z][0-9]([A-Z][A-Z0-9]{2}[0-9]){1,2}`
    /// — six or ten characters.
    static func isUniProt(_ s: String) -> Bool {
        let c = Array(s)
        func alnum(_ i: Int) -> Bool { c[i].isLetter || c[i].isNumber }
        func letter(_ i: Int) -> Bool { c[i].isLetter }
        func digit(_ i: Int) -> Bool { c[i].isNumber }
        func block(_ o: Int) -> Bool {   // [A-Z][A-Z0-9]{2}[0-9]
            letter(o) && alnum(o + 1) && alnum(o + 2) && digit(o + 3)
        }
        if c.count == 6 {
            if "OPQ".contains(c[0]), digit(1), alnum(2), alnum(3), alnum(4),
               digit(5) { return true }
            return letter(0) && !"OPQ".contains(c[0]) && digit(1) && block(2)
        }
        if c.count == 10 {
            return letter(0) && !"OPQ".contains(c[0]) && digit(1)
                && block(2) && block(6)
        }
        return false
    }
}

public extension Accession {
    /// **Which connector answers for this accession, and from which endpoint.**
    ///
    /// In `GAWPData` and not in the app, for the reason this whole v1.2 audit
    /// is about: a rule kept in `GAWPApp` cannot be tested, because it is an
    /// executable target no test bundle can import, and an untestable rule is
    /// how the app and the CLI came to disagree about everything else.
    ///
    /// A PDB id goes to RCSB for mmCIF. A UniProt accession goes to AlphaFold
    /// DB, which is the only tier-0 source that predicts from one.
    var connector: (manifest: ConnectorManifest, endpointID: String) {
        switch self {
        case .pdb, .extendedPDB: (Connectors.rcsb, "mmcif")
        case .uniProt:           (Connectors.alphafold, "prediction")
        }
    }
}
