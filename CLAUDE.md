# Email Contact Extractor (RobinMail)

## Project Overview

macOS SwiftUI application that extracts contact information from email files (.eml, .emf, .mbox, .emlx). Parses headers, signatures, and inline thread content with confidence-based scoring and deduplication. Branded as **RobinMail** in the UI.

- **Platform:** macOS 14.0+
- **Swift:** 5.9+
- **Bundle ID:** com.emailcontactextractor.app
- **Brand name:** RobinMail (completely free, no tiers or in-app purchases)
- **Dependency:** SwiftXLSX (for Excel export)

## Build & Run

```bash
# Generate Xcode project (required after adding/removing files)
xcodegen generate

# Build with SPM
swift build

# Run tests
swift test

# Build via Xcode
xcodebuild -project RobinMail.xcodeproj -scheme RobinMail
```

**Important:** After adding or removing any Swift source file, run `xcodegen generate` to sync the `.xcodeproj`. The project uses XcodeGen (`project.yml`) to auto-discover all sources.

## Architecture

### Source Layout

```
Sources/RobinMail/
  App/              - App entry point, AppState (central @MainActor state)
  Models/           - Contact, ParsedEmail, ConfidenceScore, FieldEvidence, etc.
  Parsing/          - EMLParser, MboxParser, MIMEHeaderParser
  Extraction/       - RuleBasedExtractor (9-step pipeline), HeaderExtractor,
                      SignatureExtractor, BodyContactExtractor, InlineHeaderExtractor,
                      NameParser, DomainCompanyInferrer
  Processing/       - BatchProcessor (actor), ContactMerger, FileDiscovery,
                      DuplicateDetector, FolderMonitor
  Export/           - CSVExporter, XLSXExporter, VCardExporter
  Storage/          - BlacklistStore, CompanyMappingStore, TagStore,
                      DomainAliasStore, DismissedDuplicatesStore,
                      FolderMonitorStore (JSON in ~/Library/App Support)
  Views/            - SwiftUI views (NavigationSplitView 3-column layout)
    Components/     - PostImportReviewBar (4-step guided workflow)
  Utilities/        - RegexPatterns, StringExtensions
```

### Key Patterns

- **AppState** (`@MainActor final class`): Single source of truth with `@Published` properties. All views observe via `@EnvironmentObject`.
- **Confidence scoring**: Each field (name, company) has a `ConfidenceScore` (none/low/medium/high). Merging prefers higher-confidence sources.
- **Evidence tracking**: Every extracted data point tagged with source (header, signature, domain inference, inline header). Evidence is cleaned up after merges and before conflict detection to prevent stale records from causing false flags.
- **Protocol-driven extractors**: `ContactExtractorProtocol` allows swapping extraction strategies.
- **Actor-based processing**: `BatchProcessor` uses Swift actor for thread-safe concurrent file processing.
- **Yield-based UI responsiveness**: Long-running `@MainActor` loops (preparing, merging, deduplicating) use `await Task.yield()` every 200 items to keep the UI responsive. Each phase updates `currentFileName` with countdown text (e.g. "Merging contacts… 200/8500").

### Extraction Pipeline (RuleBasedExtractor)

1. Header extraction (From, To, CC)
2. Body form field extraction
3. Signature parsing (including phone number extraction)
4. Domain company inference
5. Cross-reference signature with headers (including LinkedIn URL)
6. Standalone signature contacts
7. Inline quoted header extraction (supports EN/NL/DE/FR)
8. Body-extracted contacts (highest priority)
9. LinkedIn URL association (strict name/email matching, score >= 2 required)

### Post-Import Guided Workflow

4-step workflow bar (`PostImportReviewBar`) shown after import:

1. **Review Duplicates** — detect and merge same-person contacts across different email addresses. Auto-scans after import. Uses `DuplicateDetector` with confidence scoring. Users select which contact to keep (green checkmark) vs. merge away (red X).
2. **Check Data Conflicts** — resolve inconsistent name/company data. Locked until step 1 complete. Runs `cleanUpAllEvidence()` on open to remove stale evidence. Supports inline editing, "Keep" (solid green button, confirm current), and "Switch" (pick alternative). Counter decreases as conflicts are resolved.
3. **Review Incomplete** — fill in missing name/company on contacts. Locked until step 2 complete. Inline editing with Save/Skip per contact. Filter by Missing Name or Missing Company.
4. **Export** — CSV, VCard, or copy-as-table.

Each step shows a count badge, locks until the previous step is resolved, and shows a green checkmark when complete.

### UI Layout

3-column `NavigationSplitView`:
- **Sidebar**: Domain list + Tags list (with counts), tab to switch to Run Summary
- **Content**: PostImportReviewBar (4-step workflow) + Sortable Table with checkbox selection, search bar, filters, LinkedIn indicator column
- **Detail**: Contact detail panel with editable fields, tag assignment, LinkedIn link, evidence trail

## Conventions

- All data models conform to `Sendable` for actor compatibility
- `Contact.tags: [String]` for user-managed tags; auto-tagging removed
- Company mappings stored persistently and applied on import
- Blacklist (hidden emails/domains/patterns) persisted via `BlacklistStore`
- Domain aliases (`DomainAliasStore`) convert old domains to new (e.g. company renames)
- `capitalizedName` string extension preserves initials (e.g. "R.C." stays uppercase)
- Cross-window state updates (e.g. from Settings scene) use `Task { @MainActor in }` deferral
- `SettingsLink` used for macOS 14+ with `NSApp.sendAction` fallback for macOS 13
- Evidence cleanup (`cleanUpAllEvidence()`) runs after merges and before conflict detection to remove stale records
- Duplicate detection auto-runs after import; `hasScannedDuplicates` flag tracks state
- Visual symbols preferred over text labels: green checkmark (keep/current), red X (merge/discard)
- No import/export limits; all features (persistence, folder monitoring) available to everyone
- Long `@MainActor` loops must yield every ~200 items via `await Task.yield()` to prevent UI freezes
- Finalization phases (prepare, merge, deduplicate, domain records) show countdown progress via `currentFileName` and `isFinalising` flag
- When capturing store data for concurrent contexts, capture value-type dictionaries (e.g. `domainAliasStore.aliases`, `companyMappingStore.mappings`) rather than reference types for `Sendable` compliance
- `AppDelegate.applicationWillTerminate` calls `appState.saveAllDataNow()` for save-on-quit
- Phone numbers extracted only from the sender's own signature block, not from quoted replies or forwarded content
- Phone normalization: only digits and leading `+` are kept; parentheses, spaces, dashes, dots stripped
- Phone validation: 7–15 digits (E.164 standard), fax lines excluded, duplicates removed after normalization
- CSV/copy-as-table export uses dynamic `Phone 1`, `Phone 2`, … columns based on max phone count across contacts
- Inline table editing uses `EditableTableCell` view struct with `@Binding var editingContactID` to ensure all columns re-render (SwiftUI Table skips re-evaluating column closures for plain `Bool` params)
- `appState.editingTableContactID` (shared via AppState) enables cross-view editing dismissal (e.g. clicking detail panel closes table inline edit)
- Double-click on table rows uses `contextMenu(forSelectionType:menu:primaryAction:)` — the Apple-recommended pattern for macOS Table double-click
- Detail panel uses `.simultaneousGesture(TapGesture())` to dismiss table inline editing (`.onTapGesture` gets blocked by child TextFields)
- `FolderMonitor` reacts to FSEvents (`FolderChangeWatcher`, recursive, 3 s latency) and keeps a Combine `Timer.publish` scan as a backup; overlapping triggers are coalesced into one follow-up scan. `FolderMonitorStore` persists config + processed file set
- `BatchProcessor` processes files, and 200-message mbox batches, in parallel (`maxConcurrency` = CPU cores) and combines results in file/message order; mbox files are streamed with `MboxStreamReader`, never loaded whole
- Deleted contacts: `deletedEmails` is persisted and filters every import while the "Keep deleted contacts deleted" setting (`AppState.keepDeletedContactsDeletedKey`, UserDefaults, default on, Settings → Import) is on; when off, imported contacts are kept and only those emails are removed from the list (`AppState.applyDeletedSetting`)
- Only one import runs at a time: `startProcessing` returns `false` and shows a message while `isProcessing` is true
- `filteredContacts`, `allTags`, `conflictCount` and `incompleteCount` are cached against `contactsVersion` (bumped in `allContacts.didSet`); `TagStore` keeps tags in memory
- Hidden contacts are stashed in `hidden_contacts.json` so unhiding (email, domain or pattern) restores them after restarts; contacts still hidden by another rule stay hidden
- CSV export writes a UTF-8 BOM and CRLF rows; the "CSV for Excel" preset writes phones as `="+31…"` and prefixes `'` to values starting with `= + - @`
- Folder monitoring baseline scan on first enable marks existing files as "seen" without importing
- Security-scoped bookmarks persist monitored folder access across app restarts; stale bookmarks are re-created automatically
- `.emlx` parsing strips byte-count first line and trailing Apple plist XML before feeding to standard `parseRawEmail()`

## Configuration

- **Entitlements**: App sandbox enabled, user-selected read-write file access, app-scope bookmarks
- **project.yml**: XcodeGen config, defines targets, dependencies, entitlements
- **Package.swift**: SPM manifest (executable target + test target)

## Skills

When working on this project, always invoke the relevant installed skill(s) for Swift development tasks:

- **`swiftui-pro`** — Use when writing or reviewing SwiftUI views, layout, navigation, animations, and state management
- **`swiftui-expert-skill`** — Use for SwiftUI best practices, macOS-specific APIs, performance optimization, and view composition
- **`swift-concurrency-pro`** — Use when writing or reviewing async/await, actors, Sendable conformance, task groups, and structured concurrency
- **`swift-testing-pro`** — Use when writing or reviewing tests using Swift Testing (`@Test`, `#expect`, `#require`, parameterized testing)
- **`update-swiftui-apis`** — Use to check for deprecated SwiftUI APIs after new Xcode/iOS releases

For any SwiftUI task, invoke both `swiftui-pro` and `swiftui-expert-skill`. For concurrency code (actors, async/await, Sendable), invoke `swift-concurrency-pro`. For test code, invoke `swift-testing-pro`.

## Testing

- **Framework:** Swift Testing (not XCTest) — use `@Test`, `#expect`, `#require`
- **Structure:** Test suites are `struct`s, not `class`es
- **Naming:** `@Test("Human readable description")` on each test function
- **Assertions:** `#expect(value == expected)` instead of `XCTAssertEqual`
- **Preconditions:** `try #require(optionalValue)` instead of force-unwrapping
- **Parameterized tests:** Use `@Test(arguments:)` for data-driven tests
- **Files:** Mirror source layout: `Tests/RobinMailTests/{Extraction,Parsing,Processing,Storage}/`
- **Fixtures:** Test email files in `Tests/RobinMailTests/Fixtures/`
- **Run tests:** `swift test` (SPM) or Cmd+U (Xcode)
- **After adding test files:** Run `xcodegen generate` to update the Xcode project

### Critical constraint
- **SWIFT_VERSION must stay at 5.9** in project.yml — changing to 6.1 breaks Outlook drag-and-drop at runtime due to strict concurrency enforcement on NSView subclasses

## Development History

### Session 1: Foundation
- Created core extraction pipeline (headers, signatures, body, domain inference)
- Built SwiftUI 3-column layout with domain sidebar
- Implemented CSV, XLSX, VCard export
- Added confidence scoring and evidence tracking
- Built contact merging/deduplication by email

### Session 2: Data Quality & UX
- Added mbox file support
- Built blacklist system (hide emails, domains, wildcard patterns)
- Added company mapping (domain -> company name, persisted)
- Built duplicate review view
- Added drag & drop file import
- Implemented batch processing with progress UI

### Session 3: Tags & Editing
- Replaced auto-generated folder tags with user-managed tag system
- Added TagStore for persistent tag storage
- Built tag assignment UI (detail panel, bulk tag popover, table pills)
- Made detail panel editable (firstName, lastName, company, title, notes)
- Added contact deletion (single + bulk)
- Implemented shift-click range selection for checkboxes
- Added SettingsView with company mapping and tag management
- Created EmptyStateView with import sheet

### Session 4: Refinements & Bug Fixes
- Fixed company mapping not applying to contact list (cross-window state propagation)
- Fixed initials capitalization ("R.C." preserved as uppercase)
- Created InlineHeaderExtractor for contacts in email threads (From:/Van:/Von:/De: lines in body)
- Added `inlineHeader` evidence source type
- Fixed Settings button (use SettingsLink for macOS 14+)
- Moved select-all checkbox into table header row via ZStack overlay
- Changed checkbox selection to single-select by default (shift for range)
- Made Tags column sortable via `tagsJoined` computed property
- Fixed sidebar tag filtering (Tags section always rendered, explicit tap handler)

### Session 5: Duplicate Detection & Domain Aliases
- Built DuplicateDetector with name/domain/company matching and confidence scoring
- Created DuplicateDashboardView with clickable rows to select primary contact
- Added DomainAliasStore for company domain renames (old domain -> new domain)
- Auto-run duplicate detection after every import
- Added `hasScannedDuplicates` flag, skip scan prompt when already scanned

### Session 6: Post-Import Workflow & LinkedIn
- Built PostImportReviewBar — guided 4-step workflow (Duplicates → Conflicts → Incomplete → Export)
- Added LinkedIn URL extraction from signatures and email bodies (Step 9 in pipeline)
- Strict LinkedIn matching: requires first+last name match or email match (score >= 2), skips /company/ URLs
- LinkedIn indicator column in table (blue "in" badge), clickable link in detail panel
- LinkedIn URL included in CSV and VCard export
- Workflow ordering enforced: step 2 locked until step 1 resolved, step 3 locked until step 2 resolved
- Inline editing in Data Conflicts view with "Keep" and "Use This" buttons
- Visual symbols: green checkmark (keep/current), red X (merge/discard) in both Duplicate Dashboard and Data Conflicts
- Evidence cleanup after merge (`cleanUpAllEvidence`) prevents false conflict flags
- Data Conflicts counter decreases as conflicts are resolved, with progress tracking
- Created IncompleteContactsView — review contacts missing name/company with inline editing, filter by type, skip/save per contact

### Session 7: Free/Pro Tier & Large Import Handling
- Added PurchaseManager with StoreKit 2 for in-app purchase (Free/Pro tiers)
- Free-tier file limit changed from per-batch to total cap across imports
- Added close button for upgrade prompt banner
- Implemented persistence (save/load contacts, run logs, deleted emails) with save-on-quit via AppDelegate
- Created large test mbox file (10K emails) for performance testing
- Fixed mbox import progress reporting and UI responsiveness
- Added `isFinalising` flag and `ProcessingProgressView` for post-processing progress display

### Session 8: Performance & UI Responsiveness
- Fixed post-processing freeze: replaced buggy `Task.detached` with yield-based loops on `@MainActor`
- Captured value-type dictionaries (`aliases`, `mappings`) instead of reference types for Sendable compliance
- Added countdown progress to all finalization phases:
  - "Preparing contacts… X/Y" (name capitalisation, company mapping)
  - "Merging contacts… X/Y" (`mergeNewContacts` made async)
  - "Deduplicating… X/Y" (`deduplicateByEmail` made async)
  - "Building domain records… N contacts" (yield before rebuild)
- All long loops yield every 200 items via `await Task.yield()` to keep UI responsive
- Dynamic window title: "RobinMail Free" / "RobinMail Pro" based on purchase state
- Applied responsiveness fixes to both `startProcessing(folder:)` and `startProcessing(urls:)` code paths

### Session 9: Phone Number Extraction Improvements
- Scoped phone extraction to sender's own signature only — stops at quoted replies, forwarded content, "Sent from" markers, disclaimer text, and 2+ blank line gaps
- Added maximum digit limit (15) per E.164 standard to reject long numeric strings
- Normalized phone numbers: strip all non-digit characters except leading `+`
- Deduplication now based on normalized form, catching duplicates that only differed by formatting
- CSV and copy-as-table export: dynamic `Phone 1`, `Phone 2`, … columns instead of single semicolon-joined column

### Session 10: Table Inline Editing for Company & Cross-View Editing Dismissal
- Added Company column inline editing in table (double-click to edit, same as First Name / Last Name)
- Extracted `EditableTableCell` view struct — solves SwiftUI Table bug where column closures skip re-evaluation for certain columns; uses `@Binding var editingContactID` so each cell directly observes state changes
- Added `contextMenu(forSelectionType:menu:primaryAction:)` on Table for reliable double-click handling (replaces unreliable `onTapGesture(count: 2)` inside Table columns)
- Moved `editingTableContactID` from local `@State` to `AppState` (`@Published`) for cross-view access
- Detail panel (`ContactDetailView`) now dismisses table inline editing on tap via `.simultaneousGesture(TapGesture())` — `.onTapGesture` was blocked by child TextFields
- Right-click context menu on table rows includes "Edit" action

### Session 11: Folder Monitoring & .emlx Support
- Added `.emlx` format support (Apple Mail's native format) — strips byte-count header and plist metadata, feeds standard RFC 5322 content to existing `EMLParser`
- Added `FileDiscovery` support for `.emlx` extension
- Built `FolderMonitor` (`@MainActor ObservableObject`) — monitors a user-selected folder for new email files at a configurable polling interval using Combine `Timer.publish`
- Built `FolderMonitorStore` (JSON persistence) — stores security-scoped bookmark, polling interval, enabled state, and processed file tracking set
- Created `PollingInterval` enum with 5 presets (1 min to 1 hour)
- **Baseline scan on first enable:** marks all existing files as "already seen" without importing — only truly new files get auto-imported
- File tracking uses `"standardized_path:file_size_bytes"` identifiers so growing mbox files trigger re-processing
- Security-scoped bookmarks (`com.apple.security.files.bookmarks.app-scope` entitlement) persist folder access across app restarts
- Concurrency guard: skips polling cycle if `appState.isProcessing` is true (manual import in progress)
- New "Folder Monitor" settings tab with folder picker, interval selector, enable toggle, status display, "Scan Now" and "Clear History" buttons
- Green monitoring indicator in MainView toolbar when active
- Integrated into AppState init, `configurePersistence`, and `saveAllDataNow`
- `AppDelegate.applicationWillTerminate` stops monitoring and releases security scope before save

### Session 12: UI Polish, Toolbar Reorganisation & Import Fixes
- Reorganised toolbar into two `ToolbarItemGroup`s: Import/Export and Data Quality/Utilities
- Removed Copy Table button from toolbar; Cmd+Shift+C keyboard shortcut retained via hidden background button
- Modernised Data Conflicts view: removed small font overrides, improved button sizing, "Use This" renamed to "Switch", Keep button styled as solid green with white text (`.borderedProminent` + `.tint(.green)`)
- Modernised Hidden Items view: consistent fonts, better spacing, larger window (560×480), added subtitle description
- Fixed recent folder imports not working: implemented security-scoped bookmarks for recent folders (`RecentFolder` struct, `resolveRecentFolder()`, bookmark persistence)
- Increased Import Sheet height from 550 to 650 to accommodate recent imports list
- Font consistency pass: removed `.font(.caption)` and `.font(.caption2)` overrides across Settings (Tags), Data Conflicts, Hidden Items, and Import Sheet
- Changed "Company name" placeholder to "Company" in Settings Company Mapping tab
- Removed "Reset to Defaults" button from Settings Tags tab
- Recent folder imports use security-scoped bookmarks to retain sandbox access across sessions
- Toolbar layout: two `ToolbarItemGroup`s — Import/Export group and Data Quality/Utilities group; Copy Table removed from toolbar (Cmd+Shift+C keyboard shortcut retained via hidden button)
- Data Conflicts view: "Keep" button uses `.buttonStyle(.borderedProminent)` + `.tint(.green)` (solid green, white text); "Switch" button uses `.buttonStyle(.bordered)`; both have `.frame(width: 50)` for equal sizing
- UI font consistency: removed `.font(.caption)` overrides across Settings, Data Conflicts, Hidden Items, and Import Sheet for consistent system default font sizes

### Free app & bug-fix pass
- Removed Free/Pro tiers: deleted `PurchaseManager`, `FreeTierLimits`, `UpgradePromptView`, StoreKit config, and the Settings "Pro" tab. Persistence and folder monitoring are always on; no import or export caps
- Body decoding honours the declared charset (QP/base64), skips multipart preamble/attachments, keeps boundary case for nested parts, converts HTML-only bodies to text with line breaks
- Signature detection only looks at the sender's own text (stops at quoted/forwarded content); the sender's signature is never applied to To/CC recipients
- `DomainCompanyInferrer` keeps phones/LinkedIn/subject and ignores subdomains; `capitalizedName` keeps particles lowercase and mixed case as written
- `Contact.merge` de-duplicates evidence; duplicate merge uses current contact data; folder monitor walks nested folders; Apple Mail `Inbox.mbox/mbox` exports are discovered
