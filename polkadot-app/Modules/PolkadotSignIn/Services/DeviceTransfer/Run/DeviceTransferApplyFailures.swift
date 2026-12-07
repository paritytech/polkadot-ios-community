import Foundation
import os

/// Failed applies per checkpoint for one transfer run. Keyed by checkpoint rather than update id because a resend
/// after a reconnect carries a new id; a run that keeps failing without moving its checkpoint is stuck.
final class DeviceTransferApplyFailures: Sendable {
    private let counts = OSAllocatedUnfairLock<[UInt64: Int]>(initialState: [:])

    /// Returns the number of failures recorded at this checkpoint, including this one.
    func recordFailure(atCheckpoint checkpoint: UInt64) -> Int {
        counts.withLock { counts in
            counts[checkpoint, default: 0] += 1
            return counts[checkpoint, default: 0]
        }
    }
}
