import XCTest
@testable import HealthCore

/// El último estrés medido no se puede perder al moverte, al entrenar o cuando el reloj tarda en medir.
final class LiveTests: XCTestCase {
    let day = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_800_000_000))
    private func at(_ hour: Double) -> Date { day + hour * 3600 }

    func testMovingKeepsLastStress() throws {
        let calm = LiveState(stress: 18, heartRate: 66, date: at(12)).remembering(nil, timeline: [], day: day, now: at(12))
        let walking = LiveState(heartRate: 95, date: at(12.5), moving: true).remembering(calm, timeline: [], day: day, now: at(12.5))
        XCTAssertNil(walking.currentStress(at: at(12.5)))
        let last = try XCTUnwrap(walking.lastKnown(at: at(12.5)))
        XCTAssertEqual(last.value, 18)
        XCTAssertEqual(last.date, at(12))
        // Y sigue ahí varias lecturas después.
        let later = LiveState(heartRate: 90, date: at(13), moving: true).remembering(walking, timeline: [], day: day, now: at(13))
        XCTAssertEqual(later.lastKnown(at: at(13))?.value, 18)
    }

    func testUsesNewestOfLiveAndTimeline() {
        let timeline = [TimePoint(minute: 9 * 60, value: 40), TimePoint(minute: 11 * 60, value: 30)]
        let none = LiveState(date: at(13)).remembering(nil, timeline: timeline, day: day, now: at(13))
        XCTAssertEqual(none.lastKnown(at: at(13))?.value, 30)
        XCTAssertEqual(none.lastKnown(at: at(13))?.date, at(11.25))
        let live = LiveState(stress: 12, date: at(12.9)).remembering(nil, timeline: timeline, day: day, now: at(13))
        XCTAssertEqual(live.lastKnown(at: at(13))?.value, 12)
        // El tramo en curso no puede quedar en el futuro.
        let current = LiveState(date: at(11.1)).remembering(nil, timeline: timeline, day: day, now: at(11.1))
        XCTAssertEqual(current.lastKnown(at: at(11.1))?.date, at(11.1))
    }

    func testYesterdayIsNotToday() {
        let night = LiveState(stress: 55, date: at(23.9)).remembering(nil, timeline: [], day: day, now: at(23.9))
        XCTAssertNil(night.lastKnown(at: at(24.2)))
        let morning = LiveState(date: at(24.2)).remembering(night, timeline: [TimePoint(minute: 1380, value: 50)], day: day, now: at(24.2))
        XCTAssertNil(morning.lastStress)
    }

    func testFreshnessAndAge() {
        let s = LiveState(stress: 20, date: at(10))
        XCTAssertEqual(s.currentStress(at: at(10.2)), 20)
        XCTAssertNil(s.currentStress(at: at(10.5)))
        XCTAssertEqual(s.age(at: at(10)), "ahora")
        XCTAssertEqual(s.age(at: at(10.5)), "hace 30 min")
        XCTAssertEqual(s.age(at: at(13)), "hace 3 h")
        XCTAssertEqual(LiveState(date: .distantPast).age(at: at(13)), "sin lecturas")
    }

    /// Lo que guardó la versión anterior se tiene que poder leer.
    func testReadsStateFromPreviousVersion() throws {
        let old = #"{"stress":31,"heartRate":70,"date":800000000,"moving":false}"#
        let s = try JSONDecoder().decode(LiveState.self, from: Data(old.utf8))
        XCTAssertEqual(s.stress, 31)
        XCTAssertNil(s.lastStress)
    }

    func testExerciseNeedsDenseAndHighPulse() {
        let now = at(18)
        func hr(_ n: Int, every: Double, _ v: Double) -> [Sample] { (0..<n).map { Sample(date: now - Double($0) * every, value: v) } }
        XCTAssertTrue(Stress.looksLikeExercise(recentHR: hr(120, every: 5, 135), restingHR: 58, maxHR: 187, at: now))
        XCTAssertFalse(Stress.looksLikeExercise(recentHR: hr(120, every: 5, 80), restingHR: 58, maxHR: 187, at: now), "respirando con el reloj midiendo")
        XCTAssertFalse(Stress.looksLikeExercise(recentHR: hr(3, every: 240, 135), restingHR: 58, maxHR: 187, at: now), "pulso alto sentado: eso sí es estrés")
        XCTAssertFalse(Stress.looksLikeExercise(recentHR: hr(120, every: 5, 135), restingHR: nil, maxHR: 187, at: now))
    }

    func testReplacingRecentDays() throws {
        func input(_ offset: Int, _ hrv: Double) -> DayInput {
            DayInput(date: Calendar.current.date(byAdding: .day, value: offset, to: day)!, hrv: hrv)
        }
        let cached = (-5...0).map { input($0, 50) }
        // Mismo día: se cambian los tres últimos.
        let same = try XCTUnwrap(cached.replacingRecent(with: [-2, -1, 0].map { input($0, 60) }, keeping: 6))
        XCTAssertEqual(same.map(\.hrv), [50, 50, 50, 60, 60, 60])
        // Día nuevo: entra uno y sale el más antiguo.
        let next = try XCTUnwrap(cached.replacingRecent(with: [-1, 0, 1].map { input($0, 60) }, keeping: 6))
        XCTAssertEqual(next.count, 6)
        XCTAssertEqual(next.last?.date, input(1, 0).date)
        XCTAssertEqual(Set(next.map(\.date)).count, 6)
        // Días sin leer entre medias: hay que cargarlo todo.
        XCTAssertNil(cached.replacingRecent(with: [3, 4, 5].map { input($0, 60) }, keeping: 6))
        XCTAssertNil([DayInput]().replacingRecent(with: [input(0, 1)], keeping: 6))
    }

    /// Con 21 días de margen, el estrés de un día ya pasado no cambia al ir avanzando la ventana.
    func testPastStressStaysTheSame() throws {
        let inputs = (0..<60).map { i -> DayInput in
            let d = Calendar.current.date(byAdding: .day, value: i - 59, to: day)!
            return DayInput(date: d, hrv: 50, restingHR: 56 + Double(i % 3),
                            heartRate: (32..<88).map { Sample(date: d + Double($0) * 900 + 60, value: 68 + Double(($0 * 7 + i * 3) % 17)) })
        }
        let now = day + 23 * 3600
        let before = ScoreEngine.compute(Array(inputs[0..<59]), profile: Profile(), now: now)
        let after = ScoreEngine.compute(Array(inputs[1..<60]), profile: Profile(), now: now)
        let old = Dictionary(uniqueKeysWithValues: before.map { ($0.date, $0.stressTimeline) })
        for d in after.dropFirst(Stress.referenceDays).dropLast() {
            XCTAssertEqual(old[d.date], d.stressTimeline, "\(d.date)")
        }
    }

    func testFullHistoryRoundTripKeepsStress() throws {
        let inputs = (0..<30).map { i -> DayInput in
            let d = Calendar.current.date(byAdding: .day, value: i - 29, to: day)!
            return DayInput(date: d, hrv: 50, restingHR: 57, heartRate: (32..<88).map { Sample(date: d + Double($0) * 900, value: 70 + Double($0 % 9)) })
        }
        let days = ScoreEngine.compute(inputs, profile: Profile(), now: day + 22 * 3600)
        XCTAssertEqual(try JSONDecoder().decode([DayScores].self, from: JSONEncoder().encode(days)), days)
        XCTAssertTrue(days.allSatisfy { $0.stress != nil && !($0.stressTimeline ?? []).isEmpty })
    }

    /// A la 1 de la madrugada y sin dormir, lo medido despierto no es "la noche", y la energía sigue donde estaba.
    func testAfterMidnightBeforeSleeping() throws {
        func inputs(sleptTonight: Bool) -> [DayInput] {
            (0..<20).map { i -> DayInput in
                let d = Calendar.current.date(byAdding: .day, value: i - 19, to: day)!
                let night = SleepSummary(start: d + 1800, end: d + 8 * 3600, inBed: 7.5 * 3600, asleep: 7 * 3600)
                let isToday = i == 19
                return DayInput(date: d, hrv: isToday ? 25 : 55, restingHR: isToday ? 80 : 56, sleep: isToday && !sleptTonight ? nil : night,
                                heartRate: (0..<(isToday ? 4 : 96)).map { Sample(date: d + Double($0) * 900 + 60, value: 72) })
            }
        }
        let awake = ScoreEngine.compute(inputs(sleptTonight: false), profile: Profile(), now: at(1))
        let today = try XCTUnwrap(awake.last), yesterday = try XCTUnwrap(awake.dropLast().last)
        XCTAssertEqual(today.awaitingSleep, true)
        XCTAssertNil(today.recovery)
        XCTAssertNil(today.hrv)
        XCTAssertNotNil(yesterday.recovery)
        XCTAssertEqual(today.battery?.first?.value, yesterday.batteryNow)
        XCTAssertLessThanOrEqual(abs(try XCTUnwrap(today.batteryNow) - (try XCTUnwrap(yesterday.batteryNow))), 3)
        XCTAssertEqual(today.stressTimeline?.count, 4)
        // Ya de mañana sin sueño registrado (reloj sin seguimiento), las constantes de la madrugada sí cuentan.
        let morning = try XCTUnwrap(ScoreEngine.compute(inputs(sleptTonight: false), profile: Profile(), now: at(9)).last)
        XCTAssertNil(morning.awaitingSleep)
        XCTAssertNotNil(morning.recovery)
        XCTAssertNil(try XCTUnwrap(ScoreEngine.compute(inputs(sleptTonight: true), profile: Profile(), now: at(9)).last).awaitingSleep)
    }
}
