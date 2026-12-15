import Testing
import Foundation
@testable import PomodoroCount

@MainActor
@Suite struct ExportTests {

    @Test func emptyHistoryExportsJustTheHeader() {
        let (m, _) = makeModel()
        #expect(m.csvExport() == "timestamp,source,category,minutes\n")
    }

    @Test func oneRowPerPomodoro() {
        let (m, _) = makeModel()
        m.logExternal()
        m.logExternal()
        let lines = m.csvExport().split(separator: "\n")
        #expect(lines.count == 3)          // header + 2
        #expect(lines[0] == "timestamp,source,category,minutes")
        // 50 is the default Focus length, which a manual log stores.
        #expect(lines.dropFirst().allSatisfy { $0.hasSuffix(",manual,General,50") })
    }

    @Test func rowsAreOldestFirstRegardlessOfStorageOrder() {
        let (m, _) = makeModel()
        m.records = [
            Record(at: Date(), source: "newest"),
            Record(at: .daysAgo(5), source: "oldest"),
            Record(at: .daysAgo(2), source: "middle"),
        ]
        let sources = m.csvExport().split(separator: "\n").dropFirst()
            .map { $0.split(separator: ",")[1] }
        #expect(sources == ["oldest", "middle", "newest"])
    }

    @Test func timestampsAreISO8601() {
        let (m, _) = makeModel()
        m.records = [Record(at: Date(timeIntervalSince1970: 1_800_000_000), source: "manual")]
        let row = m.csvExport().split(separator: "\n")[1]
        let timestamp = String(row.split(separator: ",")[0])
        #expect(ISO8601DateFormatter().date(from: timestamp) != nil)
    }

    /// `source` comes out of a file the user can edit, so a stray comma or quote
    /// must not shift every following column.
    @Test func fieldsNeedingQuotesAreQuoted() {
        let (m, _) = makeModel()
        m.records = [Record(at: Date(), source: "timer, interrupted")]
        #expect(m.csvExport().contains("\"timer, interrupted\""))
    }

    @Test func embeddedQuotesAreDoubled() {
        let (m, _) = makeModel()
        m.records = [Record(at: Date(), source: "said \"go\"")]
        #expect(m.csvExport().contains("\"said \"\"go\"\"\""))
    }

    @Test func plainFieldsAreNotQuoted() {
        let (m, _) = makeModel()
        m.logExternal()
        #expect(!m.csvExport().contains("\""))
    }

    @Test func exportEndsWithANewline() {
        let (m, _) = makeModel()
        m.logExternal()
        #expect(m.csvExport().hasSuffix("\n"))
    }

    @Test func filenameCarriesTodaysDate() {
        let (m, _) = makeModel()
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        #expect(m.csvFilename == "pomodoro-count-\(formatter.string(from: Date())).csv")
    }

    @Test func rowsCarryTheirCategory() {
        let (m, _) = makeModel()
        m.records = [Record(at: Date(), source: "manual", category: "Work")]
        #expect(m.csvExport().contains(",manual,Work"))
    }

    /// Bucket pomodoros — including everything logged before categories existed
    /// — read as the bucket's name rather than blank.
    @Test func uncategorisedRowsUseTheFallbackName() {
        let (m, _) = makeModel()
        m.records = [Record(at: Date(), source: "manual")]
        #expect(m.csvExport().contains(",manual,General"))
    }

    @Test func aRenamedFallbackShowsInTheExport() {
        let (m, _) = makeModel()
        m.settings.fallbackName = "Everything else"
        m.records = [Record(at: Date(), source: "manual")]
        #expect(m.csvExport().contains(",manual,Everything else"))
    }

    /// Category names are user-entered, so a comma must not shift the columns.
    @Test func aCategoryNameWithACommaIsQuoted() {
        let (m, _) = makeModel()
        m.records = [Record(at: Date(), source: "manual", category: "Work, admin")]
        #expect(m.csvExport().contains("\"Work, admin\""))
    }

    @Test func aStoredLengthIsExported() {
        let (m, _) = makeModel()
        m.records = [Record(at: Date(), source: "timer", category: "Work", minutes: 30)]
        #expect(m.csvExport().split(separator: "\n")[1].hasSuffix(",timer,Work,30"))
    }

    /// The export is lossless: a length nobody recorded is an empty cell, not
    /// a guess dressed as a measurement.
    @Test func aRecordWithNoLengthLeavesTheCellEmpty() {
        let (m, _) = makeModel()
        m.records = [Record(at: Date(), source: "manual", category: "Work")]
        let row = m.csvExport().split(separator: "\n", omittingEmptySubsequences: false)[1]
        #expect(row.hasSuffix(",manual,Work,"))
    }
}

@MainActor
@Suite struct SchemaVersionTests {

    /// Upgrading is silent: a v1 file loads whole, is not treated as foreign,
    /// and the next save writes it as v2.
    @Test func aVersionOneFileLoadsAndIsSavedAsVersionTwo() throws {
        let url = try storeURL(containing: """
        {"schemaVersion":1,"records":[{"id":"E0E4B0A0-0000-0000-0000-000000000000",\
        "at":"2026-07-01T10:00:00Z","source":"manual","category":"Work"}],"settings":{}}
        """)
        let m = AppModel(storeURL: url)
        #expect(m.records.first?.category == "Work")
        m.settings.soundEnabled = false
        m.logExternal()

        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        #expect(json?["schemaVersion"] as? Int == 2)
        #expect((json?["records"] as? [Any])?.count == 2)
        // A length nobody recorded must never be invented on save: the
        // version-1 record had none, and the version-2 file still has none.
        let saved = json?["records"] as? [[String: Any]]
        #expect(saved?.first?["minutes"] == nil)
        #expect(saved?.first?.keys.contains("minutes") == false)
        let files = try FileManager.default.contentsOfDirectory(
            atPath: url.deletingLastPathComponent().path)
        #expect(!files.contains { $0.contains("backup") })
    }

    @Test func savedFilesCarryTheCurrentSchemaVersion() throws {
        let (m, url) = makeModel()
        m.logExternal()
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        #expect(json?["schemaVersion"] as? Int == AppModel.currentSchemaVersion)
    }

    /// Files written before versioning existed have no field and are version 1.
    @Test func filesWithoutAVersionStillLoad() throws {
        let url = try storeURL(containing: """
        {"records":[{"id":"E0E4B0A0-0000-0000-0000-000000000000",\
        "at":"2026-07-01T10:00:00Z","source":"manual"}],"settings":{}}
        """)
        #expect(AppModel(storeURL: url).totalCount == 1)
    }

    /// Opening a file from a newer build must not quietly cost the user data
    /// when this build saves over it in the older format.
    @Test func newerSchemaIsBackedUpBeforeBeingOverwritten() throws {
        let url = try storeURL(containing: """
        {"schemaVersion":99,"records":[{"id":"E0E4B0A0-0000-0000-0000-000000000000",\
        "at":"2026-07-01T10:00:00Z","source":"manual"}],"settings":{},\
        "somethingFromTheFuture":{"a":1}}
        """)
        let original = try Data(contentsOf: url)
        let m = AppModel(storeURL: url)
        #expect(m.totalCount == 1)   // reads what it understands

        let backups = try timestampedBackups(version: 99, beside: url)
        let backup = try #require(backups.first, "no timestamped v99 backup was written")
        #expect(backups.count == 1)
        #expect(try Data(contentsOf: backup) == original,
                "the backup must be the original bytes, not a re-encode")
    }

    /// A fixed name is overwritten by the next downgrade, and with it the only
    /// copy of whatever the first one dropped. This build's own backup must
    /// never land on an earlier one.
    @Test func aNewerSchemaLoadDoesNotOverwriteAnEarlierBackup() throws {
        let url = try storeURL(containing: """
        {"schemaVersion":99,"records":[],"settings":{},"later":true}
        """)
        let original = try Data(contentsOf: url)
        let earlier = url.deletingLastPathComponent().appendingPathComponent("data-v99-backup.json")
        try Data("A".utf8).write(to: earlier)

        _ = AppModel(storeURL: url)

        #expect(try String(contentsOf: earlier, encoding: .utf8) == "A")
        let backups = try timestampedBackups(version: 99, beside: url)
        #expect(backups.count == 1)
        #expect(try backups.first.map { try Data(contentsOf: $0) } == original)
    }

    /// The downgrade round trip: a version-1 build backs a v2 file up as
    /// `data-v2-backup.json` and saves v1; this build saves v2 again; the next
    /// version-1 run backs up again, over the first copy, and the lengths it
    /// held are gone. This build moves the first copy out of that path.
    @Test(arguments: [1, 2])
    func anOlderBuildsFixedNameBackupIsMovedWhereItCannotBeOverwritten(storeVersion: Int) throws {
        let url = try storeURL(containing: """
        {"schemaVersion":\(storeVersion),"records":[{"id":"E0E4B0A0-0000-0000-0000-000000000000",\
        "at":"2026-07-01T10:00:00Z","source":"manual","category":"Work"}],"settings":{}}
        """)
        let dir = url.deletingLastPathComponent()
        let fixed = dir.appendingPathComponent("data-v2-backup.json")
        let marker = Data("copy A, with the lengths".utf8)
        try marker.write(to: fixed)
        let before = try Data(contentsOf: url)

        let m = AppModel(storeURL: url)

        #expect(m.records.first?.category == "Work")
        #expect(!FileManager.default.fileExists(atPath: fixed.path))
        let moved = try timestampedBackups(version: 2, beside: url)
        #expect(moved.count == 1)
        #expect(try moved.first.map { try Data(contentsOf: $0) } == marker)
        #expect(try Data(contentsOf: url) == before, "setting a backup aside must not save the store")
    }

    /// A store that cannot be read is still a store: the app starts empty and
    /// its next save writes a fresh v2 file, which an older build will back up
    /// over copy A just the same. A rename needs no read access to data.json.
    /// `chmod 000` as in `PersistenceTests`; root reads through it.
    @Test(.enabled(if: getuid() != 0))
    func anOlderBuildsBackupIsMovedEvenWhenTheStoreCannotBeRead() throws {
        let url = try storeURL(containing: "{\"schemaVersion\":2,\"records\":[],\"settings\":{}}")
        let dir = url.deletingLastPathComponent()
        let fixed = dir.appendingPathComponent("data-v2-backup.json")
        let marker = Data("copy A, with the lengths".utf8)
        try marker.write(to: fixed)
        let fm = FileManager.default
        try fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: url.path)
        defer {
            // Whatever name the unread store ended up under, make it removable.
            for name in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] {
                try? fm.setAttributes([.posixPermissions: 0o644],
                                      ofItemAtPath: dir.appendingPathComponent(name).path)
            }
        }

        _ = AppModel(storeURL: url)

        #expect(!fm.fileExists(atPath: fixed.path))
        let moved = try timestampedBackups(version: 2, beside: url)
        #expect(moved.count == 1)
        #expect(try moved.first.map { try Data(contentsOf: $0) } == marker)
    }

    /// Equal is not foreign: after the bump, a v2 file is this build's own,
    /// and loading it — lengths included — leaves nothing beside it.
    @Test(arguments: [1, 2])
    func sameOrOlderSchemaIsNotBackedUp(version: Int) throws {
        let url = try storeURL(containing: """
        {"schemaVersion":\(version),"records":[{"id":"E0E4B0A0-0000-0000-0000-000000000000",\
        "at":"2026-07-01T10:00:00Z","source":"manual","minutes":25}],"settings":{}}
        """)
        let m = AppModel(storeURL: url)
        #expect(m.records.first?.minutes == 25)
        let dir = url.deletingLastPathComponent()
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        #expect(!files.contains { $0.contains("backup") })
    }

    /// A new install has nothing beside it to protect, and a stray file next to
    /// a missing store is not this build's business.
    @Test func aMissingStoreLeavesAStrayBackupAlone() throws {
        let url = temporaryStoreURL()
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let stray = dir.appendingPathComponent("data-v2-backup.json")
        try Data("stray".utf8).write(to: stray)

        let m = AppModel(storeURL: url)

        #expect(m.records.isEmpty)
        #expect(try String(contentsOf: stray, encoding: .utf8) == "stray")
        #expect(try timestampedBackups(version: 2, beside: url).isEmpty)
    }

    /// `data-v<N>-<digits>-backup.json` files beside the store.
    private func timestampedBackups(version: Int, beside store: URL) throws -> [URL] {
        let dir = store.deletingLastPathComponent()
        let prefix = "data-v\(version)-", suffix = "-backup.json"
        return try FileManager.default.contentsOfDirectory(atPath: dir.path)
            .filter { name in
                guard name.hasPrefix(prefix), name.hasSuffix(suffix),
                      name.count > prefix.count + suffix.count else { return false }
                let middle = name.dropFirst(prefix.count).dropLast(suffix.count)
                return middle.allSatisfy(\.isNumber)
            }
            .map { dir.appendingPathComponent($0) }
    }
}
