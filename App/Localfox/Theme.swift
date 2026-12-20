import AppKit
import SwiftUI

/// System semantic colours, so the app follows the user's tint, contrast settings
/// and both appearances. Only the status colours are literal: `systemGreen` text on
/// white is too faint to read.
///
/// Every token is a dynamic `NSColor`, so it resolves against the `\.colorScheme`
/// of the surface being drawn, under `ImageRenderer` too.
enum Theme {
    /// The working surface behind tables, detail content and sheets.
    static let background = Color(nsColor: .textBackgroundColor)
    static let toolbarBackground = Color(nsColor: .windowBackgroundColor)
    static let sidebarBackground = Color(nsColor: .windowBackgroundColor)
    static let sidebarSelection = Color(nsColor: .unemphasizedSelectedContentBackgroundColor)
    /// One step up from `background`: a contained element such as a detail card.
    static let card = Color(nsColor: .quaternarySystemFill)
    static let cardHover = Color(nsColor: .tertiarySystemFill)
    static let separator = Color(nsColor: .separatorColor)
    static let border = Color(nsColor: .separatorColor)

    static let primaryText = Color(nsColor: .labelColor)
    static let secondaryText = Color(nsColor: .secondaryLabelColor)
    static let tertiaryText = Color(nsColor: .tertiaryLabelColor)

    /// The user's system tint: primary actions and navigation.
    static let accent = Color(nsColor: .controlAccentColor)
    static let accentText = Color(nsColor: .controlAccentColor)
    /// Text on an accent or selection fill.
    static let onAccent = Color.white
    /// Solid, so whatever sits on it draws in `onAccent`.
    static let selectedRow = Color(nsColor: .selectedContentBackgroundColor)

    /// "This is healthy", never chrome.
    static let success = dynamic(dark: srgb(0.133, 0.773, 0.369), light: srgb(0.016, 0.471, 0.341))
    static let danger = dynamic(dark: srgb(0.937, 0.357, 0.357), light: srgb(0.784, 0.110, 0.110))
    /// Something the user has to fix.
    static let warning = dynamic(dark: srgb(0.965, 0.694, 0.290), light: srgb(0.706, 0.325, 0.035))
    /// A live public share.
    static let publicShare = dynamic(dark: srgb(0.376, 0.647, 0.980), light: srgb(0.146, 0.388, 0.922))

    static let pill = Color(nsColor: .quaternarySystemFill)

    /// Resolved at draw time, never at read time, so a token can stay a
    /// `static let` and SwiftUI still repaints it when the appearance moves.
    private static func dynamic(dark: NSColor, light: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
        })
    }

    private static func srgb(_ red: Double, _ green: Double, _ blue: Double) -> NSColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: 1)
    }

    enum Metrics {
        static let popoverWidth: CGFloat = 385
        static let maximumListHeight: CGFloat = 460
        static let cardRadius: CGFloat = 10
        /// Bordered controls: action buttons and the segmented picker.
        static let controlRadius: CGFloat = 8
        static let controlHeightSmall: CGFloat = 26
        static let badgeRadius: CGFloat = 3
        static let rowPaddingH: CGFloat = 12
        /// The hover and selection fill of a flat row.
        static let rowRadius: CGFloat = 8
        static let searchHeight: CGFloat = 28
        /// A flat list row. Narrower than `rowPaddingH`, so the row's text lines
        /// up with the header while its hover fill still has room to show.
        static let listRowPaddingH: CGFloat = 8
        static let listRowPaddingV: CGFloat = 8
        static let compactRowPaddingV: CGFloat = 6

        static func rowPaddingV(compact: Bool) -> CGFloat { compact ? compactRowPaddingV : listRowPaddingV }
        static func rowIcon(compact: Bool) -> CGFloat { compact ? serviceIconCompact : serviceIcon }
        /// The list's own inset from the window edge, so the fill clears it.
        static let listInset: CGFloat = 6
        /// Where a row's text starts. Headers, search and footers line up on it.
        static let contentInset: CGFloat = listInset + listRowPaddingH
        static let groupHeaderInsets = EdgeInsets(top: 6, leading: listRowPaddingH, bottom: 4, trailing: listRowPaddingH)
        /// Hover actions sit a little outside the text edge, so their glyphs and
        /// not their hit areas line up with the path they cover.
        static let headerActionsInset: CGFloat = listRowPaddingH - 4
        /// Inside a detail card, a little roomier than a row.
        static let cardPaddingH: CGFloat = 12
        static let cardPaddingV: CGFloat = 10
        static let detailPadding: CGFloat = 20
        static let detailIcon: CGFloat = 36
        static let serviceIcon: CGFloat = 18
        static let serviceIconCompact: CGFloat = 14
        /// Beside a service name on the bottom line of a project-first cell.
        static let serviceIconSmall: CGFloat = 13

        /// The icon buttons beside the app name in the popover.
        static let headerButtonSize: CGFloat = 28
        static let headerSymbolSize: CGFloat = 12
        static let dashboardWidth: CGFloat = 1180
        static let dashboardHeight: CGFloat = 820
        static let sidebarWidth: CGFloat = 206
        /// Room for the traffic lights, and the content header beside it.
        static let toolbarHeight: CGFloat = 52
    }
}

extension Font {
    /// JetBrains Mono, bundled under the SIL Open Font License. Chosen over the
    /// system monospace for its wider, more even digits, which is most of what
    /// this UI shows. The NL cut has no ligatures, so a path never renders an
    /// arrow where it should show two characters.
    static func mono(_ size: CGFloat, _ weight: MonoWeight = .regular) -> Font {
        .custom(weight.postScriptName, size: size)
    }

    enum MonoWeight {
        case regular
        case medium
        case semibold

        var postScriptName: String {
            switch self {
            case .regular: "JetBrainsMonoNL-Regular"
            case .medium: "JetBrainsMonoNL-Medium"
            case .semibold: "JetBrainsMonoNL-SemiBold"
            }
        }
    }

    static let lfName = Font.system(size: 13, weight: .semibold)
    static let lfSubtitle = Font.mono(11)
    static let lfPort = Font.system(size: 13, weight: .semibold).monospacedDigit()
    /// Every version number, Localfox's own included.
    static let lfVersion = Font.mono(11)
    static let lfSection = Font.system(size: 10.5, weight: .semibold)
    /// Proportional secondary text: subtitles and summary labels.
    static let lfDetail = Font.system(size: 12)
    static let lfDetailStrong = Font.system(size: 12, weight: .semibold)
    static let lfBadge = Font.system(size: 9, weight: .bold)
    static let lfCaption = Font.system(size: 11)
}

extension View {
    /// Every surface root wears this, and it is the only thing driving the
    /// palette: the tokens resolve against `\.colorScheme`. `preferredColorScheme`
    /// would be the obvious choice and is not usable, because it is a scene
    /// preference and no-ops under `ImageRenderer`.
    func themedSurface(_ scheme: ColorScheme) -> some View {
        environment(\.colorScheme, scheme)
    }

    /// Every group and section title: small, uppercase, tracked out.
    func groupLabelStyle() -> some View {
        font(.lfSection)
            .textCase(.uppercase)
            .tracking(0.7)
            .foregroundStyle(Theme.secondaryText)
    }
}
