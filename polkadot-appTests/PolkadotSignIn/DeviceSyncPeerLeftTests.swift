@testable import polkadot_app
import Foundation
import Operation_iOS
import SubstrateSdk
import Testing

/// Synced messages through the real update applier against a real in-memory store with the contact's chat.
@Suite(.timeLimit(.minutes(1)))
struct DeviceSyncPeerLeftTests {
    private let world = TransferStateTestWorld()
    private let allocator = InMemoryChatMessageOrderAllocator()

    init() async throws {
        try await world.setup()
    }

    @Test("The peer's leftChat locks the chat without stamping the contact as modified")
    func incomingLeftChatLocksTheChat() async throws {
        let peer = try peerId()

        try await apply([leftChat(timestamp: 1_000, from: peer)])

        #expect(try await isPeerLeft(peer))
        #expect(try await contactModifiedAt(peer) == nil)
    }

    @Test(
        "A rejoin newer than the departure ends unlocked whatever order the pages arrive in",
        arguments: [true, false]
    )
    func rejoinUnlocksWhateverThePageOrder(leftChatFirst: Bool) async throws {
        let peer = try peerId()
        let departure = [leftChat(timestamp: 1_000, from: peer)]
        let rejoin = try [acceptance(timestamp: 2_000, from: peer)]

        try await apply(leftChatFirst ? departure : rejoin)
        #expect(try await isPeerLeft(peer) == leftChatFirst)
        try await apply(leftChatFirst ? rejoin : departure)

        #expect(try await !isPeerLeft(peer))
    }

    @Test("Our own leftChat says nothing about the peer")
    func ownLeftChatDoesNotLock() async throws {
        let peer = try peerId()

        try await apply([leftChat(timestamp: 1_000, from: peer, status: .outgoing(.sent))])

        #expect(try await !isPeerLeft(peer))
    }

    @Test("The lock holds when a synced acceptedAt sits ahead of this phone's clock")
    func lockHoldsAgainstSyntheticAcceptedAt() async throws {
        let peer = try peerId()
        try await setAcceptedAt(Date().addingTimeInterval(3_600), of: peer)

        try await apply([leftChat(timestamp: 1_000, from: peer)])

        #expect(try await isPeerLeft(peer))
    }

    @Test("Applying the same departure twice keeps one lock")
    func reapplyingIsIdempotent() async throws {
        let peer = try peerId()

        try await apply([leftChat(timestamp: 1_000, from: peer)])
        let first = try await peerLeftAt(peer)
        try await apply([leftChat(timestamp: 1_000, from: peer)])

        #expect(try await peerLeftAt(peer) == first)
        #expect(try await isPeerLeft(peer))
    }
}

private extension DeviceSyncPeerLeftTests {
    func peerId() throws -> AccountId {
        try #require(world.chatManager.peer.contact).accountId
    }

    func apply(_ messages: [Chat.DeviceSyncWireMessage]) async throws {
        let applier = DeviceSyncIncomingUpdateApplier(
            remoteContactResolver: MockRemoteContactResolver(result: .success(nil)),
            contactRepositoryFactory: ChatContactRepositoryFactory(storageFacade: world.facade),
            chatRepositoryFactory: ChatRepositoryFactory(storageFacade: world.facade),
            messageRepositoryFactory: SenderOrderChatMessageRepositoryFactory(
                storageFacade: world.facade,
                orderAllocator: allocator
            ),
            removedChatRepositoryFactory: RemovedChatRepositoryFactory(storageFacade: world.facade),
            chatStateApplier: DeviceSyncChatStateApplier(
                databaseService: world.facade.databaseService,
                remoteContactResolver: MockRemoteContactResolver(result: .success(nil)),
                tldProvider: StubDotNsTldProvider(tld: "dot"),
                logger: MockLogger()
            ),
            coinageStateApplier: EmptyCoinageStateApplier(),
            flow: MockDevicePeerConnectionFlow(startResult: .success(())),
            contactsStorageService: ContactsLocalStorageService(storageFacade: world.facade, logger: MockLogger()),
            storageFacade: world.facade,
            peerLogger: MockLogger()
        )
        try await applier.apply(Chat.DeviceSyncUpdate(id: 1, entities: [.messages(messages)], timePoint: 0))
    }

    func leftChat(
        timestamp: Chat.Timestamp,
        from peer: AccountId,
        status: Chat.DeviceSyncLocalStatus = .incoming(.seen)
    ) -> Chat.DeviceSyncWireMessage {
        Chat.DeviceSyncWireMessage(
            remote: Chat.RemoteMessage(
                messageId: "left-\(timestamp)",
                timestamp: timestamp,
                versioned: .v1(.init(content: .leftChat))
            ),
            peerId: peer,
            status: status,
            order: timestamp
        )
    }

    func acceptance(timestamp: Chat.Timestamp, from peer: AccountId) throws -> Chat.DeviceSyncWireMessage {
        let device = try Chat.PeerDevice(
            statementAccountId: Data(repeating: 0x31, count: 32),
            encryptionPublicKey: Data(repeating: 0x32, count: 32)
        )
        return Chat.DeviceSyncWireMessage(
            remote: Chat.RemoteMessage(
                messageId: "accepted-\(timestamp)",
                timestamp: timestamp,
                versioned: .v1(.init(content: .multiChatAccepted(.init(requestId: "rejoin", device: device))))
            ),
            peerId: peer,
            status: .incoming(.seen),
            order: timestamp
        )
    }

    func isPeerLeft(_ peer: AccountId) async throws -> Bool {
        try #require(await ContactsLocalStorageService(storageFacade: world.facade, logger: MockLogger())
            .getContact(by: peer)
            .asyncExecute()).isPeerLeft
    }

    func peerLeftAt(_ peer: AccountId) async throws -> Date? {
        try await world.facade.databaseService.performRead { context in
            let contact: CDChatContact? = try context.first(for: .contact(for: peer))
            return contact?.peerLeftAt
        }
    }

    func contactModifiedAt(_ peer: AccountId) async throws -> Date? {
        try await world.facade.databaseService.performRead { context in
            let contact: CDChatContact? = try context.first(for: .contact(for: peer))
            return contact?.modifiedAt
        }
    }

    func setAcceptedAt(_ date: Date, of peer: AccountId) async throws {
        try await world.facade.databaseService.performWrite { context in
            let contact: CDChatContact? = try context.first(for: .contact(for: peer))
            contact?.acceptedAt = date
        }
    }
}
