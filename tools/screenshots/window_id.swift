// Prints the window number and size of the largest on-screen window owned by a process id:
//   window_id <pid>   ->   "<number> <width> <height>"
import CoreGraphics
import Foundation
let pid = Int32(CommandLine.arguments[1])!
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
let mine = list.filter { ($0[kCGWindowOwnerPID as String] as? Int32) == pid && ($0[kCGWindowLayer as String] as? Int) == 0 }
let best = mine.max { a, b in
    let ra = a[kCGWindowBounds as String] as? [String: Double] ?? [:], rb = b[kCGWindowBounds as String] as? [String: Double] ?? [:]
    return (ra["Width"] ?? 0) * (ra["Height"] ?? 0) < (rb["Width"] ?? 0) * (rb["Height"] ?? 0)
}
if let w = best, let n = w[kCGWindowNumber as String] as? Int, let r = w[kCGWindowBounds as String] as? [String: Double] {
    print(n, Int(r["Width"] ?? 0), Int(r["Height"] ?? 0))
} else { exit(1) }
