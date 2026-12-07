import CoreData
import Foundation
import FoundationExt
import Operation_iOS
import SubstrateSdk

/// Derives `peerLeftAt` from synced messages: the live mapper ignores synced rows, and no entity carries the state.
/// Message batches are a sufficient trigger because every rejoin also carries an acceptance message.
struct DeviceSyncPeerLeftApplier {
    private let storageFacade: StorageFacadeProtocol
    private let dateProvider: any DateProviding
    private let peerLogger: LoggerProtocol

    init(
        storageFacade: StorageFacadeProtocol,
        dateProvider: any DateProviding = NowDateProvider(),
        peerLogger: LoggerProtocol
    ) {
        self.storageFacade = storageFacade
        self.dateProvider = dateProvider
        self.peerLogger = peerLogger
    }

    func apply(_ wireMessages: [Chat.DeviceSyncWireMessage]) async throws {
        let peers = Set(wireMessages.filter(Self.triggersEvaluation).map(\.peerId))

        guard !peers.isEmpty else { return }

        let now = await dateProvider.read()
        let peerLogger = peerLogger

        try await storageFacade.databaseService.performWrite { context in
            for peer in peers {
                try Self.evaluate(peer: peer, now: now, in: context, logger: peerLogger)
            }
        }
    }
}

private extension DeviceSyncPeerLeftApplier {
    typealias ContentType = Chat.LocalMessage.Content.ContentType

    static let relevantContentTypes = [
        ContentType.leftChat,
        .chatAccepted,
        .multiChatAccepted,
        .versionedChatRequest,
        .chatRequest,
        .contactAdded
    ].map { Int16($0.rawValue) }

    static let leftChatContentType = Int16(ContentType.leftChat.rawValue)

    static func triggersEvaluation(_ message: Chat.DeviceSyncWireMessage) -> Bool {
        switch message.remote.versioned.ensureV1()?.content {
        case .leftChat:
            if case .incoming = message.status { true } else { false }
        case .chatAccepted,
             .multiChatAccepted,
             .contactAdded:
            true
        default:
            false
        }
    }

    /// The newest of the chat's departure, acceptance, request and contact-added rows decides; stored rows are read
    /// so the verdict is the same whatever order the pages arrived in.
    static func evaluate(
        peer: AccountId,
        now: Date,
        in context: NSManagedObjectContext,
        logger: LoggerProtocol
    ) throws {
        guard let contact: CDChatContact = try context.first(for: .contact(for: peer)), let chat = contact.chat else {
            return
        }

        let request: NSFetchRequest<CDChatMessage> = CDChatMessage.fetchRequest()
        request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            .messages(in: chat),
            NSPredicate(format: "%K IN %@", #keyPath(CDChatMessage.contentType), relevantContentTypes)
        ])

        let candidates = try context.fetch(request).filter(isCandidate)

        guard let newest = candidates.max(by: { UInt64(bitPattern: $0.timestamp) < UInt64(bitPattern: $1.timestamp) })
        else {
            return
        }

        if newest.contentType == leftChatContentType {
            guard !contact.isPeerLeft else { return }

            // `acceptedAt` on a synced phone is synthetic and may sit ahead of this clock.
            contact.peerLeftAt = max(now, contact.sessionStart.addingTimeInterval(1))
            logger.debug("Peer \(peer.toHex()) left; chat locked from synced messages")
        } else if contact.peerLeftAt != nil {
            contact.peerLeftAt = nil
            logger.debug("Peer \(peer.toHex()) rejoined; chat unlocked from synced messages")
        }
    }

    /// Our own leftChat says nothing about the peer.
    static func isCandidate(_ message: CDChatMessage) -> Bool {
        guard message.contentType == leftChatContentType else { return true }

        return Chat.LocalMessage.Status(rawValue: message.status)?.isIncoming == true
    }
}

private extension CDChatContact {
    var sessionStart: Date {
        acceptedAt ?? addedAt ?? .distantPast
    }

    var isPeerLeft: Bool {
        guard let peerLeftAt else { return false }

        return peerLeftAt > sessionStart
    }
}
