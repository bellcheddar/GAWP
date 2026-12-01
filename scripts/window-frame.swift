// Prints the on-screen frame and CGWindowID of an application's windows.
//
// `screencapture -l <id>` crops to a window exactly, which is what the App
// Store wants, and nothing in the base system prints that id. The alternative
// routes each need a permission or a dependency this does not: System Events
// needs Accessibility, and PyObjC is not installed.
//
// Output, one window per line:  <id> <x> <y> <w> <h> <owner> <pid>
//
// **THE PID IS THERE BECAUSE A NAME IS NOT AN IDENTITY.** Filtering on the
// owner's name alone picks the FIRST GAWP window on screen, which is
// whichever instance happens to be frontmost — so a capture taken while
// Marc had the app open photographed HIS window, and a "before" and an
// "after" shot came back byte-for-byte identical because neither was the
// build under test. Hours went into reading those pictures. A caller that
// launched the app knows its pid; let it say so.
import CoreGraphics
import Foundation

let wanted = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : nil
guard let list = CGWindowListCopyWindowInfo(
        [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        as? [[String: Any]] else {
    FileHandle.standardError.write(Data("cannot list windows\n".utf8))
    exit(1)
}
var printed = 0
for w in list {
    guard let owner = w[kCGWindowOwnerName as String] as? String,
          let id = w[kCGWindowNumber as String] as? Int,
          let pid = w[kCGWindowOwnerPID as String] as? Int,
          let b = w[kCGWindowBounds as String] as? [String: Any],
          let x = b["X"] as? Double, let y = b["Y"] as? Double,
          let width = b["Width"] as? Double, let height = b["Height"] as? Double
    else { continue }
    if let wanted, owner != wanted { continue }
    // Skip the shadow-only and menu-bar slivers an app also owns.
    if width < 200 || height < 200 { continue }
    print("\(id) \(Int(x)) \(Int(y)) \(Int(width)) \(Int(height)) \(owner) \(pid)")
    printed += 1
}
if printed == 0 {
    FileHandle.standardError.write(Data(
        "no window of \(wanted ?? "any app") is on screen\n".utf8))
    exit(1)
}
