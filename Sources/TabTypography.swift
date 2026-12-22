import SwiftUI

enum TabTypography {
    static func suite(size: CGFloat, weight: SuiteFont.Weight = .bold, relativeTo style: Font.TextStyle = .body) -> Font {
        SuiteFont.font(size: size, weight: weight)
    }

    static func path(size: CGFloat) -> Font { Font(terminalFont(size: size)) }

    /// Tab bar text: Medium at rest, SemiBold when the tab is selected.
    static let tabTitle = suite(size: 12.5, weight: .medium)
    static let tabTitleSelected = suite(size: 12.5, weight: .semibold)
    static func tabTitle(selected: Bool) -> Font { selected ? tabTitleSelected : tabTitle }
    /// Shortcut hints and count badges inside tabs.
    static let tabShortcut = suite(size: 11, weight: .medium)
    static let tabBadge = suite(size: 10.5, weight: .medium)
    /// The inline position number before a group name.
    static let tabPosition = suite(size: 10, weight: .medium)

    /// Page title sizes, shared by Settings, Keys, Automations, Themes and Extensions.
    static let pageTitle = suite(size: 26, weight: .bold, relativeTo: .title)
    static let pageSubtitle = suite(size: NSFont.preferredFont(forTextStyle: .callout).pointSize, weight: .regular, relativeTo: .callout)
}

/// A page's title and subtitle, set in SUITE.
struct PageTitle: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(TabTypography.pageTitle).kerning(-0.6)
            Text(subtitle).font(TabTypography.pageSubtitle).foregroundStyle(.secondary)
        }
    }
}
