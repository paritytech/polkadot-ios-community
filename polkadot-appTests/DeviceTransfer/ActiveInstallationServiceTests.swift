@testable import polkadot_app
import AsyncExtensions
import Foundation
import FoundationExt
import Individuality
import StatementStore
import StructuredConcurrencyTestSupport
import SubstrateSdk
import SubstrateSdkExt
import Testing

@Suite(.timeLimit(.minutes(1)))
struct ActiveInstallationServiceTests {
    private let store = MockStatementStore()
    private let channelStore: ChannelStatementStore
    private let schedule: DeviceTransferKeySchedule
    private let ownId = Data(repeating: 0x01, count: 32)
    private let otherId = Data(repeating: 0x02, count: 32)

    init() throws {
        schedule = try DeviceTransferKeySchedule(entropy: Data(repeating: 0x01, count: 16))
        channelStore = ChannelStatementStore(store: store)
    }

    @Test("With no record on the topic the installation is active at once; its record lands once the lite person is in")
    func firstInstallIsActiveBeforeItsRecordLands() async throws {
        let waiter = ScriptedPersonStatusWaiter()
        let service = makeService(installationId: ownId)

        await service.setup(configuration: configuration(lightPerson: waiter))

        #expect(await waitForStatus(of: service) { $0 == .active } == .active)
        #expect(try storedRecords().isEmpty)

        waiter.include()
        try await waitForRecords(1)
        #expect(try storedRecords().map(\.installationId) == [ownId])
    }

    @Test("A failed first-install publish is retried past any fixed budget until it lands")
    func failedFirstInstallIsRetried() async throws {
        let connection = FlakySubmitStatementStore(store: store, failingSubmits: 12)
        let clock = ManualClock()
        let service = makeService(installationId: ownId, clock: clock)

        await service.setup(configuration: ActiveInstallationConfiguration(
            connection: connection,
            signer: StubStatementSigner(accountId: Data(repeating: 0x0A, count: 32)),
            lightPerson: IncludedPersonStatusWaiter()
        ))

        #expect(await waitForStatus(of: service) { $0 == .active } == .active)
        for _ in 0 ..< 12 {
            await clock.resumeSleep(for: .seconds(1))
        }
        try await waitForRecords(1)
        #expect(connection.submitAttempts == 13)
        #expect(try storedRecords().map(\.installationId) == [ownId])
    }

    @Test("A publish that keeps failing leaves the installation active and keeps trying")
    func failingPublishKeepsActive() async throws {
        let connection = FlakySubmitStatementStore(store: store, failingSubmits: .max)
        let clock = ManualClock()
        let service = makeService(installationId: ownId, clock: clock)

        await service.setup(configuration: ActiveInstallationConfiguration(
            connection: connection,
            signer: StubStatementSigner(accountId: Data(repeating: 0x0A, count: 32)),
            lightPerson: IncludedPersonStatusWaiter()
        ))

        #expect(await waitForStatus(of: service) { $0 == .active } == .active)
        for _ in 0 ..< 10 {
            await clock.resumeSleep(for: .seconds(1))
        }
        await clock.waitForSleep(for: .seconds(1))
        #expect(await currentStatus(of: service) == .active)
        #expect(connection.submitAttempts == 11)
        #expect(try storedRecords().isEmpty)
    }

    @Test("Another phone's record arriving while the lite person is pending makes this one inactive and quiet")
    func otherRecordDuringPendingPersonStaysQuiet() async throws {
        let waiter = ScriptedPersonStatusWaiter()
        let connection = FlakySubmitStatementStore(store: store, failingSubmits: 0)
        let service = makeService(installationId: ownId)
        await service.setup(configuration: ActiveInstallationConfiguration(
            connection: connection,
            signer: StubStatementSigner(accountId: Data(repeating: 0x0A, count: 32)),
            lightPerson: waiter
        ))
        _ = await waitForStatus(of: service) { $0 == .active }

        let other = makeService(installationId: otherId)
        await other.setup(configuration: configuration())
        _ = await waitForStatus(of: other) { $0 == .active }
        let status = await waitForStatus(of: service) { $0 != .active }

        waiter.include()
        try await Task.sleep(for: .milliseconds(50))
        #expect(try status == .inactive(#require(storedRecords().first)))
        #expect(connection.submitAttempts == 0)
        #expect(try storedRecords().map(\.installationId) == [otherId])
    }

    @Test("Another installation's record makes this one inactive without publishing")
    func otherRecordMakesInactive() async throws {
        let other = makeService(installationId: otherId)
        await other.setup(configuration: configuration())
        _ = await waitForStatus(of: other) { $0 == .active }
        try await waitForRecords(1)

        let service = makeService(installationId: ownId)
        await service.setup(configuration: configuration())

        let status = await waitForStatus(of: service) { $0 != .unknown }
        #expect(try status == .inactive(#require(storedRecords().first)))
        #expect(try storedRecords().map(\.installationId) == [otherId])
    }

    @Test("An installation that finds its own record stays active and doesn't publish again")
    func ownRecordIsNotRepublished() async throws {
        let first = makeService(installationId: ownId)
        await first.setup(configuration: configuration())
        _ = await waitForStatus(of: first) { $0 == .active }
        try await waitForRecords(1)
        await first.throttle()

        let restarted = makeService(installationId: ownId)
        await restarted.setup(configuration: configuration())

        #expect(await waitForStatus(of: restarted) { $0 != .unknown } == .active)
        #expect(try storedRecords().count == 1)
    }

    @Test("A record that can't be read makes the installation unreadable without publishing")
    func undecryptableRecordIsUnreadable() async throws {
        try store.insertStatement(with: makeBuilder(payload: Data([1, 2, 3])))
        let service = makeService(installationId: ownId)

        await service.setup(configuration: configuration())

        #expect(await waitForStatus(of: service) { $0 != .unknown } == .unreadable)
        #expect(try store.getStatements(with: topicFilter()).count == 1)
    }

    @Test("An unreachable store leaves the status unknown and publishes nothing")
    func unreachableStoreStaysUnknown() async throws {
        let connection = UnreachableStatementStore()
        let service = makeService(installationId: ownId)

        await service.setup(configuration: ActiveInstallationConfiguration(
            connection: connection,
            signer: StubStatementSigner(accountId: Data(repeating: 0x0A, count: 32)),
            lightPerson: IncludedPersonStatusWaiter()
        ))
        await connection.waitForSubscription()
        await service.throttle()

        #expect(await currentStatus(of: service) == .unknown)
        #expect(connection.submittedCount == 0)
    }

    @Test("The status the service settles on is saved and read back after a relaunch")
    func settledStatusIsSaved() async throws {
        try await withSavedStatus { defaults in
            let dates = MockDateProvider()
            let ownStore = InstallationStatusStore(userDefaults: defaults, logger: MockLogger())
            let service = makeService(installationId: ownId, dates: dates, statusStore: ownStore)
            await service.setup(configuration: configuration())
            _ = await waitForStatus(of: service) { $0 == .active }
            try await waitForRecords(1)
            #expect(ownStore.status == .active)

            await dates.advance(by: 10)
            let other = makeService(installationId: otherId, dates: dates)
            await other.setup(configuration: configuration())
            _ = await waitForStatus(of: other) { $0 != .unknown }
            try await other.publishSelf()
            let status = await waitForStatus(of: service) { $0 != .active }

            let relaunched = InstallationStatusStore(userDefaults: defaults, logger: MockLogger())
            guard case let .inactive(record) = status else {
                Issue.record("Expected inactive, got \(String(describing: status))")
                return
            }
            #expect(relaunched.status == .inactive(record))
        }
    }

    @Test("An unreachable store keeps the status saved by an earlier launch")
    func unreachableStoreKeepsSavedStatus() async throws {
        try await withSavedStatus { defaults in
            let statusStore = InstallationStatusStore(userDefaults: defaults, logger: MockLogger())
            statusStore.save(.active)
            let connection = UnreachableStatementStore()
            let service = makeService(installationId: ownId, statusStore: statusStore)

            await service.setup(configuration: ActiveInstallationConfiguration(
                connection: connection,
                signer: StubStatementSigner(accountId: Data(repeating: 0x0A, count: 32)),
                lightPerson: IncludedPersonStatusWaiter()
            ))
            await connection.waitForSubscription()
            await service.throttle()

            #expect(statusStore.status == .active)
        }
    }

    @Test("An empty first page of a longer history doesn't count as a first install")
    func incompleteHistoryIsNotAFirstInstall() async throws {
        let other = makeService(installationId: otherId)
        await other.setup(configuration: configuration())
        _ = await waitForStatus(of: other) { $0 == .active }
        try await waitForRecords(1)
        let connection = try PagedStatementStore(pages: [
            StatementsPage(statements: [], isComplete: false),
            StatementsPage(statements: store.getStatements(with: topicFilter()), isComplete: true)
        ])
        let service = makeService(installationId: ownId)

        await service.setup(configuration: ActiveInstallationConfiguration(
            connection: connection,
            signer: StubStatementSigner(accountId: Data(repeating: 0x0A, count: 32)),
            lightPerson: IncludedPersonStatusWaiter()
        ))

        let status = await waitForStatus(of: service) { $0 != .unknown }
        #expect(try status == .inactive(#require(storedRecords().first)))
        #expect(connection.submittedCount == 0)
    }

    @Test("A phone whose clock is behind the current record still takes over by publishing past it")
    func clockBehindTheRecordStillTakesOver() async throws {
        let service = makeService(installationId: ownId, priority: 1_000)
        await service.setup(configuration: configuration())
        _ = await waitForStatus(of: service) { $0 == .active }
        try await waitForRecords(1)

        let other = makeService(installationId: otherId, priority: 500)
        await other.setup(configuration: configuration())
        _ = await waitForStatus(of: other) { $0 != .unknown }
        try await other.publishSelf()

        let status = await waitForStatus(of: service) { $0 != .active }
        guard case let .inactive(record) = status else {
            Issue.record("Expected inactive, got \(status)")
            return
        }
        #expect(record.installationId == otherId)
        #expect(try storedExpiries()[otherId] == 1_001)
    }

    @Test("A first install whose publish loses the race to another record stays quiet once it sees that record")
    func firstInstallRejectedByARaceStaysQuiet() async throws {
        channelStore.seed(channel: schedule.activeDeviceTopic, expiry: 1_000)
        let clock = ManualClock()
        let service = makeService(installationId: ownId, priority: 500, clock: clock)

        await service.setup(configuration: configuration())
        _ = await waitForStatus(of: service) { $0 == .active }
        await clock.waitForSleep(for: .seconds(1))
        try store.insertStatement(with: makeBuilder(payload: sealed(otherId), expiry: 1_000))
        let status = await waitForStatus(of: service) { $0 != .active }
        await clock.resumeSleep(for: .seconds(1))

        #expect(try status == .inactive(#require(storedRecords().first)))
        #expect(channelStore.rejectedCount == 1)
        #expect(try storedRecords().map(\.installationId) == [otherId])
    }

    @Test("Records with equal expiry in the history go to the greater installation id")
    func equalExpiryGoesToGreaterInstallationId() async throws {
        let connection = try PagedStatementStore(pages: [
            StatementsPage(
                statements: [
                    makeBuilder(payload: sealed(otherId), expiry: 7).build().encodedStatement,
                    makeBuilder(payload: sealed(ownId), expiry: 7).build().encodedStatement
                ],
                isComplete: true
            )
        ])
        let service = makeService(installationId: ownId)

        await service.setup(configuration: configuration(connection: connection))

        let status = await waitForStatus(of: service) { $0 != .unknown }
        guard case let .inactive(record) = status else {
            Issue.record("Expected inactive, got \(status)")
            return
        }
        #expect(record.installationId == otherId)
    }

    @Test("A publish rejected for a record it hasn't seen yet is retried with that record's expiry")
    func rejectedPublishRetriesWithTheNewExpiry() async throws {
        let service = makeService(installationId: ownId, priority: 1_000)
        await service.setup(configuration: configuration())
        _ = await waitForStatus(of: service) { $0 == .active }
        try await waitForRecords(1)
        channelStore.seed(channel: schedule.activeDeviceTopic, expiry: 2_000)
        let retryClock = ManualClock()

        let publishing = Task {
            try await service.publishSelf(retry: .init(attempts: 3, delay: .seconds(1), clock: retryClock))
        }
        await retryClock.waitForSleep(for: .seconds(1))
        try store.insertStatement(with: makeBuilder(payload: sealed(otherId), expiry: 2_000))
        _ = await waitForStatus(of: service) { $0 != .active }
        await retryClock.resumeSleep(for: .seconds(1))
        try await publishing.value

        #expect(await currentStatus(of: service) == .active)
        #expect(channelStore.rejectedCount == 1)
        #expect(try storedExpiries()[ownId] == 2_001)
    }

    @Test("Making this phone active by hand publishes past a record it cannot read")
    func manualActivationPublishesPastAnUnreadableRecord() async throws {
        try await channelStore.submitStatement(with: makeBuilder(payload: Data([1, 2, 3]), expiry: 3_000))
        let service = makeService(installationId: ownId, priority: 100)
        await service.setup(configuration: configuration())
        #expect(await waitForStatus(of: service) { $0 != .unknown } == .unreadable)

        try await service.publishSelf()

        #expect(await currentStatus(of: service) == .active)
        #expect(try storedExpiries()[ownId] == 3_001)
    }
}

private extension ActiveInstallationServiceTests {
    func makeService(
        installationId: Data,
        priority: UInt64 = 1_000,
        dates: MockDateProvider = MockDateProvider(),
        statusStore: InstallationStatusStoring = IgnoringInstallationStatusStore(),
        clock: ManualClock = ManualClock()
    ) -> ActiveInstallationService {
        ActiveInstallationService(
            keyScheduleFactory: DeviceTransferKeyScheduleFactory(
                entropyManager: FixedRootEntropyManager(entropy: Data(repeating: 0x01, count: 16))
            ),
            installationProvider: FixedInstallationProvider(installationId: installationId),
            publishSettings: ActiveInstallationPublishSettings(
                deviceInfo: DeviceSystemInfo(model: "iPhone 17 Pro", operatingSystem: "iOS 26.1"),
                priorityFactory: FixedStatementPriorityFactory(timestampPriority: priority),
                dateProvider: dates,
                firstInstallRetryDelay: .seconds(1),
                firstInstallMaxRetryDelay: .seconds(1),
                clock: clock
            ),
            statusStore: statusStore,
            logger: MockLogger()
        )
    }

    /// A store over a fresh defaults suite, removed again when `body` returns.
    func withSavedStatus(_ body: (UserDefaults) async throws -> Void) async throws {
        let suiteName = "ActiveInstallationServiceTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        try await body(defaults)
    }

    func configuration(
        connection: (any StatementStoreConnecting)? = nil,
        lightPerson: any PersonStatusWaiting = IncludedPersonStatusWaiter()
    ) -> ActiveInstallationConfiguration {
        ActiveInstallationConfiguration(
            connection: connection ?? channelStore,
            signer: StubStatementSigner(accountId: Data(repeating: 0x0A, count: 32)),
            lightPerson: lightPerson
        )
    }

    func waitForRecords(_ count: Int) async throws {
        while try storedRecords().count < count {
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    func topicFilter() -> TopicFilter {
        .matchAll([schedule.activeDeviceTopic])
    }

    func makeBuilder(payload: Data, expiry: UInt64 = 1) throws -> StatementSubmitParametersBuilder {
        try StatementSubmitParametersBuilder(
            signer: StubStatementSigner(accountId: Data(repeating: 0x0A, count: 32)),
            logger: nil
        )
        .addTopic1(schedule.activeDeviceTopic)
        .addChannel(schedule.activeDeviceTopic)
        .addExpiry(expiry)
        .addScaleEncodedPayload(payload.scaleEncoded())
    }

    func sealed(_ installationId: Data) throws -> Data {
        try ActiveInstallationRecordCipher(activeKey: schedule.activeKey).seal(ActiveInstallation(
            installationId: installationId,
            deviceModel: "iPhone",
            operatingSystem: "iOS",
            activatedAt: 0
        ))
    }

    func storedExpiries() throws -> [Data: UInt64] {
        let cipher = ActiveInstallationRecordCipher(activeKey: schedule.activeKey)
        var expiries: [Data: UInt64] = [:]

        for encoded in try store.getStatements(with: topicFilter()) {
            let statement = try Statement.fromScaleEncoded(encoded)
            let payload = try #require(statement.getScaleEncodedPayload())
            guard let record = try cipher.open(Data.fromScaleEncoded(payload)) else { continue }
            // The mock keeps replaced statements, so the newest expiry per installation is what the store would hold.
            expiries[record.installationId] = max(expiries[record.installationId] ?? 0, statement.getExpiry() ?? 0)
        }

        return expiries
    }

    func storedRecords() throws -> [ActiveInstallation] {
        let cipher = ActiveInstallationRecordCipher(activeKey: schedule.activeKey)

        return try store.getStatements(with: topicFilter()).compactMap { encoded in
            let statement = try Statement.fromScaleEncoded(encoded)
            let payload = try #require(statement.getScaleEncodedPayload())
            return try cipher.open(Data.fromScaleEncoded(payload))
        }
    }

    func waitForStatus(
        of service: ActiveInstallationService,
        matching predicate: @escaping (InstallationStatus) -> Bool
    ) async -> InstallationStatus? {
        do {
            for try await status in await service.statusStream where predicate(status) {
                return status
            }
        } catch {
            Issue.record("Status stream failed: \(error)")
        }
        return nil
    }

    func currentStatus(of service: ActiveInstallationService) async -> InstallationStatus? {
        await waitForStatus(of: service) { _ in true }
    }
}

private struct FixedInstallationProvider: CurrentInstallationProviding {
    let installationId: Data

    func currentInstallationId() async throws -> Data {
        installationId
    }
}

private final class UnreachableStatementStore: StatementStoreConnecting, @unchecked Sendable {
    private let subscriptions = DeviceSyncTestEventRecorder<Void>()
    private let lock = NSLock()
    private var submits = 0

    var submittedCount: Int {
        lock.withLock { submits }
    }

    func waitForSubscription() async {
        _ = await subscriptions.waitForCount(1)
    }

    func fetchStatements(with _: TopicFilter) async throws -> [Data] {
        throw URLError(.notConnectedToInternet)
    }

    func subscribeStatements(with _: TopicFilter) throws -> AnyAsyncSequence<StatementsPage> {
        subscriptions.record(())
        return AsyncThrowingStream<StatementsPage, Error> { $0.finish(throwing: URLError(.notConnectedToInternet)) }
            .eraseToAnyAsyncSequence()
    }

    func submitStatement(with _: StatementSubmitParametersBuilding) async throws {
        lock.withLock { submits += 1 }
    }
}

private final class PagedStatementStore: StatementStoreConnecting, @unchecked Sendable {
    private let pages: [StatementsPage]
    private let lock = NSLock()
    private var submits = 0

    init(pages: [StatementsPage]) {
        self.pages = pages
    }

    var submittedCount: Int {
        lock.withLock { submits }
    }

    func fetchStatements(with _: TopicFilter) async throws -> [Data] {
        []
    }

    func subscribeStatements(with _: TopicFilter) throws -> AnyAsyncSequence<StatementsPage> {
        AsyncStream<StatementsPage> { [pages] continuation in
            pages.forEach { continuation.yield($0) }
        }
        .eraseToAnyAsyncSequence()
    }

    func submitStatement(with _: StatementSubmitParametersBuilding) async throws {
        lock.withLock { submits += 1 }
    }
}

private final class FlakySubmitStatementStore: StatementStoreConnecting, @unchecked Sendable {
    private let store: MockStatementStore
    private let failingSubmits: Int
    private let lock = NSLock()
    private var attempts = 0

    init(store: MockStatementStore, failingSubmits: Int) {
        self.store = store
        self.failingSubmits = failingSubmits
    }

    var submitAttempts: Int {
        lock.withLock { attempts }
    }

    func fetchStatements(with filter: TopicFilter) async throws -> [Data] {
        try await store.fetchStatements(with: filter)
    }

    func subscribeStatements(with filter: TopicFilter) throws -> AnyAsyncSequence<StatementsPage> {
        store.subscribeStatements(with: filter)
    }

    func submitStatement(with builder: StatementSubmitParametersBuilding) async throws {
        let attempt = lock.withLock {
            attempts += 1
            return attempts
        }

        guard attempt > failingSubmits else {
            throw URLError(.timedOut)
        }

        try await store.submitStatement(with: builder)
    }
}

/// For tests that follow the live status only.
struct IgnoringInstallationStatusStore: InstallationStatusStoring {
    var status: SavedInstallationStatus? { nil }

    func save(_: InstallationStatus) {}
}
