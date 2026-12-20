import XCTest
@testable import HealthCore

final class LongevityTests: XCTestCase {
    let day = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_780_000_000))

    func testInterpolation() {
        let pts: [(Double, Double)] = [(0, 2), (10, 0), (20, -1)]
        XCTAssertEqual(Longevity.interp(-5, pts), 2)
        XCTAssertEqual(Longevity.interp(5, pts), 1, accuracy: 1e-9)
        XCTAssertEqual(Longevity.interp(15, pts), -0.5, accuracy: 1e-9)
        XCTAssertEqual(Longevity.interp(99, pts), -1)
    }

    func testFitnessAgeMatchesNorm() {
        // Un hombre de 45 con la VO2max media de su edad tiene 45 años "de forma física".
        let norm = Longevity.vo2Norm(age: 45, sex: .male)
        XCTAssertEqual(Longevity.fitnessAge(vo2max: norm, sex: .male), 45, accuracy: 0.01)
        XCTAssertLessThan(Longevity.fitnessAge(vo2max: norm + 8, sex: .male), 30)
    }

    private func days(count: Int, sleepH: Double, steps: Double, rhr: Double, start: Int = 0) -> [DayScores] {
        (0..<count).map { i in
            let d = day.addingTimeInterval(Double(start + i) * 86400)
            let bed = d.addingTimeInterval(-3600)
            var s = DayScores(date: d, hrv: 50, restingHR: rhr,
                              sleep: SleepSummary(start: bed, end: bed + sleepH * 3600, inBed: sleepH * 3600, asleep: sleepH * 3600))
            s.steps = steps
            s.sleepConsistency = 85
            s.zoneMinutes = [20, 10, 5, 2, 0]
            return s
        }
    }

    func testHealthyHabitsLowerBiologicalAge() throws {
        let good = try XCTUnwrap(Longevity.healthspan(age: 35, sex: .male, days: days(count: 30, sleepH: 8, steps: 11000, rhr: 52)))
        let bad = try XCTUnwrap(Longevity.healthspan(age: 35, sex: .male, days: days(count: 30, sleepH: 5.5, steps: 3500, rhr: 74)))
        XCTAssertLessThan(good.age, 35)
        XCTAssertGreaterThan(bad.age, 35)
        XCTAssertNil(good.pace)                  // hace falta más de mes y medio para el ritmo
        XCTAssertNil(Longevity.healthspan(age: 35, sex: nil, days: days(count: 10, sleepH: 8, steps: 9000, rhr: 55)))
    }

    func testPaceDropsWhenLastMonthImproves() throws {
        let history = days(count: 30, sleepH: 6, steps: 4000, rhr: 68) + days(count: 30, sleepH: 8, steps: 11000, rhr: 55, start: 30)
        let h = try XCTUnwrap(Longevity.healthspan(age: 35, sex: .female, days: history))
        XCTAssertLessThan(try XCTUnwrap(h.pace), 1)
    }

    func testSleepConsistency() throws {
        let regular = (0..<4).map { i -> SleepSummary in
            let bed = day.addingTimeInterval(Double(i) * 86400 - 3600)
            return SleepSummary(start: bed, end: bed + 8 * 3600, inBed: 8 * 3600, asleep: 8 * 3600)
        }
        XCTAssertEqual(SleepConsistency.score(regular), 100)
        let messy = regular.enumerated().map { i, s -> SleepSummary in
            let shift = Double(i % 2 == 0 ? 0 : 120) * 60
            return SleepSummary(start: s.start + shift, end: s.end + shift, inBed: s.inBed, asleep: s.asleep)
        }
        XCTAssertLessThan(try XCTUnwrap(SleepConsistency.score(messy)), 50)
        XCTAssertNil(SleepConsistency.score(Array(regular.prefix(2))))
    }

    func testJournalImpact() throws {
        var entries: [Date: Set<String>] = [:]
        var recovery: [Date: Int] = [:]
        for i in 0..<10 {
            let d = day.addingTimeInterval(Double(i) * 86400)
            let drank = i % 2 == 0
            entries[d] = drank ? ["Alcohol"] : ["Lectura"]
            recovery[d.addingTimeInterval(86400)] = drank ? 40 : 70
        }
        let impact = Journal.impact(entries: entries, recovery: recovery)
        let alcohol = try XCTUnwrap(impact.first { $0.tag == "Alcohol" })
        XCTAssertEqual(alcohol.recoveryDelta, -30, accuracy: 0.01)
        XCTAssertTrue(Journal.impact(entries: entries, recovery: recovery, minimum: 6).isEmpty)
    }
}
