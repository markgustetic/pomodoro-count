import Testing
import Foundation
@testable import PomodoroCount

@Suite struct StoreBackupTests {

    /// The shape the unreadable-file path already uses, so every backup this
    /// build writes sorts and reads the same way in Finder.
    @Test func aTimestampedNameCarriesTheVersionAndTheUnixSeconds() {
        let at = Date(timeIntervalSince1970: 1_797_000_000.9)
        #expect(StoreBackup.timestampedName(schemaVersion: 2, at: at) == "data-v2-1797000000-backup.json")
    }

    /// The name version-1 builds write. Pinned, because recognising what they
    /// left is the only reason this build still knows it.
    @Test func theFixedNameIsTheOneOlderBuildsWrite() {
        #expect(StoreBackup.fixedName(schemaVersion: 2) == "data-v2-backup.json")
    }

    /// An older build only backs up a file newer than itself, and the oldest
    /// there is is version 1 — so version 2 is the first fixed name that can
    /// exist, and nothing above this build's own version is one it understands.
    @Test(arguments: [
        (1, [String]()),
        (2, ["data-v2-backup.json"]),
        (3, ["data-v2-backup.json", "data-v3-backup.json"]),
    ])
    func olderBuildsCanOnlyHaveLeftVersionsFromTwoUpToThisOne(current: Int, expected: [String]) {
        #expect(StoreBackup.fixedNamesOlderBuildsMayHaveLeft(current: current) == expected)
    }
}
