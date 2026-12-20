import Foundation

/// Rules for links and Markdown that come from Reddit posts and comments, which anyone can
/// write.
public enum LinkSafety {
    /// The address to open for a link someone clicked, or nil to ignore the click.
    ///
    /// Only web links open. Other schemes (`file:`, `javascript:`, app links such as
    /// `vnc:` or `x-apple…:`) could open files or apps on the Mac, so they're ignored. Links
    /// written as Reddit paths (`/r/swift`, `/u/name`) open on www.reddit.com.
    public static func openableURL(_ url: URL) -> URL? {
        switch url.scheme?.lowercased() {
        case "http", "https":
            return url.host == nil ? nil : url
        case nil:
            return RedditWebLink.url(forPath: url.absoluteString)
        default:
            return nil
        }
    }

    /// `text` with Markdown images turned into plain links. The Markdown view would otherwise
    /// load every image as soon as the post or comment is shown, so anyone could find out the
    /// reader's IP address with an invisible image.
    public static func markdownWithoutImages(_ text: String) -> String {
        text.replacingOccurrences(of: "![", with: "[")
    }
}
