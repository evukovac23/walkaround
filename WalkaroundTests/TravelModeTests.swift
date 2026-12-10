import Foundation
import Testing
@testable import Walkaround

@Suite("Travel mode (FR-2)")
struct TravelModeTests {
    typealias Activity = TravelMode.Activity

    @Test("FR-2.1: above 12 m/s it is driving, whatever the sensors say")
    func certainlyDriving() {
        let onFoot = Activity(start: t0, onFoot: true)
        #expect(TravelMode.classify(speed: 12.1, activity: onFoot) == .driving)
        #expect(TravelMode.classify(speed: 30, activity: Activity(start: t0, cycling: true)) == .driving)
        // Exactly at the limit the sensors still decide.
        #expect(TravelMode.classify(speed: 12, activity: Activity(start: t0, cycling: true)) == .cycling)
    }

    @Test("FR-2.2: a confident motion reading decides")
    func confidentActivity() {
        #expect(TravelMode.classify(speed: 1, activity: Activity(start: t0, automotive: true)) == .driving)
        #expect(TravelMode.classify(speed: 1, activity: Activity(start: t0, cycling: true)) == .cycling)
        #expect(TravelMode.classify(speed: 5, activity: Activity(start: t0, onFoot: true)) == .walking)
        #expect(TravelMode.classify(speed: nil, activity: Activity(start: t0, onFoot: true)) == .walking)
        // Automotive wins when iOS reports several at once.
        #expect(TravelMode.classify(speed: 2, activity: Activity(start: t0, automotive: true, onFoot: true)) == .driving)
    }

    @Test("FR-2.2: on foot faster than 6 m/s is not trusted, speed decides")
    func fastOnFoot() {
        #expect(TravelMode.classify(speed: 6.5, activity: Activity(start: t0, onFoot: true)) == .cycling)
        #expect(TravelMode.classify(speed: 6, activity: Activity(start: t0, onFoot: true)) == .walking)
    }

    @Test("FR-2.2: low-confidence readings are ignored")
    func lowConfidence() {
        let unsure = Activity(start: t0, automotive: true, confident: false)
        #expect(TravelMode.classify(speed: 1, activity: unsure) == .walking)
        #expect(TravelMode.classify(speed: nil, activity: unsure) == .walking)
    }

    @Test("FR-2.3: without sensors, speed alone decides", arguments: [
        (0.0, TravelMode.walking), (3.0, .walking), (3.01, .cycling),
        (7.0, .cycling), (7.01, .driving), (12.0, .driving),
    ])
    func speedOnly(speed: Double, expected: TravelMode) {
        #expect(TravelMode.classify(speed: speed, activity: nil) == expected)
        // A reading that says nothing (stationary) also leaves it to speed.
        #expect(TravelMode.classify(speed: speed, activity: Activity(start: t0)) == expected)
    }

    @Test("FR-2.3: no speed and no sensors means walking; negative speed is unknown")
    func nothingKnown() {
        #expect(TravelMode.classify(speed: nil, activity: nil) == .walking)
        #expect(TravelMode.classify(speed: -1, activity: nil) == .walking)
        #expect(TravelMode.classify(speed: -1, activity: Activity(start: t0, cycling: true)) == .cycling)
    }

    @Test("FR-2.4: the activity in effect is the latest one started at or before the fix")
    func activityAtDate() {
        let activities = [
            Activity(start: t0, onFoot: true),
            Activity(start: t0 + 60, cycling: true),
            Activity(start: t0 + 120, automotive: true),
        ]
        #expect(TravelMode.activity(at: t0 - 1, in: activities) == nil)
        #expect(TravelMode.activity(at: t0, in: activities) == activities[0])
        #expect(TravelMode.activity(at: t0 + 59, in: activities) == activities[0])
        #expect(TravelMode.activity(at: t0 + 60, in: activities) == activities[1])
        #expect(TravelMode.activity(at: t0 + 10_000, in: activities) == activities[2])
        #expect(TravelMode.activity(at: t0, in: []) == nil)
    }

    @Test("FR-2.7, FR-2.8: limits per mode")
    func limits() {
        #expect(TravelMode.walking.maxMatchingAccuracy == 20)
        #expect(TravelMode.cycling.maxMatchingAccuracy == 30)
        #expect(TravelMode.driving.maxMatchingAccuracy == 40)
        #expect(TravelMode.walking.maxGapDistance == 80)
        #expect(TravelMode.cycling.maxGapDistance == 150)
        #expect(TravelMode.driving.maxGapDistance == 300)
        #expect(TravelMode.walking.maxPlausibleSpeed == 6)
        #expect(TravelMode.cycling.maxPlausibleSpeed == 15)
        #expect(TravelMode.driving.maxPlausibleSpeed == 50)
        // Accuracy limits never exceed what the tracker accepts at all.
        for mode in TravelMode.allCases {
            #expect(mode.maxMatchingAccuracy <= LocationTracker.maxHorizontalAccuracy)
        }
    }
}

@Suite("Download retries (FR-9.7)")
struct RetryDelayTests {
    @Test("Backoff doubles from 15 s up to 5 min")
    @MainActor
    func backoff() {
        #expect(AppModel.retryDelay(afterFailures: 0) == 15)
        #expect(AppModel.retryDelay(afterFailures: 1) == 15)
        #expect(AppModel.retryDelay(afterFailures: 2) == 30)
        #expect(AppModel.retryDelay(afterFailures: 3) == 60)
        #expect(AppModel.retryDelay(afterFailures: 5) == 240)
        #expect(AppModel.retryDelay(afterFailures: 6) == 300)
        #expect(AppModel.retryDelay(afterFailures: 10_000) == 300)
    }
}
