@testable import polkadot_app
import AsyncExtensions
import Foundation
import StatementStore
import SubstrateSdkExt

/// The real store's channel rule, which `MockStatementStore` lacks: a submission whose expiry is at or below the
/// channel's stored one is rejected.
final class ChannelStatementStore: StatementStoreConnecting, @unchecked Sendable {
    private let store: MockStatementStore
    private let lock = NSLock()
    private var expiries: [Data: UInt64] = [:]
    private var rejections = 0

    init(store: MockStatementStore) {
        self.store = store
    }

    var rejectedCount: Int {
        lock.withLock { rejections }
    }

    /// Pretends the store already holds a record the subscription has not delivered.
    func seed(channel: Data, expiry: UInt64) {
        lock.withLock { expiries[channel] = expiry }
    }

    func fetchStatements(with filter: TopicFilter) async throws -> [Data] {
        try await store.fetchStatements(with: filter)
    }

    func subscribeStatements(with filter: TopicFilter) throws -> AnyAsyncSequence<StatementsPage> {
        store.subscribeStatements(with: filter)
    }

    func submitStatement(with builder: StatementSubmitParametersBuilding) async throws {
        let statement = try Statement.fromScaleEncoded(builder.build().encodedStatement)

        if let channel = statement.getChannel(), let expiry = statement.getExpiry() {
            try lock.withLock {
                if let stored = expiries[channel], expiry <= stored {
                    rejections += 1
                    throw StatementSubmitError.rejected(.channelPriorityTooLow)
                }
                expiries[channel] = expiry
            }
        }

        try await store.submitStatement(with: builder)
    }
}
