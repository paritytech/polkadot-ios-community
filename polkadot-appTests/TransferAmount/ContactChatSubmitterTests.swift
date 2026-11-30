import Coinage
import DurableTransactions
import Foundation
import MessageExchangeKit
import Operation_iOS
import SubstrateSdk
import Testing
@testable import polkadot_app

struct ContactChatSubmitterTests {
    private let peerAccountId = Data(repeating: 0x0A, count: 32)
    private let memo = TransferMemo(entries: [Data(repeating: 0x0B, count: 64)], totalValue: 10)

    @Test func leftChatContactRefusesTransferWithoutSaving() async {
        let store = SpyMessageStore()
        let submitter = makeSubmitter(contact: makeContact(peerLeftAt: Date(timeIntervalSince1970: 200)), store: store)
        var onSavedRuns = 0

        await #expect(throws: TransferSubmitterError.peerLeftChat) {
            try await submitter.sendTransfer(
                memo,
                to: peerAccountId,
                messageId: "message-1",
                onSaved: { _ in onSavedRuns += 1 }
            )
        }

        #expect(store.saveCount == 0)
        #expect(onSavedRuns == 0)
    }

    @Test func contactThatHasNotLeftSavesMessageOnce() async throws {
        let store = SpyMessageStore()
        let submitter = makeSubmitter(contact: makeContact(peerLeftAt: nil), store: store)

        try await submitter.sendTransfer(
            memo,
            to: peerAccountId,
            messageId: "message-1",
            onSaved: { _ in }
        )

        #expect(store.saveCount == 1)
    }
}

private extension ContactChatSubmitterTests {
    func makeSubmitter(contact: Chat.Contact, store: SpyMessageStore) -> ContactChatSubmitter {
        ContactChatSubmitter(
            chatContactsProvider: StubContactsStorage(contact: contact),
            createMessageFactory: StubMessageFactory(),
            messageStore: store
        )
    }

    func makeContact(peerLeftAt: Date?) -> Chat.Contact {
        Chat.Contact(
            accountId: peerAccountId,
            username: "Alice",
            publicKey: Data(repeating: 0x02, count: 32),
            pin: nil,
            pushId: nil,
            pushToken: nil,
            voipPushToken: nil,
            peerPlatform: nil,
            lastOwnToken: nil,
            voipLastOwnToken: nil,
            chatRequest: nil,
            ownKeyId: .init(signKeyId: "sign-key", encryptionKeyId: "encryption-key"),
            imageData: nil,
            isBlocked: false,
            devices: [],
            pendingDevicesFanOut: false,
            addedAt: nil,
            acceptedAt: Date(timeIntervalSince1970: 100),
            peerLeftAt: peerLeftAt
        )
    }
}

private final class SpyMessageStore: ChatMessageTransactionalStoring, @unchecked Sendable {
    private(set) var saveCount = 0

    func save(
        _: Chat.LocalMessage,
        onSaved _: @escaping (any DurableTxRegistrationScope) throws -> Void
    ) async throws {
        saveCount += 1
    }
}

private struct StubContactsStorage: ContactsLocalStorageServicing {
    let contact: Chat.Contact?

    func getContact(by _: AccountId) -> BaseOperation<Chat.Contact?> {
        ClosureOperation<Chat.Contact?> { contact }
    }

    func getContact(byPushId _: String) -> CompoundOperationWrapper<Chat.Contact?> {
        fatalError("Not used by ContactChatSubmitter")
    }

    func getEstablishedContacts() -> BaseOperation<[Chat.Contact]> {
        fatalError("Not used by ContactChatSubmitter")
    }

    func updateOugoingSettings(_: [Chat.ContactOutgoingSettings]) -> BaseOperation<Void> {
        fatalError("Not used by ContactChatSubmitter")
    }

    func updateVoIPOugoingSettings(_: [Chat.VoIPContactOutgoingSettings]) -> BaseOperation<Void> {
        fatalError("Not used by ContactChatSubmitter")
    }

    func updateIncomingSettings(_: [Chat.ContactIncomingSettings]) -> BaseOperation<Void> {
        fatalError("Not used by ContactChatSubmitter")
    }

    func updateVoIPIncomingSettings(_: [Chat.VoIPContactIncomingSettings]) -> BaseOperation<Void> {
        fatalError("Not used by ContactChatSubmitter")
    }

    func updateDeviceSettings(_: [Chat.ContactDeviceSettings]) -> BaseOperation<Void> {
        fatalError("Not used by ContactChatSubmitter")
    }
}

private struct StubMessageFactory: LocalMessageCreatingOperationMaking {
    func createTransfer(
        to _: Chat.Id,
        memo _: TransferMemo,
        messageId _: Chat.MessageId
    ) -> BaseOperation<Void> {
        fatalError("Not used by ContactChatSubmitter")
    }

    func transferMessage(
        to chatId: Chat.Id,
        memo _: TransferMemo,
        messageId: Chat.MessageId
    ) -> Chat.LocalMessage {
        Chat.LocalMessage.newMessage(to: chatId, content: .text("memo"), messageId: messageId)
    }

    func createReplyMessageOperation(
        to _: Chat.Id,
        text _: String,
        replyToMessageId _: String
    ) -> BaseOperation<Void> {
        fatalError("Not used by ContactChatSubmitter")
    }

    func send(content _: Chat.LocalMessage.Content, to _: Chat.Id) async throws {
        fatalError("Not used by ContactChatSubmitter")
    }
}
