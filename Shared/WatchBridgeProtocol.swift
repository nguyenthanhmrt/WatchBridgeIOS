import Foundation
import CryptoKit

// MARK: - WatchBridge BLE GATT & LAN Transport Constants

public enum WatchBridgeConstants {
    /// Custom BLE Service UUID bridging iOS 15.8 <-> watchOS 26.5 independently of NanoRegistry
    public static let bleServiceUUID = "7A260001-1508-4B5A-9C26-500000000001"
    /// iPhone -> Watch notifications, calls, media state, face configs, quick toggles
    public static let txNotifyCharUUID = "7A260002-1508-4B5A-9C26-500000000002"
    /// Watch -> iPhone quick replies, health metrics, media commands, camera shutter, ping
    public static let rxWriteCharUUID = "7A260003-1508-4B5A-9C26-500000000003"
    /// High-throughput chunked payloads (Camera JPEG preview frames, batch health sync)
    public static let bulkSyncCharUUID = "7A260004-1508-4B5A-9C26-500000000004"

    /// Local Wi-Fi Bonjour service for high-bandwidth upgrade
    public static let bonjourServiceType = "_watchbridge._tcp"
    public static let lanDefaultPort: UInt16 = 49266
    /// Local HTTP Range & Proxy streaming server for Watch Video / YouTube / TikTok playback
    public static let videoRelayPort: UInt16 = 49268

    /// Local loopback bridge between Rootless BulletinBoard Tweak <-> WatchBridge iOS app
    public static let tweakBridgePort: UInt16 = 49265
    public static let appGroupID = "group.com.watchbridge.ios15"
    public static let darwinNotifyBulletin = "com.watchbridge.ios15.bulletin"
    public static let darwinNotifyReply = "com.watchbridge.ios15.reply"

    /// Priority Bundle IDs (Vietnam / Global)
    public static let zaloBundleID = "vn.com.vng.zingalo"
    public static let zaloPayBundleID = "vn.com.vng.zalopay"
    public static let messengerBundleID = "com.facebook.Messenger"
    public static let smsBundleID = "com.apple.MobileSMS"
    public static let phoneBundleID = "com.apple.mobilephone"
    public static let telegramBundleID = "ph.telegra.Telegraph"
    public static let whatsappBundleID = "net.whatsapp.WhatsApp"
    public static let facebookBundleID = "com.facebook.Facebook"
}

// MARK: - Transport State

public enum BridgeTransportMode: String, Codable, CaseIterable {
    case disconnected = "Chưa kết nối"
    case bleGatt = "Bluetooth BLE"
    case wifiLan = "Wi-Fi LAN"
    case webWatch = "Web Watch LAN"
    case dualActive = "BLE + Wi-Fi LAN"
}

// MARK: - Packet Envelope

public enum BridgePacketType: String, Codable {
    case handshake
    case handshakeAck
    case heartbeat
    case notification
    case quickReply
    case incomingCall
    case callAction
    case healthSnapshot
    case mediaState
    case mediaCommand
    case cameraControl
    case cameraFrame
    case faceConfig
    case quickToggle
    case pingDevice
    case quickRepliesSync
    case realtimeSync
    case realtimeAck
    case videoPlay
    case videoControl
    case videoSearchRequest
    case videoSearchResults
}

public struct BridgeEnvelope: Codable, Identifiable {
    public let id: String
    public let type: BridgePacketType
    public let timestamp: TimeInterval
    public let payload: Data
    public let signature: String?

    public init(
        id: String = UUID().uuidString,
        type: BridgePacketType,
        timestamp: TimeInterval = Date().timeIntervalSince1970,
        payload: Data,
        pairingPin: String? = nil
    ) {
        self.id = id
        self.type = type
        self.timestamp = timestamp
        self.payload = payload
        if let pin = pairingPin, !pin.isEmpty {
            self.signature = BridgeCrypto.sign(data: payload, pin: pin)
        } else {
            self.signature = nil
        }
    }

    public func verify(pairingPin: String) -> Bool {
        guard !pairingPin.isEmpty else { return true }
        guard let sig = signature else { return false }
        return BridgeCrypto.sign(data: payload, pin: pairingPin) == sig
    }
}

public enum BridgeCrypto {
    public static func sign(data: Data, pin: String) -> String {
        let key = SymmetricKey(data: Data(("WB265::" + pin).utf8))
        let mac = HMAC<SHA256>.authenticationCode(for: data, using: key)
        return mac.prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    public static func crc16(_ data: Data) -> UInt16 {
        var crc: UInt16 = 0xFFFF
        for byte in data {
            crc ^= UInt16(byte)
            for _ in 0..<8 {
                if (crc & 0x0001) != 0 {
                    crc = (crc >> 1) ^ 0xA001
                } else {
                    crc >>= 1
                }
            }
        }
        return crc
    }
}

// MARK: - BLE Chunk Framing (Handles MTU 20..512 bytes cleanly)

/// Binary chunk header (8 bytes):
/// [0..1] messageTag (UInt16 BE)
/// [2..3] chunkIndex (UInt16 BE)
/// [4..5] totalChunks (UInt16 BE)
/// [6..7] payloadCRC16 (UInt16 BE)
public enum BLEFrameCodec {
    public static let headerSize = 8

    public static func split(_ data: Data, maxChunkSize: Int = 160) -> [Data] {
        let payloadLimit = max(12, maxChunkSize - headerSize)
        let total = max(1, Int(ceil(Double(data.count) / Double(payloadLimit))))
        let tag = UInt16.random(in: 1...UInt16.max)
        let crc = BridgeCrypto.crc16(data)

        var chunks: [Data] = []
        chunks.reserveCapacity(total)

        for idx in 0..<total {
            let start = idx * payloadLimit
            let end = min(start + payloadLimit, data.count)
            let slice = data[start..<end]

            var frame = Data(capacity: headerSize + slice.count)
            var tBE = tag.bigEndian
            var iBE = UInt16(idx).bigEndian
            var cBE = UInt16(total).bigEndian
            var crcBE = crc.bigEndian

            frame.append(Data(bytes: &tBE, count: 2))
            frame.append(Data(bytes: &iBE, count: 2))
            frame.append(Data(bytes: &cBE, count: 2))
            frame.append(Data(bytes: &crcBE, count: 2))
            frame.append(slice)
            chunks.append(frame)
        }
        return chunks
    }
}

public final class BLEFrameReassembler {
    private struct Buffer {
        let total: Int
        let expectedCRC: UInt16
        var parts: [Int: Data] = [:]
        var updatedAt: Date = Date()
    }

    private var buffers: [UInt16: Buffer] = [:]

    public init() {}

    public func append(frame: Data) -> Data? {
        guard frame.count >= BLEFrameCodec.headerSize else { return nil }
        let tag = frame.readUInt16BE(at: 0)
        let index = Int(frame.readUInt16BE(at: 2))
        let total = Int(frame.readUInt16BE(at: 4))
        let crc = frame.readUInt16BE(at: 6)
        guard total > 0, index < total else { return nil }

        let slice = frame.subdata(in: BLEFrameCodec.headerSize..<frame.count)
        var buf = buffers[tag] ?? Buffer(total: total, expectedCRC: crc)
        buf.parts[index] = slice
        buf.updatedAt = Date()
        buffers[tag] = buf

        pruneStale()

        guard buf.parts.count == buf.total else { return nil }
        var combined = Data()
        for i in 0..<buf.total {
            guard let part = buf.parts[i] else { return nil }
            combined.append(part)
        }
        buffers.removeValue(forKey: tag)

        guard BridgeCrypto.crc16(combined) == buf.expectedCRC else {
            return nil
        }
        return combined
    }

    private func pruneStale() {
        let cutoff = Date().addingTimeInterval(-15)
        buffers = buffers.filter { $0.value.updatedAt > cutoff }
    }
}

private extension Data {
    func readUInt16BE(at offset: Int) -> UInt16 {
        let hi = UInt16(self[startIndex + offset]) << 8
        let lo = UInt16(self[startIndex + offset + 1])
        return hi | lo
    }
}

// MARK: - Domain Payloads

public struct HandshakePayload: Codable {
    public let deviceName: String
    public let osVersion: String
    public let appVersion: String
    public let pairingPin: String
    public let batteryPercent: Int
    public let lanHost: String?
    public let lanPort: UInt16?

    public init(
        deviceName: String,
        osVersion: String,
        appVersion: String = "1.0.0",
        pairingPin: String,
        batteryPercent: Int,
        lanHost: String? = nil,
        lanPort: UInt16? = nil
    ) {
        self.deviceName = deviceName
        self.osVersion = osVersion
        self.appVersion = appVersion
        self.pairingPin = pairingPin
        self.batteryPercent = batteryPercent
        self.lanHost = lanHost
        self.lanPort = lanPort
    }
}

public struct BridgeNotificationPayload: Codable, Identifiable, Equatable {
    public let id: String
    public let recordID: String
    public let bundleID: String
    public let appName: String
    public let title: String
    public let subtitle: String
    public let body: String
    public let timestamp: TimeInterval
    public let canQuickReply: Bool
    public let isHighPriority: Bool
    public let isZaloCall: Bool

    public var isZalo: Bool {
        bundleID.lowercased().contains("zingalo") || appName.lowercased().contains("zalo")
    }

    public init(
        id: String = UUID().uuidString,
        recordID: String = UUID().uuidString,
        bundleID: String,
        appName: String,
        title: String,
        subtitle: String = "",
        body: String,
        timestamp: TimeInterval = Date().timeIntervalSince1970,
        canQuickReply: Bool = true,
        isHighPriority: Bool = false,
        isZaloCall: Bool = false
    ) {
        self.id = id
        self.recordID = recordID
        self.bundleID = bundleID
        self.appName = appName
        self.title = title
        self.subtitle = subtitle
        self.body = body
        self.timestamp = timestamp
        self.canQuickReply = canQuickReply
        self.isHighPriority = isHighPriority
        self.isZaloCall = isZaloCall
    }
}

public struct QuickReplyPayload: Codable {
    public let notificationID: String
    public let recordID: String
    public let bundleID: String
    public let recipientTitle: String
    public let replyText: String
    public let sentAt: TimeInterval

    public init(
        notificationID: String,
        recordID: String,
        bundleID: String,
        recipientTitle: String,
        replyText: String,
        sentAt: TimeInterval = Date().timeIntervalSince1970
    ) {
        self.notificationID = notificationID
        self.recordID = recordID
        self.bundleID = bundleID
        self.recipientTitle = recipientTitle
        self.replyText = replyText
        self.sentAt = sentAt
    }
}

public struct IncomingCallPayload: Codable, Identifiable, Equatable {
    public let id: String
    public let callerName: String
    public let callerHandle: String
    public let sourceApp: String
    public let isVideo: Bool
    public let isActive: Bool

    public init(
        id: String = UUID().uuidString,
        callerName: String,
        callerHandle: String,
        sourceApp: String = "Điện thoại",
        isVideo: Bool = false,
        isActive: Bool = true
    ) {
        self.id = id
        self.callerName = callerName
        self.callerHandle = callerHandle
        self.sourceApp = sourceApp
        self.isVideo = isVideo
        self.isActive = isActive
    }
}

public enum CallActionKind: String, Codable {
    case accept
    case decline
    case mute
    case busyReply
}

public struct CallActionPayload: Codable {
    public let callID: String
    public let action: CallActionKind
    public let busyMessage: String?

    public init(callID: String, action: CallActionKind, busyMessage: String? = nil) {
        self.callID = callID
        self.action = action
        self.busyMessage = busyMessage
    }
}

public struct HealthSnapshotPayload: Codable, Equatable {
    public let heartRateBPM: Int
    public let spO2Percent: Int
    public let stepsToday: Int
    public let activeCalories: Int
    public let exerciseMinutes: Int
    public let standHours: Int
    public let watchBatteryPercent: Int
    public let isCharging: Bool
    public let capturedAt: TimeInterval

    public static let placeholder = HealthSnapshotPayload(
        heartRateBPM: 72,
        spO2Percent: 99,
        stepsToday: 6420,
        activeCalories: 385,
        exerciseMinutes: 26,
        standHours: 9,
        watchBatteryPercent: 86,
        isCharging: false,
        capturedAt: Date().timeIntervalSince1970
    )

    public init(
        heartRateBPM: Int,
        spO2Percent: Int,
        stepsToday: Int,
        activeCalories: Int,
        exerciseMinutes: Int,
        standHours: Int,
        watchBatteryPercent: Int,
        isCharging: Bool,
        capturedAt: TimeInterval = Date().timeIntervalSince1970
    ) {
        self.heartRateBPM = heartRateBPM
        self.spO2Percent = spO2Percent
        self.stepsToday = stepsToday
        self.activeCalories = activeCalories
        self.exerciseMinutes = exerciseMinutes
        self.standHours = standHours
        self.watchBatteryPercent = watchBatteryPercent
        self.isCharging = isCharging
        self.capturedAt = capturedAt
    }
}

public struct MediaStatePayload: Codable, Equatable {
    public let title: String
    public let artist: String
    public let album: String
    public let isPlaying: Bool
    public let volume: Float
    public let sourceApp: String

    public static let idle = MediaStatePayload(
        title: "Chưa phát nhạc",
        artist: "iPhone iOS 15.8",
        album: "",
        isPlaying: false,
        volume: 0.65,
        sourceApp: "MediaRemote"
    )

    public init(
        title: String,
        artist: String,
        album: String = "",
        isPlaying: Bool,
        volume: Float = 0.65,
        sourceApp: String = "Nhạc"
    ) {
        self.title = title
        self.artist = artist
        self.album = album
        self.isPlaying = isPlaying
        self.volume = volume
        self.sourceApp = sourceApp
    }
}

public enum MediaCommandKind: String, Codable {
    case playPause
    case nextTrack
    case previousTrack
    case volumeUp
    case volumeDown
}

public struct MediaCommandPayload: Codable {
    public let command: MediaCommandKind
    public init(command: MediaCommandKind) {
        self.command = command
    }
}

public enum CameraCommandKind: String, Codable {
    case openPreview
    case closePreview
    case captureNow
    case captureTimer3s
    case flipCamera
    case toggleFlash
}

public struct CameraControlPayload: Codable {
    public let command: CameraCommandKind
    public init(command: CameraCommandKind) {
        self.command = command
    }
}

public struct CameraFramePayload: Codable {
    public let jpegBase64: String
    public let width: Int
    public let height: Int
    public let capturedAt: TimeInterval

    public init(jpegBase64: String, width: Int, height: Int, capturedAt: TimeInterval = Date().timeIntervalSince1970) {
        self.jpegBase64 = jpegBase64
        self.width = width
        self.height = height
        self.capturedAt = capturedAt
    }
}

public struct QuickToggleStatePayload: Codable, Equatable {
    public var doNotDisturb: Bool
    public var theaterMode: Bool
    public var silentMode: Bool
    public var flashlightOn: Bool
    public var waterLock: Bool

    public init(
        doNotDisturb: Bool = false,
        theaterMode: Bool = false,
        silentMode: Bool = false,
        flashlightOn: Bool = false,
        waterLock: Bool = false
    ) {
        self.doNotDisturb = doNotDisturb
        self.theaterMode = theaterMode
        self.silentMode = silentMode
        self.flashlightOn = flashlightOn
        self.waterLock = waterLock
    }
}

public struct PingPayload: Codable {
    public let source: String
    public let strongHaptic: Bool
    public init(source: String, strongHaptic: Bool = true) {
        self.source = source
        self.strongHaptic = strongHaptic
    }
}

public struct QuickRepliesSyncPayload: Codable {
    public let replies: [String]
    public init(replies: [String]) {
        self.replies = replies
    }
}

// MARK: - Real-time Sync & Video / YouTube / TikTok Payloads

public struct RealtimeSyncPayload: Codable, Equatable {
    public let sequence: Int
    public let phoneEpochMs: Int64
    public let phoneBatteryPercent: Int
    public let phoneNetworkType: String
    public let activeMediaTitle: String
    public let activeVideoID: String?
    public let activeVideoPositionSec: Double
    public let activeVideoIsPlaying: Bool
    public let unreadZaloCount: Int

    public init(
        sequence: Int,
        phoneEpochMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
        phoneBatteryPercent: Int,
        phoneNetworkType: String = "Wi-Fi",
        activeMediaTitle: String = "",
        activeVideoID: String? = nil,
        activeVideoPositionSec: Double = 0,
        activeVideoIsPlaying: Bool = false,
        unreadZaloCount: Int = 0
    ) {
        self.sequence = sequence
        self.phoneEpochMs = phoneEpochMs
        self.phoneBatteryPercent = phoneBatteryPercent
        self.phoneNetworkType = phoneNetworkType
        self.activeMediaTitle = activeMediaTitle
        self.activeVideoID = activeVideoID
        self.activeVideoPositionSec = activeVideoPositionSec
        self.activeVideoIsPlaying = activeVideoIsPlaying
        self.unreadZaloCount = unreadZaloCount
    }
}

public struct RealtimeAckPayload: Codable {
    public let sequence: Int
    public let echoedPhoneEpochMs: Int64
    public let watchEpochMs: Int64
    public let watchBatteryPercent: Int

    public init(sequence: Int, echoedPhoneEpochMs: Int64, watchEpochMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000), watchBatteryPercent: Int) {
        self.sequence = sequence
        self.echoedPhoneEpochMs = echoedPhoneEpochMs
        self.watchEpochMs = watchEpochMs
        self.watchBatteryPercent = watchBatteryPercent
    }
}

public enum VideoSourcePlatform: String, Codable, CaseIterable, Identifiable {
    case youtube = "YouTube"
    case tiktok = "TikTok"
    case localVideo = "Video iPhone"
    case directURL = "Link trực tiếp"

    public var id: String { rawValue }
}

public struct VideoStreamPayload: Codable, Identifiable, Equatable {
    public let id: String
    public let platform: VideoSourcePlatform
    public let title: String
    public let author: String
    public let streamURL: String
    public let thumbnailURL: String?
    public let isVertical: Bool
    public let durationSeconds: Double
    public let startPositionSec: Double
    public let autoPlay: Bool

    public init(
        id: String = UUID().uuidString,
        platform: VideoSourcePlatform,
        title: String,
        author: String,
        streamURL: String,
        thumbnailURL: String? = nil,
        isVertical: Bool = false,
        durationSeconds: Double = 0,
        startPositionSec: Double = 0,
        autoPlay: Bool = true
    ) {
        self.id = id
        self.platform = platform
        self.title = title
        self.author = author
        self.streamURL = streamURL
        self.thumbnailURL = thumbnailURL
        self.isVertical = isVertical
        self.durationSeconds = durationSeconds
        self.startPositionSec = startPositionSec
        self.autoPlay = autoPlay
    }
}

public enum VideoControlAction: String, Codable {
    case play
    case pause
    case seekTo
    case seekForward10
    case seekBackward10
    case nextItem
    case previousItem
    case stop
}

public struct VideoControlPayload: Codable {
    public let videoID: String
    public let action: VideoControlAction
    public let positionSeconds: Double?

    public init(videoID: String, action: VideoControlAction, positionSeconds: Double? = nil) {
        self.videoID = videoID
        self.action = action
        self.positionSeconds = positionSeconds
    }
}

public struct VideoSearchRequestPayload: Codable {
    public let platform: VideoSourcePlatform
    public let query: String

    public init(platform: VideoSourcePlatform, query: String) {
        self.platform = platform
        self.query = query
    }
}

public struct VideoSearchItem: Codable, Identifiable, Equatable {
    public let id: String
    public let platform: VideoSourcePlatform
    public let title: String
    public let author: String
    public let durationText: String
    public let sourceURL: String
    public let thumbnailURL: String?
    public let isVertical: Bool

    public init(
        id: String,
        platform: VideoSourcePlatform,
        title: String,
        author: String,
        durationText: String,
        sourceURL: String,
        thumbnailURL: String? = nil,
        isVertical: Bool = false
    ) {
        self.id = id
        self.platform = platform
        self.title = title
        self.author = author
        self.durationText = durationText
        self.sourceURL = sourceURL
        self.thumbnailURL = thumbnailURL
        self.isVertical = isVertical
    }
}

public struct VideoSearchResultsPayload: Codable {
    public let platform: VideoSourcePlatform
    public let query: String
    public let items: [VideoSearchItem]

    public init(platform: VideoSourcePlatform, query: String, items: [VideoSearchItem]) {
        self.platform = platform
        self.query = query
        self.items = items
    }
}
