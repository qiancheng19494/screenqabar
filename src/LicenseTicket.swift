import Foundation
import Security

/// Offline verifier for license tickets, matching the Windows client
/// (`licpub.py`): RSA PKCS#1 v1.5 with SHA-256 over the base64url payload,
/// signature transmitted as lowercase hex.
///
/// Ticket wire format: `<base64url(payload)>.<hex(signature)>` where payload is
/// `{"k": key, "m": machine, "e": expires_at, "i": issued_at}`.
enum LicenseTicketError: Error, CustomStringConvertible {
    case malformed
    case badSignature
    case machineMismatch
    case expired

    var description: String {
        switch self {
        case .malformed: return "票据格式错误"
        case .badSignature: return "签名校验失败"
        case .machineMismatch: return "机器码不匹配"
        case .expired: return "票据已过期"
        }
    }
}

struct LicenseTicket {
    let key: String
    let machine: String
    let expiresAt: Double
    let issuedAt: Double

    /// DER (PKCS#1) encoding of the RSA public key from `licpub.py`:
    /// n = 20427024475805347526728815962544223556158163190261975473439896355658228645092122150247782292209517643600651679397939464324849554143927866381314109330550632505768400517266598239265284409458358173295623796001614847491745227086222927089500200544474354718128629693197875037141052505245614406715242547802300478443544221918028611700056109912304205549067935543406054466121153842265137021880130106171803530134485606700626987904133267181807288565167442395958139931634785343108498732548649885106098158783121531490409084812803550495189522002003416073334258426452869768900409391101843209651160271770851833532086021635606797959353
    /// e = 65537
    static let publicKeyDERs: [Data] = [
        Data(base64Encoded: "MIIBCgKCAQEAodAuE3C2wr//PHy/tzEXI3FnL7Z6NpvFbw+S3twW2CMus/FAj3VNlLZEK7UkJp32V7bpe8lv4X899MRHSPzQDPXLJZD5uccCvPjbdV9fj7HJkeICBuyZVZE2PNNMGz1nYYHkV+oJhclJ2aHH0H12duYcRSfdCy+MBouySSQcpeb5gzVg9QU7h57oG8HhZGVrJ2s0lKRugXYvPRTXsh6KkCEg477tbQJ0fFHT8CbsohZKx7vvhrtErKRTqPzuUQHtOgYaSAL+VzYLDc4y90VGaE6FvA556Em8fmOtSW3QrFlDdx3hRCW3STpTICNEse2bsnCcvNh5RrM/aNhfuslAuQIDAQAB")!,
        Data(base64Encoded: "MIIBDoIBBQKCAQEApZ0P5PXdRUW9+EG/VyeSh0vasxPk66HsPW6ZxpvKuQIkG3sVQ5Bs+zRwD2LVJocwlYt9xvWAdspfH/jQ/UlzNQ8hgDV+fiWzw7lAcCiQlY9UrdBSAXb+B+3PCmOA0R7sakz7et/ghLDkQLSbhr9pW8LT/MKYODwTOLts0aKMGJYyyci3P0AUQCX3SoTapdJc2+A8vaX7OQ93AQOoQaOLODKLZ+9UZwGSjd+iCBDkKDbZGxJvVJAg0Zk0TVXKdGZiHxXR1g+/s1liNLDnF2KqljlAKUvvwfpQeaFJiTqSbp+5UM060YHrt95M+8+ZeP+Z8SDhrOVZXNW0rVhxx5JTMQUCAwEAAQ==")!,
    ]

    private static let publicKeys: [SecKey] = {
        var keys: [SecKey] = []
        let attributes: [CFString: Any] = [
            kSecAttrKeyType: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass: kSecAttrKeyClassPublic,
        ]
        for der in publicKeyDERs {
            var error: Unmanaged<CFError>?
            if let key = SecKeyCreateWithData(der as CFData, attributes as CFDictionary, &error) {
                keys.append(key)
            }
        }
        return keys
    }()

    static func verify(_ ticket: String, machine: String) throws -> LicenseTicket {
        let trimmed = ticket.trimmingCharacters(in: .whitespacesAndNewlines)
        let pieces = trimmed.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        guard pieces.count == 2 else { throw LicenseTicketError.malformed }
        let bodyText = String(pieces[0])
        let signatureHex = String(pieces[1])
        guard let bodyData = bodyText.data(using: .ascii),
              let signature = data(hex: signatureHex) else {
            throw LicenseTicketError.malformed
        }
        var valid = false
        for key in publicKeys where signature.count == SecKeyGetBlockSize(key) {
            var verificationError: Unmanaged<CFError>?
            if SecKeyVerifySignature(key,
                                     .rsaSignatureMessagePKCS1v15SHA256,
                                     bodyData as CFData,
                                     signature as CFData,
                                     &verificationError) {
                valid = true
                break
            }
        }
        guard valid else { throw LicenseTicketError.badSignature }

        guard let payloadData = base64URLDecode(bodyText),
              let object = try? JSONSerialization.jsonObject(with: payloadData) as? [String: Any] else {
            throw LicenseTicketError.malformed
        }
        let ticketMachine = ((object["m"] as? String) ?? "").trimmingCharacters(in: .whitespaces).uppercased()
        guard ticketMachine == machine.trimmingCharacters(in: .whitespaces).uppercased() else {
            throw LicenseTicketError.machineMismatch
        }
        let expiresAt = (object["e"] as? NSNumber)?.doubleValue ?? 0
        let issuedAt = (object["i"] as? NSNumber)?.doubleValue ?? 0
        if expiresAt > 0 && expiresAt < Date().timeIntervalSince1970 {
            throw LicenseTicketError.expired
        }
        return LicenseTicket(key: (object["k"] as? String) ?? "",
                             machine: ticketMachine,
                             expiresAt: expiresAt,
                             issuedAt: issuedAt)
    }

    private static func base64URLDecode(_ text: String) -> Data? {
        var value = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while value.count % 4 != 0 { value.append("=") }
        return Data(base64Encoded: value)
    }

    private static func data(hex: String) -> Data? {
        var bits = Substring(hex)
        guard bits.count % 2 == 0 else { return nil }
        var output = Data(capacity: bits.count / 2)
        while !bits.isEmpty {
            let pair = bits.prefix(2)
            guard let byte = UInt8(pair, radix: 16) else { return nil }
            output.append(byte)
            bits = bits.dropFirst(2)
        }
        return output
    }
}
