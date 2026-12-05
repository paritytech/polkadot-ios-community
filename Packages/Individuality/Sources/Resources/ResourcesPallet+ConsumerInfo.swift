import Foundation
import SubstrateSdk

public extension ResourcesPallet {
    struct ConsumerInfo: Decodable, Equatable {
        @BytesCodable public var identifierKey: Data
        public let credibility: Credibility
    }

    struct ConsumerWithAccountId {
        public let accountId: AccountId
        public let info: ConsumerInfo
    }
}
