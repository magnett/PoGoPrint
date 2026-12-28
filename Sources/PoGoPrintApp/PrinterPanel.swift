import ServiceManagement
import SwiftUI

/// What the menu bar icon opens.
struct PrinterPanel: View {
    @ObservedObject var server: PrinterServer
    let openDebug: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        let status = Status(server)
        VStack(spacing: 12) {
            PrinterStage(scene: status.scene)
            VStack(spacing: 2) {
                Text(status.title).font(.system(size: 15, weight: .semibold))
                if let detail = status.detail {
                    Text(detail).font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)

            if server.testMode { testBanner }
            if !server.choices.isEmpty { chooser }
            if let action = status.action { actionButton(action) }
            if !server.isAddedToMac { addToMac }
            options
            if let last = server.last, !last.result.isProblem, !server.isBusy {
                HStack {
                    Text(last.result.title)
                    Spacer()
                    Text(last.time).monospacedDigit()
                }
                .font(.system(size: 11)).foregroundStyle(.secondary).padding(.horizontal, 4)
            }
            Divider()
            footer
        }
        .padding(14)
        .frame(width: 300)
        .onAppear {
            opensAtLogin = SMAppService.mainApp.status == .enabled
            server.refreshAddedToMac()
        }
        .onExitCommand { dismiss() }
        .onChange(of: status.title) { title in
            NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                                 userInfo: [.announcement: title, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        }
    }

    /// The panel stays above other windows, so it has to close first.
    private func showDebug() {
        let panel = NSApp.currentEvent?.window
        dismiss()
        DispatchQueue.main.async {
            // In case SwiftUI did not close it.
            if let panel, panel.isVisible { panel.close() }
            openDebug()
        }
    }

    private var testBanner: some View {
        HStack(spacing: 0) {
            Text("Nothing is printed").font(.system(size: 12, weight: .semibold))
                .lineLimit(1).minimumScaleFactor(0.9)
            Spacer(minLength: 6)
            Button { server.testMode = false } label: {
                Text("Turn Off").font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Color(hex: 0xFFE59A), in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(hex: 0x8A6A00)))
            }
            .buttonStyle(.plain)
            .disabled(server.isBusy)
        }
        .foregroundColor(Color(hex: 0x332600))
        .padding(.leading, 12).padding([.vertical, .trailing], 7)
        .background(Color(hex: 0xFFD25A), in: RoundedRectangle(cornerRadius: 8))
    }

    private var chooser: some View {
        VStack(spacing: 6) {
            ForEach(server.choices) { printer in
                Button { server.use(printer) } label: {
                    VStack(spacing: 0) {
                        Text(printer.name)
                        Text(printer.id).font(.system(size: 10)).monospaced()
                    }
                    .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
            }
        }
    }

    private func actionButton(_ action: Status.Action) -> some View {
        Button {
            switch action {
            case .check: server.check()
            case .search: server.search()
            case .restart: server.restart()
            case .openDebug: showDebug()
            }
        } label: {
            Group {
                switch action {
                case .check: Text("Check the PoGo")
                case .search: Text("Find the PoGo")
                case .restart: Text("Try Again")
                case .openDebug: Text("Open Debug")
                }
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
    }

    private var addToMac: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("This Mac does not have the PoGo in its printers yet.")
                .font(.system(size: 12)).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4)
            Button { server.addToMac() } label: {
                Text("Add to This Mac's Printers").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private var options: some View {
        VStack(spacing: 0) {
            CheckboxRow(title: "Allow Printing from the Network", detail: "For iPhones and others on the same Wi-Fi",
                        isOn: $server.shareOnNetwork)
                .disabled(server.isBusy)
            Divider().padding(.leading, 38).padding(.trailing, 12)
            CheckboxRow(title: "Open at Login", detail: "Starts when you log in",
                        isOn: Binding(get: { opensAtLogin }, set: setOpensAtLogin))
        }
        .boxed()
    }

    private var footer: some View {
        HStack {
            Button("Debug…", action: showDebug)
            Spacer()
            Button { NSApp.terminate(nil) } label: {
                HStack(spacing: 6) {
                    Text("Quit")
                    Text(verbatim: "⌘Q").foregroundStyle(.secondary).accessibilityHidden(true)
                }
            }
            .keyboardShortcut("q")
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.primary)
        .padding(.horizontal, 4)
    }

    private func setOpensAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            // macOS may want the user's approval first.
            SMAppService.openSystemSettingsLoginItems()
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }
}

/// The picture, words and button for what the printer is doing.
private struct Status {
    enum Action { case check, search, restart, openDebug }

    var scene: PrinterStage.Scene
    var title: String
    var detail: String?
    var action: Action?

    @MainActor init(_ server: PrinterServer) {
        func text(_ key: String) -> String { NSLocalizedString(key, comment: "") }

        switch (server.state, server.last?.result) {
        case (.printing, _):
            (scene, title, detail) = (.sending, text("Sending to the PoGo…"), text("Takes about 20 seconds"))
            if server.testMode { (title, detail) = (text("Saving the photo…"), nil) }
        case (.failed(let reason), _):
            (scene, title, action) = (.stopped, text("The virtual printer stopped"), .restart)
            detail = reason ?? text("Another copy may be running")
        case (.stopped, _):
            (scene, title, action) = (.stopped, text("The virtual printer stopped"), .restart)
        case _ where server.isChecking:
            (scene, title, detail) = (.checking, text("Checking the PoGo…"), text("This uses no paper"))
        case _ where server.isSearching:
            (scene, title, detail) = (.checking, text("Looking for the PoGo…"), text("This uses no paper"))
        case _ where !server.choices.isEmpty:
            (scene, title, detail) = (.ready, text("More than one PoGo found"), text("Choose yours"))
        case (_, let result?) where result.isProblem:
            title = result.title
            switch result {
            case .notFound: (scene, detail, action) = (.noAnswer, text("Turn it on and keep it close"), .search)
            case .noAnswer: (scene, detail, action) = (.noAnswer, text("Is it on and nearby?"), .check)
            case .tooManySheets: (scene, detail) = (.tooManySheets, text("Send one photo at a time"))
            default: (scene, detail, action) = (.refused, text("Details are in Debug"), .openDebug)
            }
        case _ where server.printingSince != nil:
            (scene, title) = (.printing(since: server.printingSince!), text("The PoGo is printing…"))
            detail = text("The photo comes out in less than a minute")
        case _ where server.testMode:
            (scene, title, detail) = (.test, text("Ready, test mode"), text("Photos are saved on this Mac"))
        default:
            (scene, title, detail) = (.ready, text("Ready to print"), text("Each photo uses one sheet"))
        }
    }
}

struct CheckboxRow: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    @Binding var isOn: Bool
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13))
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).opacity(isEnabled ? 1 : 0.5)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .toggleStyle(.checkbox)
        .accessibilityLabel(Text(title))
        .accessibilityHint(Text(detail))
        .padding(.horizontal, 12).padding(.vertical, 10)
    }
}

extension View {
    func boxed() -> some View {
        background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color(nsColor: .separatorColor)))
    }
}
