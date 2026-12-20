import XCTest
@testable import HealthCore

final class ScoresTests: XCTestCase {
    let history = (0..<30).map { 50 + Double($0 % 7) - 3 }   // HRV ~50 ms
    let rhrHistory = (0..<30).map { 58 + Double($0 % 3) - 1 } // FC ~58

    func testRecoveryAtBaselineIsAround60() throws {
        let score = try XCTUnwrap(Recovery.score(hrv: 50, restingHR: 58, sleepScore: 75,
                                                 hrvHistory: history, restingHRHistory: rhrHistory))
        XCTAssert((55...65).contains(score), "\(score)")
    }

    func testRecoveryRisesWithHRVAndFallsWithRHR() throws {
        let good = try XCTUnwrap(Recovery.score(hrv: 70, restingHR: 54, sleepScore: 90, hrvHistory: history, restingHRHistory: rhrHistory))
        let bad = try XCTUnwrap(Recovery.score(hrv: 32, restingHR: 66, sleepScore: 50, hrvHistory: history, restingHRHistory: rhrHistory))
        XCTAssertGreaterThan(good, 80)
        XCTAssertLessThan(bad, 25)
    }

    func testRecoveryNeedsHistory() {
        XCTAssertNil(Recovery.score(hrv: 50, restingHR: 58, sleepScore: nil, hrvHistory: [50, 51], restingHRHistory: []))
    }

    func testSleepScore() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let full = SleepSummary(start: start, end: start + 8.5 * 3600, inBed: 8.5 * 3600, asleep: 8 * 3600,
                                deep: 1.5 * 3600, rem: 1.8 * 3600, core: 4.7 * 3600, awake: 0.5 * 3600)
        let short = SleepSummary(start: start, end: start + 5 * 3600, inBed: 5 * 3600, asleep: 4 * 3600, awake: 3600)
        XCTAssertGreaterThan(SleepScore.score(full, needHours: 8, previousBedtimes: []), 85)
        XCTAssertLessThan(SleepScore.score(short, needHours: 8, previousBedtimes: []), 55)
    }

    func testStrainRange() throws {
        let profile = Profile(age: 30)
        let start = Date()
        let rest = (0..<600).map { Sample(date: start + Double($0) * 60, value: 65) }
        let workout = (0..<60).map { Sample(date: start + Double($0) * 60, value: 165) }
        XCTAssertEqual(try XCTUnwrap(Strain.score(heartRate: rest, profile: profile)), 0)
        let s = try XCTUnwrap(Strain.score(heartRate: workout, profile: profile))
        XCTAssert((10...21).contains(s), "\(s)")
    }

    func testStressIgnoresActiveHours() {
        let day = Calendar.current.startOfDay(for: Date())
        let hr = (0..<24).map { Sample(date: day + Double($0) * 3600 + 600, value: 85) }
        let hours = Stress.byHour(day: day, heartRate: hr, hrvSamples: [], stepsByHour: [10: 2000],
                                  workouts: [], restingHR: 58, hrvHistory: history)
        XCTAssertEqual(hours.count, 23)
        XCTAssertFalse(hours.contains { $0.hour == 10 })
        XCTAssertGreaterThan(Stress.daily(hours) ?? 0, 50)
    }
}
