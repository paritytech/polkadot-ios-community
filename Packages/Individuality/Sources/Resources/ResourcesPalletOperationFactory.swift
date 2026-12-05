import Foundation
import Foundation_iOS
import SubstrateSdk
import SubstrateStorageQuery
import Operation_iOS
import ChainStore

public protocol ResourcesPalletOperationMaking {
    func makeConsumerWrapperByAccountId(
        _ accountIdClosure: @escaping () throws -> [AccountId],
        blockHash: BlockHashData?
    ) -> CompoundOperationWrapper<[ResourcesPallet.ConsumerWithAccountId]>
}

public final class ResourcesPalletOperationFactory {
    let chainId: ChainId
    let chainRegistry: ChainResourceProtocol
    let storageRequestFactory: StorageRequestFactoryProtocol
    let operationQueue: OperationQueue

    public init(
        chainId: ChainId,
        chainRegistry: ChainResourceProtocol,
        operationQueue: OperationQueue
    ) {
        self.chainId = chainId
        self.chainRegistry = chainRegistry
        self.operationQueue = operationQueue

        storageRequestFactory = StorageRequestFactory(
            remoteFactory: StorageKeyFactory(),
            operationManager: OperationManager(operationQueue: operationQueue)
        )
    }
}

private extension ResourcesPalletOperationFactory {
    func createConsumerInfoWrapper(
        accountIdClosure: @escaping () throws -> [AccountId],
        connection: JSONRPCEngine,
        codingFactoryOperation: BaseOperation<RuntimeCoderFactoryProtocol>,
        blockHash: BlockHashData?
    ) -> CompoundOperationWrapper<[ResourcesPallet.ConsumerWithAccountId]> {
        let fetchWrapper: CompoundOperationWrapper<[StorageResponse<ResourcesPallet.ConsumerInfo>]>

        fetchWrapper = storageRequestFactory.queryItems(
            engine: connection,
            keyParams: {
                let accountIds = try accountIdClosure()
                return accountIds.map { BytesCodable(wrappedValue: $0) }
            },
            factory: { try codingFactoryOperation.extractNoCancellableResultData() },
            storagePath: ResourcesPallet.consumers,
            at: blockHash
        )

        let mappingOperation = ClosureOperation<[ResourcesPallet.ConsumerWithAccountId]> {
            let accountIds = try accountIdClosure()

            let responses = try fetchWrapper.targetOperation.extractNoCancellableResultData()

            return zip(accountIds, responses).compactMap { accountIdAndResponse in
                guard let consumer = accountIdAndResponse.1.value else {
                    return nil
                }

                return ResourcesPallet.ConsumerWithAccountId(
                    accountId: accountIdAndResponse.0,
                    info: consumer
                )
            }
        }

        mappingOperation.addDependency(fetchWrapper.targetOperation)

        return fetchWrapper.insertingTail(operation: mappingOperation)
    }
}

extension ResourcesPalletOperationFactory: ResourcesPalletOperationMaking {
    public func makeConsumerWrapperByAccountId(
        _ accountIdClosure: @escaping () throws -> [AccountId],
        blockHash: BlockHashData?
    ) -> CompoundOperationWrapper<[ResourcesPallet.ConsumerWithAccountId]> {
        do {
            let connection = try chainRegistry.getRpcConnectionOrError(for: chainId)
            let runtimeService = try chainRegistry.getRuntimeCodingServiceOrError(for: chainId)

            let codingFactoryOperation = runtimeService.fetchCoderFactoryOperation()

            let consumerWrapper = createConsumerInfoWrapper(
                accountIdClosure: accountIdClosure,
                connection: connection,
                codingFactoryOperation: codingFactoryOperation,
                blockHash: blockHash
            )

            consumerWrapper.addDependency(operations: [codingFactoryOperation])

            return consumerWrapper.insertingHead(operations: [codingFactoryOperation])
        } catch {
            return .createWithError(error)
        }
    }
}
