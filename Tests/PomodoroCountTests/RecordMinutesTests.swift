import Testing
import Foundation
@testable import PomodoroCount

/// Every record written from now on says how long it was, so hours survive a
/// later change to the Focus length.
@MainActor
@Suite struct RecordMinutesTests {

    /// Editing Focus mid-session changes the next session, not this record.
    @Test func aFinishedSessionStoresTheLengthItStartedWith() {
        let (m, _) = makeModel()
        m.settings.workMinutes = 50
        m.startWork()
        m.settings.workMinutes = 25
        m.forceCompleteForTesting()
        #expect(m.records.last?.minutes == 50)
    }

    @Test func theCupStoresTheTimeWorkedInARunningSession() {
        let (m, _) = makeModel()
        m.settings.workMinutes = 50
        m.startWork()
        m.setRemainingForTesting(20 * 60)
        m.restNow()
        #expect(m.records.last?.minutes == 30)
    }

    /// Paused is still mid-session, and its clock is read from a different
    /// place — `clock.remaining`, since a paused session has no end date.
    @Test func theCupStoresTheTimeWorkedInAPausedSession() {
        let (m, _) = makeModel()
        m.settings.workMinutes = 50
        m.startWork()
        m.setRemainingForTesting(20 * 60)
        m.pause()
        m.restNow()
        #expect(m.records.last?.minutes == 30)
    }

    @Test func theCupPressedAtOnceStillStoresAMinute() {
        let (m, _) = makeModel()
        m.startWork()
        m.restNow()
        #expect(m.records.last?.minutes == 1)
    }

    /// The hardware's real length is unknowable; the Focus setting is the
    /// user's own statement of what a pomodoro is.
    @Test func aManualLogStoresTheFocusLengthAtThatMoment() {
        let (m, _) = makeModel()
        m.settings.workMinutes = 25
        m.logExternal()
        m.settings.workMinutes = 50
        m.logExternal()
        #expect(m.records.map(\.minutes) == [25, 50])
    }

    @Test func minutesSurviveTheRoundTrip() {
        let (m, url) = makeModel()
        m.records = [Record(at: Date(), source: "manual", category: "Work", minutes: 42)]
        #expect(AppModel(storeURL: url).records.first?.minutes == 42)
    }

    /// Records written before lengths were kept load, and stay unknown.
    @Test func aRecordWithoutMinutesLoadsWithNone() throws {
        let url = try storeURL(containing: """
        {"records":[{"id":"E0E4B0A0-0000-0000-0000-000000000000",\
        "at":"2026-07-01T10:00:00Z","source":"manual"}],"settings":{}}
        """)
        let m = AppModel(storeURL: url)
        #expect(m.records.count == 1)
        #expect(m.records.first?.minutes == nil)
    }

    /// The Stepper holds Focus to 1...180, but a hand-edited or damaged file
    /// can hold anything, and the number is now written into every record.
    @Test func aZeroLengthFocusSettingLoadsAsOneMinute() throws {
        let url = try storeURL(containing: """
        {"records":[],"settings":{"workMinutes":0}}
        """)
        let m = AppModel(storeURL: url)
        #expect(m.settings.workMinutes == 1)
        m.logExternal()
        #expect(m.records.last?.minutes == 1)
    }

    /// A session found overdue after a sleep is dated by when it ended, but
    /// its length is still the one it started with.
    @Test func anOverdueTimerSessionStoresItsFullLength() {
        let (m, _) = makeModel()
        m.settings.workMinutes = 50
        m.startWork()
        m.forceCompleteForTesting(endedAt: Date().addingTimeInterval(-3600))
        #expect(m.records.last?.minutes == 50)
    }

    /// The cup must read the length the session started with, not the
    /// setting, which may have been edited since.
    @Test func theCupAfterAMidSessionFocusChangeUsesTheStartingLength() {
        let (m, _) = makeModel()
        m.settings.workMinutes = 50
        m.startWork()
        m.settings.workMinutes = 25
        m.setRemainingForTesting(40 * 60)
        m.restNow()
        #expect(m.records.last?.minutes == 10)
    }

    /// With no focus session there is nothing worked to record; the cup just
    /// starts a break.
    @Test func theCupOutsideAFocusSessionAppendsNoRecord() {
        let (m, _) = makeModel()
        m.restNow()
        #expect(m.records.isEmpty)
    }
}
