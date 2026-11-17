import Testing
@testable import GAWPData

@Suite("GAWPData · module")
struct ModuleTests {
    @Test("spec version is pinned")
    func specVersion() { #expect(GAWPData.specVersion == "0.1") }
}
