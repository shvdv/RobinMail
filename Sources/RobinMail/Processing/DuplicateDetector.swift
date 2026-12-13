import Foundation

/// Detects potential duplicate contacts across different email addresses
/// using name similarity, domain matching, and other signals.
///
/// **Grouping strategy**: Only high-confidence matches (exact name, same email
/// prefix, same name + same domain) are grouped transitively via Union-Find.
/// Fuzzy matches (similar name, initial expansion) are kept as standalone
/// 2-contact groups to prevent chain reactions that snowball hundreds of
/// unrelated contacts into a single mega-group.
enum DuplicateDetector {

    /// Maximum contacts before disabling cross-domain fuzzy matching (O(n^2) concern).
    private static let crossDomainFuzzyLimit = 2000

    /// Maximum contacts per domain for same-domain fuzzy matching.
    /// Domains with more contacts than this are skipped (O(n^2) would be too expensive
    /// and large generic domains produce too many false positives).
    private static let sameDomainFuzzyLimit = 200

    /// Minimum Levenshtein similarity to flag as a fuzzy match.
    private static let similarityThreshold = 0.80

    /// Generic/role email local parts that should not trigger same-local-part matching.
    private static let genericLocalParts: Set<String> = [
        "info", "contact", "admin", "office", "support", "sales",
        "hello", "mail", "noreply", "no-reply", "help", "team",
        "billing", "service", "webmaster", "postmaster", "enquiries",
        "general", "reception", "hr", "jobs", "press", "media"
    ]

    /// Progress callback type for reporting detection progress to the UI.
    typealias ProgressCallback = @Sendable (String) -> Void

    // MARK: - Public API

    /// Run potential duplicate detection on the given contacts, excluding previously dismissed pairs.
    /// The optional `progress` callback reports step descriptions for UI display.
    static func detect(
        contacts: [Contact],
        dismissedPairs: Set<String>,
        progress: ProgressCallback? = nil
    ) -> [DuplicateGroup] {
        guard contacts.count >= 2 else { return [] }

        progress?("Building indices\u{2026}")

        // Only consider contacts with full names (first + last) for name-based matching.
        // Single-word names like "Carol" cause false positives across unrelated contacts.
        let named = contacts.filter {
            let name = $0.fullName.trimmingCharacters(in: .whitespaces)
            return !name.isEmpty && name.contains(" ")
        }

        // Step 1: Build lookup indices
        var fullNameIndex: [String: [Contact]] = [:]
        var domainIndex: [String: [Contact]] = [:]

        for contact in named {
            let nameKey = contact.fullName.lowercased()
            fullNameIndex[nameKey, default: []].append(contact)

            let domainKey = contact.domain.lowercased()
            domainIndex[domainKey, default: []].append(contact)
        }

        // Collect candidate pairs with reasons
        var pairReasons: [String: Set<DuplicateMatchReason>] = [:]

        // Step 2: Same email local part match (works on ALL contacts, not just named ones)
        var localPartIndex: [String: [Contact]] = [:]
        for contact in contacts {
            let email = contact.email.lowercased()
            guard let atIndex = email.firstIndex(of: "@") else { continue }
            let localPart = String(email[email.startIndex..<atIndex])
            // Skip generic/role addresses and very short local parts
            guard localPart.count >= 3, !genericLocalParts.contains(localPart) else { continue }
            localPartIndex[localPart, default: []].append(contact)
        }

        // Pre-calculate total pairs for Step 2 progress
        var step2Total = 0
        for (_, group) in localPartIndex where group.count >= 2 {
            step2Total += group.count * (group.count - 1) / 2
        }
        var step2Done = 0
        progress?("Checking email patterns\u{2026} 0 / \(step2Total) pairs")

        for (_, group) in localPartIndex where group.count >= 2 {
            for i in 0..<group.count {
                for j in (i + 1)..<group.count {
                    step2Done += 1
                    if step2Done % 500 == 0 || step2Done == step2Total {
                        progress?("Checking email patterns\u{2026} \(step2Done) / \(step2Total) pairs")
                    }

                    let a = group[i]
                    let b = group[j]
                    guard a.email.lowercased() != b.email.lowercased() else { continue }

                    // When both contacts have full names (first + last), require
                    // last names to be similar. This prevents grouping people who
                    // share a first name or username but have different last names
                    // (e.g. "peter@a.com" Peter Johnson vs "peter@b.com" Peter Williams).
                    let aName = a.fullName.trimmingCharacters(in: .whitespaces)
                    let bName = b.fullName.trimmingCharacters(in: .whitespaces)
                    if !aName.isEmpty && aName.contains(" ") &&
                       !bName.isEmpty && bName.contains(" ") {
                        // Both have full names — require last name similarity
                        let aLast = a.lastName.lowercased()
                        let bLast = b.lastName.lowercased()
                        if !aLast.isEmpty && !bLast.isEmpty {
                            let lastSim = normalizedSimilarity(aLast, bLast)
                            if lastSim < 0.80 { continue }
                        }
                    } else if !aName.isEmpty && !bName.isEmpty {
                        // At least one has only a single-word name — use full name similarity
                        let sim = normalizedSimilarity(aName.lowercased(), bName.lowercased())
                        if sim < 0.50 { continue }
                    }

                    let key = pairKey(a, b)
                    pairReasons[key, default: []].insert(.sameEmailLocalPart)
                }
            }
        }

        // Step 3: Exact full name match (different emails)
        guard named.count >= 2 else {
            progress?("Building results\u{2026}")
            return buildResults(pairReasons: pairReasons, contacts: contacts, dismissedPairs: dismissedPairs)
        }

        progress?("Checking exact name matches\u{2026}")
        for (_, group) in fullNameIndex where group.count >= 2 {
            for i in 0..<group.count {
                for j in (i + 1)..<group.count {
                    if group[i].email.lowercased() != group[j].email.lowercased() {
                        let key = pairKey(group[i], group[j])
                        pairReasons[key, default: []].insert(.exactNameMatch)

                        // Check if also same domain
                        if group[i].domain.lowercased() == group[j].domain.lowercased() {
                            pairReasons[key, default: []].insert(.sameNameSameDomain)
                        }
                    }
                }
            }
        }

        // Step 4: Same-domain fuzzy + initial matching
        // Skip free email providers — different people often share gmail.com, outlook.com, etc.
        // Cap per-domain comparisons to avoid O(n^2) blowup on large domains.
        var step4Total = 0
        for (domain, dc) in domainIndex where dc.count >= 2 {
            guard !RegexPatterns.freeEmailProviders.contains(domain) else { continue }
            guard dc.count <= sameDomainFuzzyLimit else { continue }
            step4Total += dc.count * (dc.count - 1) / 2
        }
        var step4Done = 0
        progress?("Fuzzy name matching\u{2026} 0 / \(step4Total) pairs")

        for (domain, domainContacts) in domainIndex where domainContacts.count >= 2 {
            guard !RegexPatterns.freeEmailProviders.contains(domain) else { continue }
            guard domainContacts.count <= sameDomainFuzzyLimit else { continue }

            for i in 0..<domainContacts.count {
                for j in (i + 1)..<domainContacts.count {
                    step4Done += 1
                    if step4Done % 500 == 0 || step4Done == step4Total {
                        progress?("Fuzzy name matching\u{2026} \(step4Done) / \(step4Total) pairs")
                    }

                    let a = domainContacts[i]
                    let b = domainContacts[j]
                    guard a.email.lowercased() != b.email.lowercased() else { continue }

                    let key = pairKey(a, b)

                    // Fuzzy name matching
                    let sim = normalizedSimilarity(a.fullName.lowercased(), b.fullName.lowercased())
                    if sim >= similarityThreshold && !pairReasons[key, default: []].contains(.exactNameMatch) {
                        pairReasons[key, default: []].insert(.similarName(similarity: sim))
                    }

                    // Initial expansion matching
                    if matchesViaInitialExpansion(a, b) {
                        pairReasons[key, default: []].insert(.initialExpansionMatch)
                    }
                }
            }
        }

        // Step 5: Cross-domain fuzzy matching (only for smaller datasets)
        if named.count <= crossDomainFuzzyLimit {
            let step5Total = named.count * (named.count - 1) / 2
            var step5Done = 0
            progress?("Cross-domain matching\u{2026} 0 / \(step5Total) pairs")

            for i in 0..<named.count {
                for j in (i + 1)..<named.count {
                    step5Done += 1
                    if step5Done % 500 == 0 || step5Done == step5Total {
                        progress?("Cross-domain matching\u{2026} \(step5Done) / \(step5Total) pairs")
                    }

                    let a = named[i]
                    let b = named[j]
                    guard a.email.lowercased() != b.email.lowercased() else { continue }
                    guard a.domain.lowercased() != b.domain.lowercased() else { continue }

                    let key = pairKey(a, b)
                    guard pairReasons[key] == nil else { continue } // Already found

                    let sim = normalizedSimilarity(a.fullName.lowercased(), b.fullName.lowercased())
                    if sim >= similarityThreshold {
                        pairReasons[key, default: []].insert(.similarName(similarity: sim))
                    }

                    if matchesViaInitialExpansion(a, b) {
                        pairReasons[key, default: []].insert(.initialExpansionMatch)
                    }
                }
            }
        }

        progress?("Building results\u{2026}")
        return buildResults(pairReasons: pairReasons, contacts: contacts, dismissedPairs: dismissedPairs)
    }

    // MARK: - Result Building

    /// Filter dismissed pairs, build groups (transitive for high-confidence,
    /// standalone pairs for fuzzy-only), score and sort.
    private static func buildResults(
        pairReasons: [String: Set<DuplicateMatchReason>],
        contacts: [Contact],
        dismissedPairs: Set<String>
    ) -> [DuplicateGroup] {
        var pairReasons = pairReasons

        // Filter out dismissed pairs
        for dismissedKey in dismissedPairs {
            pairReasons.removeValue(forKey: dismissedKey)
        }

        guard !pairReasons.isEmpty else { return [] }

        // Build email-to-contact lookup (all contacts, not just named ones)
        let contactByEmail = Dictionary(
            contacts.map { ($0.email.lowercased(), $0) },
            uniquingKeysWith: { first, _ in first }
        )

        // Separate high-confidence pairs (safe to chain transitively) from
        // fuzzy-only pairs (kept as standalone 2-contact groups to prevent chain reactions).
        //
        // High confidence: exactNameMatch, sameNameSameDomain
        //   → These are name-verified and safe to chain transitively.
        //
        // Fuzzy only: sameEmailLocalPart, similarName, initialExpansionMatch
        //   → sameEmailLocalPart is NOT chained because nameless contacts can act
        //     as bridges between unrelated people (e.g. "peter@a.com" Peter Johnson
        //     ↔ "peter@b.com" (no name) ↔ "peter@c.com" Mary Brown → false group).
        //     When contacts DO share the same name, exactNameMatch handles the chaining.
        var highConfidencePairs: [String: Set<DuplicateMatchReason>] = [:]
        var fuzzyOnlyPairs: [String: Set<DuplicateMatchReason>] = [:]

        for (key, reasons) in pairReasons {
            let hasHighConfidence = reasons.contains { reason in
                switch reason {
                case .exactNameMatch, .sameNameSameDomain:
                    return true
                case .sameEmailLocalPart, .similarName, .initialExpansionMatch:
                    return false
                }
            }
            if hasHighConfidence {
                highConfidencePairs[key] = reasons
            } else {
                fuzzyOnlyPairs[key] = reasons
            }
        }

        // Build transitive groups from high-confidence pairs only
        var groups = buildTransitiveGroups(
            pairReasons: highConfidencePairs,
            contactByEmail: contactByEmail
        )

        // Build a lookup: email → group index (for deduplication with fuzzy pairs)
        var emailToGroupIndex: [String: Int] = [:]
        for (i, group) in groups.enumerated() {
            for contact in group.contacts {
                emailToGroupIndex[contact.email.lowercased()] = i
            }
        }

        // Build standalone 2-contact groups from fuzzy-only pairs.
        // Skip if both contacts already appear in the same high-confidence group.
        for (key, reasons) in fuzzyOnlyPairs {
            let emails = key.split(separator: "|").map(String.init)
            guard emails.count == 2 else { continue }

            // If both contacts are already in the same transitive group, skip
            if let g1 = emailToGroupIndex[emails[0]],
               let g2 = emailToGroupIndex[emails[1]],
               g1 == g2 {
                continue
            }

            let pairContacts = emails.compactMap { contactByEmail[$0] }
            guard pairContacts.count == 2 else { continue }

            let score = computeScore(contacts: pairContacts, reasons: reasons)
            let confidence = DuplicateMatchConfidence.fromScore(score)

            groups.append(DuplicateGroup(
                id: UUID(),
                contacts: pairContacts.sorted { $0.email < $1.email },
                reasons: reasons,
                confidence: confidence,
                score: score
            ))
        }

        // Score and sort groups
        return groups
            .sorted { $0.score > $1.score || ($0.score == $1.score && $0.contacts.count > $1.contacts.count) }
    }

    // MARK: - Pair Key

    /// Creates a canonical key for an email pair (sorted alphabetically, joined by "|").
    private static func pairKey(_ a: Contact, _ b: Contact) -> String {
        let sorted = [a.email.lowercased(), b.email.lowercased()].sorted()
        return sorted.joined(separator: "|")
    }

    // MARK: - Initial Expansion Matching

    /// Check if one contact has an initial (e.g., "J.") that matches the other's full first name.
    private static func matchesViaInitialExpansion(_ a: Contact, _ b: Contact) -> Bool {
        guard a.lastName.lowercased() == b.lastName.lowercased(),
              !a.lastName.isEmpty else { return false }

        let aIsInitial = NameParser.isInitial(a.firstName)
        let bIsInitial = NameParser.isInitial(b.firstName)

        if aIsInitial && !bIsInitial && !b.firstName.isEmpty {
            let initial = a.firstName.first?.lowercased() ?? ""
            return b.firstName.lowercased().hasPrefix(initial)
        }

        if bIsInitial && !aIsInitial && !a.firstName.isEmpty {
            let initial = b.firstName.first?.lowercased() ?? ""
            return a.firstName.lowercased().hasPrefix(initial)
        }

        return false
    }

    // MARK: - Transitive Group Building

    /// Build transitive groups from high-confidence pairs using Union-Find.
    /// Only called with pairs that are safe to chain (exact name, same local part, same name+domain).
    private static func buildTransitiveGroups(
        pairReasons: [String: Set<DuplicateMatchReason>],
        contactByEmail: [String: Contact]
    ) -> [DuplicateGroup] {
        guard !pairReasons.isEmpty else { return [] }

        // Union-Find for transitive closure (iterative to prevent stack overflow)
        var parent: [String: String] = [:]
        var rank: [String: Int] = [:]

        func find(_ x: String) -> String {
            if parent[x] == nil { parent[x] = x }
            // Walk to root
            var root = x
            while parent[root] != root { root = parent[root]! }
            // Path compression
            var node = x
            while node != root {
                let next = parent[node]!
                parent[node] = root
                node = next
            }
            return root
        }

        func union(_ x: String, _ y: String) {
            let px = find(x)
            let py = find(y)
            guard px != py else { return }
            // Union by rank to keep trees shallow
            let rx = rank[px, default: 0]
            let ry = rank[py, default: 0]
            if rx < ry {
                parent[px] = py
            } else if rx > ry {
                parent[py] = px
            } else {
                parent[py] = px
                rank[px] = rx + 1
            }
        }

        // Union all pairs
        var allReasons: [String: Set<DuplicateMatchReason>] = [:]
        for (key, reasons) in pairReasons {
            let emails = key.split(separator: "|").map(String.init)
            guard emails.count == 2 else { continue }
            union(emails[0], emails[1])
            allReasons[key] = reasons
        }

        // Group emails by root
        var emailGroups: [String: Set<String>] = [:]
        for email in parent.keys {
            let root = find(email)
            emailGroups[root, default: []].insert(email)
        }

        // Build DuplicateGroup for each cluster
        var groups: [DuplicateGroup] = []
        for (_, emails) in emailGroups {
            let contacts = emails.compactMap { contactByEmail[$0] }
            guard contacts.count >= 2 else { continue }

            // Collect all reasons for pairs in this group
            var groupReasons: Set<DuplicateMatchReason> = []
            for i in 0..<contacts.count {
                for j in (i + 1)..<contacts.count {
                    let key = [contacts[i].email.lowercased(), contacts[j].email.lowercased()].sorted().joined(separator: "|")
                    if let reasons = allReasons[key] {
                        groupReasons.formUnion(reasons)
                    }
                }
            }

            let score = computeScore(contacts: contacts, reasons: groupReasons)
            let confidence = DuplicateMatchConfidence.fromScore(score)

            groups.append(DuplicateGroup(
                id: UUID(),
                contacts: contacts.sorted { $0.email < $1.email },
                reasons: groupReasons,
                confidence: confidence,
                score: score
            ))
        }

        return groups
    }

    // MARK: - Scoring

    private static func computeScore(contacts: [Contact], reasons: Set<DuplicateMatchReason>) -> Int {
        var score = 0

        for reason in reasons {
            switch reason {
            case .exactNameMatch:
                score += 40
            case .sameNameSameDomain:
                score += 30
            case .similarName(let similarity):
                score += similarity >= 0.90 ? 35 : 25
            case .initialExpansionMatch:
                score += 20
            case .sameEmailLocalPart:
                score += 40
            }
        }

        // Same domain bonus (skip for free email providers — meaningless for gmail.com etc.)
        let domains = Set(contacts.map { $0.domain.lowercased() })
        if domains.count == 1, let domain = domains.first,
           !RegexPatterns.freeEmailProviders.contains(domain) {
            score += 15
        }

        // Same company bonus (non-empty)
        let companies = Set(contacts.map { $0.company.lowercased() }.filter { !$0.isEmpty })
        if companies.count == 1 {
            score += 10
        }

        // Overlapping source files bonus
        if contacts.count >= 2 {
            let firstFiles = contacts[0].sourceFiles
            let hasOverlap = contacts.dropFirst().contains { !$0.sourceFiles.isDisjoint(with: firstFiles) }
            if hasOverlap {
                score += 5
            }
        }

        return score
    }

    // MARK: - Levenshtein Distance

    /// Compute normalized similarity between two strings (0.0 = completely different, 1.0 = identical).
    static func normalizedSimilarity(_ a: String, _ b: String) -> Double {
        let a = Array(a)
        let b = Array(b)
        let maxLen = max(a.count, b.count)
        guard maxLen > 0 else { return 1.0 }

        // Length-difference pruning: if strings differ too much in length,
        // the similarity can't possibly reach useful thresholds.
        let lenDiff = abs(a.count - b.count)
        let bestPossible = 1.0 - Double(lenDiff) / Double(maxLen)
        if bestPossible < similarityThreshold {
            return bestPossible
        }

        var prev = Array(0...b.count)
        var curr = Array(repeating: 0, count: b.count + 1)

        for i in 1...a.count {
            curr[0] = i
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                curr[j] = min(prev[j] + 1, curr[j - 1] + 1, prev[j - 1] + cost)
            }
            swap(&prev, &curr)
        }

        return 1.0 - Double(prev[b.count]) / Double(maxLen)
    }
}
