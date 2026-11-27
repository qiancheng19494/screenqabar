import Foundation
import CryptoKit
import IOKit

/// Stable, privacy-friendly machine identifier used for one-machine-one-key
/// licensing. Mirrors the Windows client (`licensing.py`): hash a few hardware
/// identifiers with SHA-256 and render 16 characters from a 32-symbol alphabet
/// grouped as XXXX-XXXX-XXXX-XXXX.
enum MachineCode {
    static let alphabet: [Character] = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")

    static let current: String = {
        var parts: [String] = []
        if let uuid = ioString("IOPlatformUUID") { parts.append(uuid.uppercased()) }
        if let serial = ioString("IOPlatformSerialNumber") { parts.append(serial.uppercased()) }
        if parts.isEmpty {
            // Extremely unlikely fallback: keep the app usable on machines where
            // the platform expert device is unavailable.
            parts.append(ProcessInfo.processInfo.hostName)
            parts.append("\(getuid())")
        }
        let raw = "macos:" + parts.joined(separator: "|")
        let digest = SHA256.hash(data: Data(raw.utf8))
        var chars: [Character] = []
        chars.reserveCapacity(16)
        for (index, byte) in digest.enumerated() where index < 16 {
            chars.append(alphabet[Int(byte) % alphabet.count])
        }
        var code = ""
        for (index, character) in chars.enumerated() {
            if index > 0 && index % 4 == 0 { code.append("-") }
            code.append(character)
        }
        return code
    }()

    private static func ioString(_ key: String) -> String? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard let property = IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0) else {
            return nil
        }
        let value = property.takeRetainedValue()
        return value as? String
    }
}
