import Coinage
import DurableTransactions
import Foundation
import Testing
@testable import polkadot_app

/// The device-transfer warning reads one count over three tables: incoming transfers not settled yet, live rows
/// of the coinage ledger and worker operations products hold open. Settled rows, rows of another domain and
/// ended operations must not hold it back.
@Suite("Pending coinage activity counter")
struct PendingCoinageActivityCounterTests {
    @Test("counts unsettled transfers, live ledger rows and open worker operations; settled ones are left out")
    func countsPendingActivity() async throws {
        let world = TransferStateTestWorld()
        try await world.setup()
        let counter = PendingCoinageActivityCounter(storageFacade: world.facade)

        try await seedTransfers(in: world)
        try await seedLedgerRows(in: CoinageCoreDataLedger(storageFacade: world.facade))
        try await seedWorkerOperations(on: world.facade)

        let activity = try await counter.countPendingActivity()

        #expect(activity == PendingCoinageActivity(receiving: 3, txOperations: 3, workerOperations: 2))
    }

    @Test("an empty store has nothing pending")
    func emptyStoreIsEmpty() async throws {
        let world = TransferStateTestWorld()
        try await world.setup()

        let activity = try await PendingCoinageActivityCounter(storageFacade: world.facade).countPendingActivity()

        #expect(activity.isEmpty)
    }
}

private extension PendingCoinageActivityCounterTests {
    /// Counted: detecting, claiming, claimed. Left out: claimed final, failed, and outgoing sends, whose
    /// ledger rows are registered with the message and counted as txOperations.
    func seedTransfers(in world: TransferStateTestWorld) async throws {
        _ = try await world.saveTransfer(.outgoing)
        _ = try await world.saveTransfer(.incoming)
        let claiming = try await world.saveTransfer(.incoming)
        let claimedIn = try await world.saveTransfer(.incoming)
        let claimedInFinal = try await world.saveTransfer(.incoming)
        let failedIn = try await world.saveTransfer(.incoming)

        try await world.store.updateIncoming(messageId: claiming.messageId, state: .init(status: .claiming))
        try await world.store.updateIncoming(messageId: claimedIn.messageId, state: .init(status: .claimed))
        try await world.store.updateIncoming(
            messageId: claimedInFinal.messageId,
            state: .init(status: .claimedFinalized)
        )
        try await world.store.updateIncoming(messageId: failedIn.messageId, state: .init(status: .failed))
    }

    /// Live: pending, pendingSuccess, pendingSubmission. Left out: finalizedSuccess, failure, and a live row
    /// of the installation domain.
    func seedLedgerRows(in ledger: CoinageCoreDataLedger) async throws {
        let coinageIds = try await ledger.durable.register(
            (1 ... 4).map { registration(domain: .coinage, seed: UInt8($0)) }
        ) { _, _ in }
        try await ledger.updateStatus(coinageIds[1], to: .pendingSuccess)
        try await ledger.updateStatus(coinageIds[2], to: .finalizedSuccess)
        try await ledger.updateStatus(coinageIds[3], to: .failure)

        _ = try await ledger.durable.schedule(
            [DurableTxSchedule(
                domainId: .coinage,
                groupId: nil,
                policy: SubmissionPolicy(id: SubmissionPolicyId("test-policy"), params: Data([1]))
            )],
            in: nil
        ) { _, _ in }

        _ = try await ledger.durable.register([registration(domain: .coinageInstallation, seed: 9)]) { _, _ in }
    }

    /// Two operations stay open; a third was ended, which deletes its record.
    func seedWorkerOperations(on facade: StorageFacadeProtocol) async throws {
        let store = CoreDataProductOperationStore(storageFacade: facade)
        for id: UInt32 in [1, 2, 3] {
            try await store.save(ProductOperationRecord(productId: "getcash", id: id, label: nil, startedAt: Date()))
        }
        try await store.delete(productId: "getcash", id: 3)
    }

    func registration(domain: TxDomainId, seed: UInt8) -> DurableTxRegistration {
        DurableTxRegistration(
            domainId: domain,
            groupId: nil,
            txHash: Data(repeating: seed, count: 32),
            checkpoint: BlockRef(number: 100, hash: Data([100])),
            mortalityBlocks: 64
        )
    }
}
