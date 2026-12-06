import Foundation

// With a command (`Plugboard setup`, `Plugboard list`, …) it runs on the command line and exits;
// launched from Finder or `open` it is the menu bar app.
let args = Array(CommandLine.arguments.dropFirst())
if let first = args.first, !first.hasPrefix("-") {
    exit(CLI.run(args))
}
PlugboardApp.main()
