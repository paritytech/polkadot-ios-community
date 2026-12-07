import Foundation
import SubstrateSdk
import os

/// Account ids the chain returned nothing for. Lives above the connection (a sync service, a transfer run)
/// so that the first nil fails the update and the resend's nil is skipped.
final class DeviceSyncUnresolvedContacts: Sendable {
    private let accountIds = OSAllocatedUnfairLock<Set<AccountId>>(initialState: [])

    /// Returns whether the id was already remembered.
    func markUnresolved(_ accountId: AccountId) -> Bool {
        accountIds.withLock { !$0.insert(accountId).inserted }
    }

    func forget(_ accountId: AccountId) {
        accountIds.withLock { _ = $0.remove(accountId) }
    }
}
