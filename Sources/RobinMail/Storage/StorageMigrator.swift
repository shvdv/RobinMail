import Foundation

/// One-time migration from the old `EmailContactExtractor` storage directory
/// to the new `RobinMail` directory.
///
/// During the rebrand the app support folder was renamed, which means
/// existing data files (blacklist, company mappings, tags, domain aliases,
/// dismissed potential duplicates) are invisible to the new code paths.
///
/// This migrator copies each file from the old location into the new
/// location, merging where both exist, and marks the migration as
/// complete so it only runs once.
enum StorageMigrator {
    private static let migrationKey = "hasCompletedRobinMailMigration"

    /// All JSON filenames used by the various stores.
    private static let filesToMigrate = [
        "blacklist.json",
        "company_mappings_v2.json",
        "company_mappings.json",       // legacy v1 format
        "tags.json",
        "domain_aliases.json",
        "dismissed_duplicates.json",
    ]

    /// Call once at app startup, **before** any stores are initialised.
    static func migrateIfNeeded() {
        guard !UserDefaults.standard.bool(forKey: migrationKey) else { return }

        let fm = FileManager.default
        guard let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return }

        let oldDir = appSupport.appendingPathComponent("EmailContactExtractor", isDirectory: true)
        let newDir = appSupport.appendingPathComponent("RobinMail", isDirectory: true)

        // If the old directory doesn't exist there's nothing to migrate.
        guard fm.fileExists(atPath: oldDir.path) else {
            UserDefaults.standard.set(true, forKey: migrationKey)
            return
        }

        // Ensure the new directory exists.
        try? fm.createDirectory(at: newDir, withIntermediateDirectories: true)

        for filename in filesToMigrate {
            let oldFile = oldDir.appendingPathComponent(filename)
            let newFile = newDir.appendingPathComponent(filename)

            guard fm.fileExists(atPath: oldFile.path) else { continue }

            if filename == "blacklist.json" {
                mergeBlacklists(old: oldFile, new: newFile)
            } else if filename == "company_mappings_v2.json" || filename == "company_mappings.json" {
                mergeDictionaries(old: oldFile, new: newFile)
            } else if filename == "domain_aliases.json" {
                mergeDictionaries(old: oldFile, new: newFile)
            } else if filename == "dismissed_duplicates.json" {
                mergeArrayOrSet(old: oldFile, new: newFile)
            } else if filename == "tags.json" {
                mergeArrayOrSet(old: oldFile, new: newFile)
            } else {
                // Unknown file — just copy if new doesn't exist.
                if !fm.fileExists(atPath: newFile.path) {
                    try? fm.copyItem(at: oldFile, to: newFile)
                }
            }
        }

        UserDefaults.standard.set(true, forKey: migrationKey)
    }

    // MARK: - Merge helpers

    /// Merge blacklist JSON: union all set fields.
    private static func mergeBlacklists(old: URL, new: URL) {
        guard let oldData = try? Data(contentsOf: old),
              let oldDict = try? JSONSerialization.jsonObject(with: oldData) as? [String: Any] else { return }

        var mergedDict: [String: Any]
        if let newData = try? Data(contentsOf: new),
           let existingDict = try? JSONSerialization.jsonObject(with: newData) as? [String: Any] {
            mergedDict = existingDict
        } else {
            mergedDict = [:]
        }

        // Merge array fields by unioning their values.
        for key in ["excludedDomains", "excludedEmails", "excludedPatterns", "allowedDomains"] {
            let oldArr = Set((oldDict[key] as? [String]) ?? [])
            let newArr = Set((mergedDict[key] as? [String]) ?? [])
            mergedDict[key] = Array(oldArr.union(newArr)).sorted()
        }

        // Keep bool fields from new (or old as fallback).
        if mergedDict["isAllowlistMode"] == nil {
            mergedDict["isAllowlistMode"] = oldDict["isAllowlistMode"] ?? false
        }
        if mergedDict["allowPublicDomains"] == nil {
            mergedDict["allowPublicDomains"] = oldDict["allowPublicDomains"] ?? true
        }

        if let data = try? JSONSerialization.data(withJSONObject: mergedDict, options: [.sortedKeys]) {
            try? data.write(to: new, options: .atomic)
        }
    }

    /// Merge two `[String: Any]` dictionaries. New values take precedence.
    private static func mergeDictionaries(old: URL, new: URL) {
        guard let oldData = try? Data(contentsOf: old),
              let oldDict = try? JSONSerialization.jsonObject(with: oldData) as? [String: Any] else { return }

        var mergedDict: [String: Any]
        if let newData = try? Data(contentsOf: new),
           let existingDict = try? JSONSerialization.jsonObject(with: newData) as? [String: Any] {
            mergedDict = existingDict
        } else {
            mergedDict = [:]
        }

        // Old values as base, new values override.
        for (key, value) in oldDict where mergedDict[key] == nil {
            mergedDict[key] = value
        }

        if let data = try? JSONSerialization.data(withJSONObject: mergedDict, options: [.sortedKeys]) {
            try? data.write(to: new, options: .atomic)
        }
    }

    /// Merge two JSON files that contain either `[String]` arrays or `Set<String>`.
    private static func mergeArrayOrSet(old: URL, new: URL) {
        guard let oldData = try? Data(contentsOf: old),
              let oldArr = try? JSONDecoder().decode([String].self, from: oldData) else { return }

        var merged: [String]
        if let newData = try? Data(contentsOf: new),
           let newArr = try? JSONDecoder().decode([String].self, from: newData) {
            let combined = Set(oldArr).union(Set(newArr))
            merged = Array(combined).sorted()
        } else {
            merged = oldArr
        }

        if let data = try? JSONEncoder().encode(merged) {
            try? data.write(to: new, options: .atomic)
        }
    }
}
