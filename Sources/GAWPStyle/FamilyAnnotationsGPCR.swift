import Foundation
import GAWPData

/// **THE RECEPTOR'S HELICES, WHICH ARE GPCRdb'S AND NOT THE FILE'S.**
///
/// `FamilyAnnotations` itself lives in `GAWPData`; this half lives here
/// because the last step — turning GPCRdb's generic numbering into a
/// residue-index map — is `MarginPanels.gpcrdbMotifs`, and `GAWPStyle` is
/// where that is. The app reaches the same two functions through
/// `GAWPApp.gpcrdbChips`, so the tool and the app colour a receptor from
/// one source of truth rather than two implementations of it.
///
/// **WHY THIS IS THREE REQUESTS AND KLIFS IS TWO.** KLIFS is keyed by PDB
/// ID. GPCRdb is keyed by the protein, so the chain is SIFTS (which
/// UniProt entry is this chain?), UniProt (what is it called?), then
/// GPCRdb (where are its segments?). Any of them may decline, and every
/// failure returns nil: a receptor drawn with invented helices would be a
/// wrong picture presented as evidence.
extension FamilyAnnotations {

    /// GPCRdb segments — TM1–TM7, the loops, H8, the termini — keyed by
    /// residue INDEX, like `Structure.motifs`.
    ///
    /// Nil for anything GPCRdb does not recognise, which is most of the
    /// PDB and is not a failure.
    public static func gpcrdbMotifs(
        for s: Structure, pdb: String, chain: String,
        transport: any Transport = URLSessionTransport()) async -> [Int: String]? {
        let hosts: Set<String> = [Connectors.sifts.host,
                                  Connectors.uniprot.host,
                                  Connectors.gpcrdb.host]
        guard let fetcher = fetcher(hosts: hosts, transport: transport)
        else { return nil }
        let code = pdb.lowercased()
        let resolver = EntityResolver(fetcher: fetcher)
        // SIFTS first, with the file's own `_struct_ref_seq` as the
        // fallback the app uses — a structure that carries its mapping
        // should not need the network to say which entry it is.
        var mapping: SiftsMapping
        if let m = try? await resolver.sifts(
            code, reason: "GPCRdb segments for \(code.uppercased())") {
            mapping = m
        } else if let fromFile = s.fileMapping {
            mapping = fromFile
        } else {
            return nil
        }
        guard let accession = mapping.accessions(
                authorChain: s.fileChainName(said: chain)).first,
              let raw = try? await fetcher.fetch(
                Connectors.uniprot, endpointID: "entry",
                accession: accession,
                reason: "GPCRdb segments for \(code.uppercased())"),
              let entry = try? UniProtFeatures.parse(raw) else {
            return nil
        }
        let name = GPCRdb.proteinName(uniprotEntryName: entry.name)
        guard let data = try? await fetcher.fetch(
                Connectors.gpcrdb, endpointID: "residues", accession: name,
                reason: "GPCRdb numbering for \(name)"),
              let parsed = try? GPCRdb.parse(data) else {
            return nil
        }
        // **EVERY CHAIN THAT IS THIS PROTEIN, not just the one asked
        // about.**
        //
        // 4AMJ carries two copies of the receptor in the asymmetric unit.
        // Mapping one chain left the other grey beside it, so `colour the
        // protein by motif` produced a figure that coloured half the
        // protein and said nothing about why. The segments are per-chain
        // because the residue INDICES are, so each matching chain is
        // mapped and the results merged.
        var segments: [Int: String] = [:]
        for (i, c) in s.chains.enumerated()
        where mapping.accessions(authorChain: s.fileChainID(i))
            .contains(accession) {
            let part = MarginPanels.gpcrdbMotifs(
                parsed, accession: accession, mapping: mapping, in: s,
                authorChain: c.authAsymID)
            segments.merge(part) { a, _ in a }
        }
        return segments.isEmpty ? nil : segments
    }

    /// The same, for a command-line tool that is not already async.
    public static func gpcrdbMotifsSync(
        for s: Structure, pdb: String, chain: String,
        transport: any Transport = URLSessionTransport()) -> [Int: String]? {
        sync { await gpcrdbMotifs(for: s, pdb: pdb, chain: chain,
                                  transport: transport) }
    }

    /// **WHICHEVER FAMILY THIS IS, or nil.**
    ///
    /// The one entry point a figure generator wants: it does not know
    /// whether it has been handed a kinase or a receptor, and asking both
    /// in turn costs one failed lookup on the structure that is neither.
    /// KLIFS first because it is keyed by PDB ID and so answers in one
    /// request whether this is a kinase at all.
    public static func motifsSync(
        for s: Structure, pdb: String, chain: String,
        transport: any Transport = URLSessionTransport())
        -> (motifs: [Int: String], source: String)? {
        if let m = klifsMotifsSync(for: s, pdb: pdb, transport: transport) {
            return (m, "KLIFS")
        }
        if let m = gpcrdbMotifsSync(for: s, pdb: pdb, chain: chain,
                                    transport: transport) {
            return (m, "GPCRdb")
        }
        return nil
    }
}
