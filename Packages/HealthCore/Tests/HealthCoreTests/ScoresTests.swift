import XCTest
@testable import HealthCore

final class ScoresTests: XCTestCase {
    let history = (0..<30).map { 50 + Double($0 % 7) - 3 }   // HRV ~50 ms
    let rhrHistory = (0..<30).map { 58 + Double($0 % 3) - 1 } // FC ~58
    let rrHistory = (0..<30).map { 14 + Double($0 % 3) * 0.3 } // respiración ~14.3
    let day = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_800_000_000))

    // MARK: Línea base

    func testBaselineIgnoresOutliers() throws {
        let b = try XCTUnwrap(Baseline.from(history + [400], sdFloor: 1))
        XCTAssertEqual(b.mean, 50, accuracy: 1.5)
    }

    // MARK: Recuperación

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

    func testRespirationAndTemperatureOnlyPenalizeWhenHigh() throws {
        let normal = Recovery.Extras(respiratoryRate: 14.3, respiratoryHistory: rrHistory, wristTempDelta: 0.1)
        let sick = Recovery.Extras(respiratoryRate: 17.5, respiratoryHistory: rrHistory, wristTempDelta: 0.9)
        let base = try XCTUnwrap(Recovery.score(hrv: 50, restingHR: 58, sleepScore: 75, hrvHistory: history, restingHRHistory: rhrHistory))
        let withNormal = try XCTUnwrap(Recovery.score(hrv: 50, restingHR: 58, sleepScore: 75, hrvHistory: history, restingHRHistory: rhrHistory, extras: normal))
        let withSick = try XCTUnwrap(Recovery.score(hrv: 50, restingHR: 58, sleepScore: 75, hrvHistory: history, restingHRHistory: rhrHistory, extras: sick))
        XCTAssertEqual(base, withNormal)
        XCTAssertLessThan(withSick, base - 15)
    }

    func testIllnessNeedsTwoSignals() {
        let one = Recovery.illnessSignals(hrv: 50, restingHR: 64, hrvHistory: history, restingHRHistory: rhrHistory, extras: .init())
        let two = Recovery.illnessSignals(hrv: 50, restingHR: 64, hrvHistory: history, restingHRHistory: rhrHistory,
                                          extras: .init(wristTempDelta: 0.8))
        XCTAssertTrue(one.isEmpty)
        XCTAssertEqual(two.count, 2)
    }

    // MARK: Sueño

    func testSleepScore() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let full = SleepSummary(start: start, end: start + 8.5 * 3600, inBed: 8.5 * 3600, asleep: 8 * 3600,
                                deep: 1.5 * 3600, rem: 1.8 * 3600, core: 4.7 * 3600, awake: 0.5 * 3600)
        let short = SleepSummary(start: start, end: start + 5 * 3600, inBed: 5 * 3600, asleep: 4 * 3600, awake: 3600)
        XCTAssertGreaterThan(SleepScore.score(full, needHours: 8, previousBedtimes: []), 85)
        XCTAssertLessThan(SleepScore.score(short, needHours: 8, previousBedtimes: []), 55)
    }

    func testSleepNeedAddsStrainAndDebtAndSubtractsNaps() {
        let rested = SleepScore.need(baseHours: 8, strain: 5, recentNights: [], naps: 0)
        XCTAssertEqual(rested.total, 8 * 3600, accuracy: 1)
        let tired = SleepScore.need(baseHours: 8, strain: 18, recentNights: [(asleep: 6.0 * 3600, need: 8.0 * 3600)], naps: 0)
        XCTAssertEqual(tired.debt, 3600, accuracy: 1)          // 2 h de déficit × 0.5
        XCTAssertGreaterThan(tired.strain, 30 * 60)
        let napped = SleepScore.need(baseHours: 8, strain: 5, recentNights: [], naps: 1800)
        XCTAssertEqual(napped.total, 7.5 * 3600, accuracy: 1)
    }

    func testBedtimeBeforeUsualWake() throws {
        let cal = Calendar.current
        let wakes = (1...5).compactMap { cal.date(byAdding: .day, value: -$0, to: day.addingTimeInterval(7 * 3600)) }
        let bed = try XCTUnwrap(SleepScore.bedtime(need: SleepNeed(base: 8 * 3600, strain: 0, debt: 0, naps: 0),
                                                   recentWakeTimes: wakes, tonight: day))
        let hour = cal.component(.hour, from: bed), minute = cal.component(.minute, from: bed)
        XCTAssertEqual(hour, 22)                 // 7:00 − 8 h / 0,92 ≈ 22:18 → 22:15
        XCTAssert([0, 15].contains(minute), "\(minute)")
    }

    // MARK: Esfuerzo

    func testStrainRangeAndZones() throws {
        let rest = (0..<600).map { Sample(date: day + Double($0) * 60, value: 65) }
        let workout = (0..<60).map { Sample(date: day + Double($0) * 60, value: 165) }
        XCTAssertEqual(Strain.fromTrimp(Strain.trimp(heartRate: rest, restingHR: 58, maxHR: 187).trimp), 0)
        let w = Strain.trimp(heartRate: workout, restingHR: 58, maxHR: 187)
        XCTAssert((10...21).contains(Strain.fromTrimp(w.trimp)), "\(Strain.fromTrimp(w.trimp))")
        XCTAssertEqual(w.zones.reduce(0, +), 60, accuracy: 1)
        XCTAssertEqual(Strain.zone(165, restingHR: 58, maxHR: 187), 4) // 83 % de la reserva
    }

    // MARK: Estrés

    func testStressTimelineSkipsMovementWorkoutsAndSleep() {
        let hr = (0..<96).map { Sample(date: day + Double($0) * 900 + 60, value: 85) }
        let quarters = Stress.calmQuarters(day: day, heartRate: hr, stepsByQuarter: [40: 500],
                                           workouts: [Interval(start: day + 18 * 3600, end: day + 19 * 3600)],
                                           sleeps: [Interval(start: day, end: day + 7 * 3600)])
        let points = Stress.timeline(day: day, quarters: quarters, hrvSamples: [], restingHR: 58, reference: nil)
        XCTAssertEqual(points.count, 96 - 28 - 1 - 8) // el entrenamiento y la hora siguiente
        XCTAssertFalse(points.contains { $0.minute == 40 * 15 })
        XCTAssertGreaterThan(Stress.daily(points) ?? 0, 50)
        XCTAssertEqual(Stress.minutes(points).reduce(0, +), points.count * 15)
    }

    func testNormalAwakePulseIsNotStress() {
        // 64 lpm despierto con 58 en reposo nocturno: relajado. 85 lpm sin moverse: estrés medio-alto.
        let ref = Stress.Reference.fallback(restingHR: 58)
        XCTAssertLessThan(Stress.value(meanHR: 64, hrv: nil, restingHR: 58, reference: ref), 26)
        XCTAssertGreaterThan(Stress.value(meanHR: 85, hrv: nil, restingHR: 58, reference: ref), 50)
    }

    func testStressComparesWithYourAwakeNormal() {
        // Pulso habitual despierto 76 (30 % sobre el nocturno) y HRV diurna de 35 ms, menor que la nocturna.
        let ref = Stress.Reference.from(calmHR: (0..<200).map { 74 + Double($0 % 5) },
                                        awakeHRV: (0..<40).map { 33 + Double($0 % 5) }, restingHR: 58)
        XCTAssertEqual(ref.calmHR, 76)
        XCTAssertLessThan(Stress.value(meanHR: 76, hrv: 35, restingHR: 58, reference: ref), 26)
        XCTAssertLessThan(Stress.value(meanHR: 76, hrv: 15, restingHR: 58, reference: ref), 51) // una HRV baja sola no es estrés alto
        XCTAssertGreaterThan(Stress.value(meanHR: 98, hrv: 22, restingHR: 58, reference: ref), 75)
        // Un pulso siempre altísimo no pasa por normal.
        XCTAssertEqual(Stress.Reference.from(calmHR: Array(repeating: 110, count: 200), awakeHRV: [], restingHR: 58).calmHR, 87)
    }

    func testCalmDaysReadAsRelaxed() throws {
        let inputs = (0..<20).map { i -> DayInput in
            let d = Calendar.current.date(byAdding: .day, value: i - 19, to: day)!
            let sleep = SleepSummary(start: d - 3600, end: d + 7 * 3600, inBed: 8 * 3600, asleep: 7.4 * 3600,
                                     deep: 3600, rem: 1.5 * 3600, core: 4.9 * 3600, awake: 0.6 * 3600)
            return DayInput(date: d, hrv: 60 + Double(i % 5), restingHR: 55, sleep: sleep,
                            heartRate: (28..<92).map { Sample(date: d + Double($0) * 900 + 60, value: 70 + Double($0 % 7)) },
                            hrvSamples: (8..<22).map { Sample(date: d + Double($0) * 3600, value: 34 + Double($0 % 6)) })
        }
        let today = try XCTUnwrap(ScoreEngine.compute(inputs, profile: Profile(age: 30), now: day + 23 * 3600).last)
        XCTAssertLessThan(try XCTUnwrap(today.stress), 26)
        XCTAssertEqual(today.stressMinutes?.suffix(2).reduce(0, +), 0)
        XCTAssertNotNil(today.stressReference?.hrv)
    }

    func testStressNow() {
        let now = day + 12 * 3600
        let hr = (0..<10).map { Sample(date: now - Double($0) * 60, value: 60) }
        XCTAssertNotNil(Stress.now(recentHR: hr, recentHRV: [], recentSteps: 10, restingHR: 58, reference: nil, at: now))
        XCTAssertNil(Stress.now(recentHR: hr, recentHRV: [], recentSteps: 800, restingHR: 58, reference: nil, at: now))
        XCTAssertNil(Stress.now(recentHR: [], recentHRV: [], recentSteps: 0, restingHR: 58, reference: nil, at: now))
    }

    func testRecoveringAfterWorkout() {
        let w = [Interval(start: day + 18 * 3600, end: day + 19 * 3600)]
        XCTAssertFalse(Stress.isRecovering(from: w, at: day + 17.9 * 3600))
        XCTAssertTrue(Stress.isRecovering(from: w, at: day + 18.5 * 3600))
        XCTAssertTrue(Stress.isRecovering(from: w, at: day + 19.5 * 3600))
        XCTAssertFalse(Stress.isRecovering(from: w, at: day + 20.1 * 3600))
    }

    func testSleepBeforeMidnightIsNotCalm() throws {
        let inputs = (0..<2).map { i -> DayInput in
            let d = Calendar.current.date(byAdding: .day, value: i - 1, to: day)!
            let sleep = SleepSummary(start: d - 7200, end: d + 6 * 3600, inBed: 8 * 3600, asleep: 7.4 * 3600,
                                     deep: 3600, rem: 1.5 * 3600, core: 4.9 * 3600, awake: 0.6 * 3600)
            return DayInput(date: d, hrv: 60, restingHR: 55, sleep: sleep,
                            heartRate: (0..<96).map { Sample(date: d + Double($0) * 900 + 60, value: 70) })
        }
        let first = try XCTUnwrap(ScoreEngine.compute(inputs, profile: Profile(age: 30), now: day + 20 * 3600).first)
        XCTAssertEqual(first.stressTimeline?.map(\.minute).max(), 21 * 60 + 45)
    }

    // MARK: Batería

    func testBatteryDrainsWithEffortAndStress() throws {
        let calm = (0..<64).map { TimePoint(minute: 7 * 60 + $0 * 15, value: 5) }
        let tense = (0..<64).map { TimePoint(minute: 7 * 60 + $0 * 15, value: 80) }
        let wake = day + 7 * 3600, end = day + 23 * 3600
        let a = Battery.timeline(day: day, wake: wake, recovery: 80, stress: calm, heartRate: [], restingHR: 58, maxHR: 187, until: end)
        let b = Battery.timeline(day: day, wake: wake, recovery: 80, stress: tense, heartRate: [], restingHR: 58, maxHR: 187, until: end)
        XCTAssertEqual(try XCTUnwrap(a.first).value, 78)
        XCTAssertGreaterThan(try XCTUnwrap(a.last).value, 90)
        XCTAssertLessThan(try XCTUnwrap(b.last).value, 40)       // un día entero tenso deja la batería baja
        XCTAssertGreaterThan(try XCTUnwrap(b.last).value, 20)
    }

    // MARK: Motor completo

    func testEngineFillsEverything() throws {
        let cal = Calendar.current
        var inputs: [DayInput] = []
        for offset in (0..<40).reversed() {
            let d = try XCTUnwrap(cal.date(byAdding: .day, value: -offset, to: day))
            let sleep = SleepSummary(start: d - 3600, end: d + 7 * 3600, inBed: 8 * 3600, asleep: 7.4 * 3600,
                                     deep: 3600, rem: 1.5 * 3600, core: 4.9 * 3600, awake: 0.6 * 3600)
            var input = DayInput(date: d, hrv: 50 + Double(offset % 5), restingHR: 58, sleep: sleep,
                                 heartRate: (28..<92).map { Sample(date: d + Double($0) * 900, value: 70) })
            input.respiratoryRate = 14
            input.wristTemp = 34.5
            input.workoutInfos = [WorkoutInfo(start: d + 18 * 3600, end: d + 19 * 3600, name: "Carrera")]
            inputs.append(input)
        }
        let days = ScoreEngine.compute(inputs, profile: Profile(age: 30), now: day + 20 * 3600)
        let today = try XCTUnwrap(days.last)
        XCTAssertNotNil(today.recovery)
        XCTAssertNotNil(today.sleepNeed)
        XCTAssertNotNil(today.tonightNeed)
        XCTAssertNotNil(today.recommendedBedtime)
        XCTAssertNotNil(today.load)
        XCTAssertFalse(today.battery?.isEmpty ?? true)
        XCTAssertFalse(today.stressTimeline?.isEmpty ?? true)
        XCTAssertEqual(today.workouts?.count, 1)
        XCTAssertEqual(today.wristTempDelta ?? 9, 0, accuracy: 0.01)
        XCTAssertEqual(today.illnessSignals, [])
    }
}
