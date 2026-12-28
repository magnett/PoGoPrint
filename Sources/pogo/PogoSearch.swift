import Foundation
import IOBluetooth

/// Looks for printers that are on and nearby, including ones this Mac has never seen. Does not connect to them.
final class PogoSearch: NSObject, IOBluetoothDeviceInquiryDelegate {
    private var isFinished = false
    private var error = kIOReturnSuccess

    func run() throws -> [IOBluetoothDevice] {
        guard let inquiry = IOBluetoothDeviceInquiry(delegate: self) else {
            throw PogoError("Bluetooth is not available")
        }
        inquiry.updateNewDeviceNames = true
        inquiry.inquiryLength = 10
        guard inquiry.start() == kIOReturnSuccess else { throw PogoError("The search could not start. Is Bluetooth on?") }
        func found() -> [IOBluetoothDevice] {
            (inquiry.foundDevices() as? [IOBluetoothDevice] ?? []).filter(\.isPogo)
        }
        // macOS does not reliably say when it is done, so stop once there has been time to see every printer.
        // Without one, wait longer: names arrive after the devices.
        if !wait(15, until: { self.isFinished }) {
            _ = wait(20) { self.isFinished || !found().isEmpty }
            inquiry.stop()
        }
        let found = found()
        if found.isEmpty, error != kIOReturnSuccess { throw PogoError("The search failed. Is Bluetooth on?") }
        return found
    }

    func deviceInquiryComplete(_ sender: IOBluetoothDeviceInquiry!, error: IOReturn, aborted: Bool) {
        self.error = error
        isFinished = true
    }
}

extension IOBluetoothDevice {
    var isPogo: Bool { (name ?? "").localizedCaseInsensitiveContains("polaroid") }
}

func wait(_ timeout: TimeInterval, until done: () -> Bool) -> Bool {
    let deadline = Date(timeIntervalSinceNow: timeout)
    while !done(), Date() < deadline {
        RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.1))
    }
    return done()
}
