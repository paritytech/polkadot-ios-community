import Foundation
import SubstrateSdk

@testable import polkadot_app

final class SpyCallCoordinator: CallCoordinating {
    private var incomingCalls: AsyncStream<Chat.RemoteMessage>.Iterator
    private let continuation: AsyncStream<Chat.RemoteMessage>.Continuation
    private(set) var endedPeers: [AccountId] = []

    init() {
        let (stream, continuation) = AsyncStream<Chat.RemoteMessage>.makeStream()
        incomingCalls = stream.makeAsyncIterator()
        self.continuation = continuation
    }

    func nextIncomingCall() async -> Chat.RemoteMessage? {
        await incomingCalls.next()
    }

    func handleIncomingCall(in message: Chat.RemoteMessage, from _: CallPeer) async {
        continuation.yield(message)
    }

    func handleDeliveredCall(in _: Chat.RemoteMessage, to _: CallPeer) async {}

    func handleSentCall(in _: Chat.RemoteMessage, to _: CallPeer) async {}

    func initiateCall(with _: CallPeer, callType _: ChatCallType) {}

    func endCall(withPeer accountId: AccountId) async {
        endedPeers.append(accountId)
    }
}
