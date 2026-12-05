import Foundation
import MessageExchangeKit
import SubstrateSdk
import Operation_iOS
import SubstrateStorageQuery
import Individuality
import ChainRegistry

protocol RemoteContactOperationMaking: RemoteContactResolving {
    func search(by query: String) -> CompoundOperationWrapper<[Chat.RemoteContact]>
}

enum RemoteContactOperationFactoryError: Error {
    case invalidQuery(String)
}

final class RemoteContactOperationFactory {
    private let resourcesOperationMaker: ResourcesPalletOperationMaking
    private let usernameOperationFactory: UsernameOperationFactoryProtocol
    private let identityQueryFactory: IdentityPalletQueryFactoryProtocol
    private let chainRegistry: ChainRegistryProtocol
    private let namesChainId: ChainModel.Id
    private let operationQueue: OperationQueue

    init(
        chainRegistry: ChainRegistryProtocol = ChainRegistryFacade.sharedRegistry,
        connectionChainId: ChainModel.Id = AppConfig.Chains.chatChain,
        namesChainId: ChainModel.Id = AppConfig.Chains.assethubChain,
        operationQueue: OperationQueue = OperationManagerFacade.sharedDefaultQueue
    ) {
        self.chainRegistry = chainRegistry
        self.namesChainId = namesChainId
        self.operationQueue = operationQueue

        usernameOperationFactory = UsernameOperationFactory(tokenProvider: JWTTokenManager.shared)
        identityQueryFactory = IdentityPalletQueryFactory(operationQueue: operationQueue)

        resourcesOperationMaker = ResourcesPalletOperationFactory(
            chainId: connectionChainId,
            chainRegistry: chainRegistry,
            operationQueue: operationQueue
        )
    }
}

extension RemoteContactOperationFactory: RemoteContactOperationMaking {
    func search(by query: String) -> CompoundOperationWrapper<[Chat.RemoteContact]> {
        let searchWrapper = usernameOperationFactory.searchUsernameWrapper(
            for: UsernameRequestModel(prefix: query)
        )

        let searchMapOperation = ClosureOperation<[AccountId]> {
            let models = try searchWrapper.targetOperation.extractNoCancellableResultData()
            return try models
                .filter { $0.status != .failed }
                .map { model in
                    try model.accountId.toAccountId()
                }
                .distinct()
        }

        searchMapOperation.addDependency(searchWrapper.targetOperation)

        let consumerWrapper = resourcesOperationMaker.makeConsumerWrapperByAccountId(
            { try searchMapOperation.extractNoCancellableResultData() },
            blockHash: nil
        )

        consumerWrapper.addDependency(operations: [searchMapOperation])

        let namesWrapper = makeNamesWrapper { try searchMapOperation.extractNoCancellableResultData() }
        namesWrapper.addDependency(operations: [searchMapOperation])

        let mapOperation = ClosureOperation {
            let consumers = try consumerWrapper.targetOperation.extractNoCancellableResultData()
            let names = (try? namesWrapper.targetOperation.extractNoCancellableResultData()) ?? [:]

            // we could have broken records during mapping here
            return consumers.compactMap { consumer in
                try? Chat.RemoteContact(consumer: consumer, username: names[consumer.accountId])
            }
        }

        mapOperation.addDependency(consumerWrapper.targetOperation)
        mapOperation.addDependency(namesWrapper.targetOperation)

        return consumerWrapper
            .insertingHead(operations: namesWrapper.allOperations)
            .insertingHead(operations: [searchMapOperation])
            .insertingHead(operations: searchWrapper.allOperations)
            .insertingTail(operation: mapOperation)
    }

    private func fetch(by accountId: AccountId) -> CompoundOperationWrapper<Chat.RemoteContact?> {
        let wrapper = resourcesOperationMaker.makeConsumerWrapperByAccountId({ [accountId] }, blockHash: nil)
        let namesWrapper = makeNamesWrapper { [accountId] }

        let mappingOperation = ClosureOperation<Chat.RemoteContact?> {
            guard let consumer = try wrapper.targetOperation.extractNoCancellableResultData().first else {
                return nil
            }

            let names = (try? namesWrapper.targetOperation.extractNoCancellableResultData()) ?? [:]

            return try Chat.RemoteContact(consumer: consumer, username: names[accountId])
        }

        mappingOperation.addDependency(wrapper.targetOperation)
        mappingOperation.addDependency(namesWrapper.targetOperation)

        return wrapper
            .insertingHead(operations: namesWrapper.allOperations)
            .insertingTail(operation: mappingOperation)
    }

    func fetch(by accountId: AccountId) async throws -> Chat.RemoteContact? {
        let wrapper: CompoundOperationWrapper<Chat.RemoteContact?> = fetch(by: accountId)
        return try await wrapper.asyncExecute()
    }
}

private extension RemoteContactOperationFactory {
    /// A failed name lookup must not block the contact: the chat key comes from a separate chain.
    func makeNamesWrapper(
        _ accountIdsClosure: @escaping () throws -> [AccountId]
    ) -> CompoundOperationWrapper<AccountIdToUsername> {
        OperationCombiningService<AccountIdToUsername>.compoundNonOptionalWrapper(
            operationQueue: operationQueue
        ) { [chainRegistry, namesChainId, identityQueryFactory] in
            let accountIds = try accountIdsClosure()
            let connection = try chainRegistry.getConnectionOrError(for: namesChainId)
            let runtimeProvider = try chainRegistry.getRuntimeProviderOrError(for: namesChainId)

            return identityQueryFactory.queryUsernames(
                for: accountIds,
                connection: connection,
                runtimeProvider: runtimeProvider
            )
        }
    }
}
