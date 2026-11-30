import Foundation
import SubstrateSdk

extension NSPredicate {
    static func contactsAcceptedAfter(_ date: Date) -> NSPredicate {
        NSPredicate(
            format: "%K > %@",
            #keyPath(CDChatContact.acceptedAt),
            date as NSDate
        )
    }

    static var acceptedContacts: NSPredicate {
        NSPredicate(
            format: "%K == nil",
            #keyPath(CDChatContact.chatRequest)
        )
    }

    static func removedChatsAfter(_ date: Date) -> NSPredicate {
        NSPredicate(
            format: "%K > %@",
            #keyPath(CDRemovedChat.removedAt),
            date as NSDate
        )
    }

    static func removedChat(for accountId: AccountId) -> NSPredicate {
        NSPredicate(format: "%K == %@", #keyPath(CDRemovedChat.identifier), accountId.toHex())
    }

    static func devicesCreatedAfter(_ date: Date) -> NSPredicate {
        NSPredicate(
            format: "%K > %@",
            #keyPath(CDLocalDevice.createdAt),
            date as NSDate
        )
    }

    static func messagesModifiedAfter(_ timestamp: UInt64) -> NSPredicate {
        messagesModified(.after, timestamp)
    }

    /// Device transfer resumes from the last applied page, whose rows share the resume time point.
    static func messagesModifiedAtOrAfter(_ timestamp: UInt64) -> NSPredicate {
        messagesModified(.atOrAfter, timestamp)
    }

    static func syncableMessagesForAcceptedContacts(
        since timestamp: UInt64?,
        ownSignKeyIds signKeyIds: Set<String>,
        inclusive: Bool = false
    ) -> NSPredicate {
        let ownSignKeyPredicate = NSCompoundPredicate(orPredicateWithSubpredicates: [
            NSPredicate(
                format: "%K IN %@",
                #keyPath(CDChatMessage.chat.contact.ownSignKeyId),
                Array(signKeyIds)
            ),
            NSPredicate(
                format: "%K == nil",
                #keyPath(CDChatMessage.chat.contact.ownSignKeyId)
            )
        ])
        return NSCompoundPredicate(andPredicateWithSubpredicates: [
            messagesForAcceptedContacts(since: timestamp, inclusive: inclusive),
            ownSignKeyPredicate
        ])
    }
}

private extension NSPredicate {
    enum ModificationBound: String {
        case after = ">"
        case atOrAfter = ">="
    }

    static func messagesModified(_ bound: ModificationBound, _ timestamp: UInt64) -> NSPredicate {
        let rawTimestamp = Int64(bitPattern: timestamp)
        let comparison = bound.rawValue

        return NSPredicate(
            format: "(%K \(comparison) %lld) OR ((%K == nil OR %K == 0) AND %K \(comparison) %lld)",
            #keyPath(CDChatMessage.modifiedAt),
            rawTimestamp,
            #keyPath(CDChatMessage.modifiedAt),
            #keyPath(CDChatMessage.modifiedAt),
            #keyPath(CDChatMessage.timestamp),
            rawTimestamp
        )
    }
}

private extension NSPredicate {
    // Include old messages for contacts that became accepted after the checkpoint.
    static func messagesForAcceptedContacts(since timestamp: UInt64?, inclusive: Bool) -> NSPredicate {
        let acceptedContact = NSPredicate(
            format: "%K == nil",
            #keyPath(CDChatMessage.chat.contact.chatRequest)
        )

        guard let timestamp else {
            return acceptedContact
        }

        let messageAddedAfter = inclusive ? messagesModifiedAtOrAfter(timestamp) : messagesModifiedAfter(timestamp)
        let contactAcceptedAfter = NSPredicate(
            format: "%K > %@",
            #keyPath(CDChatMessage.chat.contact.acceptedAt),
            Date.fromChatTimestamp(timestamp) as NSDate
        )

        return NSCompoundPredicate(andPredicateWithSubpredicates: [
            acceptedContact,
            NSCompoundPredicate(orPredicateWithSubpredicates: [
                messageAddedAfter,
                contactAcceptedAfter
            ])
        ])
    }
}
