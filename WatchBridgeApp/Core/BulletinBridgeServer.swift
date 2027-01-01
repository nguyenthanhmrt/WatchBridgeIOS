import Foundation
import Network

/// Payload sent locally from the SpringBoard Rootless Tweak (`WatchBridgeBulletinTweak`)
/// over localhost TCP (127.0.0.1:49265) or TrollStore/AppGroup file queue.
struct TweakInboundEvent: Codable {
    let event: String               // "bulletin", "call", "callEnded", "media", "heartbeat"
    let recordID: String?
    let bundleID: String?
    let appName: String?
    let title: String?
    let subtitle: String?
    let body: String?
    let canQuickReply: Bool?
    let isVideo: Bool?
    let isPlaying: Bool?
    let artist: String?
    let volume: Float?
    let timestamp: TimeInterval?
}

struct TweakOutboundCommand: Codable {
    let command: String             // "quickReply", "callAction", "mediaCommand"
    let recordID: String?
    let bundleID: String?
    let text: String?
    let action: String?
}

/// Bridges iOS 15.8 SpringBoard BulletinBoard / TUCallCenter / MediaRemote Tweak
/// directly into WatchBridgeApp (with fallback detection for TrollStore-only mode).
final class BulletinBridgeServer: ObservableObject {
    @Published private(set) var isTweakConnected: Bool = false
    @Published private(set) var isTrollStoreSandboxFree: Bool = false
    @Published private(set) var lastTweakHeartbeat: Date?

    var onNotificationFromTweak: ((BridgeNotificationPayload) -> Void)?
    var onCallFromTweak: ((IncomingCallPayload) -> Void)?
    var onMediaFromTweak: ((MediaStatePayload) -> Void)?
    var onLog: ((String) -> Void)?

    private var listener: NWListener?
    private var tweakConnections: [ObjectIdentifier: NWConnection] = [:]
    private let queue = DispatchQueue(label: "com.watchbridge.ios15.tweakbridge", qos: .userInteractive)
    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()

    init() {
        detectEnvironment()
    }

    func start() {
        startLocalLoopbackServer()
        registerDarwinNotificationObserver()
        pollSharedQueueFile()
    }

    func stop() {
        queue.async { [weak self] in
            self?.listener?.cancel()
            self?.listener = nil
            self?.tweakConnections.values.forEach { $0.cancel() }
            self?.tweakConnections.removeAll()
        }
    }

    func sendQuickReplyToTweak(_ reply: QuickReplyPayload) -> Bool {
        let cmd = TweakOutboundCommand(
            command: "quickReply",
            recordID: reply.recordID,
            bundleID: reply.bundleID,
            text: reply.replyText,
            action: nil
        )
        return dispatchToTweak(cmd)
    }

    func sendCallActionToTweak(_ action: CallActionPayload) -> Bool {
        let cmd = TweakOutboundCommand(
            command: "callAction",
            recordID: action.callID,
            bundleID: nil,
            text: action.busyMessage,
            action: action.action.rawValue
        )
        return dispatchToTweak(cmd)
    }

    func sendMediaCommandToTweak(_ mediaCommand: MediaCommandKind) -> Bool {
        let cmd = TweakOutboundCommand(
            command: "mediaCommand",
            recordID: nil,
            bundleID: nil,
            text: nil,
            action: mediaCommand.rawValue
        )
        return dispatchToTweak(cmd)
    }

    private func detectEnvironment() {
        // Check if TrollStore no-sandbox entitlement is active on iOS 15.8
        let canReadSystemPath = FileManager.default.isReadableFile(atPath: "/var/mobile/Library/Preferences")
        let hasRootlessJB = FileManager.default.fileExists(atPath: "/var/jb/Library/MobileSubstrate/DynamicLibraries/WatchBridgeBulletin.dylib")
            || FileManager.default.fileExists(atPath: "/Library/MobileSubstrate/DynamicLibraries/WatchBridgeBulletin.dylib")
        DispatchQueue.main.async {
            self.isTrollStoreSandboxFree = canReadSystemPath
            if hasRootlessJB {
                self.onLog?("Phát hiện Tweak WatchBridgeBulletin đã cài trên máy (Rootless/Jailbreak)")
            } else if canReadSystemPath {
                self.onLog?("Đang chạy chế độ TrollStore không Sandbox (iOS 15.8)")
            }
        }
    }

    private func startLocalLoopbackServer() {
        queue.async { [weak self] in
            guard let self = self, self.listener == nil else { return }
            do {
                let params = NWParameters.tcp
                params.allowLocalEndpointReuse = true
                params.requiredLocalEndpoint = NWEndpoint.hostPort(
                    host: NWEndpoint.Host("127.0.0.1"),
                    port: NWEndpoint.Port(rawValue: WatchBridgeConstants.tweakBridgePort)!
                )
                let listener = try NWListener(using: params)
                listener.newConnectionHandler = { [weak self] conn in
                    self?.handleTweakConnection(conn)
                }
                listener.stateUpdateHandler = { [weak self] state in
                    if case .ready = state {
                        self?.emitLog("Cầu nối SpringBoard/BulletinBoard đang lắng nghe 127.0.0.1:\(WatchBridgeConstants.tweakBridgePort)")
                    }
                }
                listener.start(queue: self.queue)
                self.listener = listener
            } catch {
                self.emitLog("Không mở được cổng Tweak Bridge: \(error.localizedDescription)")
            }
        }
    }

    private func handleTweakConnection(_ connection: NWConnection) {
        let key = ObjectIdentifier(connection)
        tweakConnections[key] = connection
        var lineBuffer = Data()

        func receiveChunk() {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] data, _, isComplete, error in
                guard let self = self else { return }
                if let data = data, !data.isEmpty {
                    lineBuffer.append(data)
                    while let newlineIndex = lineBuffer.firstIndex(of: 0x0A) {
                        let lineData = lineBuffer.subdata(in: lineBuffer.startIndex..<newlineIndex)
                        lineBuffer.removeSubrange(lineBuffer.startIndex...newlineIndex)
                        if !lineData.isEmpty {
                            self.processEventJSON(lineData)
                        }
                    }
                }
                if isComplete || error != nil {
                    self.tweakConnections.removeValue(forKey: key)
                    DispatchQueue.main.async {
                        self.isTweakConnected = !self.tweakConnections.isEmpty
                    }
                    connection.cancel()
                } else {
                    receiveChunk()
                }
            }
        }

        connection.stateUpdateHandler = { [weak self] state in
            guard let self = self else { return }
            if case .ready = state {
                DispatchQueue.main.async {
                    self.isTweakConnected = true
                    self.lastTweakHeartbeat = Date()
                }
                self.emitLog("SpringBoard Tweak (BulletinBoard) đã kết nối trực tiếp!")
                receiveChunk()
            }
        }
        connection.start(queue: queue)
    }

    private func processEventJSON(_ data: Data) {
        guard let event = try? decoder.decode(TweakInboundEvent.self, from: data) else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.lastTweakHeartbeat = Date()
            self.isTweakConnected = true

            switch event.event {
            case "bulletin":
                let bundle = event.bundleID ?? "unknown"
                let appName = event.appName ?? Self.friendlyAppName(for: bundle)
                let title = event.title ?? appName
                let body = event.body ?? ""
                let isZalo = bundle.lowercased().contains("zingalo") || appName.lowercased().contains("zalo")
                let isZaloCall = isZalo && (body.lowercased().contains("cuộc gọi") || body.lowercased().contains("đang gọi") || body.lowercased().contains("calling"))

                let payload = BridgeNotificationPayload(
                    recordID: event.recordID ?? UUID().uuidString,
                    bundleID: bundle,
                    appName: appName,
                    title: title,
                    subtitle: event.subtitle ?? "",
                    body: body,
                    timestamp: event.timestamp ?? Date().timeIntervalSince1970,
                    canQuickReply: event.canQuickReply ?? true,
                    isHighPriority: isZalo || bundle == WatchBridgeConstants.smsBundleID,
                    isZaloCall: isZaloCall
                )
                self.onNotificationFromTweak?(payload)

            case "call":
                let call = IncomingCallPayload(
                    id: event.recordID ?? UUID().uuidString,
                    callerName: event.title ?? "Cuộc gọi đến",
                    callerHandle: event.subtitle ?? "",
                    sourceApp: event.appName ?? "Điện thoại",
                    isVideo: event.isVideo ?? false,
                    isActive: true
                )
                self.onCallFromTweak?(call)

            case "callEnded":
                let call = IncomingCallPayload(
                    id: event.recordID ?? "ended",
                    callerName: event.title ?? "",
                    callerHandle: "",
                    sourceApp: event.appName ?? "Điện thoại",
                    isVideo: false,
                    isActive: false
                )
                self.onCallFromTweak?(call)

            case "media":
                let media = MediaStatePayload(
                    title: event.title ?? "Đang phát",
                    artist: event.artist ?? event.subtitle ?? "",
                    isPlaying: event.isPlaying ?? false,
                    volume: event.volume ?? 0.65,
                    sourceApp: event.appName ?? "MediaRemote"
                )
                self.onMediaFromTweak?(media)

            default:
                break
            }
        }
    }

    private func dispatchToTweak(_ cmd: TweakOutboundCommand) -> Bool {
        guard var encoded = try? encoder.encode(cmd) else { return false }
        encoded.append(0x0A) // NDJSON delimiter

        if !tweakConnections.isEmpty {
            queue.async { [weak self] in
                self?.tweakConnections.values.forEach { conn in
                    conn.send(content: encoded, completion: .idempotent)
                }
            }
            return true
        }

        // Fallback via shared queue file + Darwin Notification (for TrollStore / Rootless)
        if let url = sharedReplyQueueURL() {
            try? encoded.write(to: url, options: .atomic)
            let center = CFNotificationCenterGetDarwinNotifyCenter()
            CFNotificationCenterPostNotification(
                center,
                CFNotificationName(WatchBridgeConstants.darwinNotifyReply as CFString),
                nil,
                nil,
                true
            )
            return true
        }
        return false
    }

    private func registerDarwinNotificationObserver() {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let observer = Unmanaged.passUnretained(self).toOpaque()
        CFNotificationCenterAddObserver(
            center,
            observer,
            { _, observer, _, _, _ in
                guard let observer = observer else { return }
                let server = Unmanaged<BulletinBridgeServer>.fromOpaque(observer).takeUnretainedValue()
                server.pollSharedQueueFile()
            },
            WatchBridgeConstants.darwinNotifyBulletin as CFString,
            nil,
            .deliverImmediately
        )
    }

    func pollSharedQueueFile() {
        let candidatePaths = [
            "/var/mobile/Library/Caches/WatchBridge/inbound_queue.ndjson",
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: WatchBridgeConstants.appGroupID)?
                .appendingPathComponent("inbound_queue.ndjson").path
        ].compactMap { $0 }

        for path in candidatePaths {
            guard FileManager.default.isReadableFile(atPath: path),
                  let raw = try? Data(contentsOf: URL(fileURLWithPath: path)),
                  !raw.isEmpty else { continue }
            let lines = raw.split(separator: 0x0A)
            for line in lines {
                processEventJSON(Data(line))
            }
            try? Data().write(to: URL(fileURLWithPath: path), options: .atomic)
        }
    }

    private func sharedReplyQueueURL() -> URL? {
        if isTrollStoreSandboxFree {
            let dir = URL(fileURLWithPath: "/var/mobile/Library/Caches/WatchBridge")
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            return dir.appendingPathComponent("outbound_reply.json")
        }
        return FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: WatchBridgeConstants.appGroupID)?
            .appendingPathComponent("outbound_reply.json")
    }

    static func friendlyAppName(for bundleID: String) -> String {
        switch bundleID {
        case WatchBridgeConstants.zaloBundleID: return "Zalo"
        case WatchBridgeConstants.zaloPayBundleID: return "ZaloPay"
        case WatchBridgeConstants.messengerBundleID: return "Messenger"
        case WatchBridgeConstants.smsBundleID: return "Tin nhắn"
        case WatchBridgeConstants.phoneBundleID: return "Điện thoại"
        case WatchBridgeConstants.telegramBundleID: return "Telegram"
        case WatchBridgeConstants.whatsappBundleID: return "WhatsApp"
        case WatchBridgeConstants.facebookBundleID: return "Facebook"
        default: return bundleID.components(separatedBy: ".").last ?? bundleID
        }
    }

    private func emitLog(_ text: String) {
        DispatchQueue.main.async { [weak self] in
            self?.onLog?(text)
        }
    }
}
