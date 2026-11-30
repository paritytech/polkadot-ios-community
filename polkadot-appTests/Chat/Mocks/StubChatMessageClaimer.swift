import Foundation
import os

@testable import polkadot_app

/// Hands a fixed batch to `onExpansion`; records an ack only when the closure returns.
final class StubChatMessageClaimer: ChatMessageClaiming {
    private struct State {
        var claimed: [Chat.MessageId] = []
        var acked: [Chat.MessageId] = []
    }

    private let state = OSAllocatedUnfairLock(initialState: State())
    private let batch: [Chat.RemoteMessage]

    init(batch: [Chat.RemoteMessage]) {
        self.batch = batch
    }

    var claimedMessageIds: [Chat.MessageId] {
        state.withLock { $0.claimed }
    }

    var ackedMessageIds: [Chat.MessageId] {
        state.withLock { $0.acked }
    }

    func claim(
        message: Chat.LocalMessage,
        onExpansion: @escaping MessagesExpansionClosure
    ) async throws {
        state.withLock { $0.claimed.append(message.messageId) }

        try await onExpansion(batch)

        state.withLock { $0.acked.append(message.messageId) }
    }
}
