import Foundation
import BigInt
import SubstrateSdk

public enum HydraDx {
    public typealias AssetId = BigUInt
    public static let nativeAssetId = AssetId(0)
    public static let multiTxPaymentModule = "MultiTransactionPayment"
}

public extension HydraDx {
    struct LocalRemoteAssetId: Equatable, Hashable {
        public let localAssetId: ChainAssetId
        public let remoteAssetId: HydraDx.AssetId

        public init(localAssetId: ChainAssetId, remoteAssetId: HydraDx.AssetId) {
            self.localAssetId = localAssetId
            self.remoteAssetId = remoteAssetId
        }
    }
}
