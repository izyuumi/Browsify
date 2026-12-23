import SwiftUI

struct HistoryView: View {
    @ObservedObject var history: URLHistory
    @ObservedObject var ruleEngine: RuleEngine
    @ObservedObject var browserDetector: BrowserDetector
    @ObservedObject var profileManager: ProfileManager

    @State private var selectedEntry: URLHistoryEntry?
    @State private var confirmingClear = false

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Toggle("Record redirection history", isOn: Binding(
                    get: { history.isEnabled },
                    set: { history.setEnabled($0) }
                ))
                .accessibilityIdentifier("history-recording-toggle")
                Text("Keeps up to 200 links handed off by Browsify on this Mac only. URLs may contain private query information. Browser activity that bypasses Browsify is not recorded.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()

            Divider()

            List(history.entries) { entry in
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.url.absoluteString)
                            .font(.callout)
                            .lineLimit(2)
                            .truncationMode(.middle)
                            .help(entry.url.absoluteString)
                            .textSelection(.enabled)
                        HStack(spacing: 6) {
                            Text(entry.destination)
                            Text("·")
                            Text(entry.date, style: .relative)
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Button("Create Rule…") { selectedEntry = entry }
                        .accessibilityIdentifier("history-create-rule")
                        .buttonStyle(.bordered)
                }
                .contextMenu {
                    Button("Create Rule…") { selectedEntry = entry }
                    Button("Remove Entry", role: .destructive) { history.remove(entry) }
                }
                .padding(.vertical, 3)
            }
            .overlay {
                if history.entries.isEmpty {
                    ContentUnavailableView {
                        Label("No Redirections", systemImage: "clock.arrow.circlepath")
                    } description: {
                        Text(history.isEnabled
                             ? "Links routed by Browsify will appear here."
                             : "Turn on recording to see new redirections and create rules.")
                    }
                }
            }

            Divider()
            HStack {
                Text("\(history.entries.count) entries")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Clear History…") { confirmingClear = true }
                    .disabled(history.entries.isEmpty)
            }
            .padding()
        }
        .accessibilityIdentifier("history-screen")
        .sheet(item: $selectedEntry) { entry in
            RuleEditorView(ruleEngine: ruleEngine, browserDetector: browserDetector,
                           profileManager: profileManager, rule: nil, historyEntry: entry)
        }
        .alert("Clear redirection history?", isPresented: $confirmingClear) {
            Button("Clear History", role: .destructive) { history.clear() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your routing rules will not be changed.")
        }
    }
}
