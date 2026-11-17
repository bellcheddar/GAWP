import Testing
@testable import GAWPCore

@Suite("GAWPCore · module")
struct ModuleTests {
    @Test("spec version is pinned")
    func specVersion() { #expect(GAWPCore.specVersion == "0.1") }
}
