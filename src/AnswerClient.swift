import Foundation

struct AnswerResult {
    var answer: String
    var fill: String
    var confidence: String
    var agreement: Double
    var elapsed: Double
    var reasoning: String
    var source: String
}

enum AnswerError: LocalizedError {
    case badURL(String)
    case notConfigured
    case http(Int, String)
    case network(String)
    case emptyAnswer
    case cloudQuota(String)
    case bridgeFailed(String)

    var errorDescription: String? {
        switch self {
        case .badURL(let url): return "无效的服务地址：\(url)"
        case .notConfigured: return "还没有配置答题后端：请在「设置」里填写 DeepSeek API Key，或在 DSH 中启用 screen-qa 插件使用本地桥。"
        case .http(let code, let body): return "HTTP \(code)：\(body)"
        case .network(let message): return "网络错误：\(message)"
        case .emptyAnswer: return "模型没有返回可用答案"
        case .cloudQuota(let message): return message
        case .bridgeFailed(let message): return "本地桥返回错误：\(message)"
        }
    }
}

/// Answers questions either through the local DSH screen-qa plugin bridge
/// (`http://127.0.0.1:53410`) or directly against the DeepSeek API.
final class AnswerClient {
    static let shared = AnswerClient()

    let session: URLSession

    private init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 300
        configuration.timeoutIntervalForResource = 420
        session = URLSession(configuration: configuration)
    }

    // MARK: - Public API

    func answer(question: String, completion: @escaping (Result<AnswerResult, Error>) -> Void) {
        let store = SettingsStore.shared
        switch store.backend {
        case .bridge:
            bridgeAnswer(question: question, completion: completion)
        case .cloud:
            cloudAnswer(question: question, completion: completion)
        case .apiKey:
            directAnswer(question: question, completion: completion)
        }
    }

    func bridgeHealth(completion: @escaping (Result<String, Error>) -> Void) {
        let port = SettingsStore.shared.bridgePort
        guard let url = URL(string: "http://127.0.0.1:\(port)/health") else {
            completion(.failure(AnswerError.badURL("http://127.0.0.1:\(port)/health")))
            return
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 5
        session.dataTask(with: request) { data, _, error in
            if let error = error {
                completion(.failure(AnswerError.network(error.localizedDescription)))
                return
            }
            guard let data = data,
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                completion(.failure(AnswerError.bridgeFailed("返回内容无法解析")))
                return
            }
            let ok = (object["ok"] as? Bool) ?? false
            guard ok else {
                completion(.failure(AnswerError.bridgeFailed("服务未就绪")))
                return
            }
            let name = (object["name"] as? String) ?? "screen-qa"
            let version = (object["version"] as? String) ?? "?"
            completion(.success("\(name) \(version)"))
        }.resume()
    }

    func testApiKey(completion: @escaping (Result<String, Error>) -> Void) {
        let store = SettingsStore.shared
        guard !store.apiKey.isEmpty else {
            completion(.failure(AnswerError.notConfigured))
            return
        }
        requestChat(apiKey: store.apiKey, model: store.model, question: "请只回复两个字母：OK") { result in
            switch result {
            case .success(let text):
                completion(.success(text.trimmingCharacters(in: .whitespacesAndNewlines)))
            case .failure(let error):
                completion(.failure(error))
            }
        }
    }

    // MARK: - Local bridge

    private func bridgeAnswer(question: String, completion: @escaping (Result<AnswerResult, Error>) -> Void) {
        let store = SettingsStore.shared
        let port = store.bridgePort
        guard let url = URL(string: "http://127.0.0.1:\(port)/answer") else {
            completion(.failure(AnswerError.badURL("http://127.0.0.1:\(port)/answer")))
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let payload: [String: Any] = [
            "question": question,
            "samples": store.samples,
            "verify": true,
            "reasoner": true,
            "adaptive": true,
            "fast": false
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: payload)

        session.dataTask(with: request) { data, _, error in
            if let error = error {
                completion(.failure(AnswerError.network(
                    "\(error.localizedDescription)（请确认 DSH 正在运行且已启用 screen-qa 插件）")))
                return
            }
            guard let data = data,
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                completion(.failure(AnswerError.bridgeFailed("返回内容无法解析")))
                return
            }
            let ok = (object["ok"] as? Bool) ?? false
            guard ok else {
                completion(.failure(AnswerError.bridgeFailed((object["error"] as? String) ?? "未知错误")))
                return
            }
            let answer = (object["answer"] as? String) ?? ""
            let result = AnswerResult(
                answer: answer,
                fill: (object["fill"] as? String) ?? "",
                confidence: (object["confidence"] as? String) ?? "",
                agreement: (object["agreement"] as? Double) ?? 0,
                elapsed: (object["elapsedSec"] as? Double) ?? 0,
                reasoning: (object["reasoning"] as? String) ?? "",
                source: "DSH 本地桥"
            )
            guard !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                completion(.failure(AnswerError.emptyAnswer))
                return
            }
            completion(.success(result))
        }.resume()
    }

    // MARK: - Cloud quota (license server proxy)

    /// Answers through the Screen Q&A server's DeepSeek proxy using the
    /// anonymous per-machine cloud account (no DSH, no user API key).
    private func cloudAnswer(question: String, retried: Bool = false,
                             completion: @escaping (Result<AnswerResult, Error>) -> Void) {
        let store = SettingsStore.shared
        DispatchQueue.global(qos: .userInitiated).async {
            let token: String
            do {
                token = try CloudAccount.shared.token(forceRefresh: retried)
            } catch {
                completion(.failure(error))
                return
            }
            let endpoint = CloudAccount.shared.serverAddress + "/v1/chat/completions"
            self.sampleAnswer(question: question, bearer: token, endpoint: endpoint,
                              model: store.model, samples: store.samples,
                              source: "云端额度 · \(store.model)") { result in
                if case .failure(AnswerError.http(401, _)) = result, !retried {
                    CloudAccount.shared.invalidateToken()
                    self.cloudAnswer(question: question, retried: true, completion: completion)
                    return
                }
                completion(result.mapError { self.friendlyCloudError($0) })
            }
        }
    }

    private func friendlyCloudError(_ error: Error) -> Error {
        guard case AnswerError.http(let code, let body) = error else { return error }
        if code == 402 || code == 429, body.contains("额度") {
            return AnswerError.cloudQuota(
                "云端今日额度已用完，明天会自动恢复；也可以在「设置」里改用 DSH 本地桥或自己的 API Key。")
        }
        return error
    }

    func testCloud(completion: @escaping (Result<String, Error>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let summary = try CloudAccount.shared.quotaSummary()
                completion(.success(summary))
            } catch {
                completion(.failure(error))
            }
        }
    }

    func testCurrentBackend(completion: @escaping (Result<String, Error>) -> Void) {
        switch SettingsStore.shared.backend {
        case .bridge: bridgeHealth(completion: completion)
        case .cloud: testCloud(completion: completion)
        case .apiKey: testApiKey(completion: completion)
        }
    }

    /// Runs `samples` independent chat requests and majority-votes the answers.
    private func sampleAnswer(question: String, bearer: String, endpoint: String,
                              model: String, samples: Int, source: String,
                              completion: @escaping (Result<AnswerResult, Error>) -> Void) {
        let started = Date()
        let lock = NSLock()
        var texts: [String] = []
        var firstError: Error?
        let group = DispatchGroup()

        for _ in 0..<max(1, samples) {
            group.enter()
            requestChat(apiKey: bearer, model: model, question: question, endpoint: endpoint) { result in
                lock.lock()
                switch result {
                case .success(let text): texts.append(text)
                case .failure(let error): if firstError == nil { firstError = error }
                }
                lock.unlock()
                group.leave()
            }
        }

        group.notify(queue: .global(qos: .userInitiated)) {
            lock.lock()
            let collected = texts
            lock.unlock()
            guard !collected.isEmpty else {
                completion(.failure(firstError ?? AnswerError.emptyAnswer))
                return
            }

            let parsed = collected.map { AnswerParsing.parse($0) }
            let votes = parsed.map { AnswerParsing.normalize($0.answer) }.filter { !$0.isEmpty }
            var counts: [String: Int] = [:]
            for vote in votes { counts[vote, default: 0] += 1 }
            let top = counts.max { $0.value < $1.value }
            let answer = top?.key ?? ""
            let agreement = Double(top?.value ?? 0) / Double(collected.count)
            let confidence: String
            if answer.isEmpty {
                confidence = "存疑"
            } else if agreement >= 0.999 {
                confidence = "高"
            } else if agreement >= 0.6 {
                confidence = "中"
            } else {
                confidence = "存疑"
            }
            completion(.success(AnswerResult(
                answer: answer,
                fill: parsed.first?.fill ?? "",
                confidence: confidence,
                agreement: agreement,
                elapsed: Date().timeIntervalSince(started),
                reasoning: parsed.first?.reasoning ?? "",
                source: "\(source) · \(collected.count) 次采样"
            )))
        }
    }

    // MARK: - Direct DeepSeek API

    private func directAnswer(question: String, completion: @escaping (Result<AnswerResult, Error>) -> Void) {
        let store = SettingsStore.shared
        let key = store.apiKey
        guard !key.isEmpty else {
            completion(.failure(AnswerError.notConfigured))
            return
        }
        let model = store.model
        let samples = store.samples
        let started = Date()

        let lock = NSLock()
        var texts: [String] = []
        var firstError: Error?
        let group = DispatchGroup()

        for _ in 0..<samples {
            group.enter()
            requestChat(apiKey: key, model: model, question: question) { result in
                lock.lock()
                switch result {
                case .success(let text): texts.append(text)
                case .failure(let error): if firstError == nil { firstError = error }
                }
                lock.unlock()
                group.leave()
            }
        }

        group.notify(queue: .global(qos: .userInitiated)) {
            lock.lock()
            let collected = texts
            lock.unlock()
            guard !collected.isEmpty else {
                completion(.failure(firstError ?? AnswerError.emptyAnswer))
                return
            }

            let parsed = collected.map { AnswerParsing.parse($0) }
            let votes = parsed.map { AnswerParsing.normalize($0.answer) }.filter { !$0.isEmpty }
            var counts: [String: Int] = [:]
            for vote in votes { counts[vote, default: 0] += 1 }
            let top = counts.max { $0.value < $1.value }
            let answer = top?.key ?? ""
            let agreement = collected.isEmpty ? 0 : Double(top?.value ?? 0) / Double(collected.count)
            let confidence: String
            if answer.isEmpty {
                confidence = "存疑"
            } else if agreement >= 0.999 {
                confidence = "高"
            } else if agreement >= 0.6 {
                confidence = "中"
            } else {
                confidence = "存疑"
            }
            let result = AnswerResult(
                answer: answer,
                fill: parsed.first?.fill ?? "",
                confidence: confidence,
                agreement: agreement,
                elapsed: Date().timeIntervalSince(started),
                reasoning: parsed.first?.reasoning ?? "",
                source: "DeepSeek API · \(model) · \(collected.count) 次采样"
            )
            completion(.success(result))
        }
    }

    private func requestChat(apiKey: String, model: String, question: String,
                             endpoint: String = "https://api.deepseek.com/chat/completions",
                             completion: @escaping (Result<String, Error>) -> Void) {
        guard let url = URL(string: endpoint) else {
            completion(.failure(AnswerError.badURL(endpoint)))
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        let body: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": AnswerPrompts.system],
                ["role": "user", "content": question]
            ],
            "temperature": 0.7,
            "max_tokens": 2048,
            "stream": false
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)

        session.dataTask(with: request) { data, response, error in
            if let error = error {
                completion(.failure(AnswerError.network(error.localizedDescription)))
                return
            }
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            if statusCode != 200 {
                let text = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                completion(.failure(AnswerError.http(statusCode, String(text.prefix(400)))))
                return
            }
            guard let data = data,
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let choices = object["choices"] as? [[String: Any]],
                  let message = choices.first?["message"] as? [String: Any],
                  let content = message["content"] as? String else {
                completion(.failure(AnswerError.emptyAnswer))
                return
            }
            completion(.success(content))
        }.resume()
    }
}

enum AnswerPrompts {
    static let system = """
    你是一个严谨的答题助手。请解答用户给出的题目。
    要求：
    1. 先单独一行输出「## 最终答案」，下一行给出最终答案；选择题只写选项字母，填空题写应填入的内容。
    2. 再输出「## 推理」，简要说明关键步骤。
    3. 不要输出客套话，不要重复题目。
    """
}

enum AnswerParsing {
    struct Parsed {
        var answer: String
        var fill: String
        var reasoning: String
    }

    static func parse(_ text: String) -> Parsed {
        let lines = text.components(separatedBy: .newlines)
        var answer = ""
        var fill = ""

        for (index, rawLine) in lines.enumerated() {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.contains("最终答案") || line.lowercased().contains("final answer") {
                let inline = inlineValue(line)
                if !inline.isEmpty {
                    answer = inline
                } else if index + 1 < lines.count {
                    answer = lines[index + 1].trimmingCharacters(in: .whitespaces)
                }
                break
            }
        }

        if answer.isEmpty {
            // Fall back to the last non-empty line.
            answer = lines.reversed().first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }?
                .trimmingCharacters(in: .whitespaces) ?? ""
        }
        answer = cleanup(answer)

        // The value to type into a blank is the answer without a leading option letter.
        let stripped = answer.replacingOccurrences(of: #"^[A-Fa-f][\.、\)．:：]\s*"#, with: "", options: .regularExpression)
        fill = stripped

        var reasoning = text
        if let range = text.range(of: "## 推理") {
            reasoning = String(text[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return Parsed(answer: answer, fill: fill, reasoning: reasoning)
    }

    static func normalize(_ answer: String) -> String {
        let trimmed = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        let upper = trimmed.uppercased()
        // A single option letter (e.g. "B") is a vote key of its own.
        if upper.count == 1, "ABCDEF".contains(upper) { return upper }
        return trimmed
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "`", with: "")
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines
                .union(CharacterSet(charactersIn: "。．.，,；;：:")))
    }

    private static func inlineValue(_ line: String) -> String {
        var value = line
        for marker in ["## 最终答案", "**最终答案**", "【最终答案】", "最终答案"] {
            if let range = value.range(of: marker) {
                value = String(value[range.upperBound...])
                break
            }
        }
        value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        value = value.trimmingCharacters(in: CharacterSet(charactersIn: ":：*【】` ").union(.whitespaces))
        return cleanup(value)
    }

    private static func cleanup(_ value: String) -> String {
        value
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "`", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
