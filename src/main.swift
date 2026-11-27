import AppKit

// MARK: - CLI helpers (used for automated smoke tests)

func cliValue(_ args: [String], _ flag: String) -> String? {
    guard let index = args.firstIndex(of: flag), index + 1 < args.count else { return nil }
    return args[index + 1]
}

func cliPrintError(_ message: String) {
    FileHandle.standardError.write(("error: " + message + "\n").data(using: .utf8)!)
}

func cliPrintAnswer(_ result: AnswerResult) {
    let payload: [String: Any] = [
        "answer": result.answer,
        "fill": result.fill,
        "confidence": result.confidence,
        "agreement": result.agreement,
        "elapsedSec": result.elapsed,
        "source": result.source,
        "reasoning": result.reasoning
    ]
    if let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
       let text = String(data: data, encoding: .utf8) {
        print(text)
    }
}

func runAnswerFlow(question: String) -> Int32 {
    let semaphore = DispatchSemaphore(value: 0)
    var output: Result<AnswerResult, Error>?
    AnswerClient.shared.answer(question: question) { result in
        output = result
        semaphore.signal()
    }
    semaphore.wait()

    switch output {
    case .success(let result):
        cliPrintAnswer(result)
        return 0
    case .failure(let error):
        cliPrintError(error.localizedDescription)
        return 1
    case .none:
        cliPrintError("no result")
        return 1
    }
}


func cliPrintLicense(_ status: LicenseStatus) {
    var payload = status.serialized
    payload["machine"] = LicenseManager.shared.machineCode
    payload["server"] = LicenseManager.shared.serverAddress()
    if let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
       let text = String(data: data, encoding: .utf8) {
        print(text)
    }
}

func requireLicense() -> Bool {
    let status = LicenseManager.shared.status()
    guard status.isUsable else {
        cliPrintError(status.summary)
        return false
    }
    return true
}

func runCLI(args: [String]) -> Bool {
    // LaunchServices may prepend its own arguments (e.g. -psn_...) when the app
    // is started with `open --args`; locate the first CLI flag anywhere.
    guard let flagIndex = args.firstIndex(where: { $0.hasPrefix("--") }) else { return false }
    let args = Array(args[flagIndex...])
    let mode = args[0]

    switch mode {
    case "--ocr":
        guard let path = cliValue(args, "--ocr") else {
            cliPrintError("usage: ScreenQABar --ocr <image.png>")
            return true
        }
        do {
            print(try ScreenOCR.recognize(imageAt: path))
        } catch {
            cliPrintError(error.localizedDescription)
        }
        return true

    case "--answer":
        guard let question = cliValue(args, "--answer") else {
            cliPrintError("usage: ScreenQABar --answer \"question text\"")
            return true
        }
        guard requireLicense() else { return true }
        exit(runAnswerFlow(question: question))

    case "--capture":
        let spec = cliValue(args, "--capture") ?? "full"
        var region: CGRect?
        if spec != "full" {
            let parts = spec.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            if parts.count == 4 {
                region = CGRect(x: parts[0], y: parts[1], width: parts[2], height: parts[3])
            }
        }
        let out = cliValue(args, "--out") ?? ScreenCapture.temporaryPath()
        do {
            print(try ScreenCapture.capture(region: region, to: out))
        } catch {
            cliPrintError(error.localizedDescription)
        }
        return true

    case "--flow":
        let path: String
        do {
            if let imagePath = cliValue(args, "--image") {
                path = imagePath
            } else {
                path = ScreenCapture.temporaryPath()
                try ScreenCapture.capture(region: nil, to: path)
            }
        } catch {
            cliPrintError(error.localizedDescription)
            return true
        }
        do {
            let text = try ScreenOCR.recognize(imageAt: path)
            print("----- OCR -----")
            print(text)
            print("----- ANSWER -----")
            guard requireLicense() else { exit(3) }
            exit(runAnswerFlow(question: text))
        } catch {
            cliPrintError(error.localizedDescription)
            return true
        }


    case "--license-status":
        cliPrintLicense(LicenseManager.shared.status())
        return true

    case "--license-activate":
        guard let key = cliValue(args, "--license-activate") else {
            cliPrintError("usage: ScreenQABar --license-activate <KEY> [--license-server <URL>]")
            return true
        }
        let result = LicenseManager.shared.activate(key: key, server: cliValue(args, "--license-server"))
        switch result {
        case .success(let status):
            cliPrintLicense(status)
        case .failure(let error):
            cliPrintError(error.description)
            exit(4)
        }
        return true

    case "--cloud-status":
        do {
            let details = try CloudAccount.shared.quotaDetails()
            if let data = try? JSONSerialization.data(withJSONObject: details, options: [.prettyPrinted, .sortedKeys]),
               let text = String(data: data, encoding: .utf8) {
                print(text)
            }
        } catch {
            cliPrintError(error.localizedDescription)
            exit(1)
        }
        return true

    case "--license-deactivate":
        LicenseManager.shared.deactivate()
        cliPrintLicense(LicenseManager.shared.status(reachServer: false))
        return true

    default:
        return false
    }
}

if !runCLI(args: CommandLine.arguments) {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
