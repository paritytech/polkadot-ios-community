import Foundation
import Operation_iOS
import CoreData

/// Read-only: the aggregate rows are written by `ChatMessageEntityMapper` from the stored reaction messages.
protocol ChatReactionRepositoryProtocol {
    func fetchReactions(for messageId: String) -> CompoundOperationWrapper<[Chat.MessageReaction]>

    func fetchReactions(for messageIds: [String]) -> CompoundOperationWrapper<[String: [Chat.MessageReaction]]>
}

final class ChatReactionRepository {
    private let repository: AnyDataProviderRepository<Chat.MessageReaction>
    private let operationQueue: OperationQueue

    init(
        repository: AnyDataProviderRepository<Chat.MessageReaction>,
        operationQueue: OperationQueue = OperationManagerFacade.sharedDefaultQueue
    ) {
        self.repository = repository
        self.operationQueue = operationQueue
    }
}

extension ChatReactionRepository: ChatReactionRepositoryProtocol {
    func fetchReactions(
        for messageId: String
    ) -> CompoundOperationWrapper<[Chat.MessageReaction]> {
        let fetchOperation = repository.fetchAllOperation(
            with: RepositoryFetchOptions()
        )

        let filterOperation = ClosureOperation<[Chat.MessageReaction]> {
            let allReactions = try fetchOperation.extractNoCancellableResultData()
            return allReactions.filter { $0.messageId == messageId }
        }

        filterOperation.addDependency(fetchOperation)

        return CompoundOperationWrapper(
            targetOperation: filterOperation,
            dependencies: [fetchOperation]
        )
    }

    func fetchReactions(
        for messageIds: [String]
    ) -> CompoundOperationWrapper<[String: [Chat.MessageReaction]]> {
        let fetchOperation = repository.fetchAllOperation(
            with: RepositoryFetchOptions()
        )

        let groupOperation = ClosureOperation<[String: [Chat.MessageReaction]]> {
            let allReactions = try fetchOperation.extractNoCancellableResultData()
            let messageIdSet = Set(messageIds)

            var grouped: [String: [Chat.MessageReaction]] = [:]
            for reaction in allReactions where messageIdSet.contains(reaction.messageId) {
                grouped[reaction.messageId, default: []].append(reaction)
            }

            return grouped
        }

        groupOperation.addDependency(fetchOperation)

        return CompoundOperationWrapper(
            targetOperation: groupOperation,
            dependencies: [fetchOperation]
        )
    }
}
