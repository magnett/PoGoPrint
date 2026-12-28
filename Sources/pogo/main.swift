import Foundation
import IOBluetooth

let usage = """
    pogo prepare <photo|pdf> <output folder> [--fit|--fill]
        Make the JPEGs that would be printed. Never contacts the printer.
    pogo find
        List the Polaroid printers this Mac already knows. Does not contact them.
    pogo search
        Look for printers that are on and nearby, for about 15 seconds. Does not connect to them.
    pogo check [--address <bluetooth address>]
        Ask the printer if it accepts photos. Contacts it, but sends no file.
    pogo print <photo> [--fit|--fill] [--address <bluetooth address>]
        Print one photo. USES PAPER.
    pogo <file>
        How ippeveprinter calls it, with CONTENT_TYPE set. Saves to $POGO_OUT, or prints if POGO_LIVE=1.
        Refuses jobs of more than $POGO_MAX_SHEETS sheets (default 1).
    """

func log(_ message: String) { FileHandle.standardError.write(Data((message + "\n").utf8)) }

func save(_ sheets: [Data], in folder: URL, name: String) throws -> [URL] {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return try sheets.enumerated().map { index, data in
        let url = folder.appendingPathComponent("\(name)-\(index + 1).jpg")
        try data.write(to: url)
        return url
    }
}

func printSheets(_ sheets: [Data], address: String?) throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("pogo-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let printer = try PogoSender.findPrinter(address: address)
    for file in try save(sheets, in: folder, name: "photo") {
        try PogoSender().send(file, to: printer)
    }
}

func list(_ printers: [IOBluetoothDevice], orElse message: String) {
    if printers.isEmpty { print(message) }
    for printer in printers { print(printer.addressString ?? "?", printer.name ?? "?") }
}

func run() throws {
    var arguments = Array(CommandLine.arguments.dropFirst())
    var scaling: PhotoPreparer.Scaling?
    if let i = arguments.firstIndex(of: "--fit") { arguments.remove(at: i); scaling = .fit }
    if let i = arguments.firstIndex(of: "--fill") { arguments.remove(at: i); scaling = .fill }
    var address: String?
    if let i = arguments.firstIndex(of: "--address"), i + 1 < arguments.count {
        address = arguments[i + 1]
        arguments.removeSubrange(i...(i + 1))
    }
    let environment = ProcessInfo.processInfo.environment

    switch (arguments.first, arguments.count) {
    case (let file?, 1) where environment["CONTENT_TYPE"] != nil:
        let pages = try PhotoPreparer.prepare(URL(fileURLWithPath: file), scaling: scaling)
        let copies = max(1, Int(environment["IPP_COPIES"] ?? "") ?? 1)
        let limit = Int(environment["POGO_MAX_SHEETS"] ?? "") ?? 1
        guard pages.count * copies <= limit else {
            throw PogoError("The job needs \(pages.count * copies) sheets, the limit is \(limit)")
        }
        let sheets = (0..<copies).flatMap { _ in pages }
        if environment["POGO_LIVE"] == "1" {
            try printSheets(sheets, address: environment["POGO_ADDRESS"])
            log("INFO: Sent to the PoGo")
        } else {
            let folder = URL(fileURLWithPath: environment["POGO_OUT"] ?? "out")
            let files = try save(sheets, in: folder, name: "job-\(Int(Date().timeIntervalSince1970))")
            log("INFO: Test mode, saved \(files.map(\.lastPathComponent).joined(separator: ", "))")
        }

    case ("prepare", 3):
        let input = URL(fileURLWithPath: arguments[1])
        let sheets = try PhotoPreparer.prepare(input, scaling: scaling)
        let name = input.deletingPathExtension().lastPathComponent
        for url in try save(sheets, in: URL(fileURLWithPath: arguments[2]), name: name) { print(url.path) }

    case ("find", 1):
        list(PogoSender.knownPrinters(), orElse: "No known Polaroid printer")

    case ("search", 1):
        list(try PogoSearch().run(), orElse: "No Polaroid printer found")

    case ("check", 1):
        let printer = try PogoSender.findPrinter(address: address)
        let started = Date()
        defer { log(String(format: "Took %.1f seconds", Date().timeIntervalSince(started))) }
        try PogoSender().check(printer)
        print("The printer answered and accepts Object Push")

    case ("print", 2):
        let sheets = try PhotoPreparer.prepare(URL(fileURLWithPath: arguments[1]), scaling: scaling)
        guard sheets.count == 1 else { throw PogoError("Refusing to print \(sheets.count) pages") }
        try printSheets(sheets, address: address)
        print("Sent to the printer")

    default:
        throw PogoError("Usage:\n\(usage)")
    }
}

do { try run() } catch {
    log("ERROR: \(error.localizedDescription)")
    exit(1)
}
