import Foundation
import SubstrateSdk
import BigInt
import XcmDefinition

public enum AssetConversionPallet {
    public typealias AssetId = Xcm.Version4<XcmUni.AssetId>

    public enum PoolAsset {
        case native
        case assets(pallet: UInt8, index: BigUInt)
        case foreign(AssetId)
        case undefined(AssetId)
    }
}

public extension AssetConversionPallet.AssetId {
    var location: XcmUni.RelativeLocation {
        wrapped.location
    }

    init(parents: UInt8, interior: XcmUni.Junctions) {
        self.init(
            wrapped: XcmUni.AssetId(
                location: XcmUni.RelativeLocation(
                    parents: parents,
                    interior: interior
                )
            )
        )
    }
}

public protocol AssetConversionAssetIdProtocol {
    var parents: UInt8 { get }
    var items: [XcmUni.Junction] { get }
}

extension AssetConversionPallet.AssetId: AssetConversionAssetIdProtocol {
    public var parents: UInt8 { location.parents }
    public var items: [XcmUni.Junction] { location.interior.items }
}

extension XcmUni.RelativeLocation: AssetConversionAssetIdProtocol {
    public var items: [XcmUni.Junction] { interior.items }
}
