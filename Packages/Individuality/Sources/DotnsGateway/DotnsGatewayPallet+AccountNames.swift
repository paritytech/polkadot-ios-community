import Foundation
import SubstrateSdk
import SubstrateSdkExt
import SubstrateStorageSubscription

public extension DotnsGatewayPallet {
    struct NameEntry: Decodable, Equatable {
        @BytesCodable public var label: Data
    }

    struct AccountNameRecord: Decodable, Equatable {
        public let lite: NameEntry?
        public let full: NameEntry?

        public var preferredLabel: Data? {
            full?.label ?? lite?.label
        }
    }

    static var accountNames: StorageCodingPath {
        StorageCodingPath(moduleName: name, itemName: "AccountNames")
    }

    enum Storage {
        case accountNames(AccountId)
    }
}

extension DotnsGatewayPallet.Storage: StoragePathConvertible {
    public var moduleName: String {
        DotnsGatewayPallet.name
    }

    public var name: String {
        switch self {
        case .accountNames:
            "AccountNames"
        }
    }
}

extension DotnsGatewayPallet.Storage: SubscriptionRequestConvertible {
    public var request: any SubscriptionRequestProtocol {
        switch self {
        case let .accountNames(accountId):
            MapSubscriptionRequest(
                storagePath: self(),
                localKey: "",
                keyParamClosure: { BytesCodable(wrappedValue: accountId) }
            )
        }
    }
}
