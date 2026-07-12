import Foundation

actor PythonRunner {
    static let shared = PythonRunner()

    private init() {}

    private static var devProjectRoot: String {
        if let env = ProcessInfo.processInfo.environment["POST_IN_X_DEV_ROOT"] {
            return env
        }
        let cwd = FileManager.default.currentDirectoryPath
        if cwd.hasSuffix("/app") {
            return (cwd as NSString).deletingLastPathComponent
        }
        return cwd
    }

    private var bundledResourcesURL: URL? {
        let resources = Bundle.main.bundleURL
            .appendingPathComponent("Contents/Resources", isDirectory: true)
        let fm = FileManager.default
        let pythonAtBundle = resources.appendingPathComponent("python/bin/python3").path
        return fm.fileExists(atPath: pythonAtBundle) ? resources : nil
    }

    private var pythonPath: String {
        if let envPath = ProcessInfo.processInfo.environment["POST_IN_X_PYTHON"] {
            return envPath
        }
        if let res = bundledResourcesURL {
            return res.appendingPathComponent("python/bin/python3").path
        }
        return "\(Self.devProjectRoot)/venv/bin/python"
    }

    private var scriptsDir: String {
        if let envDir = ProcessInfo.processInfo.environment["POST_IN_X_SCRIPTS"] {
            return envDir
        }
        if let res = bundledResourcesURL {
            return res.appendingPathComponent("scripts").path
        }
        return Self.devProjectRoot
    }

    private var extraEnv: [String: String] {
        var env: [String: String] = [:]
        let inheritedPath = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        let home = ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()
        env["HOME"] = home
        env["PATH"] = "\(home)/.local/bin:\(home)/bin:/opt/homebrew/bin:/usr/local/bin:\(inheritedPath)"

        guard let res = bundledResourcesURL else { return env }
        env["PYTHONPATH"] = res.appendingPathComponent("site-packages").path
        env["PLAYWRIGHT_BROWSERS_PATH"] = res.appendingPathComponent("playwright-browsers").path
        return env
    }

    func generateCaptions(
        type: PresetType,
        brainDump: String,
        links: [String],
        remarks: String,
        model: ModelChoice,
        previous: [String]? = nil,
        mediaHint: String? = nil
    ) async throws -> CaptionsResult {
        var args: [String] = [
            "--type", type.rawValue,
            "--topic", brainDump,
            "--count", "3",
            "--model", model.rawValue,
        ]
        if !remarks.isEmpty {
            args.append(contentsOf: ["--remarks", remarks])
        }
        if !links.isEmpty {
            args.append("--links")
            args.append(contentsOf: links)
        }
        if let previous, !previous.isEmpty,
           let jsonData = try? JSONSerialization.data(withJSONObject: previous),
           let jsonString = String(data: jsonData, encoding: .utf8) {
            args.append(contentsOf: ["--previous", jsonString])
        }
        if let mediaHint, !mediaHint.isEmpty {
            args.append(contentsOf: ["--media-hint", mediaHint])
        }
        let json = try await runScript(name: "gen_captions.py", args: args)
        return try decode(json: json, as: CaptionsResult.self, requireSuccess: true)
    }

    func generateThreads(
        type: PresetType,
        brainDump: String,
        links: [String],
        remarks: String,
        model: ModelChoice,
        previous: [[String]]? = nil,
        mediaHint: String? = nil
    ) async throws -> ThreadCaptionsResult {
        var args: [String] = [
            "--type", type.rawValue,
            "--topic", brainDump,
            "--count", "3",
            "--model", model.rawValue,
            "--mode", "thread",
        ]
        if !remarks.isEmpty {
            args.append(contentsOf: ["--remarks", remarks])
        }
        if !links.isEmpty {
            args.append("--links")
            args.append(contentsOf: links)
        }
        if let previous, !previous.isEmpty,
           let jsonData = try? JSONSerialization.data(withJSONObject: previous),
           let jsonString = String(data: jsonData, encoding: .utf8) {
            args.append(contentsOf: ["--previous", jsonString])
        }
        if let mediaHint, !mediaHint.isEmpty {
            args.append(contentsOf: ["--media-hint", mediaHint])
        }
        let json = try await runScript(name: "gen_captions.py", args: args)
        return try decode(json: json, as: ThreadCaptionsResult.self, requireSuccess: true)
    }

    func postThread(_ tweets: [String], dryRun: Bool = false, mediaPaths: [URL] = []) async throws -> PostResult {
        guard let jsonData = try? JSONSerialization.data(withJSONObject: tweets),
              let jsonString = String(data: jsonData, encoding: .utf8) else {
            throw PythonRunnerError(message: "Failed to serialize thread tweets")
        }
        var args: [String] = ["--thread", jsonString]
        if dryRun {
            args.append("--dry-run")
        }
        if !mediaPaths.isEmpty {
            args.append("--media")
            args.append(contentsOf: mediaPaths.map(\.path))
        }
        let json = try await runScript(name: "post_caption.py", args: args)
        return try decode(json: json, as: PostResult.self, requireSuccess: true)
    }

    func postCaption(_ caption: String, dryRun: Bool = false, mediaPaths: [URL] = []) async throws -> PostResult {
        var args: [String] = ["--caption", caption]
        if dryRun {
            args.append("--dry-run")
        }
        if !mediaPaths.isEmpty {
            args.append("--media")
            args.append(contentsOf: mediaPaths.map(\.path))
        }
        let json = try await runScript(name: "post_caption.py", args: args)
        return try decode(json: json, as: PostResult.self, requireSuccess: true)
    }

    private func runScript(name: String, args: [String]) async throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: pythonPath)
        process.arguments = ["\(scriptsDir)/\(name)"] + args

        var env = ProcessInfo.processInfo.environment
        for (k, v) in extraEnv { env[k] = v }
        process.environment = env

        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr

        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Data, Error>) in
            do {
                try process.run()
            } catch {
                cont.resume(throwing: error)
                return
            }
            DispatchQueue.global(qos: .userInitiated).async {
                process.waitUntilExit()
                let out = stdout.fileHandleForReading.readDataToEndOfFile()
                let err = stderr.fileHandleForReading.readDataToEndOfFile()
                if process.terminationStatus != 0 && out.isEmpty {
                    let msg = String(data: err, encoding: .utf8) ?? "unknown error"
                    cont.resume(throwing: PythonRunnerError(message: "\(name) exited with code \(process.terminationStatus): \(msg.prefix(500))"))
                    return
                }
                cont.resume(returning: out)
            }
        }
    }

    private func decode<T: Decodable>(json: Data, as type: T.Type, requireSuccess: Bool) throws -> T {
        let lines = (String(data: json, encoding: .utf8) ?? "")
            .split(whereSeparator: { $0.isNewline })
            .map { String($0) }
        guard let lastLine = lines.last(where: { $0.hasPrefix("{") }) ?? lines.last,
              let lineData = lastLine.data(using: .utf8) else {
            throw PythonRunnerError(message: "No JSON in script output")
        }
        let decoded = try JSONDecoder().decode(T.self, from: lineData)
        if requireSuccess {
            let mirror = Mirror(reflecting: decoded)
            let success = mirror.children.first(where: { $0.label == "success" })?.value as? Bool ?? false
            if !success {
                let error = mirror.children.first(where: { $0.label == "error" })?.value as? String
                let message = mirror.children.first(where: { $0.label == "message" })?.value as? String
                throw PythonRunnerError(message: [error, message].compactMap { $0 }.joined(separator: ": ").nilIfEmpty ?? "Script failed")
            }
        }
        return decoded
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
