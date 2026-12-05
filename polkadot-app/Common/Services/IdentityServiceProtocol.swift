import Foundation
import SubstrateSdk
import Individuality
import Combine

enum IdentityServiceError: Error {
    case accountNotFound
}

/// Reads account usernames from **DotnsGateway.AccountNames**.
protocol IdentityServiceProtocol {
    /// Subscribes to the preferred username: the full one if registered, otherwise the lite one.
    func subscribe(to accountId: AccountId) -> AnyPublisher<Username?, Error>
    /// Queries the preferred username once: the full one if registered, otherwise the lite one.
    func username(for accountId: AccountId) -> AnyPublisher<Username?, Error>
    /// Queries once the lite username the account claimed on a device.
    func liteUsername(for accountId: AccountId) -> AnyPublisher<Username?, Error>
}

final class IdentityService: BaseSubscriptionService {}

extension IdentityService: IdentityServiceProtocol {
    func subscribe(
        to accountId: AccountId
    ) -> AnyPublisher<Username?, any Error> {
        let path = DotnsGatewayPallet.Storage.accountNames(accountId)
        let record: AnyPublisher<DotnsGatewayPallet.AccountNameRecord?, Error> = subscription(
            request: path.batchStorageRequest(mapping: nil)
        )

        return record
            .compactMap { $0 }
            .map { $0.preferredLabel.flatMap { Username(rawData: $0) } }
            .eraseToAnyPublisher()
    }

    func username(
        for accountId: AccountId
    ) -> AnyPublisher<Username?, any Error> {
        accountNames(for: accountId)
            .map { $0?.preferredLabel.flatMap { Username(rawData: $0) } }
            .eraseToAnyPublisher()
    }

    func liteUsername(
        for accountId: AccountId
    ) -> AnyPublisher<Username?, any Error> {
        accountNames(for: accountId)
            .map { $0?.lite.flatMap { Username(rawData: $0.label) } }
            .eraseToAnyPublisher()
    }
}

private extension IdentityService {
    func accountNames(
        for accountId: AccountId
    ) -> AnyPublisher<DotnsGatewayPallet.AccountNameRecord?, any Error> {
        let record: AnyPublisher<DotnsGatewayPallet.AccountNameRecord?, Error> = queryStorage(
            at: DotnsGatewayPallet.Storage.accountNames(accountId),
            params: [BytesCodable(wrappedValue: accountId)]
        )

        return record
            .tryCatch { error in
                guard case SubscriptionServiceError.noData = error else {
                    throw error
                }
                return Just<DotnsGatewayPallet.AccountNameRecord?>(nil).setFailureType(to: Error.self)
            }
            .eraseToAnyPublisher()
    }
}
