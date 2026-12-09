import Foundation
import SubstrateSdk

extension HydraDx {
    static var accountFeeCurrencyPath: StorageCodingPath {
        StorageCodingPath(moduleName: multiTxPaymentModule, itemName: "AccountCurrencyMap")
    }
}
