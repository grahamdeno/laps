import Foundation
@testable import RecapLaps

extension Meeting {
    /// An empty meeting with a name.
    init(title: String, startedAt: Date) {
        self = Meeting.new(startedAt: startedAt)
        self.title = title
    }
}
