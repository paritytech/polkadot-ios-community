import CoreData
import Foundation
import SubstrateSdkExt

extension DeviceSyncChatStateCollector {
    /// Sent after the messages of its update, so the receiver can resolve the marks to its own orders.
    func collectSeenStates(after cutoff: Date?) async throws -> [Chat.DeviceSyncEntity] {
        try await databaseService.performRead { context in
            let chats = try Self.fetch(CDChat.self, matching: Self.seenStatePredicate(after: cutoff), in: context)
            let states = try chats.compactMap { try Self.makeSeenState(of: $0, in: context) }

            return states.isEmpty ? [] : [.chatsSeenStateUpdated(states)]
        }
    }

    func countSeenStates(after cutoff: Date?) async throws -> Int {
        try await databaseService.performRead { context in
            try context.count(for: Self.request(CDChat.self, matching: Self.seenStatePredicate(after: cutoff)))
        }
    }
}

private extension DeviceSyncChatStateCollector {
    static func seenStatePredicate(after cutoff: Date?) -> NSPredicate {
        let marked = NSPredicate(
            format: "%K != nil AND %K == nil AND (%K > 0 OR %K > 0)",
            #keyPath(CDChat.contact),
            #keyPath(CDChat.contact.chatRequest),
            #keyPath(CDChat.peerSeenOrder),
            #keyPath(CDChat.lastSentSeenOrder)
        )

        guard let cutoff else { return marked }

        return NSCompoundPredicate(andPredicateWithSubpredicates: [
            marked,
            NSPredicate(format: "%K >= %@", #keyPath(CDChat.contact.modifiedAt), cutoff as NSDate)
        ])
    }

    static func makeSeenState(of chat: CDChat, in context: NSManagedObjectContext) throws -> Chat
        .DeviceSyncChatSeenState? {
        guard let accountId = try chat.contact?.identifier?.fromHex() else { return nil }

        let chatId = Chat.Id.person(accountId)
        let peerSeen = chat.peerSeenOrder > 0
            ? try newestMark(
                matching: .postedOutgoingMessages(in: chatId, orderAtOrBefore: chat.peerSeenOrder),
                in: context
            )
            : nil
        let sentSeen = chat.lastSentSeenOrder > 0
            ? try newestMark(
                matching: .incomingMessages(in: chatId, orderAtOrBefore: chat.lastSentSeenOrder),
                in: context
            )
            : nil

        guard peerSeen != nil || sentSeen != nil else { return nil }

        return Chat.DeviceSyncChatSeenState(
            chatId: .contact(accountId: accountId),
            peerSeen: peerSeen,
            sentSeen: sentSeen
        )
    }

    static func newestMark(matching predicate: NSPredicate, in context: NSManagedObjectContext) throws -> Chat
        .DeviceSyncSeenMark? {
        let request = CDChatMessage.fetchRequest()
        request.predicate = predicate
        request.sortDescriptors = [
            NSSortDescriptor(key: #keyPath(CDChatMessage.order), ascending: false),
            NSSortDescriptor(key: #keyPath(CDChatMessage.timestamp), ascending: false)
        ]
        request.fetchLimit = 1

        guard let message = try context.fetch(request).first, let messageId = message.messageId else { return nil }

        return Chat.DeviceSyncSeenMark(messageId: messageId, timestamp: UInt64(bitPattern: message.timestamp))
    }
}
