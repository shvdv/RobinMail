import Foundation

/// Default rule-based contact extractor.
/// Extracts from headers and signatures, then cross-references to upgrade
/// name and company confidence when signature data confirms header/domain data.
final class RuleBasedExtractor: ContactExtractorProtocol {
    func extract(from email: ParsedEmail) -> [ExtractedContact] {
        // Step 1: Extract from headers (From, To, CC)
        var results = HeaderExtractor.extract(from: email)

        // Step 2: Extract structured contact data from the body (form fields)
        var bodyContacts: [ExtractedContact] = []
        if let body = email.bodyPlainText {
            bodyContacts = BodyContactExtractor.extract(from: body, sourceFile: email.filePath, emailDate: email.date)
        }

        // Step 3: Parse the signature (without creating separate contacts yet)
        let sigData: SignatureExtractor.SignatureData?
        if let body = email.bodyPlainText {
            sigData = SignatureExtractor.parseSignature(from: body, headerAddresses: email.from)
        } else {
            sigData = nil
        }

        // Step 4: Enrich with domain inference first (gives us a baseline company)
        results = results.map { DomainCompanyInferrer.enrich($0) }

        // Step 5: Cross-reference the sender with their signature data.
        // The signature belongs to the sender only: applying it to To/CC recipients
        // would give them the sender's company, job title, phone or even name.
        if let sig = sigData {
            let senderEmails = Set(email.from.map { $0.address.lowercased() })
            results = results.map { contact in
                guard senderEmails.contains(contact.email.lowercased()) else { return contact }
                return crossReference(contact: contact, signature: sig, sourceFile: email.filePath, emailDate: email.date)
            }
        }

        // Step 6: Add standalone signature contacts (emails in signature not in headers)
        if let body = email.bodyPlainText {
            let knownEmails = Set(results.map { $0.email } + bodyContacts.map { $0.email })
            let sigContacts = SignatureExtractor.extract(
                from: body,
                headerAddresses: email.from,
                sourceFile: email.filePath,
                emailDate: email.date
            ).filter { !knownEmails.contains($0.email) }
            results.append(contentsOf: sigContacts.map { DomainCompanyInferrer.enrich($0) })
        }

        // Step 7: Extract contacts from inline/quoted headers in email threads
        // (e.g. "From: Name <email>" lines in forwarded/replied message bodies)
        if let body = email.bodyPlainText {
            let knownEmails = Set(results.map { $0.email } + bodyContacts.map { $0.email })
            let inlineContacts = InlineHeaderExtractor.extract(
                from: body,
                sourceFile: email.filePath,
                emailDate: email.date
            ).filter { !knownEmails.contains($0.email) }
            results.append(contentsOf: inlineContacts.map { DomainCompanyInferrer.enrich($0) })
        }

        // Step 8: Add body-extracted contacts, preferring body data over signature data
        // for the same email address (body has explicit structured fields = higher quality)
        let bodyEmails = Set(bodyContacts.map { $0.email })
        results = results.filter { !bodyEmails.contains($0.email) }
        results.append(contentsOf: bodyContacts.map { DomainCompanyInferrer.enrich($0) })

        // Step 9: Scan full body for LinkedIn URLs and associate with contacts
        if let body = email.bodyPlainText {
            let linkedInURLs = body.extractMatches(pattern: RegexPatterns.linkedInURLPattern)
            if !linkedInURLs.isEmpty {
                results = associateLinkedInURLs(linkedInURLs, with: results, body: body)
            }
        }

        // Step 10: Attach the email subject to all extracted contacts
        let subject = email.subject.isEmpty ? nil : email.subject
        if subject != nil {
            results = results.map { $0.withSubject(subject) }
        }

        return results
    }

    /// Cross-reference a header-extracted contact with signature data.
    /// Upgrades company and name if the signature confirms or improves the data.
    private func crossReference(
        contact: ExtractedContact,
        signature: SignatureExtractor.SignatureData,
        sourceFile: String,
        emailDate: Date?
    ) -> ExtractedContact {
        var updatedCompany = contact.company
        var updatedCompanyConfidence = contact.confidenceCompany
        var updatedFirstName = contact.firstName
        var updatedLastName = contact.lastName
        var updatedNameConfidence = contact.confidenceName
        var updatedTitle = contact.title
        var evidence = contact.evidence

        // --- Company cross-referencing ---
        // If we have a domain-inferred company (e.g. "Acme"), check if the signature
        // has a full company name containing similar wording (e.g. "Acme Corporation")
        if let sigCompany = signature.company {
            let domainCompany = (contact.company ?? "").lowercased()
            let sigCompanyLower = sigCompany.lowercased()

            if domainCompany.isEmpty {
                // No company yet — use signature company directly
                updatedCompany = sigCompany
                updatedCompanyConfidence = .high
                evidence.append(FieldEvidence(
                    fieldName: "company",
                    value: sigCompany,
                    source: .signatureBlock,
                    rawText: signature.rawBlock,
                    sourceFile: sourceFile
                ))
            } else if sigCompanyLower.contains(domainCompany) && sigCompany.count > (contact.company ?? "").count {
                // Signature has a longer/fuller version that contains the domain-inferred name
                // e.g. domain gave "Acme", signature has "Acme Corporation" → upgrade
                updatedCompany = sigCompany
                updatedCompanyConfidence = .high
                evidence.append(FieldEvidence(
                    fieldName: "company",
                    value: sigCompany,
                    source: .signatureBlock,
                    rawText: signature.rawBlock,
                    sourceFile: sourceFile
                ))
            } else if domainCompany == sigCompanyLower {
                // Exact match between domain inference and signature — upgrade to medium
                updatedCompanyConfidence = .medium
            }
        }

        // --- Name cross-referencing ---
        // If we inferred a name from the email local part (medium confidence),
        // check if the signature confirms it
        if let sigName = signature.name {
            let sigParsed = NameParser.parseDisplayName(sigName)
            let currentFirst = (contact.firstName ?? "").lowercased()
            let currentLast = (contact.lastName ?? "").lowercased()
            let sigFirst = sigParsed.firstName.lowercased()
            let sigLast = sigParsed.lastName.lowercased()

            let hasCurrentName = !currentFirst.isEmpty || !currentLast.isEmpty

            if !hasCurrentName, signatureNameMatchesEmail(sigFirst: sigFirst, sigLast: sigLast, email: contact.email) {
                // No name from headers — use signature name (medium, single source)
                // but only if signature name has some plausible overlap with email address
                updatedFirstName = sigParsed.firstName.nilIfBlank
                updatedLastName = sigParsed.lastName.nilIfBlank
                updatedNameConfidence = .medium
                evidence.append(FieldEvidence(
                    fieldName: "name",
                    value: sigName,
                    source: .signatureBlock,
                    rawText: signature.rawBlock,
                    sourceFile: sourceFile
                ))
            } else if nameMatches(currentFirst: currentFirst, currentLast: currentLast, sigFirst: sigFirst, sigLast: sigLast) {
                // Signature confirms the header name — high confidence (two sources agree)
                if !sigParsed.firstName.isEmpty {
                    updatedFirstName = sigParsed.firstName
                }
                if !sigParsed.lastName.isEmpty {
                    updatedLastName = sigParsed.lastName
                }
                updatedNameConfidence = .high
                evidence.append(FieldEvidence(
                    fieldName: "name",
                    value: sigName,
                    source: .signatureBlock,
                    rawText: signature.rawBlock,
                    sourceFile: sourceFile
                ))
            }
        }

        // --- Title cross-referencing ---
        if let sigTitle = signature.title, (updatedTitle == nil || updatedTitle!.isEmpty) {
            updatedTitle = sigTitle
        }

        // The signature belongs to this contact (the sender) unless it lists other
        // email addresses but not this one.
        let signatureIsContacts = signature.emails.isEmpty
            || signature.emails.contains(where: { $0.lowercased() == contact.email.lowercased() })

        // --- LinkedIn URL cross-referencing ---
        let updatedLinkedInURL: String?
        if let existing = contact.linkedInURL {
            updatedLinkedInURL = existing
        } else if let sigLinkedIn = signature.linkedInURL, signatureIsContacts {
            updatedLinkedInURL = sigLinkedIn
        } else {
            updatedLinkedInURL = contact.linkedInURL
        }

        // --- Phone number cross-referencing ---
        let updatedPhoneNumbers: [String]?
        if let existing = contact.phoneNumbers, !existing.isEmpty {
            updatedPhoneNumbers = existing
        } else if !signature.phoneNumbers.isEmpty, signatureIsContacts {
            updatedPhoneNumbers = signature.phoneNumbers
        } else {
            updatedPhoneNumbers = contact.phoneNumbers
        }

        return ExtractedContact(
            email: contact.email,
            firstName: updatedFirstName,
            lastName: updatedLastName,
            company: updatedCompany,
            title: updatedTitle,
            domain: contact.domain,
            sourceFile: contact.sourceFile,
            evidence: evidence,
            confidenceName: updatedNameConfidence,
            confidenceCompany: updatedCompanyConfidence,
            emailDate: contact.emailDate,
            linkedInURL: updatedLinkedInURL,
            phoneNumbers: updatedPhoneNumbers
        )
    }

    /// Check if a signature-extracted name has any plausible relationship to an email address.
    /// Prevents random body text (like "One Mobile" from Zoom dial-in) from being used as a name.
    private func signatureNameMatchesEmail(sigFirst: String, sigLast: String, email: String) -> Bool {
        let localPart = email.split(separator: "@").first.map { String($0).lowercased() } ?? ""
        guard !localPart.isEmpty else { return true }

        // Split email local part by common separators
        let emailParts = localPart.split(omittingEmptySubsequences: true) { "._-".contains($0) }
            .map(String.init)

        // Check if any name component (3+ chars) appears in the email local part
        if sigFirst.count >= 3, localPart.contains(sigFirst) { return true }
        if sigLast.count >= 3, localPart.contains(sigLast) { return true }

        // Check if any email part matches a name component
        for part in emailParts where part.count >= 3 {
            if sigFirst.count >= 3, (sigFirst.hasPrefix(part) || part.hasPrefix(sigFirst)) { return true }
            if sigLast.count >= 3, (sigLast.hasPrefix(part) || part.hasPrefix(sigLast)) { return true }
        }

        return false
    }

    /// Associate LinkedIn URLs found in the body with contacts, but ONLY when there
    /// is a positive match between the LinkedIn profile slug and the contact's name or email.
    /// Never assigns a LinkedIn URL speculatively — mismatches are worse than missing data.
    private func associateLinkedInURLs(_ urls: [String], with contacts: [ExtractedContact], body: String) -> [ExtractedContact] {
        var updatedContacts = contacts
        var assignedURLs: Set<String> = Set(contacts.compactMap(\.linkedInURL))

        for url in urls {
            guard !assignedURLs.contains(url) else { continue }
            let urlLower = url.lowercased()

            // Extract the profile slug (the part after /in/ or /pub/)
            // Skip /company/ URLs — they don't map to individual contacts
            let slug: String
            if let range = urlLower.range(of: "/in/") {
                slug = String(urlLower[range.upperBound...])
                    .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            } else if let range = urlLower.range(of: "/pub/") {
                slug = String(urlLower[range.upperBound...])
                    .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            } else {
                // Company URL — skip, doesn't identify a person
                continue
            }

            guard !slug.isEmpty else { continue }

            let slugParts = slug.split(separator: "-").map(String.init)
            // Need at least 2 slug parts to form a meaningful name match (e.g., "john-doe")
            guard slugParts.count >= 2 else { continue }

            var bestMatchIndex = -1
            var bestMatchScore = 0

            for (i, contact) in updatedContacts.enumerated() where contact.linkedInURL == nil {
                let first = (contact.firstName ?? "").lowercased()
                let last = (contact.lastName ?? "").lowercased()
                let localPart = contact.email.split(separator: "@").first.map { String($0).lowercased() } ?? ""

                var score = 0

                // Check first name match against slug parts (require 3+ chars to avoid false positives)
                let firstMatch = !first.isEmpty && first.count >= 3
                    && slugParts.contains(where: { $0 == first || ($0.count >= 3 && ($0.hasPrefix(first) || first.hasPrefix($0))) })
                if firstMatch { score += 1 }

                // Check last name match against slug parts
                let lastMatch = !last.isEmpty && last.count >= 3
                    && slugParts.contains(where: { $0 == last || ($0.count >= 3 && ($0.hasPrefix(last) || last.hasPrefix($0))) })
                if lastMatch { score += 1 }

                // Check email local part match
                if !localPart.isEmpty && localPart.count >= 5 {
                    let normalizedLocal = localPart.replacingOccurrences(of: ".", with: "-")
                    if slug.contains(normalizedLocal) || normalizedLocal.contains(slug) {
                        score += 2
                    }
                }

                // Require at least both first AND last name match, or an email match
                if score >= 2 && score > bestMatchScore {
                    bestMatchScore = score
                    bestMatchIndex = i
                }
            }

            // Only assign if we found a strong positive match
            if bestMatchIndex >= 0 {
                let c = updatedContacts[bestMatchIndex]
                updatedContacts[bestMatchIndex] = ExtractedContact(
                    email: c.email,
                    firstName: c.firstName,
                    lastName: c.lastName,
                    company: c.company,
                    title: c.title,
                    domain: c.domain,
                    sourceFile: c.sourceFile,
                    evidence: c.evidence,
                    confidenceName: c.confidenceName,
                    confidenceCompany: c.confidenceCompany,
                    emailDate: c.emailDate,
                    linkedInURL: url,
                    phoneNumbers: c.phoneNumbers
                )
                assignedURLs.insert(url)
            }
        }

        return updatedContacts
    }

    /// Check if the current name (possibly from email local part) matches the signature name.
    /// Handles partial matches like "jane" matching "Jane" or "doe" matching "Doe".
    private func nameMatches(currentFirst: String, currentLast: String, sigFirst: String, sigLast: String) -> Bool {
        // At least one component must match
        let firstMatches = !currentFirst.isEmpty && !sigFirst.isEmpty &&
            (currentFirst == sigFirst || currentFirst.hasPrefix(sigFirst) || sigFirst.hasPrefix(currentFirst))
        let lastMatches = !currentLast.isEmpty && !sigLast.isEmpty &&
            (currentLast == sigLast || currentLast.hasPrefix(sigLast) || sigLast.hasPrefix(currentLast))

        return firstMatches || lastMatches
    }
}
