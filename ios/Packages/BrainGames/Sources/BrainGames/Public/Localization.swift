import Foundation

@inline(__always)
func loc(_ key: String, fallback: String) -> String {
    let s = NSLocalizedString(key, comment: "")
    return s == key ? fallback : s
}

