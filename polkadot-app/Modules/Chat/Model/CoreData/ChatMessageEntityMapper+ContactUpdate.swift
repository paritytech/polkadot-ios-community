import Foundation
import CoreData
import SubstrateSdk

extension ChatMessageEntityMapper {
    func updateChatBasedOnNewMessage(
        chatEntity: CDChat,
        message: Chat.LocalMessage,
        messageState: MessageState,
        messageEntity: CDChatMessage,
        context: NSManagedObjectContext
    ) throws {
        updateLastMessage(
            message: message,
            messageState: messageState,
            messageEntity: messageEntity,
            chatEntity: chatEntity
        )

        try updateMessageStatus(
            messageEntity: messageEntity,
            message: message,
            context: context
        )

        // Last: the rule reads the saved row back, including its status.
        try updateContactState(
            message: message,
            messageState: messageState,
            chatEntity: chatEntity,
            context: context
        )
    }
}

private extension ChatMessageEntityMapper {
    func updateLastMessage(
        message: Chat.LocalMessage,
        messageState: MessageState,
        messageEntity: CDChatMessage,
        chatEntity: CDChat
    ) {
        // system messages, reactions and edits shouldn't update lastDisplayMessage
        guard messageState.isNew, !message.isExcludedFromChatList else {
            return
        }

        guard let lastMessage = chatEntity.lastDisplayMessage else {
            chatEntity.lastDisplayMessage = messageEntity
            return
        }

        guard lastMessage.messageId != message.messageId else {
            return
        }

        let lastOrder = UInt64(bitPattern: lastMessage.order)
        let lastTimestamp = UInt64(bitPattern: lastMessage.timestamp)
        let newOrder = UInt64(bitPattern: messageEntity.order)
        let newTimestamp = UInt64(bitPattern: messageEntity.timestamp)

        guard (lastOrder, lastTimestamp) <= (newOrder, newTimestamp) else {
            return
        }

        lastMessage.lastDisplayMessageChat = nil
        chatEntity.lastDisplayMessage = messageEntity
    }

    /// The newest of the chat's departure and acceptance rows decides whether the peer left and when the chat was
    /// accepted; stored rows are read so every source (inbox, extension, sync, transfer) and every arrival order
    /// reach the same verdict.
    func updateContactState(
        message: Chat.LocalMessage,
        messageState: MessageState,
        chatEntity: CDChat,
        context: NSManagedObjectContext
    ) throws {
        guard messageState.isNew, message.affectsContactState, let contact = chatEntity.contact else {
            return
        }

        let request: NSFetchRequest<CDChatMessage> = CDChatMessage.fetchRequest()
        request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            .messages(in: chatEntity),
            NSPredicate(format: "%K IN %@", #keyPath(CDChatMessage.contentType), Self.contactStateContentTypes)
        ])

        let candidates = try context.fetch(request).filter(\.isContactStateCandidate)

        guard let newest = candidates.max(by: { UInt64(bitPattern: $0.timestamp) < UInt64(bitPattern: $1.timestamp) })
        else {
            return
        }

        switch UInt8(exactly: newest.contentType).flatMap(Chat.LocalMessage.Content.ContentType.init(rawValue:)) {
        case .leftChat:
            guard !contact.isPeerLeft else { return }

            let now = Date()
            contact.peerLeftAt = now
            // Synced rows are never sent back; a local departure is.
            if message.creationSource == .localDevice {
                contact.modifiedAt = now
            }
        case .chatAccepted,
             .multiChatAccepted:
            let acceptedAt = Date.fromChatTimestamp(UInt64(bitPattern: newest.timestamp))
            if contact.acceptedAt != acceptedAt {
                contact.acceptedAt = acceptedAt
            }
            if contact.peerLeftAt != nil {
                contact.peerLeftAt = nil
            }
        default:
            return
        }
    }

    func updateMessageStatus(
        messageEntity: CDChatMessage,
        message: Chat.LocalMessage,
        context: NSManagedObjectContext
    ) throws {
        let update = Chat.ChatMessageStatusUpdate(messageId: message.messageId, status: message.status)
        let updateMapper = ChatMessageStatusUpdateMapper()
        try updateMapper.populate(entity: messageEntity, from: update, using: context)
    }
}

private extension ChatMessageEntityMapper {
    static let contactStateContentTypes = [
        Chat.LocalMessage.Content.ContentType.leftChat,
        .chatAccepted,
        .multiChatAccepted
    ].map { Int16($0.rawValue) }
}

private extension Chat.LocalMessage {
    var affectsContactState: Bool {
        switch content {
        case .leftChat: status.isIncoming
        case .chatAccepted,
             .multiChatAccepted: true
        default: false
        }
    }
}

private extension CDChatMessage {
    /// Our own leftChat says nothing about the peer.
    var isContactStateCandidate: Bool {
        guard contentType == Int16(Chat.LocalMessage.Content.ContentType.leftChat.rawValue) else { return true }

        return Chat.LocalMessage.Status(rawValue: status)?.isIncoming == true
    }
}

private extension CDChatContact {
    var isPeerLeft: Bool {
        guard let peerLeftAt else { return false }

        return peerLeftAt > (acceptedAt ?? addedAt ?? .distantPast)
    }
}
