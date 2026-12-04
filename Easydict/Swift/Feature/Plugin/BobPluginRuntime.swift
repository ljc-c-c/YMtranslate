//
//  Copyright © 2026 izual. All rights reserved.
//

import Foundation
import JavaScriptCore
import os

// MARK: - BobPluginError

/// An error reported by a plugin (`{error: {type, message}}`) or by the plugin host.
struct BobPluginError: LocalizedError {
    let type: String
    let message: String

    var errorDescription: String? {
        message
    }
}

// MARK: - BobPluginRuntime

/// Runs one Bob-format plugin (`info.json` + `main.js`) in its own JavaScriptCore context.
///
/// All JavaScript runs on a private serial queue. Network, file, timer and WebSocket work is done
/// natively and answered by id through the prelude's `__dispatch` / `__wsEvent`, so no JavaScript
/// object is retained across threads. Depends only on Foundation and JavaScriptCore, so it can be
/// compiled and tested on its own.
final class BobPluginRuntime {
    // MARK: Lifecycle

    /// Loads the prelude and the plugin's main script.
    /// - Parameters:
    ///   - info: The parsed `info.json`, exposed as `$info`.
    ///   - options: Option values by identifier, exposed as `$option`.
    init(
        pluginDirectory: URL,
        sandboxDirectory: URL,
        info: [String: Any],
        options: [String: Any],
        logger: @escaping Logger
    ) throws {
        self.pluginDirectory = pluginDirectory
        self.sandboxDirectory = sandboxDirectory
        self.logger = logger
        let identifier = info["identifier"] as? String ?? pluginDirectory.lastPathComponent
        self.queue = DispatchQueue(label: "BobPlugin.\(identifier)")

        var loadError: Error?
        queue.sync {
            do {
                try load(info: info, options: options)
            } catch {
                loadError = error
            }
        }
        if let loadError {
            throw loadError
        }
    }

    deinit {
        httpTasks.values.forEach { $0.cancel() }
        sockets.values.forEach { $0.session?.invalidateAndCancel() }
    }

    // MARK: Internal

    typealias Logger = (_ level: String, _ message: String) -> ()

    let pluginDirectory: URL
    let sandboxDirectory: URL

    /// Whether the plugin defines a function (global or exported) with this name.
    func hasFunction(_ name: String) -> Bool {
        queue.sync {
            context?.objectForKeyedSubscript("__has")?.call(withArguments: [name])?.toBool() ?? false
        }
    }

    /// Calls a synchronous plugin function such as `supportLanguages()` or `pluginTimeoutInterval()`.
    func callSync(_ name: String) -> Any? {
        queue.sync {
            guard let value = context?.objectForKeyedSubscript("__callSync")?.call(withArguments: [name]),
                  value.isString, let json = value.toString() else { return nil }
            return try? JSONSerialization.jsonObject(with: Data(json.utf8), options: [.fragmentsAllowed])
        }
    }

    /// Calls `translate` / `ocr` / `tts` (with `query`) or `pluginValidate` and waits for its completion.
    /// - Returns: The completion object, e.g. `["result": ...]`. A `{error: ...}` completion is thrown.
    func invoke(
        _ name: String,
        query: [String: Any] = [:],
        timeout: TimeInterval = 60,
        onStream: (([String: Any]) -> ())? = nil
    ) async throws
        -> [String: Any] {
        try Task.checkCancellation()
        let callId = UUID().uuidString
        let queryData = try JSONSerialization.data(withJSONObject: query)
        let queryJSON = String(data: queryData, encoding: .utf8) ?? "{}"
        let isCancelled = OSAllocatedUnfairLock(initialState: false)

        let value: Any = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Any, Error>) in
                queue.async { [self] in
                    guard !isCancelled.withLock({ $0 }) else {
                        continuation.resume(throwing: CancellationError())
                        return
                    }
                    guard let context else {
                        continuation.resume(throwing: BobPluginError(type: "unknown", message: "Plugin is not loaded"))
                        return
                    }
                    pending[callId] = Pending(continuation: continuation, onStream: onStream)
                    context.objectForKeyedSubscript("__invoke")?.call(withArguments: [callId, name, queryJSON])
                    guard pending[callId] != nil else { return }
                    queue.asyncAfter(deadline: .now() + timeout) { [weak self] in
                        self?.cancelCall(callId, with: BobPluginError(
                            type: "network",
                            message: "The plugin did not respond within \(Int(timeout)) seconds"
                        ))
                    }
                }
            }
        } onCancel: { [weak self] in
            isCancelled.withLock { $0 = true }
            self?.queue.async { [weak self] in
                self?.cancelCall(callId, with: CancellationError())
            }
        }

        try Task.checkCancellation()
        guard let object = value as? [String: Any] else {
            throw BobPluginError(type: "api", message: "The plugin returned no result")
        }
        if let error = object["error"] as? [String: Any] {
            throw BobPluginError(
                type: error["type"] as? String ?? "unknown",
                message: error["message"] as? String ?? "Unknown plugin error"
            )
        }
        return object
    }

    /// Stops pending work; the runtime cannot be used afterwards.
    func invalidate() {
        queue.async { [self] in
            httpTasks.values.forEach { $0.cancel() }
            httpTasks.removeAll()
            sockets.values.forEach { $0.session?.invalidateAndCancel() }
            sockets.removeAll()
            activeTimers.removeAll()
            for callId in Array(pending.keys) {
                finish(callId, .failure(CancellationError()))
            }
            context = nil
        }
    }

    // MARK: Private

    private struct Pending {
        let continuation: CheckedContinuation<Any, Error>
        let onStream: (([String: Any]) -> ())?
    }

    private let queue: DispatchQueue
    private let logger: Logger
    private let session = URLSession(configuration: .default)

    // State below is only touched on `queue`.
    private var context: JSContext?
    private var lastException: String?
    private var pending: [String: Pending] = [:]
    private var httpTasks: [String: URLSessionTask] = [:]
    private var activeTimers = Set<String>()
    private var sockets: [String: SocketBox] = [:]

    // MARK: Loading

    private func load(info: [String: Any], options: [String: Any]) throws {
        guard let context = JSContext() else {
            throw BobPluginError(type: "unknown", message: "Cannot create a JavaScript context")
        }
        self.context = context
        context.name = "Plugin \(info["identifier"] as? String ?? "")"
        context.exceptionHandler = { [weak self] _, exception in
            let message = exception?.toString() ?? "Unknown error"
            let stack = exception?.objectForKeyedSubscript("stack")?.toString() ?? ""
            self?.lastException = message
            self?.logger("error", "JavaScript exception: \(message)\n\(stack)")
        }
        installNativeBridge(in: context)

        context.evaluateScript(BobPluginPrelude.source, withSourceURL: URL(string: "ymtranslate://prelude.js"))
        if let lastException {
            throw BobPluginError(type: "unknown", message: "Plugin host failed to start: \(lastException)")
        }
        context.objectForKeyedSubscript("__setup")?.call(withArguments: [info, options])

        let mainFile = info["main"] as? String ?? "main.js"
        let mainURL = pluginDirectory.appendingPathComponent(mainFile)
        guard let source = try? String(contentsOf: mainURL, encoding: .utf8) else {
            throw BobPluginError(type: "param", message: "\(mainFile) is missing in the plugin")
        }
        lastException = nil
        context.evaluateScript(source, withSourceURL: mainURL)
        if let lastException {
            throw BobPluginError(type: "param", message: "\(mainFile) failed to load: \(lastException)")
        }
    }

    // MARK: Native Bridge

    private func installNativeBridge(in context: JSContext) {
        guard let native = JSValue(newObjectIn: context) else { return }
        func set(_ name: String, _ block: Any) {
            native.setObject(block, forKeyedSubscript: name as NSString)
        }

        let log: @convention(block) (String, String) -> () = { [weak self] level, message in
            self?.logger(level, message)
        }
        set("log", log)

        let http: @convention(block) (String, String, Bool) -> () = { [weak self] id, json, stream in
            self?.performHTTP(id: id, json: json, stream: stream)
        }
        set("http", http)

        let httpCancel: @convention(block) (String) -> () = { [weak self] id in
            self?.httpTasks.removeValue(forKey: id)?.cancel()
        }
        set("httpCancel", httpCancel)

        let setTimer: @convention(block) (String, Double, Bool) -> () = { [weak self] id, milliseconds, repeats in
            self?.activeTimers.insert(id)
            self?.scheduleTimer(id: id, milliseconds: milliseconds, repeats: repeats)
        }
        set("setTimer", setTimer)

        let clearTimer: @convention(block) (String) -> () = { [weak self] id in
            self?.activeTimers.remove(id)
        }
        set("clearTimer", clearTimer)

        let file: @convention(block) (String, String) -> String = { [weak self] operation, json in
            self?.performFileOperation(operation, json: json) ?? #"{"error":"unavailable"}"#
        }
        set("file", file)

        let readPluginFile: @convention(block) (String) -> JSValue? = { [weak self] path in
            let current = JSContext.current()
            guard let self, let url = try? resolveFilePath("/" + path, writable: false),
                  let text = try? String(contentsOf: url, encoding: .utf8) else {
                return JSValue(nullIn: current)
            }
            return JSValue(object: text, in: current)
        }
        set("readPluginFile", readPluginFile)

        let complete: @convention(block) (String, String) -> () = { [weak self] callId, json in
            let object = (try? JSONSerialization.jsonObject(with: Data(json.utf8), options: [.fragmentsAllowed])) ??
                NSNull()
            self?.finish(callId, .success(object))
        }
        set("complete", complete)

        let stream: @convention(block) (String, String) -> () = { [weak self] callId, json in
            guard let object = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
            else { return }
            self?.pending[callId]?.onStream?(object)
        }
        set("stream", stream)

        let wsCreate: @convention(block) (String, String) -> () = { [weak self] id, json in
            self?.createSocket(id: id, json: json)
        }
        set("wsCreate", wsCreate)

        let wsOpen: @convention(block) (String) -> () = { [weak self] id in
            self?.openSocket(id: id)
        }
        set("wsOpen", wsOpen)

        let wsSendString: @convention(block) (String, String) -> () = { [weak self] id, text in
            self?.sendSocket(id: id, message: .string(text))
        }
        set("wsSendString", wsSendString)

        let wsSendData: @convention(block) (String, String) -> () = { [weak self] id, base64 in
            self?.sendSocket(id: id, message: .data(Data(base64Encoded: base64) ?? Data()))
        }
        set("wsSendData", wsSendData)

        let wsClose: @convention(block) (String, Int) -> () = { [weak self] id, code in
            let closeCode = URLSessionWebSocketTask.CloseCode(rawValue: code) ?? .normalClosure
            self?.sockets[id]?.task?.cancel(with: closeCode, reason: nil)
        }
        set("wsClose", wsClose)

        let wsPing: @convention(block) (String) -> () = { [weak self] id in
            self?.sockets[id]?.task?.sendPing { error in
                self?.queue.async {
                    if error == nil { self?.socketEvent(id, "pong", NSNull()) }
                }
            }
        }
        set("wsPing", wsPing)

        context.setObject(native, forKeyedSubscript: "__native" as NSString)
    }

    private func dispatch(_ id: String, _ payload: Any, keep: Bool = false) {
        context?.objectForKeyedSubscript("__dispatch")?.call(withArguments: [id, payload, keep])
    }

    private func finish(_ callId: String, _ result: Result<Any, Error>) {
        guard let pending = pending.removeValue(forKey: callId) else { return }
        pending.continuation.resume(with: result)
    }

    private func cancelCall(_ callId: String, with error: Error) {
        guard pending[callId] != nil else { return }
        // Signal listeners may synchronously complete the plugin call.
        finish(callId, .failure(error))
        context?.objectForKeyedSubscript("__cancel")?.call(withArguments: [callId])
    }

    // MARK: Timers

    private func scheduleTimer(id: String, milliseconds: Double, repeats: Bool) {
        queue.asyncAfter(deadline: .now() + max(milliseconds, 0) / 1000) { [weak self] in
            guard let self, activeTimers.contains(id) else { return }
            if !repeats {
                activeTimers.remove(id)
            }
            dispatch(id, NSNull(), keep: repeats)
            if repeats, activeTimers.contains(id) {
                scheduleTimer(id: id, milliseconds: milliseconds, repeats: true)
            }
        }
    }

    // MARK: HTTP

    private func performHTTP(id: String, json: String, stream: Bool) {
        guard let object = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              let urlString = object["url"] as? String,
              let url = URL(string: urlString)
              ?? URL(string: urlString.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")
        else {
            let payload: [String: Any] = ["type": "done", "statusCode": 0, "error": "Invalid request URL"]
            dispatch(id, payload)
            return
        }

        var request = URLRequest(url: url, timeoutInterval: object["timeout"] as? Double ?? 60)
        request.httpMethod = object["method"] as? String ?? "GET"
        for (key, value) in object["header"] as? [String: Any] ?? [:] {
            request.setValue("\(value)", forHTTPHeaderField: key)
        }
        if let files = object["files"] as? [[String: Any]] {
            let boundary = "YMPluginBoundary-\(UUID().uuidString)"
            request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
            request.httpBody = multipartBody(
                boundary: boundary,
                fields: object["fields"] as? [String: String] ?? [:],
                files: files
            )
        } else if let base64 = object["bodyBase64"] as? String {
            request.httpBody = Data(base64Encoded: base64)
        } else if let text = object["bodyText"] as? String {
            request.httpBody = Data(text.utf8)
        }

        if stream {
            startStream(id: id, request: request)
            return
        }

        let task = session.dataTask(with: request) { [weak self] data, response, error in
            self?.queue.async {
                guard let self else { return }
                self.httpTasks.removeValue(forKey: id)
                self.dispatch(id, self.responsePayload(response, data: data, error: error))
            }
        }
        httpTasks[id] = task
        task.resume()
    }

    private func startStream(id: String, request: URLRequest) {
        let delegate = StreamDelegate(
            onChunk: { [weak self] data in
                self?.queue.async {
                    self?.dispatch(id, ["type": "chunk", "base64": data.base64EncodedString()], keep: true)
                }
            },
            onComplete: { [weak self] response, error in
                self?.queue.async {
                    guard let self else { return }
                    self.httpTasks.removeValue(forKey: id)
                    var payload = self.responsePayload(response, data: nil, error: error)
                    payload["type"] = "done"
                    self.dispatch(id, payload)
                }
            }
        )
        let streamSession = URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)
        let task = streamSession.dataTask(with: request)
        httpTasks[id] = task
        task.resume()
        streamSession.finishTasksAndInvalidate()
    }

    private func responsePayload(_ response: URLResponse?, data: Data?, error: Error?) -> [String: Any] {
        var payload: [String: Any] = [:]
        if let http = response as? HTTPURLResponse {
            payload["statusCode"] = http.statusCode
            var headers: [String: String] = [:]
            for (key, value) in http.allHeaderFields {
                headers["\(key)"] = "\(value)"
            }
            payload["headers"] = headers
        } else {
            payload["statusCode"] = 0
        }
        if let response {
            payload["url"] = response.url?.absoluteString ?? ""
            payload["mime"] = response.mimeType ?? ""
            payload["expectedLength"] = response.expectedContentLength
            if let encoding = response.textEncodingName { payload["encoding"] = encoding }
            if let filename = response.suggestedFilename { payload["suggestedFilename"] = filename }
        }
        if let data {
            payload["bodyBase64"] = data.base64EncodedString()
        }
        if let error {
            let nsError = error as NSError
            payload["error"] = nsError.localizedDescription
            payload["errorCode"] = nsError.code
            payload["errorDomain"] = nsError.domain
        }
        return payload
    }

    private func multipartBody(boundary: String, fields: [String: String], files: [[String: Any]]) -> Data {
        var body = Data()
        func append(_ string: String) { body.append(Data(string.utf8)) }
        for (name, value) in fields {
            append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n")
        }
        for file in files {
            let name = file["name"] as? String ?? "file"
            let filename = file["filename"] as? String ?? name
            let contentType = file["contentType"] as? String ?? "application/octet-stream"
            append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"; filename=\"\(filename)\"\r\n")
            append("Content-Type: \(contentType)\r\n\r\n")
            body.append(Data(base64Encoded: file["base64"] as? String ?? "") ?? Data())
            append("\r\n")
        }
        append("--\(boundary)--\r\n")
        return body
    }

    // MARK: Files

    /// `/...` is the plugin folder (read-only), `$sandbox/...` the plugin's private writable folder.
    private func resolveFilePath(_ path: String, writable: Bool) throws -> URL {
        let base: URL
        let relative: String
        if path.hasPrefix("$sandbox") {
            base = sandboxDirectory
            relative = String(path.dropFirst("$sandbox".count))
        } else if path.hasPrefix("/") {
            guard !writable else { throw BobPluginError(type: "param", message: "The plugin folder is read-only") }
            base = pluginDirectory
            relative = path
        } else {
            throw BobPluginError(type: "param", message: "Path must start with / or $sandbox/")
        }
        let root = base.standardizedFileURL.path
        let url = base.appendingPathComponent(relative).standardizedFileURL
        guard url.path == root || url.path.hasPrefix(root + "/") else {
            throw BobPluginError(type: "param", message: "Path is outside the plugin folders")
        }
        return url
    }

    private func performFileOperation(_ operation: String, json: String) -> String {
        let args = (try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]) ?? [:]
        let fileManager = FileManager.default
        var value: Any = NSNull()
        var errorMessage: String?
        do {
            switch operation {
            case "read":
                let url = try resolveFilePath(args["path"] as? String ?? "", writable: false)
                value = try Data(contentsOf: url).base64EncodedString()
            case "write":
                let url = try resolveFilePath(args["path"] as? String ?? "", writable: true)
                try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try (Data(base64Encoded: args["base64"] as? String ?? "") ?? Data()).write(to: url, options: .atomic)
                value = true
            case "delete":
                try fileManager.removeItem(at: resolveFilePath(args["path"] as? String ?? "", writable: true))
                value = true
            case "list":
                let url = try resolveFilePath(args["path"] as? String ?? "", writable: false)
                value = try fileManager.contentsOfDirectory(atPath: url.path)
            case "copy", "move":
                let source = try resolveFilePath(args["src"] as? String ?? "", writable: operation == "move")
                let destination = try resolveFilePath(args["dst"] as? String ?? "", writable: true)
                try fileManager.createDirectory(
                    at: destination.deletingLastPathComponent(), withIntermediateDirectories: true
                )
                if operation == "copy" {
                    try fileManager.copyItem(at: source, to: destination)
                } else {
                    try fileManager.moveItem(at: source, to: destination)
                }
                value = true
            case "mkdir":
                let url = try resolveFilePath(args["path"] as? String ?? "", writable: true)
                try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
                value = true
            case "exists":
                let url = try resolveFilePath(args["path"] as? String ?? "", writable: false)
                value = fileManager.fileExists(atPath: url.path)
            case "isDirectory":
                let url = try resolveFilePath(args["path"] as? String ?? "", writable: false)
                var isDirectory: ObjCBool = false
                value = fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
            default:
                throw BobPluginError(type: "param", message: "Unknown file operation \(operation)")
            }
        } catch {
            errorMessage = error.localizedDescription
            value = operation == "read" || operation == "list" ? NSNull() : false
        }
        var result: [String: Any] = ["value": value]
        if let errorMessage { result["error"] = errorMessage }
        let data = (try? JSONSerialization.data(withJSONObject: result, options: [.fragmentsAllowed])) ?? Data()
        return String(data: data, encoding: .utf8) ?? "{}"
    }
}

// MARK: - BobPluginRuntime + WebSocket

extension BobPluginRuntime {
    private func socketEvent(_ id: String, _ type: String, _ payload: Any) {
        context?.objectForKeyedSubscript("__wsEvent")?.call(withArguments: [id, type, payload])
    }

    private func createSocket(id: String, json: String) {
        guard let object = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              let url = URL(string: object["url"] as? String ?? "") else {
            socketEvent(id, "error", "Invalid WebSocket URL")
            socketEvent(id, "close", ["code": 1006, "reason": "Invalid URL"])
            return
        }
        var request = URLRequest(url: url, timeoutInterval: object["timeout"] as? Double ?? 60)
        for (key, value) in object["header"] as? [String: Any] ?? [:] {
            request.setValue("\(value)", forHTTPHeaderField: key)
        }

        let box = SocketBox()
        box.onOpen = { [weak self] in
            self?.queue.async { self?.socketEvent(id, "open", NSNull()) }
        }
        box.onClose = { [weak self] code, reason in
            self?.queue.async { self?.closeSocket(id: id, code: code, reason: reason) }
        }
        box.onError = { [weak self] message in
            self?.queue.async {
                guard self?.sockets[id]?.closed == false else { return }
                self?.socketEvent(id, "error", message)
            }
        }
        let socketSession = URLSession(configuration: .default, delegate: box, delegateQueue: nil)
        box.session = socketSession
        box.task = socketSession.webSocketTask(with: request)
        sockets[id] = box
    }

    private func openSocket(id: String) {
        guard let box = sockets[id] else { return }
        box.task?.resume()
        receiveSocket(id: id)
    }

    private func receiveSocket(id: String) {
        sockets[id]?.task?.receive { [weak self] result in
            self?.queue.async {
                guard let self, let box = self.sockets[id], !box.closed else { return }
                switch result {
                case let .success(.string(text)):
                    self.socketEvent(id, "string", text)
                    self.receiveSocket(id: id)
                case let .success(.data(data)):
                    self.socketEvent(id, "data", data.base64EncodedString())
                    self.receiveSocket(id: id)
                case .success:
                    self.receiveSocket(id: id)
                case let .failure(error):
                    self.socketEvent(id, "error", error.localizedDescription)
                    let code = box.task?.closeCode.rawValue ?? 1006
                    self.closeSocket(id: id, code: code == 0 ? 1006 : code, reason: error.localizedDescription)
                }
            }
        }
    }

    private func sendSocket(id: String, message: URLSessionWebSocketTask.Message) {
        sockets[id]?.task?.send(message) { [weak self] error in
            guard let error else { return }
            self?.queue.async { self?.socketEvent(id, "error", error.localizedDescription) }
        }
    }

    private func closeSocket(id: String, code: Int, reason: String) {
        guard let box = sockets[id], !box.closed else { return }
        box.closed = true
        socketEvent(id, "close", ["code": code, "reason": reason])
        sockets.removeValue(forKey: id)
        box.session?.invalidateAndCancel()
    }
}

// MARK: - StreamDelegate

/// Forwards response body chunks of a streaming request.
private final class StreamDelegate: NSObject, URLSessionDataDelegate {
    // MARK: Lifecycle

    init(onChunk: @escaping (Data) -> (), onComplete: @escaping (URLResponse?, Error?) -> ()) {
        self.onChunk = onChunk
        self.onComplete = onComplete
    }

    // MARK: Internal

    func urlSession(_: URLSession, dataTask _: URLSessionDataTask, didReceive data: Data) {
        onChunk(data)
    }

    func urlSession(_: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        onComplete(task.response, error)
    }

    // MARK: Private

    private let onChunk: (Data) -> ()
    private let onComplete: (URLResponse?, Error?) -> ()
}

// MARK: - SocketBox

/// Holds one WebSocket task and relays its lifecycle callbacks.
private final class SocketBox: NSObject, URLSessionWebSocketDelegate {
    var session: URLSession?
    var task: URLSessionWebSocketTask?
    var closed = false
    var onOpen: () -> () = {}
    var onClose: (Int, String) -> () = { _, _ in }
    var onError: (String) -> () = { _ in }

    func urlSession(_: URLSession, webSocketTask _: URLSessionWebSocketTask, didOpenWithProtocol _: String?) {
        onOpen()
    }

    func urlSession(
        _: URLSession,
        webSocketTask _: URLSessionWebSocketTask,
        didCloseWith closeCode: URLSessionWebSocketTask.CloseCode,
        reason: Data?
    ) {
        onClose(closeCode.rawValue, reason.flatMap { String(data: $0, encoding: .utf8) } ?? "")
    }

    func urlSession(_: URLSession, task _: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            onError(error.localizedDescription)
            onClose(1006, error.localizedDescription)
        }
    }
}
