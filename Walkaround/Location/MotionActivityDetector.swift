import CoreMotion
import Foundation

/// Reads walking, cycling and automotive activity from the phone's motion
/// coprocessor (Core Motion). iOS fuses the accelerometer, gyroscope and
/// other signals itself and keeps a short history, which the app queries
/// for the time of each location fix. Nothing leaves the device.
final class MotionActivityDetector {
    private let manager = CMMotionActivityManager()
    private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "Walkaround.motion"
        queue.maxConcurrentOperationCount = 1
        return queue
    }()

    /// False on devices without a motion coprocessor or when the user
    /// denied Motion & Fitness access; GPS speed is used alone then.
    var isAvailable: Bool {
        guard CMMotionActivityManager.isActivityAvailable() else { return false }
        let status = CMMotionActivityManager.authorizationStatus()
        return status != .denied && status != .restricted
    }

    /// Asks for Motion & Fitness access: the first query shows the prompt.
    func requestPermission() {
        guard CMMotionActivityManager.isActivityAvailable(),
              CMMotionActivityManager.authorizationStatus() == .notDetermined
        else { return }
        manager.queryActivityStarting(from: Date().addingTimeInterval(-60), to: Date(), to: queue) { _, _ in }
    }

    /// Activities recorded between two dates, oldest first.
    func activities(from start: Date, to end: Date) async -> [TravelMode.Activity] {
        guard isAvailable, start < end else { return [] }
        return await withCheckedContinuation { continuation in
            manager.queryActivityStarting(from: start, to: end, to: queue) { activities, _ in
                let converted = (activities ?? []).map { activity in
                    TravelMode.Activity(
                        start: activity.startDate,
                        automotive: activity.automotive,
                        cycling: activity.cycling,
                        onFoot: activity.walking || activity.running,
                        confident: activity.confidence != .low
                    )
                }
                continuation.resume(returning: converted.sorted { $0.start < $1.start })
            }
        }
    }
}
