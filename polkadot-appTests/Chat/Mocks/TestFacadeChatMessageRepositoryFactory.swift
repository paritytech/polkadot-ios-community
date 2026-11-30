import CoreData
import Foundation
import Operation_iOS

@testable import polkadot_app

/// Real message repositories on a test facade with an in-memory order allocator, so tests never
/// touch the shared order counter file.
final class TestFacadeChatMessageRepositoryFactory: ChatMessageRepositoryMaking {
    private let storageFacade: StorageFacadeProtocol
    private let orderAllocator: ChatMessageOrderAllocating

    init(
        storageFacade: StorageFacadeProtocol,
        orderAllocator: ChatMessageOrderAllocating = InMemoryChatMessageOrderAllocator()
    ) {
        self.storageFacade = storageFacade
        self.orderAllocator = orderAllocator
    }

    var databaseService: CoreDataServiceProtocol {
        storageFacade.databaseService
    }

    func createRepository(forFilter filter: NSPredicate?) -> AnyDataProviderRepository<Chat.LocalMessage> {
        createRepository(forFilter: filter, sortDescriptors: [])
    }

    func createRepository(
        forFilter filter: NSPredicate?,
        sortDescriptors: [NSSortDescriptor]
    ) -> AnyDataProviderRepository<Chat.LocalMessage> {
        AnyDataProviderRepository(
            storageFacade.createRepository(
                filter: filter,
                sortDescriptors: sortDescriptors,
                mapper: AnyCoreDataMapper(ChatMessageEntityMapper(orderAllocator: orderAllocator))
            )
        )
    }
}
