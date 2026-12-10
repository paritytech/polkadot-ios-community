import Foundation
import SubstrateSdk
import Coinage
import ChainRegistry
import Products

protocol WalletFlowContextProtocol {
    var coinageService: CoinageServicing { get }
    var coinageBackupSyncService: CoinageBackupSyncServicing { get }
    var networkStatusService: NetworkStatusProviding { get }
    var flowState: SPAFlowState { get }
}

final class WalletFlowContext: WalletFlowContextProtocol {
    let coinageService: CoinageServicing
    let coinageBackupSyncService: CoinageBackupSyncServicing
    let networkStatusService: NetworkStatusProviding
    let flowState: SPAFlowState

    init(
        coinageService: CoinageServicing,
        coinageBackupSyncService: CoinageBackupSyncServicing,
        networkStatusService: NetworkStatusProviding,
        flowState: SPAFlowState
    ) {
        self.coinageService = coinageService
        self.coinageBackupSyncService = coinageBackupSyncService
        self.networkStatusService = networkStatusService
        self.flowState = flowState
    }
}
