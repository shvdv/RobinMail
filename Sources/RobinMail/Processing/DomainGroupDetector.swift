import Foundation

/// Detects domains that likely belong to the same organisation by comparing
/// the base name (the part before the TLD).
/// For example, `acme.com`, `acme.nl`, and `acme.co.uk` all share the base name "acme".
enum DomainGroupDetector {

    /// Known multi-part country TLDs (e.g. `.co.uk`, `.com.au`).
    private static let multiPartTLDs: Set<String> = [
        "co.uk", "co.nl", "co.jp", "co.kr", "co.in", "co.za", "co.nz",
        "com.au", "com.br", "com.cn", "com.mx", "com.sg", "com.hk", "com.tw",
        "org.uk", "org.au", "net.au", "ac.uk", "gov.uk",
    ]

    /// Extract the base name from a domain, stripping the TLD.
    /// Examples:
    ///   - `acme.com` → `acme`
    ///   - `acme.co.uk` → `acme`
    ///   - `my-company.nl` → `my-company`
    ///   - `sub.acme.com` → `acme` (takes second-to-last part for subdomains)
    static func baseName(for domain: String) -> String {
        let lower = domain.lowercased()

        // Check for multi-part TLDs first
        for tld in multiPartTLDs {
            if lower.hasSuffix(".\(tld)") {
                let withoutTLD = String(lower.dropLast(tld.count + 1))
                let parts = withoutTLD.split(separator: ".")
                return String(parts.last ?? Substring(withoutTLD))
            }
        }

        // Standard single-part TLD
        let parts = lower.split(separator: ".")
        guard parts.count >= 2 else { return lower }

        // For subdomains (e.g. mail.acme.com), take second-to-last part
        if parts.count > 2 {
            return String(parts[parts.count - 2])
        }

        return String(parts[0])
    }

    /// Detect groups of related domains from the given domain records.
    /// Returns only groups with 2+ domains (single domains are not suggestions).
    /// Excludes free email providers (gmail, outlook, etc.).
    static func detectGroups(from domainRecords: [DomainRecord]) -> [DomainGroupSuggestion] {
        // Filter out free email providers
        let corporateDomains = domainRecords.filter {
            !RegexPatterns.freeEmailProviders.contains($0.domain.lowercased())
        }

        // Group by base name
        var groups: [String: [(domain: String, contactCount: Int)]] = [:]
        for record in corporateDomains {
            let base = baseName(for: record.domain)
            guard !base.isEmpty else { continue }
            groups[base, default: []].append((record.domain, record.contactCount))
        }

        // Only keep groups with 2+ domains
        return groups.compactMap { base, members in
            guard members.count >= 2 else { return nil }

            let sortedMembers = members.sorted { $0.contactCount > $1.contactCount }
            let totalContacts = members.reduce(0) { $0 + $1.contactCount }

            // Suggest the company name from the base name (capitalised)
            let suggestedCompany = base.split(separator: "-")
                .map { String($0).capitalized }
                .joined(separator: " ")

            return DomainGroupSuggestion(
                id: UUID(),
                baseName: base,
                suggestedCompany: suggestedCompany,
                domains: sortedMembers.map(\.domain),
                totalContacts: totalContacts
            )
        }
        .sorted { $0.totalContacts > $1.totalContacts }
    }
}
