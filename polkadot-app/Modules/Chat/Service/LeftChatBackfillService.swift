import CoreData
import Foundation

protocol LeftChatBackfilling {
    func backfill() async throws
}

/// Chats left before `CDChatContact.peerLeftAt` existed carry no marker, so this derives it once from
/// stored messages. Only contacts with a nil `peerLeftAt` are touched, which makes reruns no-ops.
final class LeftChatBackfillService: LeftChatBackfilling {
    private let storageFacade: StorageFacadeProtocol

    init(storageFacade: StorageFacadeProtocol) {
        self.storageFacade = storageFacade
    }

    func backfill() async throws {
        try await storageFacade.databaseService.performWrite { context in
            try Self.backfillPeerLeft(in: context)
        }
    }
}

private extension LeftChatBackfillService {
    static let relevantContentTypes: [Int16] = [
        Chat.LocalMessage.Content.ContentType.leftChat,
        .chatAccepted,
        .multiChatAccepted,
        .versionedChatRequest,
        .chatRequest
    ].map { Int16($0.rawValue) }

    static let leftChatContentType = Int16(Chat.LocalMessage.Content.ContentType.leftChat.rawValue)

    static func backfillPeerLeft(in context: NSManagedObjectContext) throws {
        let request: NSFetchRequest<CDChatMessage> = CDChatMessage.fetchRequest()
        request.predicate = NSPredicate(
            format: "%K IN %@ AND chat.contact.peerLeftAt == nil",
            #keyPath(CDChatMessage.contentType),
            relevantContentTypes
        )

        let candidates = try context.fetch(request).filter(isPeerLeftCandidate)
        let candidatesByChat = Dictionary(grouping: candidates) { $0.chat?.objectID }

        for messages in candidatesByChat.values {
            guard
                let newest = messages.max(by: { UInt64(bitPattern: $0.timestamp) < UInt64(bitPattern: $1.timestamp) }),
                newest.contentType == leftChatContentType,
                let contact = newest.chat?.contact
            else {
                continue
            }

            contact.peerLeftAt = Date.fromChatTimestamp(UInt64(bitPattern: newest.timestamp))
        }
    }

    /// A leftChat only counts when the peer sent it; our own leftChat says nothing about the peer.
    static func isPeerLeftCandidate(_ message: CDChatMessage) -> Bool {
        guard message.contentType == leftChatContentType else {
            return true
        }

        return Chat.LocalMessage.Status(rawValue: message.status)?.isIncoming == true
    }
}
