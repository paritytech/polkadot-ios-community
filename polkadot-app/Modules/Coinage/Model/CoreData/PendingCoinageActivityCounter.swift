import Coinage
import CoreData
import DurableTransactions
import Foundation
import Operation_iOS

/// Coinage work only this device can finish, so a device transfer warns before leaving it behind.
struct PendingCoinageActivity: Equatable, Sendable {
    /// Incoming transfers not settled yet. A claim this phone starts after the count mints into an
    /// installation the new phone's rescan may already have passed, so the ledger alone can't vouch for them.
    let receiving: Int
    /// Live rows of the durability ledger: sends, reclaims, claims, recycles, splits and unloads in flight
    /// or waiting to be built.
    let txOperations: Int
    /// Keep-alive operations products hold open (GetCash across a top-up or withdrawal): the product side of a
    /// payment has no ledger row until its first submission, and its records never travel.
    let workerOperations: Int

    var isEmpty: Bool { receiving == 0 && txOperations == 0 && workerOperations == 0 }
}

protocol PendingCoinageActivityCounting: Sendable {
    func countPendingActivity() async throws -> PendingCoinageActivity
}

final class PendingCoinageActivityCounter: PendingCoinageActivityCounting, @unchecked Sendable {
    private let databaseService: CoreDataServiceProtocol

    init(storageFacade: StorageFacadeProtocol) {
        databaseService = storageFacade.databaseService
    }

    func countPendingActivity() async throws -> PendingCoinageActivity {
        try await databaseService.performRead { context in
            try PendingCoinageActivity(
                receiving: context.count(for: Self.unsettledIncomingTransfers),
                txOperations: context.count(for: Self.liveCoinageTransactions),
                workerOperations: context.count(for: Self.openWorkerOperations)
            )
        }
    }
}

private extension PendingCoinageActivityCounter {
    static var unsettledIncomingTransfers: NSFetchRequest<CDChatMessage> {
        let request = NSFetchRequest<CDChatMessage>(entityName: String(describing: CDChatMessage.self))
        request.predicate = .incomingCoinageSendMessages()
        return request
    }

    static var liveCoinageTransactions: NSFetchRequest<CDDurableTx> {
        let request = NSFetchRequest<CDDurableTx>(entityName: String(describing: CDDurableTx.self))
        request.predicate = .liveTransactions(domain: .coinage)
        return request
    }

    static var openWorkerOperations: NSFetchRequest<CDProductOperation> {
        NSFetchRequest<CDProductOperation>(entityName: String(describing: CDProductOperation.self))
    }
}
