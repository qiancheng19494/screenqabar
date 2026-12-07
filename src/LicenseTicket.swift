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
    /// n = 20906770521309391057518390182845450952531470707550495215168822851241887040276445893921693355343931912449958971171318868939640503264975800911742321796054499996452444159095634676354631405625170312136716309068971129379062825100376911314974841847084875533974909198711862957496090379831285180926870659358485686996778801177167930380047660330106912914748591293245978083857393996114129223579821730811544066455913976434894378723397044697378163865350047753662072045126792686158520650889484004810671788623001442553499810750708557844977002331410180031931658015909160816929729819806451651991856736120739976229796949609158628496177
    /// e = 65537
    static let publicKeyDER = Data(base64Encoded:
        "MIIBCgKCAQEApZ0P5PXdRUW9+EG/VyeSh0vasxPk66HsPW6ZxpvKuQIkG3sVQ5Bs+zRwD2LVJocwlYt9xvWAdspfH/jQ/UlzNQ8hgDV+fiWzw7lAcCiQlY9UrdBSAXb+B+3PCmOA0R7sakz7et/ghLDkQLSbhr9pW8LT/MKYODwTOLts0aKMGJYyyci3P0AUQCX3SoTapdJc2+A8vaX7OQ93AQOoQaOLODKLZ+9UZwGSjd+iCBDkKDbZGxJvVJAg0Zk0TVXKdGZiHxXR1g+/s1liNLDnF2KqljlAKUvvwfpQeaFJiTqSbp+5UM060YHrt95M+8+ZeP+Z8SDhrOVZXNW0rVhxx5JTMQIDAQAB"
    )!

    private static let publicKey: SecKey? = {
        let attributes: [CFString: Any] = [
            kSecAttrKeyType: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass: kSecAttrKeyClassPublic,
        ]
        var error: Unmanaged<CFError>?
        return SecKeyCreateWithData(publicKeyDER as CFData, attributes as CFDictionary, &error)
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
        guard let key = publicKey else { throw LicenseTicketError.badSignature }
        guard signature.count == SecKeyGetBlockSize(key) else { throw LicenseTicketError.malformed }
        var verificationError: Unmanaged<CFError>?
        let valid = SecKeyVerifySignature(key,
                                          .rsaSignatureMessagePKCS1v15SHA256,
                                          bodyData as CFData,
                                          signature as CFData,
                                          &verificationError)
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
