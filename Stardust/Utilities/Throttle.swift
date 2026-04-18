import Foundation

/// Throttles async updates to a target rate.
actor Throttle {
    private let interval: Duration
    private var lastFire: ContinuousClock.Instant?

    init(interval: Duration) {
        self.interval = interval
    }

    /// Returns true if enough time has passed since the last fire.
    func shouldFire() -> Bool {
        let now = ContinuousClock.now
        if let last = lastFire, now - last < interval {
            return false
        }
        lastFire = now
        return true
    }

    /// Reset the throttle state.
    func reset() {
        lastFire = nil
    }
}
