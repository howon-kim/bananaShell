import SwiftUI

/// The tab bars' text, as banana-design roles at the sizes a tab has room for.
enum TabTypography {
    struct Style {
        let role: BananaTextRole
        let size: CGFloat
        /// A weight of the tab's own, when the role's does not fit.
        var weight: BananaTypeface.Weight? = nil
        var font: Font { weight.map { BananaTypeface.font(size: size, weight: $0) } ?? .bananaRole(role, size: size) }
        var kerning: CGFloat { role.kerning(size: size) }

        /// Tab names: medium at rest, semibold when the tab is selected.
        static func title(selected: Bool) -> Style { Style(role: selected ? .headline : .caption, size: 12.5) }
        /// The selected group's name, bold so the current group reads first.
        static let selectedGroup = Style(role: .headline, size: 12.5, weight: .bold)
        /// Shortcut hints inside tabs.
        static let shortcut = Style(role: .caption, size: 11)
        /// Counts inside tabs.
        static let badge = Style(role: .badge, size: 10.5)
        /// The position number before a group name.
        static let position = Style(role: .micro, size: 10)
        /// A shortcut in the place of a position or page number, which is narrower.
        static let compactShortcut = Style(role: .micro, size: 8.5)
        /// CPU and memory under a group name.
        static let groupResources = Style(role: .micro, size: 8.5)
        /// The two lines of usage bars beside a terminal's title.
        static let meter = Style(role: .micro, size: 9.5)
        /// Usage and status beside a terminal's title.
        static let detail = Style(role: .caption, size: 11)
    }

    /// Paths and other code, in the terminal's font.
    static func path(size: CGFloat) -> Font { Font(terminalFont(size: size)) }
}

extension Text {
    func tabTypography(_ style: TabTypography.Style) -> Text { font(style.font).kerning(style.kerning) }
}

extension View {
    func tabTypography(_ style: TabTypography.Style) -> some View { font(style.font).kerning(style.kerning) }
}

/// A page's title and subtitle, shared by Settings, Keys, Themes and Extensions.
struct PageTitle: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).bananaTypography(.pageTitle)
            Text(subtitle).bananaTypography(.subtitle).foregroundStyle(.secondary)
        }
    }
}
