import CoreData
import Foundation
import MessageExchangeKit
import Operation_iOS
import SubstrateSdk

protocol LeaveChatServicing {
    func leaveChat(_ chat: Chat.LocalModel) async throws
}

enum LeaveChatServiceError: Error {
    case personChatExpected
}

final class LeaveChatService {
    private let outboxService: ChatOutboxServicing
    private let chatRepository: AnyDataProviderRepository<Chat.LocalModel>
    private let contactRepository: AnyDataProviderRepository<Chat.Contact>
    private let removalCleanupService: ChatRemovalCleanupServicing
    private let callCoordinator: CallCoordinating?

    init(
        outboxService: ChatOutboxServicing,
        removalCleanupService: ChatRemovalCleanupServicing,
        callCoordinator: CallCoordinating?,
        storageFacade: StorageFacadeProtocol = UserDataStorageFacade.shared
    ) {
        self.outboxService = outboxService
        self.removalCleanupService = removalCleanupService
        self.callCoordinator = callCoordinator

        chatRepository = AnyDataProviderRepository(
            storageFacade.createRepository(
                filter: nil,
                sortDescriptors: [],
                mapper: AnyCoreDataMapper(ChatModelMapper())
            )
        )

        contactRepository = AnyDataProviderRepository(
            storageFacade.createRepository(
                filter: nil,
                sortDescriptors: [],
                mapper: AnyCoreDataMapper(ChatContactMapper())
            )
        )
    }
}

extension LeaveChatService: LeaveChatServicing {
    func leaveChat(_ chat: Chat.LocalModel) async throws {
        guard case let .person(contact) = chat.peer else {
            throw LeaveChatServiceError.personChatExpected
        }

        await callCoordinator?.endCall(withPeer: contact.accountId)

        if !contact.isPeerLeft {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                outboxService.sendPeerLeftMessage(to: contact) {
                    continuation.resume()
                }
            }
        }

        try await chatRepository.saveOperation({ [] }, { [chat.chatId.rawRepresentation] }).asyncExecute()
        try await contactRepository.saveOperation({ [] }, { [contact.identifier] }).asyncExecute()

        try await removalCleanupService.cleanUpAfterRemoval(of: contact.accountId)
    }
}
