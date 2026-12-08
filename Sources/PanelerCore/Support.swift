import Foundation

/// Where to chip in for Paneler. One place for the link: the Settings window,
/// `paneler support` and the README all show this one.
public enum Support {
    /// Polar pay what you want checkout ("Support Paneler", $1 minimum).
    public static let url = URL(string: "https://buy.polar.sh/polar_cl_uvUZSxQ77PPlKCjcXWRMlHKhMqY6cZHYuLRTi3iSpJL")!

    public static let text = "Paneler is free and open source. If it saves you time, you can pay what it's worth to you. It keeps the updates coming."

    public struct View: Codable, Equatable, Sendable {
        public let url: String
        public let text: String
    }

    public static var view: View { View(url: url.absoluteString, text: text) }
}
