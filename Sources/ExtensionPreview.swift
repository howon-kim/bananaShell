import SwiftUI

/// A two-step terminal example, played in a loop.
struct ExtensionDemo {
    let explanation: String
    let action: String
    let before: AttributedString
    let after: AttributedString

    private static func ink(_ value: String, _ color: Color) -> AttributedString {
        var text = AttributedString(value)
        text.foregroundColor = color
        return text
    }

    static func example(for plugin: ShellPlugin) -> Self? {
        switch plugin.id {
        case ShellPlugin.suggestions.id:
            return Self(explanation: "A command from your history appears in gray as you type. Accept the rest with the right arrow.",
                        action: "Press →", before: "❯ git st" + ink("atus", .secondary), after: "❯ git status")
        case ShellPlugin.highlighting.id:
            return Self(explanation: "Command names change color as you type. Here, fixing the typo turns the command green.",
                        action: "Correct the typo", before: "❯ " + ink("gti", .red) + " status",
                        after: "❯ " + ink("git", .green) + " status")
        case "zsh-fast-syntax-highlighting":
            let command = "❯ " + ink("git", .green) + " " + ink("commit", .cyan)
            let options = " " + ink("-a", .mint) + " " + ink("-m", .mint) + " "
                + ink("\"fix ", .yellow) + ink("$TAG", .orange) + ink("\"", .yellow)
            return Self(explanation: "Colors subcommands, flags, variables, and quoted strings separately as you type.",
                        action: "Add options", before: command, after: command + options)
        case ShellPlugin.corrections.id:
            return Self(explanation: "After a command fails, enter f to review a suggested correction.",
                        action: "Enter f", before: "❯ git sttaus\ngit: 'sttaus' is not a git command.",
                        after: "❯ f\nSuggested fix   git status")
        case ShellPlugin.xcodeBuild.id:
            let picker = "❯ xb\n" + ink("  Run in Xcode\n\n  ❯ bananaCal      ", .mint)
                + "iPhone 17 Pro\n    bananaShell    " + ink("My Mac\n\n", .secondary)
            let footer = ink("  ↑↓ Move   ↵ Run   Esc Quit", .secondary)
            return Self(explanation: "Use ↑ and ↓ to choose an open Xcode project. Press Return to run it using its active Xcode scheme and destination.",
                        action: "Press Return", before: picker + ink("  Scheme bananaCal\n", .secondary) + footer,
                        after: picker + ink("  Scheme bananaCal  ·  Run requested\n", .secondary) + footer)
        case ShellPlugin.completionMenu.id:
            let before = "❯ git switch\n" + ink("  4/4\n", .secondary) + ink("  ❯ main\n", .mint)
                + "    notch-alerts\n    release-0.2\n    tab-menu"
            let after = "❯ git switch\n" + ink("  1/4 ", .secondary) + "tab\n" + ink("  ❯ tab-menu", .mint)
            return Self(explanation: "Press Tab and type to narrow the list. Move with ↑ and ↓, and press Return to insert the choice.",
                        action: "Type tab", before: before, after: after)
        case ShellPlugin.folderJump.id:
            return Self(explanation: "Type z and part of the name of a folder you have visited before. Type zi to choose from a list.",
                        action: "Press Return", before: ink("~\n", .secondary) + "❯ z weather",
                        after: ink("~\n", .secondary) + "❯ z weather\n" + ink("~/Developer/weather-api\n", .mint) + "❯ ")
        case "zsh-autopair":
            return Self(explanation: "Type an opening quote and the closing quote appears with the cursor between the two.",
                        action: "Type an opening quote", before: "❯ echo ▏", after: "❯ echo \"▏\"")
        case "zsh-vi-mode":
            return Self(explanation: "Edit the command line with vi motions. Escape enters normal mode, 0 moves to the start, and dw deletes the first word.",
                        action: "Press Esc, 0, dw", before: "❯ echo hello world", after: "❯ hello world")
        case "zsh-history-substring-search":
            return Self(explanation: "Enter part of an earlier command, then use your history-search binding to recall the matching line.",
                        action: "Search history", before: "❯ --short", after: "❯ git status --short")
        case "zsh-navigation-tools":
            let footer = ink("  ↑↓ Move   ↵ Select   Esc Quit", .secondary)
            let before = "❯ n-history\n" + ink("  Filter: ", .secondary) + "git\n"
                + ink("  ❯ git status --short\n", .mint) + "    git rebase -i main\n" + footer
            let after = "❯ n-history\n" + ink("  Filter: ", .secondary) + "git rebase\n"
                + ink("  ❯ git rebase -i main\n", .mint) + ink("    1 match\n", .secondary) + footer
            return Self(explanation: "Opens filterable lists inside the terminal: press Ctrl-R (or n-history) for history, n-cd for folders, and n-kill for processes.",
                        action: "Type rebase", before: before, after: after)
        case "zsh-you-should-use":
            return Self(explanation: "With gs already set as your alias for git status, running the long form brings up an alias reminder.",
                        action: "Enter the command", before: "❯ git status", after: "❯ git status\nAlias reminder   gs")
        case "zsh-system-clipboard":
            return Self(explanation: "In vi command mode, paste text from the system clipboard into the command line. Here the clipboard contains hello.",
                        action: "Paste hello", before: "❯ echo ", after: "❯ echo hello")
        default: return nil
        }
    }
}

struct ExtensionPreview: View {
    let item: ExtensionItem
    let formula: HomebrewFormula?
    @State private var advanced = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            MarketplaceEyebrow("How it works")
            switch item {
            case .usage:
                builtInPreview(action: "Run low",
                               explanation: "When Claude, Cursor, or Grok reports plan usage, remaining session and weekly bars appear on the terminal's card header. Low limits turn orange, then red.") {
                    aiUsagePreview
                }
            case .resources:
                builtInPreview(action: "Spike CPU",
                               explanation: "Shows CPU and memory for a terminal's processes on its card header. Above 80% CPU, the bar turns orange and a CPU badge appears on the tab.") {
                    terminalUsagePreview
                }
            case .groupResources:
                builtInPreview(action: "Run a build",
                               explanation: "Shows the combined CPU and memory of every terminal in a group under its name. Above 80% CPU, the total turns orange.") {
                    groupUsagePreview
                }
            case .plugin(let plugin):
                if let demo = ExtensionDemo.example(for: plugin) {
                    DemoFrame(action: demo.action, advanced: $advanced) {
                        // Both steps take up space, so the page below stays put as they alternate.
                        ZStack(alignment: .topLeading) {
                            Text(demo.before).opacity(advanced ? 0 : 1)
                            Text(demo.after).opacity(advanced ? 1 : 0)
                        }
                        .font(TabTypography.path(size: 12))
                        .frame(maxWidth: .infinity, minHeight: 54, alignment: .topLeading)
                        .padding(12)
                    }
                    Text(demo.explanation).bananaTypography(.secondary).fixedSize(horizontal: false, vertical: true)
                } else if let formula {
                    ExtensionReadmePreview(formula: formula)
                } else {
                    Text("Usage information is unavailable for this installed copy.").bananaTypography(.secondary).foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func builtInPreview<Content: View>(action: String, explanation: String,
                                               @ViewBuilder content: @escaping () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            DemoFrame(action: action, advanced: $advanced, content: content)
            Text(explanation).bananaTypography(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var aiUsagePreview: some View {
        let limits = advanced
            ? [ClaudeLimits.Remaining(period: "5h", label: "18%", percent: 18),
               ClaudeLimits.Remaining(period: "7d", label: "8%", percent: 8)]
            : [ClaudeLimits.Remaining(period: "5h", label: "79%", percent: 79),
               ClaudeLimits.Remaining(period: "7d", label: "39%", percent: 39)]
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                ProgramLogo(name: "claude", size: 12)
                    .foregroundStyle(Color(nsColor: CompletionOrigin.claudeTint))
                Text("Fix release script").tabTypography(.title(selected: true)).lineLimit(1)
                Spacer(minLength: 4)
                TerminalUsageMeters(limits: limits, resources: nil, ink: .white)
            }
            .padding(.horizontal, 10).frame(height: 32)
            .background(Color.white.opacity(0.04))
            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.5)
            Text("❯ claude").font(TabTypography.path(size: 11)).foregroundStyle(.secondary)
                .padding(.horizontal, 10).padding(.vertical, 8)
        }
        .background(Color.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(0.08)))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .padding(12)
    }

    private var terminalUsagePreview: some View {
        let sample = advanced
            ? ProcessResources(cpuPercent: 142, memoryBytes: 1_288_490_189, processCount: 6)
            : ProcessResources(cpuPercent: 18, memoryBytes: 335_544_320, processCount: 2)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "terminal.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
                Text("swift build").tabTypography(.title(selected: true)).lineLimit(1)
                Spacer(minLength: 4)
                Text(verbatim: sample.cpuLabel)
                    .bananaTypography(.badge, size: 10).monospacedDigit()
                    .foregroundStyle(.orange)
                    .opacity(sample.isHot ? 1 : 0)
            }
            .padding(.horizontal, 10).frame(width: 170, height: 26)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(.white.opacity(0.10)))

            HStack(spacing: 6) {
                Image(systemName: "terminal")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
                Text("swift build").tabTypography(.title(selected: true)).lineLimit(1)
                Spacer(minLength: 4)
                TerminalUsageMeters(limits: [], resources: sample, ink: .white)
            }
            .padding(.horizontal, 10).frame(height: 32)
            .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(0.08)))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
    }

    private var groupUsagePreview: some View {
        let primary = advanced
            ? ProcessResources(cpuPercent: 148, memoryBytes: 1_503_238_554, processCount: 8)
            : ProcessResources(cpuPercent: 12, memoryBytes: 356_515_840, processCount: 3)
        let secondary = ProcessResources(cpuPercent: 6, memoryBytes: 241_172_480, processCount: 2)
        return HStack(spacing: 8) {
            groupPill(title: "bananaShell", resources: primary, selected: true) {
                ProgramLogo(name: "claude", size: 13)
                    .foregroundStyle(Color(nsColor: CompletionOrigin.claudeTint))
            }
            groupPill(title: "Docs", resources: secondary, selected: false) {
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
    }

    private func groupPill<Icon: View>(title: String, resources: ProcessResources, selected: Bool,
                                       @ViewBuilder icon: () -> Icon) -> some View {
        HStack(spacing: 7) {
            icon()
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .tabTypography(selected ? .selectedGroup : .title(selected: false))
                    .foregroundStyle(selected ? .primary : .secondary)
                    .lineLimit(1)
                Text(verbatim: "888% · 8.8 GB").hidden()
                    .overlay(alignment: .leading) { Text(verbatim: resources.compact).fixedSize() }
                    .tabTypography(.groupResources).monospacedDigit().lineLimit(1)
                    .foregroundStyle(resources.isHot ? Color.orange : Color.secondary)
            }
            .padding(.bottom, 1)
        }
        .padding(.horizontal, 12).frame(height: 36)
        .background(Color.white.opacity(selected ? 0.10 : 0.04), in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(selected ? 0.14 : 0.08)))
    }
}

/// Alternates between an example's two steps for as long as it is shown.
private struct DemoFrame<Content: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let action: String
    @Binding var advanced: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                ForEach([Color.red, .yellow, .green], id: \.self) { Circle().fill($0.opacity(0.75)).frame(width: 8, height: 8) }
                Spacer()
                Text(action).bananaTypography(.caption)
                    .foregroundStyle(advanced ? Color.accentColor : .secondary)
            }
            .padding(.horizontal, 10).frame(height: 28)
            .background(Color.white.opacity(0.05))
            content()
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: advanced)
        .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.08)))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        // The explanation below says the same without changing every few seconds.
        .accessibilityHidden(true)
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(advanced ? 2.6 : 1.8))
                if !Task.isCancelled { advanced.toggle() }
            }
        }
    }
}

private struct ExtensionReadmePreview: View {
    let formula: HomebrewFormula
    @State private var excerpt: String?
    @State private var loading = true

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if loading {
                ProgressView("Loading usage notes…").controlSize(.small)
            } else if let excerpt {
                Text(verbatim: excerpt).bananaTypography(.secondary).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(12)
                    .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.08)))
            } else {
                Text(formula.desc ?? "See the project README for usage examples.").bananaTypography(.secondary)
            }
            if let project = formula.homepage {
                Link("Read the full README", destination: URL(string: "#readme", relativeTo: project)?.absoluteURL ?? project)
                    .bananaTypography(.secondary)
            }
        }
        .task(id: formula.urls.stable.url) {
            loading = true
            excerpt = nil
            let snippet = await formula.usageExcerpt()
            if !Task.isCancelled { excerpt = snippet; loading = false }
        }
    }
}
