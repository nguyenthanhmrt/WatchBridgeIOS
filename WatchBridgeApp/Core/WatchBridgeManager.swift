import Foundation
import SwiftUI
import Combine
import AudioToolbox
import CallKit
import UIKit

struct AppNotificationRule: Identifiable, Codable, Equatable {
    let id: String              // bundleID
    var name: String
    var symbolName: String
    var tintHex: String
    var enabled: Bool
    var priorityAlert: Bool
}

struct BridgeLogEntry: Identifiable {
    let id = UUID()
    let timestamp: Date
    let message: String
    let isImportant: Bool
}

/// Central coordinator for WatchBridge iOS 15.8 replacing Apple Watch companion app.
final class WatchBridgeManager: NSObject, ObservableObject {
    // Subsystems
    let bleEngine = BLEPeripheralEngine()
    let lanServer = LANBridgeServer()
    let bulletinBridge = BulletinBridgeServer()
    let healthService = HealthKitSyncService()
    let mediaBridge = MediaRemoteBridge()
    let cameraController = CameraRemoteController()
    let videoRelayServer = LocalVideoRelayServer()
    let videoExtractor = VideoExtractorService()

    private let callObserver = CXCallObserver()
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private var cancellables = Set<AnyCancellable>()
    private var realtimeTimer: Timer?
    private var realtimeSequence: Int = 0

    // Connection & Device State
    @Published var pairedWatchName: String = "Apple Watch • watchOS 26.5"
    @Published var watchOSVersion: String = "26.5"
    @Published var pairingPin: String = "265158"
    @Published var transportMode: BridgeTransportMode = .disconnected
    @Published var isWatchAuthenticated: Bool = false

    // Domain State
    @Published var healthSnapshot: HealthSnapshotPayload = .placeholder
    @Published var heartRateHistory: [Int] = [68, 71, 74, 72, 79, 76, 73, 75, 72]
    @Published var faceConfig: WatchFaceConfig = .default
    @Published var quickToggles: QuickToggleStatePayload = QuickToggleStatePayload()
    @Published var mediaState: MediaStatePayload = .idle
    @Published var recentNotifications: [BridgeNotificationPayload] = []
    @Published var activeCall: IncomingCallPayload?
    @Published var logs: [BridgeLogEntry] = []

    // Zalo & Notification Rules
    @Published var zaloPriorityEnabled: Bool = true
    @Published var zaloCallBridgeEnabled: Bool = true
    @Published var quickReplies: [String] = [
        "Đang chạy xe, lát gọi lại nhé!",
        "Ok bạn nhé 👍",
        "Đợi mình 5 phút",
        "Đang bận họp, nhắn Zalo giúp mình",
        "Đã nhận được rồi nhé!"
    ]
    @Published var appRules: [AppNotificationRule] = [
        AppNotificationRule(id: WatchBridgeConstants.zaloBundleID, name: "Zalo", symbolName: "bubble.left.and.bubble.right.fill", tintHex: "#0068FF", enabled: true, priorityAlert: true),
        AppNotificationRule(id: WatchBridgeConstants.zaloPayBundleID, name: "ZaloPay", symbolName: "creditcard.fill", tintHex: "#008FE5", enabled: true, priorityAlert: true),
        AppNotificationRule(id: WatchBridgeConstants.messengerBundleID, name: "Messenger", symbolName: "bolt.horizontal.circle.fill", tintHex: "#0084FF", enabled: true, priorityAlert: false),
        AppNotificationRule(id: WatchBridgeConstants.smsBundleID, name: "Tin nhắn (SMS / iMessage)", symbolName: "message.fill", tintHex: "#30D158", enabled: true, priorityAlert: true),
        AppNotificationRule(id: WatchBridgeConstants.phoneBundleID, name: "Cuộc gọi đến", symbolName: "phone.fill", tintHex: "#34C759", enabled: true, priorityAlert: true),
        AppNotificationRule(id: WatchBridgeConstants.telegramBundleID, name: "Telegram", symbolName: "paperplane.fill", tintHex: "#2AABEE", enabled: true, priorityAlert: false),
        AppNotificationRule(id: WatchBridgeConstants.facebookBundleID, name: "Facebook", symbolName: "globe", tintHex: "#1877F2", enabled: false, priorityAlert: false)
    ]

    // Real-time Sync & Video Streaming State
    @Published var isRealtimeSyncEnabled: Bool = true
    @Published var requireWebWatchPin: Bool = false
    @Published var realtimeRTTMs: Int = 0
    @Published var lastRealtimeSyncAt: Date?
    @Published var activeVideoStream: VideoStreamPayload?
    @Published var videoQueue: [VideoStreamPayload] = []
    @Published var activeVideoPositionSec: Double = 0
    @Published var activeVideoIsPlaying: Bool = false
    @Published var youtubeSearchResults: [VideoSearchItem] = []
    @Published var isExtractingVideo: Bool = false
    @Published var videoStatusMessage: String = "Sẵn sàng phát YouTube, TikTok & Video sang Apple Watch"
    private var latestCameraFrameBase64: String?

    @Published var isShowingCameraRemoteSheet: Bool = false

    override init() {
        super.init()
        loadSavedSettings()
        wireSubsystems()
        // Defer hardware/network/BLE engine startup slightly so iOS 15.8 finishes mounting SwiftUI WindowGroup cleanly
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.startAllServices()
        }
    }

    private func wireSubsystems() {
        // Forward nested ObservableObject updates so SwiftUI views refresh immediately
        bleEngine.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        lanServer.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        bulletinBridge.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        healthService.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        videoRelayServer.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        videoRelayServer.onLog = { [weak self] msg in
            self?.appendLog("[VideoRelay] \(msg)")
        }
        videoRelayServer.onWebStateRequest = { [weak self] pin in
            self?.buildWebWatchStateJSON(providedPin: pin)
        }
        videoRelayServer.onWebCommandReceived = { [weak self] body in
            self?.handleWebWatchCommand(body) ?? false
        }

        // Combine BLE + LAN + Web Watch connection states into unified transportMode
        Publishers.CombineLatest3(
            bleEngine.$subscribedCentralCount,
            lanServer.$connectedPeerCount,
            videoRelayServer.$isWebWatchActive
        )
            .receive(on: DispatchQueue.main)
            .sink { [weak self] bleCount, lanCount, webActive in
                guard let self = self else { return }
                if bleCount > 0 && lanCount > 0 {
                    self.transportMode = .dualActive
                } else if lanCount > 0 {
                    self.transportMode = .wifiLan
                } else if bleCount > 0 {
                    self.transportMode = .bleGatt
                } else if webActive {
                    self.transportMode = .webWatch
                    self.isWatchAuthenticated = true
                } else {
                    self.transportMode = .disconnected
                    self.isWatchAuthenticated = false
                }
            }
            .store(in: &cancellables)

        bleEngine.onEnvelopeReceived = { [weak self] env in
            self?.handleInboundEnvelope(env, via: "BLE")
        }
        bleEngine.onLog = { [weak self] msg in
            self?.appendLog("[BLE] \(msg)")
        }

        lanServer.onEnvelopeReceived = { [weak self] env in
            self?.handleInboundEnvelope(env, via: "Wi-Fi")
        }
        lanServer.onLog = { [weak self] msg in
            self?.appendLog("[LAN] \(msg)")
        }

        bulletinBridge.onNotificationFromTweak = { [weak self] notif in
            self?.forwardSystemNotification(notif)
        }
        bulletinBridge.onCallFromTweak = { [weak self] call in
            self?.handleSystemCall(call)
        }
        bulletinBridge.onMediaFromTweak = { [weak self] media in
            self?.mediaBridge.updateFromTweak(media)
        }
        bulletinBridge.onLog = { [weak self] msg in
            self?.appendLog("[Bridge] \(msg)", important: true)
        }

        mediaBridge.onMediaStateChanged = { [weak self] media in
            self?.mediaState = media
            self?.sendPacket(type: .mediaState, value: media)
        }

        cameraController.onPreviewFrameReady = { [weak self] frame in
            self?.latestCameraFrameBase64 = frame.jpegBase64
            self?.sendPacket(type: .cameraFrame, value: frame, preferLAN: true, useBulkBLE: true)
        }

        callObserver.setDelegate(self, queue: DispatchQueue.main)
    }

    func startAllServices() {
        UIDevice.current.isBatteryMonitoringEnabled = true
        bleEngine.start()
        lanServer.start()
        bulletinBridge.start()
        mediaBridge.startObserving()
        videoRelayServer.start()
        startRealtimeSyncLoop()
        appendLog("WatchBridge iOS 15.8 đã sẵn sàng ghép nối watchOS 26.5 (Real-time Sync + Video)", important: true)
    }

    // MARK: - Real-time Sync Engine (1Hz Heartbeat + Instant Delta)

    func startRealtimeSyncLoop() {
        realtimeTimer?.invalidate()
        realtimeTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.videoRelayServer.refreshWebWatchTimeout()
            guard self.isRealtimeSyncEnabled else { return }
            self.pushRealtimeHeartbeat()
        }
    }

    // MARK: - Web Watch OS (Zero-Install Browser Bridge for Apple Watch watchOS 26.5)

    private struct WebWatchStateDTO: Encodable {
        let phoneEpochMs: Int64
        let phoneName: String
        let iosVersion: String
        let phoneBattery: Int
        let zaloCount: Int
        let faceAccent: String
        let flashlightOn: Bool
        let notifications: [BridgeNotificationPayload]
        let quickReplies: [String]
        let activeCall: IncomingCallPayload?
        let media: MediaStatePayload
        let activeVideo: VideoStreamPayload?
        let activeVideoIsPlaying: Bool
        let youtubeResults: [VideoSearchItem]
        let cameraFrameBase64: String?
    }

    private func buildWebWatchStateJSON(providedPin: String?) -> Data? {
        if requireWebWatchPin, (providedPin ?? "") != pairingPin {
            return Data("{\"error\":\"invalid_pin\"}".utf8)
        }
        var dto: WebWatchStateDTO!
        let buildBlock = {
            let battery = UIDevice.current.batteryLevel >= 0 ? Int((UIDevice.current.batteryLevel * 100).rounded()) : 100
            dto = WebWatchStateDTO(
                phoneEpochMs: Int64(Date().timeIntervalSince1970 * 1000),
                phoneName: UIDevice.current.name,
                iosVersion: UIDevice.current.systemVersion,
                phoneBattery: battery,
                zaloCount: self.recentNotifications.filter { $0.isZalo }.count,
                faceAccent: self.faceConfig.accent.rawValue,
                flashlightOn: self.quickToggles.flashlightOn,
                notifications: Array(self.recentNotifications.prefix(15)),
                quickReplies: self.quickReplies,
                activeCall: self.activeCall,
                media: self.mediaState,
                activeVideo: self.activeVideoStream,
                activeVideoIsPlaying: self.activeVideoIsPlaying,
                youtubeResults: Array(self.youtubeSearchResults.prefix(8)),
                cameraFrameBase64: self.cameraController.isRunning ? self.latestCameraFrameBase64 : nil
            )
        }
        if Thread.isMainThread {
            buildBlock()
        } else {
            DispatchQueue.main.sync(execute: buildBlock)
        }
        return try? JSONEncoder().encode(dto)
    }

    private func handleWebWatchCommand(_ body: Data) -> Bool {
        guard let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let cmd = json["cmd"] as? String else {
            return false
        }
        if requireWebWatchPin {
            let p = json["pin"] as? String ?? ""
            guard p == pairingPin else { return false }
        }

        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            switch cmd {
            case "quickReply":
                let reply = QuickReplyPayload(
                    notificationID: UUID().uuidString,
                    recordID: (json["recordID"] as? String) ?? "",
                    bundleID: (json["bundleID"] as? String) ?? WatchBridgeConstants.zaloBundleID,
                    recipientTitle: (json["title"] as? String) ?? "Zalo",
                    replyText: (json["text"] as? String) ?? ""
                )
                let ok = self.bulletinBridge.sendQuickReplyToTweak(reply)
                self.appendLog("Web Watch trả lời -> \(reply.recipientTitle): \"\(reply.replyText)\" (\(ok ? "Đã gửi SpringBoard" : "Chờ Tweak"))", important: true)

            case "callAction":
                if let raw = json["action"] as? String, let kind = CallActionKind(rawValue: raw) {
                    let act = CallActionPayload(callID: self.activeCall?.id ?? "", action: kind, busyMessage: json["text"] as? String)
                    _ = self.bulletinBridge.sendCallActionToTweak(act)
                    if kind == .decline || kind == .busyReply { self.activeCall = nil }
                }

            case "media":
                if let raw = json["action"] as? String, let kind = MediaCommandKind(rawValue: raw) {
                    self.sendMediaCommand(kind)
                }

            case "camera":
                if let raw = json["action"] as? String, let kind = CameraCommandKind(rawValue: raw) {
                    self.handleRemoteCameraCommand(kind)
                }

            case "videoControl":
                if let raw = json["action"] as? String, let kind = VideoControlAction(rawValue: raw) {
                    self.sendVideoControl(kind)
                }

            case "videoSearch":
                if let q = json["query"] as? String {
                    self.searchYouTube(query: q, forwardToWatch: true)
                }

            case "videoSelect":
                if let u = json["url"] as? String {
                    self.castVideoURL(u)
                }

            case "ping":
                self.playFindMyiPhoneAlert()
                self.appendLog("Apple Watch (Web OS) đang Ping tìm iPhone!", important: true)

            case "toggle":
                if let key = json["key"] as? String {
                    var next = self.quickToggles
                    if key == "doNotDisturb" { next.doNotDisturb.toggle() }
                    if key == "theaterMode" { next.theaterMode.toggle() }
                    if key == "flashlightOn" { next.flashlightOn.toggle() }
                    self.updateQuickToggles(next)
                }

            default:
                break
            }
        }
        return true
    }

    func pushRealtimeHeartbeat() {
        guard transportMode != .disconnected else { return }
        realtimeSequence += 1
        let battery = UIDevice.current.batteryLevel >= 0 ? Int((UIDevice.current.batteryLevel * 100).rounded()) : 100
        let netType = lanServer.connectedPeerCount > 0 ? "Wi-Fi LAN" : "BLE"
        let zaloUnread = recentNotifications.filter { $0.isZalo }.count

        let sync = RealtimeSyncPayload(
            sequence: realtimeSequence,
            phoneEpochMs: Int64(Date().timeIntervalSince1970 * 1000),
            phoneBatteryPercent: battery,
            phoneNetworkType: netType,
            activeMediaTitle: mediaState.title,
            activeVideoID: activeVideoStream?.id,
            activeVideoPositionSec: activeVideoPositionSec,
            activeVideoIsPlaying: activeVideoIsPlaying,
            unreadZaloCount: zaloUnread
        )
        sendPacket(type: .realtimeSync, value: sync, preferLAN: true)
    }

    // MARK: - Video / YouTube / TikTok Cast & Two-Way Sync

    func castVideoURL(_ rawURL: String) {
        isExtractingVideo = true
        videoStatusMessage = "Đang tách luồng video chuẩn Apple Watch..."
        videoExtractor.resolve(urlString: rawURL, relayServer: videoRelayServer) { [weak self] result in
            guard let self = self else { return }
            self.isExtractingVideo = false
            switch result {
            case .success(let stream):
                self.playVideoOnWatch(stream)
            case .failure(let error):
                self.videoStatusMessage = error.localizedDescription
                self.appendLog("Lỗi tách video: \(error.localizedDescription)", important: true)
            }
        }
    }

    func castLocalVideoFile(_ fileURL: URL, title: String? = nil) {
        let lanURL = videoRelayServer.registerLocalVideo(fileURL: fileURL)
        let stream = VideoStreamPayload(
            platform: .localVideo,
            title: title ?? fileURL.deletingPathExtension().lastPathComponent,
            author: UIDevice.current.name,
            streamURL: lanURL,
            isVertical: false,
            autoPlay: true
        )
        playVideoOnWatch(stream)
    }

    func castDirectStream(platform: VideoSourcePlatform, title: String, author: String, streamURL: String, isVertical: Bool) {
        let finalURL = (platform == .tiktok && videoRelayServer.isRunning)
            ? videoRelayServer.proxiedStreamURL(for: streamURL, referer: "https://www.tiktok.com/")
            : streamURL
        let stream = VideoStreamPayload(
            platform: platform,
            title: title,
            author: author,
            streamURL: finalURL,
            isVertical: isVertical,
            autoPlay: true
        )
        playVideoOnWatch(stream)
    }

    func playVideoOnWatch(_ stream: VideoStreamPayload) {
        activeVideoStream = stream
        activeVideoPositionSec = stream.startPositionSec
        activeVideoIsPlaying = stream.autoPlay
        if !videoQueue.contains(where: { $0.id == stream.id }) {
            videoQueue.insert(stream, at: 0)
            if videoQueue.count > 20 { videoQueue.removeLast() }
        }
        videoStatusMessage = "Đang chiếu [\(stream.platform.rawValue)]: \(stream.title)"
        sendPacket(type: .videoPlay, value: stream, preferLAN: true)
        pushRealtimeHeartbeat()
        appendLog("Chiếu \(stream.platform.rawValue) lên Watch: \(stream.title)", important: true)
    }

    func searchYouTube(query: String, forwardToWatch: Bool = false) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isExtractingVideo = true
        videoStatusMessage = "Đang tìm YouTube: \"\(trimmed)\"..."
        videoExtractor.searchYouTube(query: trimmed) { [weak self] items in
            guard let self = self else { return }
            self.isExtractingVideo = false
            self.youtubeSearchResults = items
            self.videoStatusMessage = items.isEmpty ? "Không tìm thấy kết quả YouTube" : "Tìm thấy \(items.count) video YouTube"
            if forwardToWatch {
                let res = VideoSearchResultsPayload(platform: .youtube, query: trimmed, items: Array(items.prefix(8)))
                self.sendPacket(type: .videoSearchResults, value: res, preferLAN: true)
            }
        }
    }

    func sendVideoControl(_ action: VideoControlAction, positionSeconds: Double? = nil) {
        guard let current = activeVideoStream else { return }
        switch action {
        case .play: activeVideoIsPlaying = true
        case .pause: activeVideoIsPlaying = false
        case .seekTo: if let pos = positionSeconds { activeVideoPositionSec = max(0, pos) }
        case .seekForward10: activeVideoPositionSec += 10
        case .seekBackward10: activeVideoPositionSec = max(0, activeVideoPositionSec - 10)
        case .stop:
            activeVideoIsPlaying = false
            activeVideoStream = nil
        case .nextItem:
            stepVideoQueue(offset: 1)
            return
        case .previousItem:
            stepVideoQueue(offset: -1)
            return
        }
        let ctrl = VideoControlPayload(videoID: current.id, action: action, positionSeconds: positionSeconds ?? activeVideoPositionSec)
        sendPacket(type: .videoControl, value: ctrl, preferLAN: true)
    }

    private func stepVideoQueue(offset: Int) {
        guard !videoQueue.isEmpty else { return }
        if let current = activeVideoStream, let idx = videoQueue.firstIndex(where: { $0.id == current.id }) {
            let nextIdx = (idx + offset + videoQueue.count) % videoQueue.count
            playVideoOnWatch(videoQueue[nextIdx])
        } else {
            playVideoOnWatch(videoQueue[0])
        }
    }

    // MARK: - Outbound Actions (iPhone -> Apple Watch)

    func forwardSystemNotification(_ notification: BridgeNotificationPayload) {
        // Respect per-app filter rules
        if let rule = appRules.first(where: { $0.id == notification.bundleID }), !rule.enabled {
            return
        }
        if notification.isZalo && !zaloPriorityEnabled {
            return
        }

        recentNotifications.insert(notification, at: 0)
        if recentNotifications.count > 40 {
            recentNotifications.removeLast()
        }

        sendPacket(type: .notification, value: notification)
        appendLog("Đã chuyển [\(notification.appName)] \(notification.title): \(notification.body)", important: notification.isZalo)
    }

    func sendTestZaloNotification() {
        let testNotif = BridgeNotificationPayload(
            bundleID: WatchBridgeConstants.zaloBundleID,
            appName: "Zalo",
            title: "Minh Anh",
            subtitle: "Tin nhắn Zalo mới",
            body: "Tối nay 7h qua quán cũ uống cafe nhé! Có nhận được trên Apple Watch không?",
            canQuickReply: true,
            isHighPriority: true,
            isZaloCall: false
        )
        forwardSystemNotification(testNotif)
    }

    func sendTestIncomingCall() {
        let call = IncomingCallPayload(
            callerName: "Minh Anh (Zalo)",
            callerHandle: "0909 123 456",
            sourceApp: "Zalo Audio",
            isVideo: false,
            isActive: true
        )
        handleSystemCall(call)
    }

    func handleSystemCall(_ call: IncomingCallPayload) {
        activeCall = call.isActive ? call : nil
        sendPacket(type: .incomingCall, value: call)
        appendLog(call.isActive ? "Cuộc gọi đến: \(call.callerName) (\(call.sourceApp))" : "Cuộc gọi đã kết thúc", important: true)
    }

    func applyWatchFace(_ config: WatchFaceConfig) {
        faceConfig = config
        saveSettings()
        sendPacket(type: .faceConfig, value: config)
        appendLog("Đã đẩy mặt đồng hồ '\(config.style.displayName)' sang Apple Watch", important: true)
    }

    func updateQuickToggles(_ toggles: QuickToggleStatePayload) {
        quickToggles = toggles
        sendPacket(type: .quickToggle, value: toggles)
        appendLog("Đã đồng bộ Cài đặt nhanh Watch (DND: \(toggles.doNotDisturb ? "Bật" : "Tắt"), Đèn pin: \(toggles.flashlightOn ? "Bật" : "Tắt"))")
    }

    func pingAppleWatch() {
        let ping = PingPayload(source: UIDevice.current.name, strongHaptic: true)
        sendPacket(type: .pingDevice, value: ping)
        appendLog("Đã gửi tín hiệu Ping tìm Apple Watch!", important: true)
    }

    func syncQuickRepliesToWatch() {
        saveSettings()
        sendPacket(type: .quickRepliesSync, value: QuickRepliesSyncPayload(replies: quickReplies))
        appendLog("Đã đồng bộ \(quickReplies.count) mẫu trả lời nhanh Zalo sang Watch")
    }

    func sendMediaCommand(_ command: MediaCommandKind) {
        mediaBridge.execute(command) { [weak self] cmd in
            self?.bulletinBridge.sendMediaCommandToTweak(cmd) ?? false
        }
    }

    func regeneratePairingPin() {
        pairingPin = String(format: "%06d", Int.random(in: 100000...999999))
        saveSettings()
        appendLog("Mã ghép đôi mới: \(pairingPin)", important: true)
    }

    // MARK: - URL Scheme Bridge (Shortcuts Automation fallback for non-JB TrollStore)
    // Example: watchbridge://notify?app=zalo&title=Minh+Anh&body=Alo+ban+oi
    func handleIncomingURL(_ url: URL) {
        guard url.scheme?.lowercased() == "watchbridge" else { return }
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
        let query = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name.lowercased(), $0.value ?? "") })

        if components.host?.lowercased() == "notify" {
            let appKey = query["app"]?.lowercased() ?? "zalo"
            let bundleID = appKey == "zalo" ? WatchBridgeConstants.zaloBundleID : (query["bundle"] ?? "com.apple.shortcuts")
            let appName = appKey == "zalo" ? "Zalo" : (query["name"] ?? appKey.capitalized)
            let notif = BridgeNotificationPayload(
                bundleID: bundleID,
                appName: appName,
                title: query["title"] ?? appName,
                body: query["body"] ?? "Bạn có thông báo mới",
                canQuickReply: true,
                isHighPriority: appKey == "zalo"
            )
            forwardSystemNotification(notif)
        }
    }

    // MARK: - Inbound Handler (Apple Watch -> iPhone iOS 15.8)

    private func handleInboundEnvelope(_ envelope: BridgeEnvelope, via channel: String) {
        guard envelope.type == .handshake || envelope.verify(pairingPin: pairingPin) else {
            appendLog("Từ chối gói tin sai chữ ký PIN từ \(channel)", important: true)
            return
        }

        switch envelope.type {
        case .handshake:
            if let hs = try? decoder.decode(HandshakePayload.self, from: envelope.payload) {
                if hs.pairingPin == pairingPin {
                    pairedWatchName = hs.deviceName
                    watchOSVersion = hs.osVersion
                    isWatchAuthenticated = true
                    appendLog("Ghép đôi thành công: \(hs.deviceName) (watchOS \(hs.osVersion)) qua \(channel)", important: true)

                    let battery = max(0, Int(UIDevice.current.batteryLevel * 100))
                    let ack = HandshakePayload(
                        deviceName: UIDevice.current.name,
                        osVersion: UIDevice.current.systemVersion,
                        pairingPin: pairingPin,
                        batteryPercent: battery,
                        lanHost: nil,
                        lanPort: lanServer.listeningPort
                    )
                    sendPacket(type: .handshakeAck, value: ack)
                    sendPacket(type: .faceConfig, value: faceConfig)
                    sendPacket(type: .quickRepliesSync, value: QuickRepliesSyncPayload(replies: quickReplies))
                    sendPacket(type: .mediaState, value: mediaState)
                } else {
                    appendLog("Sai mã PIN ghép đôi từ Watch (\(hs.pairingPin))", important: true)
                }
            }

        case .healthSnapshot:
            if let snap = try? decoder.decode(HealthSnapshotPayload.self, from: envelope.payload) {
                healthSnapshot = snap
                if snap.heartRateBPM > 30 {
                    heartRateHistory.append(snap.heartRateBPM)
                    if heartRateHistory.count > 24 {
                        heartRateHistory.removeFirst()
                    }
                }
                healthService.syncSnapshot(snap)
            }

        case .quickReply:
            if let reply = try? decoder.decode(QuickReplyPayload.self, from: envelope.payload) {
                let delivered = bulletinBridge.sendQuickReplyToTweak(reply)
                appendLog(
                    "Trả lời nhanh từ Watch -> \(reply.recipientTitle): \"\(reply.replyText)\" (\(delivered ? "Đã gửi SpringBoard" : "Chờ Tweak"))",
                    important: true
                )
            }

        case .callAction:
            if let action = try? decoder.decode(CallActionPayload.self, from: envelope.payload) {
                _ = bulletinBridge.sendCallActionToTweak(action)
                if action.action == .decline || action.action == .busyReply {
                    activeCall = nil
                }
                appendLog("Lệnh cuộc gọi từ Watch: \(action.action.rawValue)", important: true)
            }

        case .mediaCommand:
            if let cmd = try? decoder.decode(MediaCommandPayload.self, from: envelope.payload) {
                sendMediaCommand(cmd.command)
                appendLog("Điều khiển nhạc từ Watch: \(cmd.command.rawValue)")
            }

        case .cameraControl:
            if let cam = try? decoder.decode(CameraControlPayload.self, from: envelope.payload) {
                handleRemoteCameraCommand(cam.command)
            }

        case .quickToggle:
            if let toggles = try? decoder.decode(QuickToggleStatePayload.self, from: envelope.payload) {
                quickToggles = toggles
            }

        case .pingDevice:
            playFindMyiPhoneAlert()
            appendLog("Apple Watch đang Ping tìm iPhone này!", important: true)

        case .realtimeAck:
            if let ack = try? decoder.decode(RealtimeAckPayload.self, from: envelope.payload) {
                let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
                let rtt = max(1, Int(nowMs - ack.echoedPhoneEpochMs))
                realtimeRTTMs = rtt
                lastRealtimeSyncAt = Date()
            }

        case .videoControl:
            if let ctrl = try? decoder.decode(VideoControlPayload.self, from: envelope.payload) {
                switch ctrl.action {
                case .play: activeVideoIsPlaying = true
                case .pause: activeVideoIsPlaying = false
                case .seekTo: if let p = ctrl.positionSeconds { activeVideoPositionSec = p }
                case .seekForward10: activeVideoPositionSec += 10
                case .seekBackward10: activeVideoPositionSec = max(0, activeVideoPositionSec - 10)
                case .nextItem: stepVideoQueue(offset: 1)
                case .previousItem: stepVideoQueue(offset: -1)
                case .stop:
                    activeVideoIsPlaying = false
                    activeVideoStream = nil
                }
                appendLog("Điều khiển Video từ Watch: \(ctrl.action.rawValue)")
            }

        case .videoSearchRequest:
            if let req = try? decoder.decode(VideoSearchRequestPayload.self, from: envelope.payload) {
                appendLog("Apple Watch yêu cầu tìm \(req.platform.rawValue): \"\(req.query)\"", important: true)
                searchYouTube(query: req.query, forwardToWatch: true)
            }

        case .videoPlay:
            if let stream = try? decoder.decode(VideoStreamPayload.self, from: envelope.payload) {
                // Watch selected a search result sourceURL -> resolve full playable stream & send back
                castVideoURL(stream.streamURL)
            }

        default:
            break
        }
    }

    private func handleRemoteCameraCommand(_ command: CameraCommandKind) {
        switch command {
        case .openPreview:
            isShowingCameraRemoteSheet = true
            cameraController.startSession()
        case .closePreview:
            cameraController.stopSession()
            isShowingCameraRemoteSheet = false
        case .captureNow:
            cameraController.triggerCapture(withTimer3s: false)
        case .captureTimer3s:
            cameraController.triggerCapture(withTimer3s: true)
        case .flipCamera:
            cameraController.flipCamera()
        case .toggleFlash:
            cameraController.toggleFlash()
        }
        appendLog("Camera Remote từ Watch: \(command.rawValue)")
    }

    private func playFindMyiPhoneAlert() {
        for i in 0..<3 {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.7) {
                AudioServicesPlaySystemSound(1005)
                AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
            }
        }
    }

    private func sendPacket<T: Encodable>(
        type: BridgePacketType,
        value: T,
        preferLAN: Bool = false,
        useBulkBLE: Bool = false
    ) {
        guard let payload = try? encoder.encode(value) else { return }
        let envelope = BridgeEnvelope(type: type, payload: payload, pairingPin: pairingPin)

        if lanServer.connectedPeerCount > 0 {
            lanServer.send(envelope: envelope)
            if preferLAN { return }
        }
        if bleEngine.subscribedCentralCount > 0 {
            bleEngine.send(envelope: envelope, useBulkChannel: useBulkBLE)
        }
    }

    func appendLog(_ message: String, important: Bool = false) {
        DispatchQueue.main.async {
            self.logs.insert(BridgeLogEntry(timestamp: Date(), message: message, isImportant: important), at: 0)
            if self.logs.count > 80 {
                self.logs.removeLast()
            }
        }
    }

    // MARK: - Persistence

    private func saveSettings() {
        let ud = UserDefaults.standard
        ud.set(pairingPin, forKey: "wb_pairing_pin")
        ud.set(quickReplies, forKey: "wb_quick_replies")
        if let faceData = try? encoder.encode(faceConfig) {
            ud.set(faceData, forKey: "wb_face_config")
        }
        if let rulesData = try? encoder.encode(appRules) {
            ud.set(rulesData, forKey: "wb_app_rules")
        }
    }

    private func loadSavedSettings() {
        let ud = UserDefaults.standard
        if let savedPin = ud.string(forKey: "wb_pairing_pin"), savedPin.count == 6 {
            pairingPin = savedPin
        }
        if let savedReplies = ud.stringArray(forKey: "wb_quick_replies"), !savedReplies.isEmpty {
            quickReplies = savedReplies
        }
        if let faceData = ud.data(forKey: "wb_face_config"),
           let savedFace = try? decoder.decode(WatchFaceConfig.self, from: faceData) {
            faceConfig = savedFace
        }
        if let rulesData = ud.data(forKey: "wb_app_rules"),
           let savedRules = try? decoder.decode([AppNotificationRule].self, from: rulesData) {
            appRules = savedRules
        }
    }
}

extension WatchBridgeManager: CXCallObserverDelegate {
    func callObserver(_ callObserver: CXCallObserver, callChanged call: CXCall) {
        if call.hasEnded {
            handleSystemCall(IncomingCallPayload(id: call.uuid.uuidString, callerName: "", callerHandle: "", isActive: false))
        } else if !call.isOutgoing && !call.hasConnected {
            handleSystemCall(
                IncomingCallPayload(
                    id: call.uuid.uuidString,
                    callerName: "Cuộc gọi đến (iPhone)",
                    callerHandle: "CallKit / GSM",
                    sourceApp: "Điện thoại",
                    isActive: true
                )
            )
        }
    }
}
