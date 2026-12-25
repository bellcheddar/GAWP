import Testing
import Foundation
@testable import GAWPGrammar

struct LegendDiagTests {
    @Test("parse shape after the fix")
    func diag() throws {
        var out: [String] = []
        for t in ["select residues with B-factor above 50",
                  "select residues with a B-factor above 50",
                  "select residues with a hydrophobicity above 1.5"] {
            guard let st = try? Canon.parse(t) else { out.append("\(t)=UNPARSED"); continue }
            var line = "`\(t)` mods=\(st.modifiers.map { "\($0.kind)" })"
            if case .noun(let n)? = st.object {
                line += " post=\(n.postFilters.map { "\($0.kind):\($0.canonical)" })"
            }
            out.append(line)
        }
        #expect(Bool(false), "\(out.joined(separator: " ;; "))")
    }
}
