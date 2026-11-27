import CoreGraphics
import Foundation

let opts: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
let list = (CGWindowListCopyWindowInfo(opts, kCGNullWindowID) as? [[String: Any]]) ?? []
var found = 0
for w in list {
    let owner = w[kCGWindowOwnerName as String] as? String ?? "?"
    let layer = w[kCGWindowLayer as String] as? Int ?? -1
    let pid = w[kCGWindowOwnerPID as String] as? Int ?? -1
    let bounds = w[kCGWindowBounds as String] as? [String: Any] ?? [:]
    if owner.contains("ScreenQA") || owner.contains("ScreenQABar") || layer == 25 {
        found += 1
        print("owner=\(owner) pid=\(pid) layer=\(layer) bounds=\(bounds)")
    }
}
print("total_windows=\(list.count) matched=\(found)")
