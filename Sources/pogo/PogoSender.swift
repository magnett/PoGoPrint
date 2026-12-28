import Foundation
import IOBluetooth

/// Sends one JPEG with OBEX Object Push. Must be used on the main thread.
final class PogoSender: NSObject {
    private var service: OBEXFileTransferServices?
    private var result: OBEXError?
    private var connectionStatus: IOReturn?
    private var sdpStatus: IOReturn?

    /// Devices this Mac already knows about. Does not contact any of them.
    static func knownPrinters() -> [IOBluetoothDevice] {
        let recent = IOBluetoothDevice.recentDevices(0) as? [IOBluetoothDevice] ?? []
        let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
        var seen = Set<String>()
        return (recent + paired).filter {
            $0.isPogo && seen.insert($0.addressString ?? "").inserted
        }
    }

    static func findPrinter(address: String?) throws -> IOBluetoothDevice {
        if let address {
            guard let device = IOBluetoothDevice(addressString: address) else {
                throw PogoError("\(address) is not a Bluetooth address")
            }
            return device
        }
        let printers = knownPrinters()
        guard let printer = printers.first else {
            throw PogoError("No known Polaroid printer. Run pogo search")
        }
        guard printers.count == 1 else {
            throw PogoError("Several Polaroid printers are known. Choose one with --address")
        }
        return printer
    }

    /// Opens and closes an Object Push session. Contacts the printer, but sends no file.
    func check(_ device: IOBluetoothDevice) throws {
        try withObjectPush(on: device) { _ in }
    }

    func send(_ file: URL, to device: IOBluetoothDevice) throws {
        try withObjectPush(on: device) { service in
            try step("Sending", timeout: 120) { service.sendFile(file.path) }
        }
    }

    private func withObjectPush(on device: IOBluetoothDevice, _ body: (OBEXFileTransferServices) throws -> Void) throws {
        defer { device.closeConnection() }
        try connect(to: device)
        let record = try objectPushRecord(of: device)
        guard let session = IOBluetoothOBEXSession(sdpServiceRecord: record),
              let service = OBEXFileTransferServices(obexSession: session)
        else { throw PogoError("The Object Push session could not be created") }

        self.service = service
        service.delegate = self
        defer { service.delegate = nil }

        try step("Connecting", timeout: 30) { service.connectToObjectPushService() }
        // A failed disconnect says nothing about the photo, so it is ignored.
        defer { try? step("Disconnecting", timeout: 10) { service.disconnect() } }
        try body(service)
    }

    // macOS does not reliably call back for the next two requests, so also watch the device's own state.

    private func connect(to device: IOBluetoothDevice) throws {
        guard !device.isConnected() else { return }
        connectionStatus = nil
        let started = device.openConnection(self)
        guard started == kIOReturnSuccess else {
            throw PogoError("The printer cannot be reached (\(Self.hex(started)))")
        }
        _ = wait(20) { device.isConnected() || self.connectionStatus != nil }
        guard device.isConnected() else {
            let code = connectionStatus.map { " (\(Self.hex($0)))" } ?? ""
            throw PogoError("The printer did not answer\(code). Is it on and nearby?")
        }
    }

    private func objectPushRecord(of device: IOBluetoothDevice) throws -> IOBluetoothSDPServiceRecord {
        let objectPush = IOBluetoothSDPUUID(uuid16: 0x1105)
        if let known = device.getServiceRecord(for: objectPush) { return known }
        let previous = device.getLastServicesUpdate()
        guard device.performSDPQuery(self) == kIOReturnSuccess else {
            throw PogoError("The printer's services could not be read")
        }
        _ = wait(20) { self.sdpStatus != nil || device.getLastServicesUpdate() != previous }
        guard let record = device.getServiceRecord(for: objectPush) else {
            throw PogoError("The device does not offer Object Push")
        }
        return record
    }

    private static func hex(_ status: IOReturn) -> String {
        "0x" + String(UInt32(bitPattern: status), radix: 16)
    }

    private func step(_ name: String, timeout: TimeInterval, _ start: () -> OBEXError) throws {
        result = nil
        let started = start()
        guard started == 0 else { throw PogoError("\(name) failed (\(started))") }
        guard wait(timeout, until: { self.result != nil }) else { throw PogoError("\(name) timed out") }
        if result == -21860 {
            throw PogoError("\(name): the printer refused the file (-21860, Not Acceptable)")
        }
        guard result == 0 else { throw PogoError("\(name) failed (\(result!))") }
    }

    @objc func connectionComplete(_ device: IOBluetoothDevice!, status: IOReturn) { connectionStatus = status }
    @objc func sdpQueryComplete(_ device: IOBluetoothDevice!, status: IOReturn) { sdpStatus = status }

    override func fileTransferServicesConnectionComplete(_ inServices: OBEXFileTransferServices!, error inError: OBEXError) {
        result = inError
    }
    override func fileTransferServicesDisconnectionComplete(_ inServices: OBEXFileTransferServices!, error inError: OBEXError) {
        result = inError
    }
    override func fileTransferServicesSendFileComplete(_ inServices: OBEXFileTransferServices!, error inError: OBEXError) {
        result = inError
    }
}
