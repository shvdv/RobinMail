import Foundation

struct Blacklist: Codable, Sendable {
    var excludedDomains: Set<String>
    var excludedEmails: Set<String>
    var excludedPatterns: [String]
    var allowedDomains: Set<String>
    var isAllowlistMode: Bool
    /// When true (default), common free email providers (Gmail, Hotmail, Outlook, etc.)
    /// are automatically treated as allowed in allowlist mode.
    var allowPublicDomains: Bool

    static let empty = Blacklist(
        excludedDomains: [],
        excludedEmails: [],
        excludedPatterns: [],
        allowedDomains: [],
        isAllowlistMode: false,
        allowPublicDomains: true
    )

    /// Pre-filled defaults for new users — provides useful starting patterns
    /// and serves as examples of the wildcard syntax.
    static let defaults = Blacklist(
        excludedDomains: [],
        excludedEmails: [],
        excludedPatterns: [
            "noreply*",
            "no-reply*",
            "donotreply*",
            "mailer-daemon*",
            "postmaster*",
            "bounce*",
            "notifications*",
        ],
        allowedDomains: [],
        isAllowlistMode: false,
        allowPublicDomains: true
    )

    // MARK: - Public (free) email domains

    /// Well-known free / consumer email providers.
    static let publicDomains: Set<String> = [
        // Google
        "gmail.com", "googlemail.com",
        // Microsoft
        "hotmail.com", "hotmail.nl", "hotmail.co.uk", "hotmail.fr", "hotmail.de",
        "hotmail.it", "hotmail.es", "hotmail.be",
        "outlook.com", "outlook.nl", "outlook.co.uk", "outlook.fr", "outlook.de",
        "live.com", "live.nl", "live.co.uk", "live.fr", "live.de", "live.be",
        "msn.com",
        // Yahoo
        "yahoo.com", "yahoo.nl", "yahoo.co.uk", "yahoo.fr", "yahoo.de",
        "yahoo.it", "yahoo.es", "yahoo.co.in",
        "ymail.com", "rocketmail.com",
        // Apple
        "icloud.com", "me.com", "mac.com",
        // AOL
        "aol.com", "aol.co.uk",
        // ProtonMail
        "protonmail.com", "proton.me", "pm.me",
        // Others
        "zoho.com",
        "mail.com",
        "gmx.com", "gmx.de", "gmx.net", "gmx.at",
        "yandex.com", "yandex.ru",
        "tutanota.com", "tuta.io",
        "hey.com",
        "fastmail.com",
        // Dutch providers
        "ziggo.nl", "kpnmail.nl", "xs4all.nl", "planet.nl", "hetnet.nl",
        "home.nl", "upcmail.nl", "casema.nl", "chello.nl",
    ]

    // MARK: - Codable (backwards compatible)

    enum CodingKeys: String, CodingKey {
        case excludedDomains, excludedEmails, excludedPatterns
        case allowedDomains, isAllowlistMode, allowPublicDomains
    }

    init(excludedDomains: Set<String>, excludedEmails: Set<String>,
         excludedPatterns: [String], allowedDomains: Set<String>,
         isAllowlistMode: Bool, allowPublicDomains: Bool = true)
    {
        self.excludedDomains = excludedDomains
        self.excludedEmails = excludedEmails
        self.excludedPatterns = excludedPatterns
        self.allowedDomains = allowedDomains
        self.isAllowlistMode = isAllowlistMode
        self.allowPublicDomains = allowPublicDomains
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        excludedDomains = try c.decode(Set<String>.self, forKey: .excludedDomains)
        excludedEmails = try c.decode(Set<String>.self, forKey: .excludedEmails)
        excludedPatterns = try c.decode([String].self, forKey: .excludedPatterns)
        allowedDomains = try c.decode(Set<String>.self, forKey: .allowedDomains)
        isAllowlistMode = try c.decode(Bool.self, forKey: .isAllowlistMode)
        // New field — default to true if missing in older data files.
        allowPublicDomains = try c.decodeIfPresent(Bool.self, forKey: .allowPublicDomains) ?? true
    }

    // MARK: - No-reply patterns

    static let defaultNoReplyPatterns: Set<String> = [
        "noreply", "no-reply", "donotreply", "mailer-daemon",
        "postmaster", "bounce", "notifications",
    ]

    // MARK: - Exclusion logic

    func isExcluded(email: String, domain: String) -> Bool {
        let lowerEmail = email.lowercased()
        let lowerDomain = domain.lowercased()

        // In allowlist mode, public domains auto-allow is combined with the
        // explicit allowlist. Outside allowlist mode, only the explicit
        // allowlist overrides the hidden-domains list — public domains follow
        // normal hidden-list rules so the user can still hide gmail.com etc.
        let isExplicitlyAllowed = allowedDomains.contains(lowerDomain)
        let isPublicAllowed = isAllowlistMode && allowPublicDomains
            && Self.publicDomains.contains(lowerDomain)
        let domainIsAllowed = isExplicitlyAllowed || isPublicAllowed

        // Allowlist mode: reject anything that isn't explicitly allowed.
        if isAllowlistMode {
            if !domainIsAllowed { return true }
        }

        // Domain-level exclusion — skipped when the domain is explicitly
        // allowed, so the allowlist takes precedence over the hidden list.
        if !domainIsAllowed {
            if excludedDomains.contains(lowerDomain) { return true }
        }

        // Individual email exclusions always apply, even for allowed domains.
        if excludedEmails.contains(lowerEmail) { return true }

        // Built-in no-reply patterns always apply.
        let localPart = lowerEmail.split(separator: "@").first.map(String.init) ?? ""
        if Self.defaultNoReplyPatterns.contains(where: { localPart.contains($0) }) { return true }

        // User-defined wildcard patterns always apply.
        for pattern in excludedPatterns {
            if matchesPattern(email: lowerEmail, pattern: pattern.lowercased()) {
                return true
            }
        }

        return false
    }

    private func matchesPattern(email: String, pattern: String) -> Bool {
        let regexPattern = "^" + NSRegularExpression.escapedPattern(for: pattern)
            .replacingOccurrences(of: "\\*", with: ".*") + "$"
        return email.matchesRegex(regexPattern)
    }

    mutating func addDomain(_ domain: String) { excludedDomains.insert(domain.lowercased()) }
    mutating func removeDomain(_ domain: String) { excludedDomains.remove(domain.lowercased()) }
    mutating func addEmail(_ email: String) { excludedEmails.insert(email.lowercased()) }
    mutating func removeEmail(_ email: String) { excludedEmails.remove(email.lowercased()) }

    mutating func addPattern(_ pattern: String) {
        let p = pattern.trimmed
        if !p.isEmpty && !excludedPatterns.contains(p) { excludedPatterns.append(p) }
    }

    mutating func removePattern(at index: Int) {
        guard excludedPatterns.indices.contains(index) else { return }
        excludedPatterns.remove(at: index)
    }

    mutating func addAllowedDomain(_ domain: String) { allowedDomains.insert(domain.lowercased()) }
    mutating func removeAllowedDomain(_ domain: String) { allowedDomains.remove(domain.lowercased()) }

    func exportAsJSON() throws -> Data { try JSONEncoder().encode(self) }
    static func importFromJSON(_ data: Data) throws -> Blacklist { try JSONDecoder().decode(Blacklist.self, from: data) }
}
