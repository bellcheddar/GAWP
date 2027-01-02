import Foundation

extension SceneState {
    /// **EVERYTHING ABOUT THE SCENE A STATEMENT COULD LEGITIMATELY
    /// CHANGE**, as one string to compare. Not the script and not the
    /// count of statements applied: both move for a statement that did
    /// nothing. Not the antecedent either — every statement sets that.
    ///
    /// It was a list inside the app's own report of whether a line did
    /// anything; it is here since 2027-01-02 because the check on a
    /// model's suggestion asks the same question of a copy of the scene,
    /// and a second list would have been a second answer.
    public var whatShows: String {
        [
            "\(furniture)",
            "\(styles)", "\(colours)", "\(hidden)",
            "\(labelled)", "\(labelEachResidue)",
            "\(carbonColour)", "\(rankingBy)",
            "\(decorations)", "\(transparency)",
            "\(materials)", "\(colourSchemes)",
            "\(colourRanges)", "\(carve.keys.sorted())",
            "\(colourRampHues)",
            "\(String(describing: mapColour))",
            "\(String(describing: labelColour))",
            "\(String(describing: selected))",
            "\(names.keys.sorted())",
        ].joined(separator: "|")
    }
}
