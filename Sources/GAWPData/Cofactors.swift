// Cofactors.swift — PDBe's cofactor list, frozen.
//
// **WHY A TABLE AND NOT A GUESS.** `the co-factor` meant `the ligand` until
// 2026-11-26, which is right in a one-ligand figure and wrong in exactly the
// structures anyone says the word about. Marc ruled on the alternative: match
// the structure's own ligands against PDBe's published list, resolve when one
// matches, propose the candidates when several do.
//
// No viewer defines the word. PyMOL, ChimeraX and Mol* were all checked and
// none of them has a `cofactor` selector, so there is no convention to follow
// and the only defensible answer is somebody else's published, citable list.
//
// **SOURCE.** https://www.ebi.ac.uk/pdbe/api/pdb/compound/cofactors, fetched
// 2026-11-26. 27 classes, 364 chemical component ids. PDBe returns a
// twenty-eighth class named "NA" carrying no ids, which is dropped here.
//
// **WHAT IS NOT IN IT, and this is the point of using a real list:** ATP,
// ADP, GTP and every metal ion. They are substrates and ions, not cofactors,
// however often a figure legend calls them one. `the cofactor` on a kinase
// with ATP bound says so rather than selecting the ATP.
//
// **FROZEN, deliberately.** The table is committed rather than fetched: R7
// forbids a test that reaches the network, and a figure's meaning must not
// change because a database was updated between two runs of the same script.
// `GRAMMAR.md` §6 requires a vague term to resolve ONCE and freeze its answer
// into the script, which is the other half of the same argument.
import Foundation

public enum Cofactors {

    /// Chemical component id to the PDBe class it belongs to.
    public static let byCompID: [String: String] = [
        // Adenosylcobalamin (4)
        "B12": "Adenosylcobalamin", "CNC": "Adenosylcobalamin",
        "COB": "Adenosylcobalamin", "COY": "Adenosylcobalamin",
        // Ascorbic acid (1)
        "ASC": "Ascorbic acid",
        // Biopterin (8)
        "4AB": "Biopterin", "7AP": "Biopterin", "BHS": "Biopterin",
        "BIO": "Biopterin", "H2B": "Biopterin", "H4B": "Biopterin",
        "HBI": "Biopterin", "WSD": "Biopterin",
        // Biotin (5)
        "BTI": "Biotin", "BTN": "Biotin", "BYT": "Biotin", "DTB": "Biotin",
        "Y7Y": "Biotin",
        // Coenzyme A (75)
        "01A": "Coenzyme A", "01K": "Coenzyme A", "0ET": "Coenzyme A",
        "1C4": "Coenzyme A", "1CV": "Coenzyme A", "1CZ": "Coenzyme A",
        "1HA": "Coenzyme A", "1VU": "Coenzyme A", "1XE": "Coenzyme A",
        "2CP": "Coenzyme A", "2NE": "Coenzyme A", "3CP": "Coenzyme A",
        "3H9": "Coenzyme A", "3HC": "Coenzyme A", "4CA": "Coenzyme A",
        "4CO": "Coenzyme A", "8JD": "Coenzyme A", "8Z2": "Coenzyme A",
        "ACO": "Coenzyme A", "AMX": "Coenzyme A", "BCA": "Coenzyme A",
        "BCO": "Coenzyme A", "BSJ": "Coenzyme A", "BYC": "Coenzyme A",
        "CA3": "Coenzyme A", "CA5": "Coenzyme A", "CA6": "Coenzyme A",
        "CA8": "Coenzyme A", "CAA": "Coenzyme A", "CAJ": "Coenzyme A",
        "CAO": "Coenzyme A", "CIC": "Coenzyme A", "CMC": "Coenzyme A",
        "CMX": "Coenzyme A", "CO6": "Coenzyme A", "CO8": "Coenzyme A",
        "COA": "Coenzyme A", "COD": "Coenzyme A", "COF": "Coenzyme A",
        "COO": "Coenzyme A", "COT": "Coenzyme A", "COW": "Coenzyme A",
        "COZ": "Coenzyme A", "DCA": "Coenzyme A", "DCC": "Coenzyme A",
        "FAM": "Coenzyme A", "FCX": "Coenzyme A", "FRE": "Coenzyme A",
        "FYN": "Coenzyme A", "GRA": "Coenzyme A", "HAX": "Coenzyme A",
        "HMG": "Coenzyme A", "HSC": "Coenzyme A", "HXC": "Coenzyme A",
        "MCA": "Coenzyme A", "MCD": "Coenzyme A", "MDE": "Coenzyme A",
        "MLC": "Coenzyme A", "MYA": "Coenzyme A", "NHM": "Coenzyme A",
        "NHQ": "Coenzyme A", "NHW": "Coenzyme A", "NMX": "Coenzyme A",
        "OXK": "Coenzyme A", "S0N": "Coenzyme A", "SCA": "Coenzyme A",
        "SCD": "Coenzyme A", "SCO": "Coenzyme A", "SDX": "Coenzyme A",
        "SOP": "Coenzyme A", "T1G": "Coenzyme A", "TC6": "Coenzyme A",
        "WCA": "Coenzyme A", "YNC": "Coenzyme A", "ZOZ": "Coenzyme A",
        // Coenzyme B (6)
        "SHT": "Coenzyme B", "TP7": "Coenzyme B", "TPZ": "Coenzyme B",
        "TXZ": "Coenzyme B", "XP8": "Coenzyme B", "XP9": "Coenzyme B",
        // Coenzyme M (1)
        "COM": "Coenzyme M",
        // Dipyrromethane (3)
        "18W": "Dipyrromethane", "29P": "Dipyrromethane",
        "DPM": "Dipyrromethane",
        // Factor F430 (2)
        "F43": "Factor F430", "M43": "Factor F430",
        // Flavin Mononucleotide (7)
        "4LS": "Flavin Mononucleotide", "4LU": "Flavin Mononucleotide",
        "FMN": "Flavin Mononucleotide", "FNR": "Flavin Mononucleotide",
        "FNS": "Flavin Mononucleotide", "IRF": "Flavin Mononucleotide",
        "RBF": "Flavin Mononucleotide",
        // Flavin adenine dinucleotide (15)
        "6FA": "Flavin adenine dinucleotide",
        "FA8": "Flavin adenine dinucleotide",
        "FAA": "Flavin adenine dinucleotide",
        "FAB": "Flavin adenine dinucleotide",
        "FAD": "Flavin adenine dinucleotide",
        "FAE": "Flavin adenine dinucleotide",
        "FAO": "Flavin adenine dinucleotide",
        "FAS": "Flavin adenine dinucleotide",
        "FCG": "Flavin adenine dinucleotide",
        "FDA": "Flavin adenine dinucleotide",
        "FED": "Flavin adenine dinucleotide",
        "FSH": "Flavin adenine dinucleotide",
        "P5F": "Flavin adenine dinucleotide",
        "RFL": "Flavin adenine dinucleotide",
        "SFD": "Flavin adenine dinucleotide",
        // Glutathione (53)
        "0HG": "Glutathione", "0HH": "Glutathione", "1JO": "Glutathione",
        "1JP": "Glutathione", "1R4": "Glutathione", "3GC": "Glutathione",
        "48T": "Glutathione", "5AU": "Glutathione", "ABY": "Glutathione",
        "AHE": "Glutathione", "ATA": "Glutathione", "BOB": "Glutathione",
        "BYG": "Glutathione", "EPY": "Glutathione", "ESG": "Glutathione",
        "GBI": "Glutathione", "GBP": "Glutathione", "GBX": "Glutathione",
        "GDN": "Glutathione", "GDS": "Glutathione", "GF5": "Glutathione",
        "GGC": "Glutathione", "GIP": "Glutathione", "GNB": "Glutathione",
        "GPR": "Glutathione", "GPS": "Glutathione", "GS8": "Glutathione",
        "GSB": "Glutathione", "GSF": "Glutathione", "GSH": "Glutathione",
        "GSM": "Glutathione", "GSN": "Glutathione", "GSO": "Glutathione",
        "GTB": "Glutathione", "GTD": "Glutathione", "GTS": "Glutathione",
        "GTX": "Glutathione", "GTY": "Glutathione", "GVX": "Glutathione",
        "HAG": "Glutathione", "IBG": "Glutathione", "ICY": "Glutathione",
        "JM2": "Glutathione", "JM5": "Glutathione", "JM7": "Glutathione",
        "L9X": "Glutathione", "LEE": "Glutathione", "LZ6": "Glutathione",
        "RGE": "Glutathione", "TGG": "Glutathione", "TS5": "Glutathione",
        "VWW": "Glutathione", "ZBF": "Glutathione",
        // Heme (25)
        "6HE": "Heme", "7HE": "Heme", "CCH": "Heme", "COH": "Heme",
        "DDH": "Heme", "DHE": "Heme", "FDE": "Heme", "FMI": "Heme",
        "HAS": "Heme", "HDD": "Heme", "HDE": "Heme", "HEA": "Heme",
        "HEB": "Heme", "HEC": "Heme", "HEM": "Heme", "HIF": "Heme",
        "ISW": "Heme", "MH0": "Heme", "MNH": "Heme", "MNR": "Heme",
        "PP9": "Heme", "SH0": "Heme", "SRM": "Heme", "ZEM": "Heme",
        "ZNH": "Heme",
        // Lipoic acid (2)
        "LPA": "Lipoic acid", "LPB": "Lipoic acid",
        // MIO (1)
        "MDO": "MIO",
        // Menaquinone (1)
        "MQ7": "Menaquinone",
        // Molybdopterin (9)
        "2MD": "Molybdopterin", "MCN": "Molybdopterin",
        "MGD": "Molybdopterin", "MSS": "Molybdopterin",
        "MTE": "Molybdopterin", "MTQ": "Molybdopterin",
        "MTV": "Molybdopterin", "PCD": "Molybdopterin",
        "XAX": "Molybdopterin",
        // Nicotinamide-adenine dinucleotide (44)
        "0WD": "Nicotinamide-adenine dinucleotide",
        "1DG": "Nicotinamide-adenine dinucleotide",
        "3AA": "Nicotinamide-adenine dinucleotide",
        "3CD": "Nicotinamide-adenine dinucleotide",
        "6V0": "Nicotinamide-adenine dinucleotide",
        "8ID": "Nicotinamide-adenine dinucleotide",
        "A3D": "Nicotinamide-adenine dinucleotide",
        "AP0": "Nicotinamide-adenine dinucleotide",
        "CND": "Nicotinamide-adenine dinucleotide",
        "DG1": "Nicotinamide-adenine dinucleotide",
        "DN4": "Nicotinamide-adenine dinucleotide",
        "EAD": "Nicotinamide-adenine dinucleotide",
        "ENA": "Nicotinamide-adenine dinucleotide",
        "LNC": "Nicotinamide-adenine dinucleotide",
        "N01": "Nicotinamide-adenine dinucleotide",
        "NA0": "Nicotinamide-adenine dinucleotide",
        "NAD": "Nicotinamide-adenine dinucleotide",
        "NAE": "Nicotinamide-adenine dinucleotide",
        "NAI": "Nicotinamide-adenine dinucleotide",
        "NAJ": "Nicotinamide-adenine dinucleotide",
        "NAP": "Nicotinamide-adenine dinucleotide",
        "NAQ": "Nicotinamide-adenine dinucleotide",
        "NAX": "Nicotinamide-adenine dinucleotide",
        "NBD": "Nicotinamide-adenine dinucleotide",
        "NBP": "Nicotinamide-adenine dinucleotide",
        "NDC": "Nicotinamide-adenine dinucleotide",
        "NDE": "Nicotinamide-adenine dinucleotide",
        "NDO": "Nicotinamide-adenine dinucleotide",
        "NDP": "Nicotinamide-adenine dinucleotide",
        "NHD": "Nicotinamide-adenine dinucleotide",
        "NPW": "Nicotinamide-adenine dinucleotide",
        "ODP": "Nicotinamide-adenine dinucleotide",
        "P1H": "Nicotinamide-adenine dinucleotide",
        "PAD": "Nicotinamide-adenine dinucleotide",
        "SAD": "Nicotinamide-adenine dinucleotide",
        "SAE": "Nicotinamide-adenine dinucleotide",
        "SND": "Nicotinamide-adenine dinucleotide",
        "TAD": "Nicotinamide-adenine dinucleotide",
        "TAP": "Nicotinamide-adenine dinucleotide",
        "TDT": "Nicotinamide-adenine dinucleotide",
        "TXD": "Nicotinamide-adenine dinucleotide",
        "TXE": "Nicotinamide-adenine dinucleotide",
        "TXP": "Nicotinamide-adenine dinucleotide",
        "ZID": "Nicotinamide-adenine dinucleotide",
        // Orthoquinone residues (LTQ, TTQ, CTQ) (4)
        "0AF": "Orthoquinone residues (LTQ, TTQ, CTQ)",
        "TOQ": "Orthoquinone residues (LTQ, TTQ, CTQ)",
        "TQQ": "Orthoquinone residues (LTQ, TTQ, CTQ)",
        "TRQ": "Orthoquinone residues (LTQ, TTQ, CTQ)",
        // Phosphopantetheine (1)
        "PNS": "Phosphopantetheine",
        // Pyridoxal 5'-phosphate (10)
        "MPL": "Pyridoxal 5'-phosphate", "NOP": "Pyridoxal 5'-phosphate",
        "NPL": "Pyridoxal 5'-phosphate", "PDP": "Pyridoxal 5'-phosphate",
        "PLP": "Pyridoxal 5'-phosphate", "PLR": "Pyridoxal 5'-phosphate",
        "PMP": "Pyridoxal 5'-phosphate", "PXP": "Pyridoxal 5'-phosphate",
        "PZP": "Pyridoxal 5'-phosphate", "UAH": "Pyridoxal 5'-phosphate",
        // Pyrroloquinoline Quinone (1)
        "PQQ": "Pyrroloquinoline Quinone",
        // S-adenosylmethionine (24)
        "0UM": "S-adenosylmethionine", "0XU": "S-adenosylmethionine",
        "0Y0": "S-adenosylmethionine", "0Y1": "S-adenosylmethionine",
        "0Y2": "S-adenosylmethionine", "36A": "S-adenosylmethionine",
        "37H": "S-adenosylmethionine", "4IK": "S-adenosylmethionine",
        "62X": "S-adenosylmethionine", "6NR": "S-adenosylmethionine",
        "76H": "S-adenosylmethionine", "76J": "S-adenosylmethionine",
        "76K": "S-adenosylmethionine", "76L": "S-adenosylmethionine",
        "76M": "S-adenosylmethionine", "EEM": "S-adenosylmethionine",
        "K15": "S-adenosylmethionine", "SA8": "S-adenosylmethionine",
        "SAH": "S-adenosylmethionine", "SAM": "S-adenosylmethionine",
        "SFG": "S-adenosylmethionine", "SMM": "S-adenosylmethionine",
        "SX0": "S-adenosylmethionine", "TT8": "S-adenosylmethionine",
        // Tetrahydrofolic acid (8)
        "1YJ": "Tetrahydrofolic acid", "C2F": "Tetrahydrofolic acid",
        "FFO": "Tetrahydrofolic acid", "FON": "Tetrahydrofolic acid",
        "FOZ": "Tetrahydrofolic acid", "THF": "Tetrahydrofolic acid",
        "THG": "Tetrahydrofolic acid", "THH": "Tetrahydrofolic acid",
        // Thiamine diphosphate (38)
        "1TP": "Thiamine diphosphate", "1U0": "Thiamine diphosphate",
        "2TP": "Thiamine diphosphate", "5GY": "Thiamine diphosphate",
        "8EF": "Thiamine diphosphate", "8EL": "Thiamine diphosphate",
        "8EO": "Thiamine diphosphate", "8FL": "Thiamine diphosphate",
        "8PA": "Thiamine diphosphate", "D7K": "Thiamine diphosphate",
        "EN0": "Thiamine diphosphate", "HTL": "Thiamine diphosphate",
        "M6T": "Thiamine diphosphate", "N1T": "Thiamine diphosphate",
        "N3T": "Thiamine diphosphate", "R1T": "Thiamine diphosphate",
        "S1T": "Thiamine diphosphate", "T5X": "Thiamine diphosphate",
        "T6F": "Thiamine diphosphate", "TD6": "Thiamine diphosphate",
        "TD7": "Thiamine diphosphate", "TD8": "Thiamine diphosphate",
        "TD9": "Thiamine diphosphate", "TDK": "Thiamine diphosphate",
        "TDL": "Thiamine diphosphate", "TDM": "Thiamine diphosphate",
        "TDP": "Thiamine diphosphate", "TDW": "Thiamine diphosphate",
        "THD": "Thiamine diphosphate", "THV": "Thiamine diphosphate",
        "THW": "Thiamine diphosphate", "THY": "Thiamine diphosphate",
        "TP8": "Thiamine diphosphate", "TPP": "Thiamine diphosphate",
        "TPU": "Thiamine diphosphate", "TPW": "Thiamine diphosphate",
        "TZD": "Thiamine diphosphate", "WWF": "Thiamine diphosphate",
        // Topaquinone (10)
        "1TY": "Topaquinone", "2TY": "Topaquinone", "AGQ": "Topaquinone",
        "G27": "Topaquinone", "HCC": "Topaquinone", "P2Q": "Topaquinone",
        "P3Q": "Topaquinone", "TPQ": "Topaquinone", "TYQ": "Topaquinone",
        "TYY": "Topaquinone",
        // Ubiquinone (6)
        "4YP": "Ubiquinone", "AT5": "Ubiquinone", "UQ1": "Ubiquinone",
        "UQ2": "Ubiquinone", "UQ5": "Ubiquinone", "UQ6": "Ubiquinone",
    ]

    /// How many classes the table covers, for a test that would otherwise
    /// have to count the strings.
    public static var classCount: Int { Set(byCompID.values).count }

    /// The class a component belongs to, or nil when it is not a cofactor.
    public static func cofactorClass(of compID: String) -> String? {
        byCompID[compID.uppercased()]
    }
}
