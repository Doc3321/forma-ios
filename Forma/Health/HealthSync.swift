import Foundation
import HealthKit
import Observation

/// Apple Health: reads daily steps (Health merges iPhone + Watch so nothing double-counts) and recent workouts and
/// weight, and saves FORMA workouts back. Steps go to PUT /api/body/steps/{date} automatically, which replaces the
/// manual "copy from Health" step the web app needs.
@MainActor @Observable
final class HealthSync {
    static let shared = HealthSync()
    private let store = HKHealthStore()
    var enabled: Bool { didSet { UserDefaults.standard.set(enabled, forKey: "health.enabled") } }
    private(set) var lastSync: Date?

    init() { enabled = UserDefaults.standard.bool(forKey: "health.enabled") }

    var available: Bool { HKHealthStore.isHealthDataAvailable() }

    private var readTypes: Set<HKObjectType> {
        [HKQuantityType(.stepCount), HKQuantityType(.bodyMass), HKQuantityType(.activeEnergyBurned), HKQuantityType(.distanceWalkingRunning),
         HKQuantityType(.distanceCycling), HKQuantityType(.heartRate), HKObjectType.workoutType(), HKCategoryType(.sleepAnalysis)]
    }
    private var shareTypes: Set<HKSampleType> { [HKObjectType.workoutType(), HKQuantityType(.bodyMass)] }

    /// Asks once (from Settings or onboarding). Returns whether Health is now on.
    func enable() async -> Bool {
        guard available else { return false }
        do {
            try await store.requestAuthorization(toShare: shareTypes, read: readTypes)
            enabled = true
            await syncIfAllowed(force: true)
            return true
        } catch { return false }
    }

    /// Sends the last 7 days of steps (once per hour at most). Health doesn't tell apps whether read access was granted,
    /// so a day with no samples is skipped, never sent as 0.
    func syncIfAllowed(force: Bool = false) async {
        guard enabled, available, !Config.demo else { return }
        if !force, let l = lastSync, Date().timeIntervalSince(l) < 3600 { return }
        lastSync = Date()
        let cal = Calendar.current
        let start = cal.date(byAdding: .day, value: -6, to: cal.startOfDay(for: Date()))!
        for (day, steps) in await dailySteps(from: start) where steps > 0 {
            struct Body: Encodable { let steps: Int }
            try? await API.shared.put("/api/body/steps/\(DateOnly.string(day))", Body(steps: steps))
        }
    }

    func dailySteps(from start: Date) async -> [(Date, Int)] {
        await withCheckedContinuation { c in
            let q = HKStatisticsCollectionQuery(quantityType: HKQuantityType(.stepCount), quantitySamplePredicate: HKQuery.predicateForSamples(withStart: start, end: Date()),
                                                options: .cumulativeSum, anchorDate: Calendar.current.startOfDay(for: start), intervalComponents: DateComponents(day: 1))
            q.initialResultsHandler = { _, results, _ in
                var out: [(Date, Int)] = []
                results?.enumerateStatistics(from: start, to: Date()) { s, _ in
                    if let v = s.sumQuantity()?.doubleValue(for: .count()) { out.append((s.startDate, Int(v))) }
                }
                c.resume(returning: out)
            }
            store.execute(q)
        }
    }

    /// Latest body weight in kg (nil if none or no access).
    func latestWeightKg() async -> Double? {
        await withCheckedContinuation { c in
            let q = HKSampleQuery(sampleType: HKQuantityType(.bodyMass), predicate: nil, limit: 1,
                                  sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)]) { _, s, _ in
                c.resume(returning: (s?.first as? HKQuantitySample)?.quantity.doubleValue(for: .gramUnit(with: .kilo)))
            }
            store.execute(q)
        }
    }

    /// Workouts recorded by the Watch or other apps in the last `days` days (for "import from Health").
    func recentWorkouts(days: Int = 14) async -> [HKWorkout] {
        await withCheckedContinuation { c in
            let start = Date().addingTimeInterval(-Double(days) * 86400)
            let q = HKSampleQuery(sampleType: .workoutType(), predicate: HKQuery.predicateForSamples(withStart: start, end: Date()), limit: 50,
                                  sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)]) { _, s, _ in
                c.resume(returning: (s as? [HKWorkout]) ?? [])
            }
            store.execute(q)
        }
    }

    /// Saves a finished FORMA session to Health so rings and other apps see it.
    func saveWorkout(_ type: HKWorkoutActivityType, start: Date, end: Date, kcal: Double? = nil, distanceMeters: Double? = nil) async {
        guard enabled, available, !Config.demo else { return }
        let config = HKWorkoutConfiguration()
        config.activityType = type
        let builder = HKWorkoutBuilder(healthStore: store, configuration: config, device: .local())
        do {
            try await builder.beginCollection(at: start)
            var samples: [HKSample] = []
            if let kcal { samples.append(HKQuantitySample(type: HKQuantityType(.activeEnergyBurned), quantity: HKQuantity(unit: .kilocalorie(), doubleValue: kcal), start: start, end: end)) }
            if let d = distanceMeters {
                let t = type == .cycling ? HKQuantityType(.distanceCycling) : HKQuantityType(.distanceWalkingRunning)
                samples.append(HKQuantitySample(type: t, quantity: HKQuantity(unit: .meter(), doubleValue: d), start: start, end: end))
            }
            if !samples.isEmpty { try await builder.addSamples(samples) }
            try await builder.endCollection(at: end)
            _ = try await builder.finishWorkout()
        } catch { /* Health write is best effort */ }
    }
}
