import Foundation

/// Pure helpers for the website blocker.
public enum DomainMatcher {
    /// "https://www.Reddit.com/r/swift?x=1" -> "reddit.com". Returns nil if it isn't a plausible domain.
    public static func normalize(_ input: String) -> String? {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let r = s.range(of: "://") { s = String(s[r.upperBound...]) }
        s = s.components(separatedBy: CharacterSet(charactersIn: "/?#")).first ?? s
        if let at = s.lastIndex(of: "@") { s = String(s[s.index(after: at)...]) }
        s = s.components(separatedBy: ":").first ?? s
        if s.hasPrefix("www.") { s.removeFirst(4) }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789-.")
        guard s.contains("."), !s.hasPrefix("."), !s.hasSuffix("."),
              s.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        return s
    }

    /// The blocked domain matching this page URL (the domain itself or any subdomain), if any.
    public static func blockedDomain(forURL urlString: String, in domains: [String]) -> String? {
        guard let host = URLComponents(string: urlString)?.host?.lowercased() else { return nil }
        return domains.first { host == $0 || host.hasSuffix("." + $0) }
    }
}
