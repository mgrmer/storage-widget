import Foundation

enum WidgetDestination: String {
    case panel = "show"
    case history

    static let scheme = "diskspace-widget"

    var url: URL { URL(string: "\(Self.scheme)://\(rawValue)")! }

    init?(url: URL) {
        guard url.scheme == Self.scheme, let host = url.host else { return nil }
        self.init(rawValue: host)
    }
}
