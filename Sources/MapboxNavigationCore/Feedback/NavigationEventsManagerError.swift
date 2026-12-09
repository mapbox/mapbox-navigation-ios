import Foundation

/// An error that occures during event sending.
@_spi(Internal)
public enum NavigationEventsManagerError: LocalizedError {
    case failedToSend(reason: String)
    case invalidData
}
