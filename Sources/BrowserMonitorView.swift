import SwiftUI
import WebKit

/// One page from choosing its components to watching them, without leaving it.
struct BrowserMonitorView: View {
    @ObservedObject var monitor: BrowserMonitor
    let close: () -> Void
    @State private var shortest: String
    @State private var longest: String

    init(monitor: BrowserMonitor, close: @escaping () -> Void) {
        self.monitor = monitor
        self.close = close
        _shortest = State(initialValue: String(Int(monitor.interval.lowerBound)))
        _longest = State(initialValue: String(Int(monitor.interval.upperBound)))
    }

    private var range: ClosedRange<Double>? {
        guard let low = Int(shortest), let high = Int(longest), low >= 1, high <= 3600, low <= high else { return nil }
        return Double(low)...Double(high)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                TextField("Web address", text: $monitor.address)
                    .textFieldStyle(.roundedBorder).onSubmit(monitor.go).disabled(monitor.watching)
                Button("Go", action: monitor.go).disabled(monitor.watching)
                PanelActionButton(symbol: "xmark", title: "Close monitor", action: close)
            }
            HStack(spacing: 8) {
                Toggle(isOn: $monitor.selecting) { Label("Select components", systemImage: "cursorarrow.click.2") }
                    .toggleStyle(.button).disabled(monitor.watching || monitor.pageURL == nil)
                Spacer(minLength: 0)
                Text("Refresh every").foregroundStyle(.secondary)
                TextField("5", text: $shortest).textFieldStyle(.roundedBorder).frame(width: 48)
                    .accessibilityLabel("Shortest wait in seconds")
                Text("to").foregroundStyle(.secondary)
                TextField("10", text: $longest).textFieldStyle(.roundedBorder).frame(width: 48)
                    .accessibilityLabel("Longest wait in seconds")
                Text("seconds").foregroundStyle(.secondary)
                if monitor.watching {
                    Button { BrowserMonitorHost.shared.stop(monitor) } label: { Label("Stop", systemImage: "stop.fill") }
                } else {
                    Button { monitor.start() } label: { Label("Start", systemImage: "play.fill") }
                        .buttonStyle(.borderedProminent).disabled(!monitor.canStart || range == nil)
                }
            }.lineLimit(1)
            status.bananaTypography(.secondary)
            MonitorPage(view: monitor.webView)
                .frame(maxWidth: .infinity, minHeight: 200, maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(monitor.selecting ? Color.accentColor : monitor.watching ? Color.green : .clear, lineWidth: 2)
                    .allowsHitTesting(false))
            if !monitor.components.isEmpty { chosen }
            if !monitor.events.isEmpty { log }
        }
        .onChange(of: shortest) { _ in applyRange() }
        .onChange(of: longest) { _ in applyRange() }
    }

    // A running monitor uses the new range from its next wait on.
    private func applyRange() { if let range { monitor.interval = range } }

    @ViewBuilder private var status: some View {
        if let error = monitor.error {
            Label(error, systemImage: "exclamationmark.circle.fill").foregroundStyle(.orange)
        } else if range == nil {
            Label("Enter 1 to 3600 seconds, the shorter wait first.", systemImage: "exclamationmark.circle.fill").foregroundStyle(.orange)
        } else if monitor.watching {
            HStack(spacing: 6) {
                Circle().fill(Color.green).frame(width: 6, height: 6)
                Text("Watching · \(monitor.checks) checks")
                if let next = monitor.nextRefresh, next > Date() {
                    Text("· Refreshes in")
                    Text(timerInterval: Date()...next, countsDown: true).monospacedDigit()
                } else { Text("· Checking…") }
            }.foregroundStyle(.secondary)
        } else if monitor.pageURL == nil {
            Text("Open the page to watch. Sign in here if it needs it.").foregroundStyle(.secondary)
        } else if monitor.selecting {
            Text("Click everything to watch. Click a component again to take it out.").foregroundStyle(Color.accentColor)
        } else if monitor.components.isEmpty {
            Text("Turn on Select components, then click everything to watch.").foregroundStyle(.secondary)
        } else {
            Text("Press Start. This page keeps refreshing and reports what changes.").foregroundStyle(.secondary)
        }
    }

    private var chosen: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(monitor.components) { component in
                    HStack(spacing: 5) {
                        Text(verbatim: component.label).lineLimit(1).frame(maxWidth: 160).fixedSize()
                        if component.changes > 0 {
                            Text(verbatim: String(component.changes)).monospacedDigit().foregroundStyle(.orange)
                                .accessibilityLabel("\(component.changes) changes")
                        }
                        if !monitor.watching {
                            Button { monitor.remove(component) } label: { Image(systemName: "xmark").font(.caption2) }
                                .buttonStyle(.plain).accessibilityLabel("Remove " + component.label)
                        }
                    }
                    .bananaTypography(.caption).padding(.horizontal, 9).padding(.vertical, 5)
                    .background(Color.primary.opacity(0.07), in: Capsule())
                    .help(component.label)
                }
                if !monitor.watching && monitor.components.count > 1 {
                    Button("Clear all", action: monitor.clearComponents).buttonStyle(.plain).bananaTypography(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var log: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 4) {
                ForEach(monitor.events) { event in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(event.date, format: .dateTime.hour().minute().second()).monospacedDigit().foregroundStyle(.secondary)
                        Text(verbatim: event.text).foregroundStyle(event.alert ? Color.orange : .primary).textSelection(.enabled)
                    }.bananaTypography(.caption)
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(8)
        }
        .frame(height: 84)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
    }
}

/// Holds the monitor's own page, which outlives this view.
private struct MonitorPage: NSViewRepresentable {
    let view: WKWebView

    func makeNSView(context: Context) -> NSView {
        let box = NSView()
        attach(to: box)
        return box
    }

    func updateNSView(_ box: NSView, context: Context) { attach(to: box) }

    private func attach(to box: NSView) {
        guard view.superview !== box else { return }
        view.removeFromSuperview()
        view.frame = box.bounds
        view.autoresizingMask = [.width, .height]
        box.addSubview(view)
    }
}
