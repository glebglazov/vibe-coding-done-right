import Foundation

/// Pages of the release site that both apps link to. The site also serves the
/// Mac app's Sparkle appcast, which `SUFeedURL` in vcdr-mac/Info.plist names.
enum ReleaseSite {
    // MARK: - Constants

    static let privacyPolicy = URL(string: "https://vcdr.glebglazov.me/privacy.html")!
}
