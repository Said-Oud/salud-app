import XCTest
@testable import HealthCore

/// Avisar cuando toca y, sobre todo, no molestar cuando no.
final class AlertTests: XCTestCase {
    let day = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_800_000_000))
    private func at(_ hour: Double) -> Date { day + hour * 3600 }

    private func plan(_ d: DayScores?, _ kind: AlertKind, hour: Double, sent: [AlertKind: Date] = [:], bedtime: Date? = nil,
                      journaled: Bool = false) -> Notice? {
        AlertPlanner.plan(today: d, bedtime: bedtime, sleepNeed: SleepNeed(base: 8 * 3600, strain: 1200, debt: 0, naps: 0),
                          journaled: journaled, enabled: [kind], sent: sent, now: at(hour)).first
    }

    private func slept(recovery: Int?) -> DayScores {
        DayScores(date: day, sleep: SleepSummary(start: at(-1), end: at(7), inBed: 8 * 3600, asleep: 7 * 3600 + 300), recovery: recovery)
    }

    private func stressed(_ values: [Int], from hour: Double, estimated: Bool = false) -> DayScores {
        var d = DayScores(date: day)
        d.stressReference = Stress.Reference(calmHR: 71, spread: 6, estimated: estimated)
        d.stressTimeline = values.enumerated().map { TimePoint(minute: Int(hour * 60) + $0.offset * 15, value: $0.element) }
        d.heartRate5m = (0..<288).map { TimePoint(minute: $0 * 5, value: 88) }
        return d
    }

    func testMorningOncePerDayAndOnlyInTheMorning() throws {
        let a = try XCTUnwrap(plan(slept(recovery: 72), .morning, hour: 7.5))
        XCTAssertEqual(a.title, "Recuperación 72 %")
        XCTAssertTrue(a.body.hasPrefix("Has dormido 7 h 5 min."), a.body)
        XCTAssertNil(plan(slept(recovery: 72), .morning, hour: 9, sent: [.morning: at(7.5)]))
        XCTAssertNotNil(plan(slept(recovery: 72), .morning, hour: 9, sent: [.morning: at(-16)]))
        XCTAssertNil(plan(slept(recovery: 72), .morning, hour: 15))
        XCTAssertNil(plan(slept(recovery: nil), .morning, hour: 8))
        XCTAssertNil(plan(slept(recovery: 72), .morning, hour: 31), "los datos de ayer no valen")
    }

    func testStressNeedsToLast() throws {
        let a = try XCTUnwrap(plan(stressed([20, 78, 82, 75], from: 11), .stress, hour: 12.1))
        XCTAssertTrue(a.body.contains("88") && a.body.contains("71"), a.body)
        XCTAssertNil(plan(stressed([20, 25, 90], from: 11), .stress, hour: 11.8), "un pico suelto")
        XCTAssertNil(plan(stressed([85, 85, 40], from: 11), .stress, hour: 11.8), "ya ha bajado")
        XCTAssertNil(plan(stressed([80, 80, 80], from: 9), .stress, hour: 12), "fue hace horas")
        XCTAssertNil(plan(stressed([80, 80], from: 11), .stress, hour: 11.6), "media hora no basta")
    }

    func testStressDoesNotNag() {
        let d = stressed([80, 80, 80], from: 11)
        XCTAssertNil(plan(d, .stress, hour: 11.8, sent: [.stress: at(9)]))
        XCTAssertNotNil(plan(d, .stress, hour: 11.8, sent: [.stress: at(7)]))
        XCTAssertNil(plan(stressed([80, 80, 80], from: 22.5), .stress, hour: 23.3), "de noche no")
        XCTAssertNil(plan(stressed([80, 80, 80], from: 11, estimated: true), .stress, hour: 11.8), "aún no te conoce")
    }

    func testBedtimeIsScheduledHalfAnHourBefore() throws {
        let a = try XCTUnwrap(plan(nil, .bedtime, hour: 18, bedtime: at(23.25)))
        XCTAssertEqual(a.date, at(22.75))
        XCTAssertTrue(a.body.contains("23:15") && a.body.contains("8 h 20 min"), a.body)
        XCTAssertNil(plan(nil, .bedtime, hour: 23, bedtime: at(23.25)), "ya ha pasado")
        XCTAssertNil(plan(nil, .bedtime, hour: 18))
    }

    func testEnergyOncePerDay() {
        var d = DayScores(date: day)
        d.battery = [TimePoint(minute: 1000, value: 14)]
        XCTAssertNotNil(plan(d, .energy, hour: 17))
        XCTAssertNil(plan(d, .energy, hour: 19, sent: [.energy: at(17)]))
        XCTAssertNil(plan(d, .energy, hour: 23))
        d.battery = [TimePoint(minute: 1000, value: 40)]
        XCTAssertNil(plan(d, .energy, hour: 17))
    }

    func testJournalSkipsTodayIfDone() {
        XCTAssertEqual(plan(nil, .journal, hour: 12)?.date, at(21.5))
        XCTAssertEqual(plan(nil, .journal, hour: 12, journaled: true)?.date, Calendar.current.date(byAdding: .day, value: 1, to: at(21.5)))
        XCTAssertEqual(plan(nil, .journal, hour: 22)?.date, Calendar.current.date(byAdding: .day, value: 1, to: at(21.5)))
    }

    func testDisabledMeansSilent() {
        var d = stressed([90, 90, 90], from: 11)
        d.battery = [TimePoint(minute: 700, value: 5)]
        XCTAssertTrue(AlertPlanner.plan(today: d, bedtime: at(23), sleepNeed: nil, journaled: false, enabled: [], sent: [:], now: at(11.8)).isEmpty)
    }
}
