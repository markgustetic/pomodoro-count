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
        (1, [Int]()),
        (2, [2]),
        (3, [2, 3]),
    ])
    func olderBuildsCanOnlyHaveLeftVersionsFromTwoUpToThisOne(current: Int, expected: [Int]) {
        #expect(StoreBackup.versionsOlderBuildsMayHaveBackedUp(current: current) == expected)
    }
}
