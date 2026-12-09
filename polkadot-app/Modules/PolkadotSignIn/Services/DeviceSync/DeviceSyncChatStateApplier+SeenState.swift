import CoreData
import Foundation

extension DeviceSyncChatStateApplier {
    /// Marks resolve with the live receipt rule and only move a chat's state forward.
    func applySeenStates(_ states: [Chat.DeviceSyncChatSeenState]) async throws {
        let logger = logger

        try await databaseService.performWrite { context in
            for state in states {
                guard case let .contact(accountId) = state.chatId else { continue }

                let chatId = Chat.Id.person(accountId)
                guard let chat: CDChat = try context.first(for: .chat(for: chatId.rawRepresentation)) else {
                    logger.debug("No chat for synced seen state, skipping")
                    continue
                }

                try Self.applyPeerSeen(state.peerSeen, to: chat, chatId: chatId, in: context)
                try Self.applySentSeen(state.sentSeen, to: chat, chatId: chatId, in: context)
            }
        }
    }
}

private extension DeviceSyncChatStateApplier {
    static func applyPeerSeen(
        _ mark: Chat.DeviceSyncSeenMark?,
        to chat: CDChat,
        chatId: Chat.Id,
        in context: NSManagedObjectContext
    ) throws {
        guard let mark else { return }

        let content = ChatRemoteMessageContent.SeenContent(messageId: mark.messageId, timestamp: mark.timestamp)
        guard let order = try context.seenReceiptOrder(for: [content], in: chatId), order > chat.peerSeenOrder else {
            return
        }

        chat.peerSeenOrder = order
    }

    static func applySentSeen(
        _ mark: Chat.DeviceSyncSeenMark?,
        to chat: CDChat,
        chatId: Chat.Id,
        in context: NSManagedObjectContext
    ) throws {
        guard let mark else { return }

        guard
            let message = try context.incomingMessage(
                withId: mark.messageId,
                orTimestampAtOrBefore: mark.timestamp,
                in: chatId
            ),
            (message.order, message.timestamp) > (chat.lastSentSeenOrder, chat.lastSentSeenTimestamp)
        else {
            return
        }

        chat.lastSentSeenOrder = message.order
        chat.lastSentSeenTimestamp = message.timestamp
    }
}
