import Foundation
import SubstrateSdk
import SubstrateSdkExt
import Individuality

extension Chat.RemoteContact {
    init(consumer: ResourcesPallet.ConsumerWithAccountId, username: Username?) throws {
        let chatPublicKey = try Chat.OnChainEncryptionIdentifier
            .fromScaleEncoded(consumer.info.identifierKey)
            .localPublicKey

        self.init(
            accountId: consumer.accountId,
            username: username?.value ?? "",
            chatPublicKey: chatPublicKey,
            imageData: nil
        )
    }
}
