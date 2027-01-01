import Foundation
import Network
import Darwin

/// Lightweight HTTP/1.1 Range Streaming & Media Proxy Server running on iPhone iOS 15.8 (port 49268).
/// Serves:
/// 1. `/local/<token>.mp4` — Local iPhone Photos/Files videos with full `HTTP 206 Partial Content` byte-range support for watchOS AVPlayer.
/// 2. `/proxy?url=<percent-encoded>` — Relays YouTube / TikTok media streams with proper Referer/User-Agent headers so watchOS AVPlayer never hits 403 Forbidden.
final class LocalVideoRelayServer: ObservableObject {
    @Published private(set) var isRunning: Bool = false
    @Published private(set) var localIPAddress: String = "127.0.0.1"
    @Published private(set) var port: UInt16 = WatchBridgeConstants.videoRelayPort

    var onLog: ((String) -> Void)?

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "com.watchbridge.ios15.videorelay", qos: .userInitiated)
    private var registeredFiles: [String: URL] = [:]

    func start() {
        refreshLocalIPAddress()
        queue.async { [weak self] in
            guard let self = self, self.listener == nil else { return }
            do {
                let params = NWParameters.tcp
                params.allowLocalEndpointReuse = true
                let nwPort = NWEndpoint.Port(rawValue: WatchBridgeConstants.videoRelayPort) ?? .any
                let listener = try NWListener(using: params, on: nwPort)
                listener.stateUpdateHandler = { [weak self] state in
                    guard let self = self else { return }
                    if case .ready = state {
                        let actualPort = listener.port?.rawValue ?? WatchBridgeConstants.videoRelayPort
                        DispatchQueue.main.async {
                            self.isRunning = true
                            self.port = actualPort
                        }
                        self.onLog?("Video Relay Server sẵn sàng: http://\(self.localIPAddress):\(actualPort)")
                    }
                }
                listener.newConnectionHandler = { [weak self] conn in
                    self?.handleConnection(conn)
                }
                listener.start(queue: self.queue)
                self.listener = listener
            } catch {
                self.onLog?("Không khởi chạy được Video Relay Server: \(error.localizedDescription)")
            }
        }
    }

    func stop() {
        queue.async { [weak self] in
            self?.listener?.cancel()
            self?.listener = nil
            DispatchQueue.main.async {
                self?.isRunning = false
            }
        }
    }

    /// Registers a local video file and returns its LAN HTTP URL playable on Apple Watch AVPlayer.
    func registerLocalVideo(fileURL: URL) -> String {
        refreshLocalIPAddress()
        let token = UUID().uuidString.prefix(12).lowercased()
        let ext = fileURL.pathExtension.isEmpty ? "mp4" : fileURL.pathExtension.lowercased()
        let key = "\(token).\(ext)"
        queue.async { [weak self] in
            self?.registeredFiles[key] = fileURL
        }
        return "http://\(localIPAddress):\(port)/local/\(key)"
    }

    /// Wraps a remote TikTok / YouTube URL through the iPhone HTTP relay proxy.
    func proxiedStreamURL(for remoteURL: String, referer: String? = nil) -> String {
        refreshLocalIPAddress()
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=?+")
        let encodedURL = remoteURL.addingPercentEncoding(withAllowedCharacters: allowed) ?? remoteURL
        var result = "http://\(localIPAddress):\(port)/proxy?url=\(encodedURL)"
        if let ref = referer, let encodedRef = ref.addingPercentEncoding(withAllowedCharacters: allowed) {
            result += "&ref=\(encodedRef)"
        }
        return result
    }

    func refreshLocalIPAddress() {
        let ip = Self.currentWiFiIPAddress() ?? "127.0.0.1"
        DispatchQueue.main.async {
            self.localIPAddress = ip
        }
    }

    // MARK: - HTTP Connection Handling

    private func handleConnection(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] data, _, _, error in
            guard let self = self, let data = data, error == nil,
                  let requestText = String(data: data, encoding: .utf8) else {
                connection.cancel()
                return
            }
            self.routeRequest(requestText, connection: connection)
        }
    }

    private func routeRequest(_ requestText: String, connection: NWConnection) {
        let lines = requestText.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else {
            connection.cancel()
            return
        }
        let parts = requestLine.components(separatedBy: " ")
        guard parts.count >= 2 else {
            connection.cancel()
            return
        }
        let method = parts[0].uppercased()
        let pathAndQuery = parts[1]

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            if let idx = line.firstIndex(of: ":") {
                let k = line[..<idx].trimmingCharacters(in: .whitespaces).lowercased()
                let v = line[line.index(after: idx)...].trimmingCharacters(in: .whitespaces)
                headers[k] = v
            }
        }

        if pathAndQuery.hasPrefix("/local/") {
            let key = String(pathAndQuery.dropFirst("/local/".count))
            serveLocalFile(key: key, method: method, rangeHeader: headers["range"], connection: connection)
        } else if pathAndQuery.hasPrefix("/proxy?") {
            serveProxyStream(pathAndQuery: pathAndQuery, method: method, rangeHeader: headers["range"], connection: connection)
        } else {
            sendSimpleStatus("404 Not Found", body: "WatchBridge Video Relay", connection: connection)
        }
    }

    private func serveLocalFile(key: String, method: String, rangeHeader: String?, connection: NWConnection) {
        guard let fileURL = registeredFiles[key],
              let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
              let fileSize = (attrs[.size] as? NSNumber)?.int64Value,
              fileSize > 0 else {
            sendSimpleStatus("404 Not Found", body: "File not found", connection: connection)
            return
        }

        let contentType = fileURL.pathExtension.lowercased() == "mov" ? "video/quicktime" : "video/mp4"
        var startByte: Int64 = 0
        var endByte: Int64 = fileSize - 1
        var isPartial = false

        if let rangeHeader = rangeHeader, rangeHeader.hasPrefix("bytes=") {
            let rangeSpec = rangeHeader.dropFirst("bytes=".count).components(separatedBy: "-")
            if let s = Int64(rangeSpec[0]) {
                startByte = max(0, min(s, fileSize - 1))
                isPartial = true
            }
            if rangeSpec.count > 1, !rangeSpec[1].isEmpty, let e = Int64(rangeSpec[1]) {
                endByte = max(startByte, min(e, fileSize - 1))
            }
        }

        // Cap each single response burst to 2MB for snappy AVPlayer scrubbing on Watch
        let maxChunk: Int64 = 2 * 1024 * 1024
        if isPartial && (endByte - startByte + 1) > maxChunk {
            endByte = startByte + maxChunk - 1
        }
        let length = endByte - startByte + 1

        var header = isPartial ? "HTTP/1.1 206 Partial Content\r\n" : "HTTP/1.1 200 OK\r\n"
        header += "Content-Type: \(contentType)\r\n"
        header += "Accept-Ranges: bytes\r\n"
        header += "Content-Length: \(length)\r\n"
        if isPartial {
            header += "Content-Range: bytes \(startByte)-\(endByte)/\(fileSize)\r\n"
        }
        header += "Connection: close\r\n\r\n"

        guard let headerData = header.data(using: .utf8) else {
            connection.cancel()
            return
        }

        if method == "HEAD" {
            connection.send(content: headerData, completion: .contentProcessed { _ in connection.cancel() })
            return
        }

        guard let fh = try? FileHandle(forReadingFrom: fileURL) else {
            connection.cancel()
            return
        }
        defer { try? fh.close() }
        do {
            try fh.seek(toOffset: UInt64(startByte))
            let bodyData = try fh.read(upToCount: Int(length)) ?? Data()
            var response = Data(capacity: headerData.count + bodyData.count)
            response.append(headerData)
            response.append(bodyData)
            connection.send(content: response, completion: .contentProcessed { _ in
                connection.cancel()
            })
        } catch {
            connection.cancel()
        }
    }

    private func serveProxyStream(pathAndQuery: String, method: String, rangeHeader: String?, connection: NWConnection) {
        guard let comps = URLComponents(string: "http://localhost" + pathAndQuery),
              let rawTarget = comps.queryItems?.first(where: { $0.name == "url" })?.value,
              let targetURL = URL(string: rawTarget) else {
            sendSimpleStatus("400 Bad Request", body: "Missing url", connection: connection)
            return
        }
        let referer = comps.queryItems?.first(where: { $0.name == "ref" })?.value

        var req = URLRequest(url: targetURL, timeoutInterval: 20)
        req.httpMethod = method == "HEAD" ? "HEAD" : "GET"
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 15_8 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148", forHTTPHeaderField: "User-Agent")
        if let range = rangeHeader {
            req.setValue(range, forHTTPHeaderField: "Range")
        }
        if let referer = referer {
            req.setValue(referer, forHTTPHeaderField: "Referer")
        }

        let task = URLSession.shared.dataTask(with: req) { data, response, error in
            guard let http = response as? HTTPURLResponse, error == nil else {
                self.sendSimpleStatus("502 Bad Gateway", body: "Relay failed", connection: connection)
                return
            }
            let statusLine = http.statusCode == 206 ? "HTTP/1.1 206 Partial Content\r\n" : "HTTP/1.1 \(http.statusCode) OK\r\n"
            let contentType = http.value(forHTTPHeaderField: "Content-Type") ?? "video/mp4"
            let payload = data ?? Data()

            var header = statusLine
            header += "Content-Type: \(contentType)\r\n"
            header += "Accept-Ranges: bytes\r\n"
            header += "Content-Length: \(method == "HEAD" ? (http.expectedContentLength > 0 ? http.expectedContentLength : 0) : Int64(payload.count))\r\n"
            if let cr = http.value(forHTTPHeaderField: "Content-Range") {
                header += "Content-Range: \(cr)\r\n"
            }
            header += "Connection: close\r\n\r\n"

            var out = Data(header.utf8)
            if method != "HEAD" {
                out.append(payload)
            }
            connection.send(content: out, completion: .contentProcessed { _ in
                connection.cancel()
            })
        }
        task.resume()
    }

    private func sendSimpleStatus(_ status: String, body: String, connection: NWConnection) {
        let raw = "HTTP/1.1 \(status)\r\nContent-Type: text/plain\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
        connection.send(content: Data(raw.utf8), completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    static func currentWiFiIPAddress() -> String? {
        var address: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        for ptr in sequence(first: firstAddr, next: { $0.pointee.ifa_next }) {
            let iface = ptr.pointee
            let addrFamily = iface.ifa_addr.pointee.sa_family
            if addrFamily == UInt8(AF_INET) {
                let name = String(cString: iface.ifa_name)
                if name == "en0" || name == "en1" || name == "bridge100" {
                    var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    getnameinfo(
                        iface.ifa_addr,
                        socklen_t(iface.ifa_addr.pointee.sa_len),
                        &hostname,
                        socklen_t(hostname.count),
                        nil,
                        0,
                        NI_NUMERICHOST
                    )
                    let ip = String(cString: hostname)
                    if !ip.isEmpty && !ip.hasPrefix("169.254.") {
                        address = ip
                        if name == "en0" { break }
                    }
                }
            }
        }
        return address
    }
}
