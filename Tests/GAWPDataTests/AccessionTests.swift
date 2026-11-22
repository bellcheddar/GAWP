import Testing
import Foundation
@testable import GAWPData

/// **What a user may type into `load`, decided offline.**
///
/// Marc's requirement: autocomplete so that only valid entries can be
/// fetched. Two questions hide inside that, and this suite is about the one
/// that can be answered with no network: is the string SHAPED like an
/// accession? Whether the entry exists is `AccessionSuggester`'s problem and
/// costs a round trip.
///
/// The case that matters most here is `9ZZZ`. While checking RCSB's search
/// API it was used as a supposedly-impossible id, and the download returned a
/// real 3.2 MB structure: the PDB has reached 9-prefixed codes. **An id that
/// looks implausible to a human is a valid id**, and a validator that encoded
/// anyone's sense of plausibility would reject real entries.
@Suite("accession shapes")
struct AccessionTests {

    func ok(_ s: String) -> Accession? {
        switch Accession.classify(s) {
        case .success(let a): return a
        case .failure: return nil
        }
    }
    func problem(_ s: String) -> Accession.Problem? {
        switch Accession.classify(s) {
        case .success: return nil
        case .failure(let p): return p
        }
    }

    @Test("four-character PDB ids, normalised upper case")
    func pdbIDs() {
        #expect(ok("1UBQ") == .pdb("1UBQ"), "1UBQ: \(String(describing: ok("1UBQ")))")
        #expect(ok("1ubq") == .pdb("1UBQ"), "lower case did not normalise")
        #expect(ok("4hhb") == .pdb("4HHB"), "4hhb: \(String(describing: ok("4hhb")))")
        #expect(ok("1bna") == .pdb("1BNA"), "a fixture id was rejected")
        // The one that proved the point.
        #expect(ok("9ZZZ") == .pdb("9ZZZ"),
                "9ZZZ is a real entry and was rejected as implausible")
    }

    @Test("a PDB id never starts with zero, and is said so by name")
    func zeroPrefix() {
        #expect(problem("0ABC") == .pdbMustNotStartWithZero,
                "0ABC gave \(String(describing: problem("0ABC")))")
    }

    @Test("four letters are not a PDB id")
    func lettersAreNotIDs() {
        #expect(problem("ABCD") == .unrecognised,
                "ABCD gave \(String(describing: problem("ABCD")))")
    }

    @Test("UniProt accessions, six and ten characters")
    func uniProt() {
        #expect(ok("P69905") == .uniProt("P69905"), "haemoglobin alpha rejected")
        #expect(ok("Q8N3R9") == .uniProt("Q8N3R9"), "Q8N3R9 rejected")
        #expect(ok("A0A023GPI8") == .uniProt("A0A023GPI8"),
                "a ten-character accession was rejected")
        #expect(ok("p69905") == .uniProt("P69905"), "lower case did not normalise")
    }

    /// AlphaFold spells its own files `AF-P69905-F1-model_v6.cif`, and people
    /// paste the stem. The accession inside is what every connector keys on.
    @Test("an AF-prefixed name yields the accession inside it")
    func alphaFoldPrefix() {
        #expect(ok("AF-P69905-F1") == .uniProt("P69905"),
                "AF-P69905-F1: \(String(describing: ok("AF-P69905-F1")))")
        #expect(ok("AF-P69905") == .uniProt("P69905"),
                "AF-P69905: \(String(describing: ok("AF-P69905")))")
    }

    @Test("the extended PDB id form")
    func extended() {
        #expect(ok("pdb_00001ubq") == .extendedPDB("pdb_00001ubq"),
                "extended id: \(String(describing: ok("pdb_00001ubq")))")
    }

    /// A PATH IS NOT AN ACCESSION, and saying "not a PDB id" to someone who
    /// typed a filename is an answer that helps nobody. `load` accepts both,
    /// so this classifier has to hand the path case back rather than claim it.
    @Test("a path is refused as a path")
    func paths() {
        #expect(problem("/Users/dellboy/1ubq.cif") == .looksLikeAPath,
                "a path gave \(String(describing: problem("/Users/dellboy/1ubq.cif")))")
        #expect(problem("1ubq.cif") == .looksLikeAPath,
                "a bare filename gave \(String(describing: problem("1ubq.cif")))")
    }

    @Test("empty and wrong-length inputs name what is wrong")
    func lengths() {
        #expect(problem("") == .empty, "empty gave \(String(describing: problem("")))")
        #expect(problem("   ") == .empty, "whitespace was not treated as empty")
        #expect(problem("hello") == .wrongLength(5),
                "hello gave \(String(describing: problem("hello")))")
        #expect(problem("ABCDEFGHIJK") == .wrongLength(11),
                "an 11-character string gave \(String(describing: problem("ABCDEFGHIJK")))")
    }

    /// NEGATIVE CONTROL. Without this the suite passes for a classifier that
    /// accepts everything, which is the failure mode that matters: this exists
    /// to stop a fetch, and one that never stops anything is worse than none
    /// because it is believed.
    @Test("rubbish is refused")
    func rubbishIsRefused() {
        for junk in ["hello world", "!!!!", "1", "12", "123", "λλλλ", "null"] {
            #expect(problem(junk) != nil, "\(junk) was accepted as an accession")
        }
    }
}
