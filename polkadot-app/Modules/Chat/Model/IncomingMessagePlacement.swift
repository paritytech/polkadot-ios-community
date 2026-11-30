import Foundation

/// Where incoming rows land in the feed: direct delivery gets a fresh order, messages expanded
/// from a compacted container take the container's place.
enum IncomingMessagePlacement {
    case latest
    case inPlaceOf(compacted: Chat.LocalMessage)
}
