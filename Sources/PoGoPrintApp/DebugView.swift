import SwiftUI

/// Test mode and the history of jobs, away from everyday use.
struct DebugView: View {
    @ObservedObject var server: PrinterServer
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            CheckboxRow(title: "Test Mode (No Paper)",
                        detail: "Saves the photos in a folder. When it is off, each print uses one sheet.",
                        isOn: $server.testMode)
                .disabled(server.isBusy)
                .boxed()
            HStack {
                Button("Check the PoGo") { server.check() }.disabled(server.isBusy)
                Button("Find the PoGo") { server.search() }.disabled(server.isBusy)
                Button("Show Test Prints") { NSWorkspace.shared.open(PrinterServer.testFolder) }
            }
            HStack {
                Text("Recent jobs").font(.headline)
                Spacer()
                Button("Copy", action: copy)
                Button("Clear") { server.clearLog() }
            }
            .disabled(server.log.isEmpty)
            Table(server.log) {
                TableColumn("Time") { Text($0.time).monospacedDigit() }.width(60)
                TableColumn("Job") { Text($0.job) }.width(80)
                TableColumn("Result") { entry in
                    VStack(alignment: .leading) {
                        Text(entry.result.title)
                            .foregroundColor(entry.result.isProblem ? .problem(colorScheme == .dark) : .primary)
                        if let details = entry.result.details, details != entry.result.title {
                            Text(details).font(.caption).foregroundStyle(.secondary)
                                .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .help(entry.result.details ?? entry.result.title)
                }
            }
        }
        .padding(18)
        .frame(minWidth: 560, minHeight: 360)
    }

    private func copy() {
        let lines = server.log.map { entry in
            [entry.date.formatted(.iso8601), entry.job, entry.result.title, entry.result.details]
                .compactMap { $0 }.joined(separator: "\t")
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
    }
}
