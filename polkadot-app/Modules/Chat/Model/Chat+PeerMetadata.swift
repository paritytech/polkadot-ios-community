import Foundation

extension Chat {
    enum PeerMetadataInput: Equatable {
        struct InputField: Equatable {
            let canPay: Bool
            let canAttachFile: Bool
        }

        case inputField(InputField)
        case incomingRequest
        case outgoingRequest
        case cancelledRequest
        case blockedUser
        case peerLeft
        case empty

        var isInputField: Bool {
            switch self {
            case .inputField:
                true
            default:
                false
            }
        }
    }

    struct PeerMetadata: Equatable {
        let name: String
        let icon: Icon
        let input: PeerMetadataInput
        let moreActions: [Chat.PeerAction]

        var canCall: Bool {
            moreActions.contains(.audioCall) || moreActions.contains(.videoCall)
        }
    }
}

struct ChatWithPeerMetadata {
    let chat: Chat.LocalModel
    let peerMetadata: Chat.PeerMetadata
}

extension Chat.PeerMetadata {
    static var unknown: Chat.PeerMetadata {
        Chat.PeerMetadata(
            name: "Unknown",
            icon: .image(nil),
            input: .empty,
            moreActions: []
        )
    }
}

extension Chat.PeerMetadata {
    enum Icon: Equatable {
        case image(Data?)
        case bot
    }
}
