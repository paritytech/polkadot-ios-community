import Foundation
import SubstrateSdk
import BigInt

extension HydraDx {
    struct SetCurrencyCall: Codable {
        @StringCodable var currency: HydraDx.AssetId

        func runtimeCall() -> RuntimeCall<Self> {
            .init(moduleName: HydraDx.multiTxPaymentModule, callName: "set_currency", args: self)
        }
    }
}
