import Testing
@testable import GAWPMigrate

@Suite("GAWPMigrate · module")
struct ModuleTests {
    @Test("spec version is pinned")
    func specVersion() { #expect(GAWPMigrate.specVersion == "0.1") }
}
