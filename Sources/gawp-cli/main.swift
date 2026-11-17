import GAWPGrammar

// Full subcommand surface lands in task 1.15.
let args = Array(CommandLine.arguments.dropFirst())
if args.first == "--version" || args.isEmpty {
    print("gawp-cli — GAWP spec \(GAWPGrammar.specVersion)")
}
