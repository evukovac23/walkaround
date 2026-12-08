import Foundation

/// How the user is moving at a given moment.
enum TravelMode: String, Codable, CaseIterable {
    /// Walking or running. Always counted.
    case walking
    case cycling
    /// Car, bus, tram or train: iOS reports them all as automotive.
    case driving

    /// Above this speed (m/s, about 11 km/h) GPS alone suggests the user
    /// is no longer on foot.
    static let maxWalkingSpeed = 3.0
    /// Above this speed (about 25 km/h) GPS alone suggests a vehicle.
    static let maxCyclingSpeed = 7.0
    /// Above this speed (about 43 km/h) it is a vehicle, whatever the
    /// motion sensors say.
    static let certainlyDrivingSpeed = 12.0
    /// On-foot readings above this speed (about 22 km/h) are not trusted.
    static let maxRunningSpeed = 6.0

    /// Faster moves between two fixes (m/s) are GPS jumps, not travel.
    var maxPlausibleSpeed: Double {
        switch self {
        case .walking: Self.maxRunningSpeed
        case .cycling: 15
        case .driving: 50
        }
    }

    /// Only fixes at least this precise (meters) mark streets as walked.
    /// On foot it is strict: indoors the phone falls back to Wi-Fi and
    /// cell positioning, which wanders toward nearby streets. A moving bike
    /// or car is outdoors, where a looser limit keeps fast stretches.
    var maxMatchingAccuracy: Double {
        switch self {
        case .walking: 20
        case .cycling: 30
        case .driving: 40
        }
    }

    /// Gaps between fixes up to this long (meters) are filled in. Faster
    /// travel covers more ground between two fixes.
    var maxGapDistance: Double {
        switch self {
        case .walking: 80
        case .cycling: 150
        case .driving: 300
        }
    }

    /// What the phone's motion coprocessor reported, reduced to what the
    /// app needs. Kept free of CoreMotion so the rules can be tested.
    struct Activity: Equatable {
        var start: Date
        var automotive = false
        var cycling = false
        /// Walking or running.
        var onFoot = false
        /// False for low-confidence readings.
        var confident = true
    }

    /// Decides the mode from the motion activity and the GPS speed in m/s.
    /// Either may be missing.
    static func classify(speed: Double?, activity: Activity?) -> TravelMode {
        let speed = speed.flatMap { $0 >= 0 ? $0 : nil }
        if let speed, speed > certainlyDrivingSpeed {
            return .driving
        }
        if let activity, activity.confident {
            if activity.automotive { return .driving }
            if activity.cycling { return .cycling }
            if activity.onFoot, speed.map({ $0 <= maxRunningSpeed }) ?? true { return .walking }
        }
        guard let speed else { return .walking }
        if speed <= maxWalkingSpeed { return .walking }
        if speed <= maxCyclingSpeed { return .cycling }
        return .driving
    }

    /// The activity in effect at `date`: the latest one that started at or
    /// before it. `activities` must be sorted by start date.
    static func activity(at date: Date, in activities: [Activity]) -> Activity? {
        var low = 0, high = activities.count
        while low < high {
            let mid = (low + high) / 2
            if activities[mid].start <= date { low = mid + 1 } else { high = mid }
        }
        return low > 0 ? activities[low - 1] : nil
    }
}
