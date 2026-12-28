import AppKit

/// Runs macOS's own IPP server (ippeveprinter), which calls the bundled `pogo` tool for every job.
@MainActor
final class PrinterServer: ObservableObject {
    /// `failed` carries the system's reason, if there is one.
    enum State: Equatable { case stopped, ready, printing, failed(String?) }

    struct Printer: Identifiable { let id: String, name: String }

    static let port = "8631"
    static let name = "Polaroid PoGo"

    @Published private(set) var state = State.stopped
    /// Result of the last job or check, shown in the panel.
    @Published private(set) var last: Entry?
    /// Everything since the app opened, newest first, shown in the Debug window.
    @Published private(set) var log: [Entry] = []
    /// When the last photo was sent, while the paper is probably still coming out.
    @Published private(set) var printingSince: Date?
    /// The PoGo does not say when it is done, so this is an estimate.
    static let paperTime: TimeInterval = 40
    @Published private(set) var isChecking = false
    @Published private(set) var isSearching = false
    /// Filled when there is more than one PoGo and the user has to choose.
    @Published private(set) var choices: [Printer] = []
    @Published private(set) var isAddedToMac = true

    /// Saves the photos instead of using paper.
    @Published var testMode = UserDefaults.standard.bool(forKey: "testMode") {
        didSet { UserDefaults.standard.set(testMode, forKey: "testMode"); restart() }
    }
    /// Lets other computers and phones on the network print.
    @Published var shareOnNetwork = UserDefaults.standard.bool(forKey: "shareOnNetwork") {
        didSet { UserDefaults.standard.set(shareOnNetwork, forKey: "shareOnNetwork"); restart() }
    }

    static let supportFolder = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("PoGo Print")
    static let testFolder = supportFolder.appendingPathComponent("Test Prints")

    private var process: Process?
    private var partialLine = ""
    var isBusy: Bool { state == .printing || isChecking || isSearching }

    private var pidFile: URL { Self.supportFolder.appendingPathComponent("server.pid") }
    private var tool: URL { Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/pogo") }

    // MARK: Server

    func start() {
        guard process == nil else { return }
        do {
            try FileManager.default.createDirectory(at: Self.testFolder, withIntermediateDirectories: true)
            stopLeftoverServer()

            let server = Process()
            server.executableURL = URL(fileURLWithPath: "/usr/bin/ippeveprinter")
            var arguments = ["-p", Self.port, "-c", tool.path, "-v",
                             "-a", Bundle.main.url(forResource: "pogo", withExtension: "conf")!.path]
            if shareOnNetwork {
                // iPhones only look for printers announced with the _universal subtype.
                // With any -n the server would not listen on the network.
                arguments += ["-r", "_print,_universal"]
            } else {
                // With this host name the server only listens on the Mac itself.
                arguments += ["-n", "localhost", "-r", "off"]
            }
            server.arguments = arguments + [Self.name]
            server.environment = ProcessInfo.processInfo.environment.merging([
                "POGO_LIVE": testMode ? "0" : "1",
                "POGO_OUT": Self.testFolder.path,
            ]) { $1 }
            if let address { server.environment?["POGO_ADDRESS"] = address }

            let errors = Pipe()
            server.standardError = errors
            server.standardOutput = FileHandle.nullDevice
            errors.fileHandleForReading.readabilityHandler = { [weak self] handle in
                let data = handle.availableData
                if data.isEmpty { handle.readabilityHandler = nil; return }
                let text = String(decoding: data, as: UTF8.self)
                Task { @MainActor in self?.read(text, from: server) }
            }
            server.terminationHandler = { [weak self] ended in
                Task { @MainActor in self?.serverEnded(ended) }
            }
            try server.run()
            process = server
            try? "\(server.processIdentifier)".write(to: pidFile, atomically: true, encoding: .utf8)
            state = .ready
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    func stop() {
        guard let server = process else { return }
        process = nil
        server.terminate()
        server.waitUntilExit()
        try? FileManager.default.removeItem(at: pidFile)
        state = .stopped
    }

    func restart() {
        // An old problem must not hide what the next print will do.
        if last?.result.isProblem == true { last = nil }
        stop()
        start()
    }

    private func serverEnded(_ ended: Process) {
        guard ended === process else { return }
        process = nil
        state = .failed(nil)
    }

    /// If the app was force quit, its server is still running and holds the port.
    private func stopLeftoverServer() {
        guard let text = try? String(contentsOf: pidFile, encoding: .utf8), let pid = pid_t(text) else { return }
        let (_, command) = Self.run("/bin/ps", ["-p", "\(pid)", "-o", "command="])
        if command.contains("ippeveprinter"), command.contains(tool.path) {
            kill(pid, SIGTERM)
            usleep(300_000)
        }
        try? FileManager.default.removeItem(at: pidFile)
    }

    private func read(_ text: String, from server: Process) {
        guard server === process else { return }
        var lines = (partialLine + text).components(separatedBy: "\n")
        partialLine = lines.removeLast()
        for line in lines where line.hasPrefix("[Job ") {
            if line.contains("] Running command") {
                state = .printing
                last = nil
                printingSince = nil
            } else if let range = line.range(of: "Command - INFO: ") ?? line.range(of: "Command - ERROR: ") {
                let job = String(line.dropFirst(5).prefix { $0.isNumber })
                record(job, JobResult(message: String(line[range.upperBound...])))
            } else if line.contains("] Processing time") {
                state = .ready
            }
        }
    }

    private func showPaperComingOut() {
        let start = Date()
        printingSince = start
        Task {
            try? await Task.sleep(nanoseconds: UInt64(Self.paperTime * 1_000_000_000))
            // A newer photo has its own time.
            if printingSince == start { printingSince = nil }
        }
    }

    private func record(_ job: String, _ result: JobResult) {
        if result == .sent { showPaperComingOut() }
        let entry = Entry(job: job, result: result)
        last = entry
        log.insert(entry, at: 0)
        if log.count > 200 { log.removeLast() }
    }

    func clearLog() { log = [] }

    // MARK: PoGo and macOS printers

    func check() {
        isChecking = true
        last = nil
        let tool = tool.path, arguments = ["check"] + (address.map { ["--address", $0] } ?? [])
        Task {
            let (status, output) = await Task.detached { Self.run(tool, arguments) }.value
            isChecking = false
            let result = status == 0 ? .answered : JobResult(message: Self.error(in: output) ?? "The check failed")
            record(NSLocalizedString("Check", comment: ""), result)
        }
    }

    /// The printer the user found or chose. Without one, `pogo` uses the only PoGo macOS knows.
    private var address: String? { UserDefaults.standard.string(forKey: "printerAddress") }

    func use(_ printer: Printer) {
        choices = []
        UserDefaults.standard.set(printer.id, forKey: "printerAddress")
        restart()
        record(NSLocalizedString("Search", comment: ""), .found)
    }

    /// On a Mac that has never seen a PoGo, says so before the first print fails.
    func findKnownPrinter() {
        guard address == nil else { return }
        let tool = tool.path
        Task {
            let (status, output) = await Task.detached { Self.run(tool, ["find"], errors: false) }.value
            let printers = Self.printers(in: output)
            guard status == 0, !isBusy, last == nil else { return }
            if printers.isEmpty { last = Entry(job: "", result: .notFound(output)) }
            if printers.count > 1 { choices = printers }
        }
    }

    func search() {
        isSearching = true
        last = nil
        choices = []
        let tool = tool.path
        Task {
            let (status, output) = await Task.detached { Self.run(tool, ["search"]) }.value
            isSearching = false
            let printers = Self.printers(in: output)
            if printers.count == 1 {
                use(printers[0])
            } else if printers.isEmpty {
                let message = status == 0 ? "No Polaroid printer found" : Self.error(in: output) ?? "The search failed"
                record(NSLocalizedString("Search", comment: ""), JobResult(message: message))
            } else {
                choices = printers
            }
        }
    }

    func refreshAddedToMac() {
        Task {
            isAddedToMac = await Task.detached { Self.run("/usr/bin/lpstat", ["-v", "PoGo"]).0 == 0 }.value
        }
    }

    /// Adds the printer to this Mac's Print dialog. `lpadmin -m everywhere` names the paper wrongly, so
    /// the description comes from the tool macOS uses for AirPrint printers.
    func addToMac() {
        let uri = "ipp://localhost:\(Self.port)/ipp/print", name = Self.name
        let ppd = Self.supportFolder.appendingPathComponent("PoGo.ppd")
        Task {
            let added = await Task.detached { () -> Bool in
                let (_, text) = Self.run("/System/Library/Printers/Libraries/ipp2ppd", [uri, "everywhere"], errors: false)
                guard text.hasPrefix("*PPD-Adobe"),
                      (try? text.write(to: ppd, atomically: true, encoding: .utf8)) != nil else { return false }
                return Self.run("/usr/sbin/lpadmin", ["-p", "PoGo", "-D", name, "-E", "-v", uri, "-P", ppd.path,
                                                      "-o", "printer-is-shared=false"]).0 == 0
            }.value
            record(NSLocalizedString("Setup", comment: ""), added ? .added : .other("The printer could not be added"))
            refreshAddedToMac()
        }
    }

    // MARK: Helpers

    /// Reads lines like "00-11-22-33-44-55 Polaroid 33 44 55".
    private static func printers(in output: String) -> [Printer] {
        output.components(separatedBy: "\n").compactMap { line in
            guard let range = line.range(of: "^([0-9a-f]{2}-){5}[0-9a-f]{2} ", options: .regularExpression) else { return nil }
            return Printer(id: String(line[range].dropLast()), name: String(line[range.upperBound...]))
        }
    }

    private static func error(in output: String) -> String? {
        output.components(separatedBy: "\n").first { $0.hasPrefix("ERROR: ") }.map { String($0.dropFirst(7)) }
    }

    nonisolated private static func run(_ path: String, _ arguments: [String], errors: Bool = true) -> (Int32, String) {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = errors ? pipe : FileHandle.nullDevice
        do { try process.run() } catch { return (-1, "") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}
