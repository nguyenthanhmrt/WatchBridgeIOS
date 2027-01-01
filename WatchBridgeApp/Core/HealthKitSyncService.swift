import Foundation
import HealthKit

/// Saves biometric snapshots received from Apple Watch (watchOS 26.5)
/// into iOS 15.8 Apple Health (HealthKit).
final class HealthKitSyncService: ObservableObject {
    @Published private(set) var isAuthorized: Bool = false
    @Published private(set) var lastSyncedAt: Date?
    @Published private(set) var statusMessage: String = "Chưa kết nối HealthKit"

    private let healthStore = HKHealthStore()
    private var lastSavedSteps: Int = 0

    func requestAuthorization() {
        guard HKHealthStore.isHealthDataAvailable() else {
            DispatchQueue.main.async {
                self.statusMessage = "Thiết bị không hỗ trợ HealthKit"
            }
            return
        }
        // Avoid Objective-C NSException crash when installed via TrollStore/Free Sideload without HealthKit provisioning
        guard Bundle.main.path(forResource: "embedded", ofType: "mobileprovision") != nil else {
            DispatchQueue.main.async {
                self.statusMessage = "Bản TrollStore: Lưu sức khỏe nội bộ trong WatchBridge (cần ký Apple Dev để ghi Apple Health)"
            }
            return
        }

        let writeTypes: Set<HKSampleType> = Set([
            HKObjectType.quantityType(forIdentifier: .heartRate),
            HKObjectType.quantityType(forIdentifier: .oxygenSaturation),
            HKObjectType.quantityType(forIdentifier: .stepCount),
            HKObjectType.quantityType(forIdentifier: .activeEnergyBurned)
        ].compactMap { $0 })

        let readTypes: Set<HKObjectType> = Set(writeTypes)

        healthStore.requestAuthorization(toShare: writeTypes, read: readTypes) { [weak self] granted, error in
            DispatchQueue.main.async {
                self?.isAuthorized = granted
                if let error = error {
                    self?.statusMessage = "Lỗi HealthKit: \(error.localizedDescription)"
                } else {
                    self?.statusMessage = granted ? "Đã kết nối Apple Health (iOS 15.8)" : "Chưa cấp quyền Apple Health"
                }
            }
        }
    }

    func syncSnapshot(_ snapshot: HealthSnapshotPayload, completion: ((Bool) -> Void)? = nil) {
        guard HKHealthStore.isHealthDataAvailable(), isAuthorized else {
            completion?(false)
            return
        }

        let now = Date(timeIntervalSince1970: snapshot.capturedAt)
        var samples: [HKSample] = []

        if snapshot.heartRateBPM > 30,
           let hrType = HKQuantityType.quantityType(forIdentifier: .heartRate) {
            let unit = HKUnit.count().unitDivided(by: .minute())
            let quantity = HKQuantity(unit: unit, doubleValue: Double(snapshot.heartRateBPM))
            samples.append(HKQuantitySample(type: hrType, quantity: quantity, start: now, end: now))
        }

        if snapshot.spO2Percent >= 70 && snapshot.spO2Percent <= 100,
           let spo2Type = HKQuantityType.quantityType(forIdentifier: .oxygenSaturation) {
            let quantity = HKQuantity(unit: .percent(), doubleValue: Double(snapshot.spO2Percent) / 100.0)
            samples.append(HKQuantitySample(type: spo2Type, quantity: quantity, start: now, end: now))
        }

        let stepDelta = snapshot.stepsToday - lastSavedSteps
        if stepDelta > 0,
           let stepType = HKQuantityType.quantityType(forIdentifier: .stepCount) {
            let start = now.addingTimeInterval(-60)
            let quantity = HKQuantity(unit: .count(), doubleValue: Double(stepDelta))
            samples.append(HKQuantitySample(type: stepType, quantity: quantity, start: start, end: now))
            lastSavedSteps = snapshot.stepsToday
        }

        guard !samples.isEmpty else {
            completion?(true)
            return
        }

        healthStore.save(samples) { [weak self] success, error in
            DispatchQueue.main.async {
                if success {
                    self?.lastSyncedAt = Date()
                    self?.statusMessage = "Đã ghi \(samples.count) chỉ số vào Apple Health"
                } else if let error = error {
                    self?.statusMessage = "Lỗi ghi HealthKit: \(error.localizedDescription)"
                }
                completion?(success)
            }
        }
    }
}
