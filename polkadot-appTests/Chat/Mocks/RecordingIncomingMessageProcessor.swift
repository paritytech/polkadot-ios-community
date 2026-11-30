import Foundation
import os

@testable import polkadot_app

final class RecordingIncomingMessageProcessor: IncomingMessageProcessing {
    private let batches = OSAllocatedUnfairLock<[[Chat.RemoteMessage]]>(initialState: [])

    var processedBatches: [[Chat.RemoteMessage]] {
        batches.withLock { $0 }
    }

    func process(messages: [Chat.RemoteMessage], from _: Chat.Contact) {
        batches.withLock { $0.append(messages) }
    }
}
