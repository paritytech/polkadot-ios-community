@testable import polkadot_app
import Foundation

struct ThrowingCoinageStateApplier: DeviceSyncCoinageStateApplying {
    let error: Error = MockDeviceSyncError.entityApplicationFailed

    func applyHandedOffCoins(_: [Chat.DeviceSyncHandedOffCoin]) async throws {
        throw error
    }

    func applyTransferStates(
        _: [Chat.DeviceSyncCoinageMessageStatusUpdate]
    ) async throws -> [Chat.DeviceSyncCoinageMessageStatusUpdate] {
        throw error
    }
}
