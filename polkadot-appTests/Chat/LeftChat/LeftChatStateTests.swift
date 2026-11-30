import Foundation
import MessageExchangeKit
import Operation_iOS
import Testing
@testable import polkadot_app

struct LeftChatStateTests {
    struct PeerLeftScenario: Sendable {
        let addedAt: Date?
        let acceptedAt: Date?
        let peerLeftAt: Date?
        let expectedIsPeerLeft: Bool
    }

    struct PeerMetadataScenario: Sendable {
        let isBlocked: Bool
        let peerLeftAt: Date?
        let chatRequest: Chat.Request?
        let expectedInput: Chat.PeerMetadataInput
        let expectedMoreActions: [Chat.PeerAction]
    }

    struct NonLeftMessageScenario: Sendable {
        let status: Chat.LocalMessage.Status
        let content: Chat.LocalMessage.Content
    }

    struct StaleLeftChatScenario: Sendable {
        let addedAt: Date?
        let acceptedAt: Date?
        let content: Chat.RemoteMessageContentV1.MessageContent
        let timestamp: UInt64
        let expectedIsStale: Bool
    }

    private let fixture = SeenReceiptStorageFixture()
    private let acceptorDevice = Chat.PeerDevice(
        statementAccountId: Data(repeating: 0x0C, count: 32),
        encryptionPublicKey: Data(repeating: 0x0D, count: 32)
    )

    @Test(arguments: [
        PeerLeftScenario(
            addedAt: nil,
            acceptedAt: nil,
            peerLeftAt: nil,
            expectedIsPeerLeft: false
        ),
        PeerLeftScenario(
            addedAt: nil,
            acceptedAt: Date(timeIntervalSince1970: 100),
            peerLeftAt: Date(timeIntervalSince1970: 200),
            expectedIsPeerLeft: true
        ),
        PeerLeftScenario(
            addedAt: nil,
            acceptedAt: Date(timeIntervalSince1970: 300),
            peerLeftAt: Date(timeIntervalSince1970: 200),
            expectedIsPeerLeft: false
        ),
        PeerLeftScenario(
            addedAt: Date(timeIntervalSince1970: 100),
            acceptedAt: nil,
            peerLeftAt: Date(timeIntervalSince1970: 200),
            expectedIsPeerLeft: true
        ),
        PeerLeftScenario(
            addedAt: nil,
            acceptedAt: nil,
            peerLeftAt: Date(timeIntervalSince1970: 200),
            expectedIsPeerLeft: true
        )
    ])
    func isPeerLeftComparesPeerLeftAtWithAcceptance(_ scenario: PeerLeftScenario) {
        let contact = makeContact(
            addedAt: scenario.addedAt,
            acceptedAt: scenario.acceptedAt,
            peerLeftAt: scenario.peerLeftAt
        )

        #expect(contact.isPeerLeft == scenario.expectedIsPeerLeft)
    }

    @Test(arguments: [
        StaleLeftChatScenario(
            addedAt: nil,
            acceptedAt: Date(timeIntervalSince1970: 300),
            content: .leftChat,
            timestamp: 200_000,
            expectedIsStale: true
        ),
        StaleLeftChatScenario(
            addedAt: Date(timeIntervalSince1970: 300),
            acceptedAt: nil,
            content: .leftChat,
            timestamp: 200_000,
            expectedIsStale: true
        ),
        StaleLeftChatScenario(
            addedAt: nil,
            acceptedAt: Date(timeIntervalSince1970: 100),
            content: .leftChat,
            timestamp: 200_000,
            expectedIsStale: false
        ),
        StaleLeftChatScenario(
            addedAt: nil,
            acceptedAt: Date(timeIntervalSince1970: 300),
            content: .text("text"),
            timestamp: 200_000,
            expectedIsStale: false
        ),
        StaleLeftChatScenario(
            addedAt: nil,
            acceptedAt: nil,
            content: .leftChat,
            timestamp: 200_000,
            expectedIsStale: false
        ),
        StaleLeftChatScenario(
            addedAt: nil,
            acceptedAt: Date(timeIntervalSince1970: 200),
            content: .leftChat,
            timestamp: 200_000,
            expectedIsStale: true
        )
    ])
    func isStaleLeftChatComparesMessageWithSessionStart(_ scenario: StaleLeftChatScenario) {
        let contact = makeContact(addedAt: scenario.addedAt, acceptedAt: scenario.acceptedAt)
        let message = Chat.RemoteMessage(
            messageId: "message",
            timestamp: scenario.timestamp,
            versioned: .v1(.init(content: scenario.content))
        )

        #expect(contact.isStale(leftChat: message) == scenario.expectedIsStale)
    }

    @Test(arguments: [
        PeerMetadataScenario(
            isBlocked: true,
            peerLeftAt: Date(timeIntervalSince1970: 200),
            chatRequest: nil,
            expectedInput: .blockedUser,
            expectedMoreActions: []
        ),
        PeerMetadataScenario(
            isBlocked: false,
            peerLeftAt: Date(timeIntervalSince1970: 200),
            chatRequest: Chat.Request(
                requestId: "r1",
                contactAccountId: Data(repeating: 0x01, count: 32),
                timestamp: 1,
                status: .incoming(.new),
                message: nil
            ),
            expectedInput: .incomingRequest,
            expectedMoreActions: []
        ),
        PeerMetadataScenario(
            isBlocked: false,
            peerLeftAt: Date(timeIntervalSince1970: 200),
            chatRequest: nil,
            expectedInput: .peerLeft,
            expectedMoreActions: [.blockUser, .leaveChat]
        ),
        PeerMetadataScenario(
            isBlocked: false,
            peerLeftAt: nil,
            chatRequest: nil,
            expectedInput: .inputField(.init(canPay: true, canAttachFile: true)),
            expectedMoreActions: [.audioCall, .videoCall, .blockUser, .leaveChat]
        )
    ])
    func peerMetadataPrecedenceBlockedThenRequestThenLeft(_ scenario: PeerMetadataScenario) {
        let metadata = makeContact(
            isBlocked: scenario.isBlocked,
            peerLeftAt: scenario.peerLeftAt,
            chatRequest: scenario.chatRequest
        ).toPeerMetadata()

        #expect(metadata.input == scenario.expectedInput)
        #expect(metadata.moreActions == scenario.expectedMoreActions)
    }

    @Test func incomingLeftChatMarksPeerLeft() async throws {
        try await seedChat()
        try await insertIncomingLeftChat()

        let contact = try await fetchStoredContact()

        #expect(contact.isPeerLeft)
    }

    @Test(arguments: [
        NonLeftMessageScenario(status: .incoming(.new), content: .text("text")),
        NonLeftMessageScenario(status: .outgoing(.new), content: .leftChat)
    ])
    func messageOtherThanIncomingLeftChatDoesNotMarkPeerLeft(_ scenario: NonLeftMessageScenario) async throws {
        try await seedChat()
        try await fixture.insertMessage(
            fixture.makeMessage(id: "message", status: scenario.status, timestamp: 2, content: scenario.content),
            order: 2
        )

        let contact = try await fetchStoredContact()

        #expect(contact.peerLeftAt == nil)
    }

    @Test func rejoinAcceptClearsPeerLeft() async throws {
        try await seedChat()
        try await insertIncomingLeftChat()

        let remote = makeRemoteRequest()
        let device = acceptorDevice
        try await fixture.facade.databaseService.performWrite { [remote, device] context in
            let request = try context.insertNew(CDChatRequest.self)
            try AcceptIncomingChatRequestMapper().populate(
                entity: request,
                from: .new(remote, acceptorDevice: device),
                using: context
            )
        }

        let contact = try await fetchStoredContact()
        #expect(!contact.isPeerLeft)
    }
}

private extension LeftChatStateTests {
    var contactRepository: AnyDataProviderRepository<Chat.Contact> {
        fixture.facade.makeRepo(mapper: ChatContactMapper())
    }

    func makeContact(
        isBlocked: Bool = false,
        addedAt: Date? = nil,
        acceptedAt: Date? = nil,
        peerLeftAt: Date? = nil,
        chatRequest: Chat.Request? = nil
    ) -> Chat.Contact {
        Chat.Contact(
            accountId: fixture.peerAccountId,
            username: "Alice",
            publicKey: Data(repeating: 0x02, count: 32),
            pin: nil,
            pushId: nil,
            pushToken: nil,
            voipPushToken: nil,
            peerPlatform: nil,
            lastOwnToken: nil,
            voipLastOwnToken: nil,
            chatRequest: chatRequest,
            ownKeyId: .init(signKeyId: "sign-key", encryptionKeyId: "encryption-key"),
            imageData: nil,
            isBlocked: isBlocked,
            devices: [],
            pendingDevicesFanOut: false,
            addedAt: addedAt,
            acceptedAt: acceptedAt,
            peerLeftAt: peerLeftAt
        )
    }

    func seedChat() async throws {
        var peer = fixture.makePeer()
        peer.acceptedAt = .distantPast

        try await contactRepository
            .saveOperation({ [peer] }, { [] })
            .asyncExecute()

        try await fixture.facade.makeRepo(mapper: ChatModelMapper())
            .saveOperation({ [.newChatWithContact(peer)] }, { [] })
            .asyncExecute()
    }

    func insertIncomingLeftChat() async throws {
        try await fixture.insertMessage(
            fixture.makeMessage(id: "left", status: .incoming(.new), timestamp: 2, content: .leftChat),
            order: 2
        )
    }

    func fetchStoredContact() async throws -> Chat.Contact {
        let peerId = fixture.peerAccountId
        let contact = try await contactRepository
            .fetchOperation(by: { peerId.toHex() }, options: .init())
            .asyncExecute()

        return try #require(contact)
    }

    func makeRemoteRequest() -> ChatRequest.ValidatedRemoteModel {
        ChatRequest.ValidatedRemoteModel(
            message: Chat.RequestMessage(
                messageId: "rejoin",
                timestamp: 2,
                content: .v1(Chat.RequestContentV1(pushToken: nil, welcomeMessage: nil))
            ),
            peerAccountId: fixture.peerAccountId,
            peerStatementAccountId: fixture.peerAccountId
        )
    }
}
