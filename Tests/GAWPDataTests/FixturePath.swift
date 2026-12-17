import Foundation

/// **WHERE A FIXTURE LIVES IS THE RULE, so there is no rule to apply twice.**
///
/// `fixtures/cif` is the app's SAMPLE LIST: `GAWPApp.bundledSamples` offers
/// every `.cif` in it to the user, `bundle.sh` copies the directory whole,
/// and the App Store description states the count — `ListingClaimsTests`
/// fails when the two disagree, which is how this surfaced on 2026-12-16.
///
/// The synthetic fixtures are test geometry: two alanines and a
/// chloroethane, an ideal poly-alanine helix carrying pLDDT bands, a pair
/// of cofactors built to prove a refusal. They demonstrate nothing a user
/// opening a sample wants, so Marc ruled on 2026-12-16 that all three leave
/// the list. They live in `fixtures/synthetic/`, which is not copied into
/// the bundle and not counted by the claim.
///
/// A rule stated once and applied in two places is the defect this
/// repository keeps finding. The directory is the statement.
func fixtureSubdirectory(_ name: String) -> String {
    name.hasPrefix("synth-") ? "synthetic" : "cif"
}
