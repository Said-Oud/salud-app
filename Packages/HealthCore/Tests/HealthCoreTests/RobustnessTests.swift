import XCTest
@testable import HealthCore

/// Casos límite: datos vacíos, absurdos o desordenados no deben colgar la app
/// ni dar números fuera de rango (NaN, negativos, más de 100...).
final class RobustnessTests: XCTestCase {
    let day = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_800_000_000))

    private func assertSane(_ days: [DayScores], file: StaticString = #filePath, line: UInt = #line) {
        for d in days {
            if let r = d.recovery { XCTAssert((0...100).contains(r), "recuperación \(r)", file: file, line: line) }
            if let s = d.sleepScore { XCTAssert((0...100).contains(s), "sueño \(s)", file: file, line: line) }
            if let s = d.stress { XCTAssert((0...100).contains(s), "estrés \(s)", file: file, line: line) }
            if let s = d.strain { XCTAssert(s.isFinite && (0...21).contains(s), "esfuerzo \(s)", file: file, line: line) }
            for p in d.stressTimeline ?? [] { XCTAssert((0...100).contains(p.value), "estrés tramo \(p.value)", file: file, line: line) }
            for p in d.battery ?? [] { XCTAssert((0...100).contains(p.value), "batería \(p.value)", file: file, line: line) }
            if let b = d.batteryNow { XCTAssert((0...100).contains(b), "batería ahora \(b)", file: file, line: line) }
            if let p = d.sleepPerformance { XCTAssert((0...100).contains(p), "rendimiento \(p)", file: file, line: line) }
            if let c = d.sleepConsistency { XCTAssert((0...100).contains(c), "regularidad \(c)", file: file, line: line) }
            if let n = d.sleepNeed { XCTAssert(n.total.isFinite && n.total > 0 && n.total < 14 * 3600, "necesidad \(n.total)", file: file, line: line) }
            if let h = d.healthspan {
                XCTAssert(h.age.isFinite, "edad biológica", file: file, line: line)
                if let p = h.pace { XCTAssert(p.isFinite && (-1...3).contains(p), "ritmo \(p)", file: file, line: line) }
            }
        }
    }

    func testEmptyInputs() {
        XCTAssertTrue(ScoreEngine.compute([], profile: Profile(age: 30), now: day).isEmpty)
    }

    func testSingleEmptyDay() throws {
        let days = ScoreEngine.compute([DayInput(date: day)], profile: Profile(age: 30), now: day + 12 * 3600)
        let today = try XCTUnwrap(days.last)
        XCTAssertNil(today.recovery, "sin historial no hay recuperación")
        assertSane(days)
    }

    func testAbsurdValuesStayInRange() {
        var inputs: [DayInput] = []
        for offset in (0..<35).reversed() {
            let d = Calendar.current.date(byAdding: .day, value: -offset, to: day)!
            // Noche con fin antes del inicio y valores imposibles.
            let sleep = SleepSummary(start: d + 3600, end: d - 3600, inBed: -10, asleep: 20 * 3600,
                                     deep: -5, rem: .nan, core: 0, awake: .infinity)
            var input = DayInput(date: d,
                                 hrv: offset % 3 == 0 ? 0 : (offset % 3 == 1 ? 900 : .nan),
                                 restingHR: offset % 2 == 0 ? 0 : 250,
                                 sleep: offset % 4 == 0 ? nil : sleep,
                                 heartRate: [Sample(date: d + 3600, value: .nan), Sample(date: d + 7200, value: 400),
                                             Sample(date: d + 7200, value: -20), Sample(date: d + 10_000, value: 0)])
            input.respiratoryRate = .nan
            input.spo2 = 3
            input.wristTemp = -400
            input.steps = -100
            input.vo2max = 0
            inputs.append(input)
        }
        let days = ScoreEngine.compute(inputs.shuffled(), profile: Profile(age: 30), now: day + 12 * 3600)
        assertSane(days)
    }

    func testDuplicatedAndUnsortedDays() {
        let base = (0..<20).map { off -> DayInput in
            let d = Calendar.current.date(byAdding: .day, value: -off, to: day)!
            return DayInput(date: d, hrv: 50, restingHR: 58,
                            heartRate: (30..<90).map { Sample(date: d + Double($0) * 900, value: 72) })
        }
        let days = ScoreEngine.compute(base + base.reversed(), profile: Profile(age: 30), now: day + 20 * 3600)
        assertSane(days)
        XCTAssertEqual(Set(days.map(\.date)).count, days.count, "un DayScores por día")
    }

    func testExtremeAgesForHealthspan() {
        for age in [0, 12, 99, 130] {
            let days = (0..<40).map { off -> DayScores in
                var d = DayScores(date: day - Double(off) * 86_400, hrv: 40, restingHR: 60)
                d.steps = 8000
                d.vo2max = 40
                return d
            }
            if let h = Longevity.healthspan(age: age, sex: .male, days: days) {
                XCTAssert(h.age.isFinite && h.age >= 0, "edad \(age) → \(h.age)")
            }
        }
    }

    /// Lo que guarda la app y lee el widget tiene que volver igual.
    func testDayScoresRoundTrip() throws {
        var d = DayScores(date: day, hrv: 51.5, restingHR: 57, recovery: 64, strain: 11.2, stress: 33)
        d.stressTimeline = [TimePoint(minute: 600, value: 40)]
        d.sleep = SleepSummary(start: day - 3600, end: day + 7 * 3600, inBed: 8 * 3600, asleep: 7 * 3600,
                               deep: 3600, rem: 3600, core: 5 * 3600, awake: 0)
        d.sleep?.stages = [SleepStage(start: day, end: day + 1800, kind: .deep)]
        d.extras = ["timeInDaylight": 42]
        let back = try JSONDecoder().decode(DayScores.self, from: JSONEncoder().encode(d))
        XCTAssertEqual(back, d)
    }

    /// 90 días con pulso cada 5 min: tiene que calcularse rápido (se hace en cada apertura).
    func testComputePerformance() {
        let inputs = (0..<90).reversed().map { off -> DayInput in
            let d = Calendar.current.date(byAdding: .day, value: -off, to: day)!
            var input = DayInput(date: d, hrv: 45 + Double(off % 9), restingHR: 57 + Double(off % 4),
                                 heartRate: (0..<288).map { Sample(date: d + Double($0) * 300, value: 60 + Double(($0 * 7) % 50)) })
            input.steps = 8000
            return input
        }
        measure {
            _ = ScoreEngine.compute(inputs, profile: Profile(age: 30), now: day + 20 * 3600)
        }
    }
}
