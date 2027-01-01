import Foundation
import CoreBluetooth
import Network
import WatchKit
import UIKit

/// Apple Watch (watchOS 26.5) companion bridge client connecting directly to iPhone iOS 15.8
/// over CoreBluetooth BLE GATT + Bonjour Wi-Fi LAN without Apple WatchConnectivity.
final class WatchClientManager: NSObject, ObservableObject {
    @Published var transportMode: BridgeTransportMode = .disconnected
    @Published var connectedPhoneName: String = "Đang tìm iPhone iOS 15.8..."
    @Published var pairingPin: String = "265158"
    @Published var isAuthenticated: Bool = false

    @Published var faceConfig: WatchFaceConfig = .default
    @Published var healthSnapshot: HealthSnapshotPayload = .placeholder
    @Published var notifications: [BridgeNotificationPayload] = []
    @Published var latestBannerNotification: BridgeNotificationPayload?
    @Published var activeCall: IncomingCallPayload?
    @Published var mediaState: MediaStatePayload = .idle
    @Published var quickToggles: QuickToggleStatePayload = QuickToggleStatePayload()
    @Published var quickReplies: [String] = [
        "Đang chạy xe, lát gọi lại nhé!",
        "Ok bạn nhé 👍",
        "Đợi mình 5 phút",
        "Đã nhận được rồi!"
    ]
    @Published var cameraPreviewImage: UIImage?

    // Real-time Sync & Video / YouTube / TikTok State
    @Published var clockOffsetMs: Int64 = 0
    @Published var phoneBatteryPercent: Int = 100
    @Published var isRealtimeLive: Bool = false
    @Published var activeVideoStream: VideoStreamPayload?
    @Published var videoIsPlaying: Bool = false
    @Published var videoSearchResults: [VideoSearchItem] = []
    @Published var latestVideoControl: VideoControlPayload?
    @Published var latestVideoControlNonce: Int = 0

    let healthSensor = WatchHealthSensorService()

    private var centralManager: CBCentralManager?
    private var connectedPeripheral: CBPeripheral?
    private var rxWriteChar: CBCharacteristic?
    private var bulkChar: CBCharacteristic?

    private var lanBrowser: NWBrowser?
    private var lanConnection: NWConnection?

    private let bleQueue = DispatchQueue(label: "com.watchbridge.watch.ble", qos: .userInitiated)
    private let lanQueue = DispatchQueue(label: "com.watchbridge.watch.lan", qos: .userInitiated)
    private let reassembler = BLEFrameReassembler()
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    override init() {
        super.init()
        if let saved = UserDefaults.standard.string(forKey: "wb_watch_pin"), saved.count == 6 {
            pairingPin = saved
        }
        healthSensor.onSnapshotReady = { [weak self] snap in
            self?.healthSnapshot = snap
            self?.sendPacket(type: .healthSnapshot, value: snap)
        }
        start()
    }

    func start() {
        healthSensor.start()
        bleQueue.async { [weak self] in
            guard let self = self, self.centralManager == nil else { return }
            self.centralManager = CBCentralManager(delegate: self, queue: self.bleQueue)
        }
        startLANBrowser()
    }

    func reconnectWithPin(_ newPin: String) {
        pairingPin = newPin
        UserDefaults.standard.set(newPin, forKey: "wb_watch_pin")
        sendHandshake()
    }

    // MARK: - Outbound Commands (Watch -> iPhone iOS 15.8)

    func sendQuickReply(for notification: BridgeNotificationPayload, text: String) {
        let payload = QuickReplyPayload(
            notificationID: notification.id,
            recordID: notification.recordID,
            bundleID: notification.bundleID,
            recipientTitle: notification.title,
            replyText: text
        )
        sendPacket(type: .quickReply, value: payload)
        WKInterfaceDevice.current().play(.success)
    }

    func sendCallAction(_ action: CallActionKind, busyMessage: String? = nil) {
        guard let call = activeCall else { return }
        let payload = CallActionPayload(callID: call.id, action: action, busyMessage: busyMessage)
        sendPacket(type: .callAction, value: payload)
        if action == .decline || action == .busyReply {
            activeCall = nil
        }
        WKInterfaceDevice.current().play(.click)
    }

    func sendMediaCommand(_ kind: MediaCommandKind) {
        sendPacket(type: .mediaCommand, value: MediaCommandPayload(command: kind))
        WKInterfaceDevice.current().play(.click)
    }

    func sendCameraCommand(_ kind: CameraCommandKind) {
        sendPacket(type: .cameraControl, value: CameraControlPayload(command: kind))
        WKInterfaceDevice.current().play(.click)
    }

    func pingPhone() {
        let ping = PingPayload(source: WKInterfaceDevice.current().name, strongHaptic: true)
        sendPacket(type: .pingDevice, value: ping)
        WKInterfaceDevice.current().play(.directionUp)
    }

    func pushQuickToggles() {
        sendPacket(type: .quickToggle, value: quickToggles)
    }

    func requestYouTubeSearch(_ query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        sendPacket(type: .videoSearchRequest, value: VideoSearchRequestPayload(platform: .youtube, query: trimmed))
        WKInterfaceDevice.current().play(.click)
    }

    func selectVideoSearchItem(_ item: VideoSearchItem) {
        let req = VideoStreamPayload(
            id: item.id,
            platform: item.platform,
            title: item.title,
            author: item.author,
            streamURL: item.sourceURL,
            thumbnailURL: item.thumbnailURL,
            isVertical: item.isVertical,
            autoPlay: true
        )
        sendPacket(type: .videoPlay, value: req)
        WKInterfaceDevice.current().play(.click)
    }

    func sendVideoControl(_ action: VideoControlAction, positionSeconds: Double? = nil) {
        let vid = activeVideoStream?.id ?? ""
        if action == .play { videoIsPlaying = true }
        if action == .pause { videoIsPlaying = false }
        if action == .stop {
            videoIsPlaying = false
            activeVideoStream = nil
        }
        sendPacket(type: .videoControl, value: VideoControlPayload(videoID: vid, action: action, positionSeconds: positionSeconds))
        WKInterfaceDevice.current().play(.click)
    }

    private func sendHandshake() {
        let device = WKInterfaceDevice.current()
        let battery = device.batteryLevel >= 0 ? Int((device.batteryLevel * 100).rounded()) : 85
        let hs = HandshakePayload(
            deviceName: device.name,
            osVersion: device.systemVersion,
            pairingPin: pairingPin,
            batteryPercent: battery
        )
        sendPacket(type: .handshake, value: hs)
    }

    private func sendPacket<T: Encodable>(type: BridgePacketType, value: T) {
        guard let body = try? encoder.encode(value) else { return }
        let envelope = BridgeEnvelope(type: type, payload: body, pairingPin: pairingPin)
        guard let raw = try? encoder.encode(envelope) else { return }

        // Prefer Wi-Fi LAN if ready
        if let conn = lanConnection, conn.state == .ready {
            var lenBE = UInt32(raw.count).bigEndian
            var packet = Data(bytes: &lenBE, count: 4)
            packet.append(raw)
            conn.send(content: packet, completion: .idempotent)
            return
        }

        // Fallback to CoreBluetooth BLE GATT Write
        bleQueue.async { [weak self] in
            guard let self = self,
                  let peripheral = self.connectedPeripheral,
                  let char = self.rxWriteChar else { return }
            let mtu = max(20, min(peripheral.maximumWriteValueLength(for: .withoutResponse), 180))
            let frames = BLEFrameCodec.split(raw, maxChunkSize: mtu)
            for frame in frames {
                peripheral.writeValue(frame, for: char, type: .withResponse)
            }
        }
    }

    // MARK: - Inbound Handler (iPhone iOS 15.8 -> Apple Watch)

    private func handleEnvelope(_ envelope: BridgeEnvelope) {
        guard envelope.type == .handshakeAck || envelope.verify(pairingPin: pairingPin) else { return }

        switch envelope.type {
        case .handshakeAck:
            if let ack = try? decoder.decode(HandshakePayload.self, from: envelope.payload) {
                connectedPhoneName = "\(ack.deviceName) (iOS \(ack.osVersion))"
                isAuthenticated = true
                WKInterfaceDevice.current().play(.success)
                healthSensor.refreshAllMetrics()
            }

        case .notification:
            if let notif = try? decoder.decode(BridgeNotificationPayload.self, from: envelope.payload) {
                notifications.insert(notif, at: 0)
                if notifications.count > 30 {
                    notifications.removeLast()
                }
                if !quickToggles.doNotDisturb {
                    latestBannerNotification = notif
                    WKInterfaceDevice.current().play(notif.isZalo ? .notification : .click)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 5.0) { [weak self] in
                        if self?.latestBannerNotification?.id == notif.id {
                            self?.latestBannerNotification = nil
                        }
                    }
                }
            }

        case .incomingCall:
            if let call = try? decoder.decode(IncomingCallPayload.self, from: envelope.payload) {
                activeCall = call.isActive ? call : nil
                if call.isActive && !quickToggles.doNotDisturb {
                    WKInterfaceDevice.current().play(.notification)
                }
            }

        case .faceConfig:
            if let config = try? decoder.decode(WatchFaceConfig.self, from: envelope.payload) {
                faceConfig = config
                WKInterfaceDevice.current().play(.click)
            }

        case .quickToggle:
            if let toggles = try? decoder.decode(QuickToggleStatePayload.self, from: envelope.payload) {
                quickToggles = toggles
            }

        case .mediaState:
            if let media = try? decoder.decode(MediaStatePayload.self, from: envelope.payload) {
                mediaState = media
            }

        case .cameraFrame:
            if let frame = try? decoder.decode(CameraFramePayload.self, from: envelope.payload),
               let data = Data(base64Encoded: frame.jpegBase64),
               let img = UIImage(data: data) {
                cameraPreviewImage = img
            }

        case .quickRepliesSync:
            if let sync = try? decoder.decode(QuickRepliesSyncPayload.self, from: envelope.payload), !sync.replies.isEmpty {
                quickReplies = sync.replies
            }

        case .pingDevice:
            for i in 0..<4 {
                DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.55) {
                    WKInterfaceDevice.current().play(.notification)
                }
            }

        case .realtimeSync:
            if let sync = try? decoder.decode(RealtimeSyncPayload.self, from: envelope.payload) {
                let watchNowMs = Int64(Date().timeIntervalSince1970 * 1000)
                clockOffsetMs = sync.phoneEpochMs - watchNowMs
                phoneBatteryPercent = sync.phoneBatteryPercent
                isRealtimeLive = true
                if sync.activeVideoID != nil {
                    videoIsPlaying = sync.activeVideoIsPlaying
                }
                let watchBatt = WKInterfaceDevice.current().batteryLevel >= 0
                    ? Int((WKInterfaceDevice.current().batteryLevel * 100).rounded())
                    : healthSnapshot.watchBatteryPercent
                let ack = RealtimeAckPayload(
                    sequence: sync.sequence,
                    echoedPhoneEpochMs: sync.phoneEpochMs,
                    watchEpochMs: watchNowMs,
                    watchBatteryPercent: watchBatt
                )
                sendPacket(type: .realtimeAck, value: ack)
            }

        case .videoPlay:
            if let stream = try? decoder.decode(VideoStreamPayload.self, from: envelope.payload) {
                activeVideoStream = stream
                videoIsPlaying = stream.autoPlay
                WKInterfaceDevice.current().play(.start)
            }

        case .videoControl:
            if let ctrl = try? decoder.decode(VideoControlPayload.self, from: envelope.payload) {
                latestVideoControl = ctrl
                latestVideoControlNonce += 1
                switch ctrl.action {
                case .play: videoIsPlaying = true
                case .pause: videoIsPlaying = false
                case .stop:
                    videoIsPlaying = false
                    activeVideoStream = nil
                default: break
                }
            }

        case .videoSearchResults:
            if let res = try? decoder.decode(VideoSearchResultsPayload.self, from: envelope.payload) {
                videoSearchResults = res.items
                WKInterfaceDevice.current().play(.notification)
            }

        default:
            break
        }
    }

    // MARK: - Wi-Fi LAN Bonjour Client

    private func startLANBrowser() {
        lanQueue.async { [weak self] in
            guard let self = self, self.lanBrowser == nil else { return }
            let params = NWParameters()
            params.includePeerToPeer = true
            let browser = NWBrowser(for: .bonjour(type: WatchBridgeConstants.bonjourServiceType, domain: nil), using: params)
            browser.browseResultsChangedHandler = { [weak self] results, _ in
                guard let self = self, self.lanConnection == nil else { return }
                if let first = results.first {
                    self.connectLAN(endpoint: first.endpoint)
                }
            }
            browser.start(queue: self.lanQueue)
            self.lanBrowser = browser
        }
    }

    private func connectLAN(endpoint: NWEndpoint) {
        let conn = NWConnection(to: endpoint, using: .tcp)
        lanConnection = conn
        conn.stateUpdateHandler = { [weak self] state in
            guard let self = self else { return }
            switch state {
            case .ready:
                self.updateTransportMode()
                self.sendHandshake()
                self.readLANHeader(conn)
            case .failed, .cancelled:
                self.lanConnection = nil
                self.updateTransportMode()
            default:
                break
            }
        }
        conn.start(queue: lanQueue)
    }

    private func readLANHeader(_ conn: NWConnection) {
        conn.receive(minimumIncompleteLength: 4, maximumLength: 4) { [weak self] data, _, isComplete, error in
            guard let self = self else { return }
            if let data = data, data.count == 4, error == nil {
                let len = data.withUnsafeBytes { $0.load(as: UInt32.self).bigEndian }
                guard len > 0, len < 2_500_000 else { conn.cancel(); return }
                self.readLANBody(Int(len), conn: conn)
            } else if isComplete || error != nil {
                conn.cancel()
            }
        }
    }

    private func readLANBody(_ len: Int, conn: NWConnection) {
        conn.receive(minimumIncompleteLength: len, maximumLength: len) { [weak self] data, _, isComplete, error in
            guard let self = self else { return }
            if let data = data, data.count == len, error == nil {
                if let env = try? self.decoder.decode(BridgeEnvelope.self, from: data) {
                    DispatchQueue.main.async { self.handleEnvelope(env) }
                }
                self.readLANHeader(conn)
            } else if isComplete || error != nil {
                conn.cancel()
            }
        }
    }

    private func updateTransportMode() {
        let hasBLE = connectedPeripheral?.state == .connected && rxWriteChar != nil
        let hasLAN = lanConnection?.state == .ready
        DispatchQueue.main.async {
            if hasBLE && hasLAN {
                self.transportMode = .dualActive
            } else if hasLAN {
                self.transportMode = .wifiLan
            } else if hasBLE {
                self.transportMode = .bleGatt
            } else {
                self.transportMode = .disconnected
            }
        }
    }
}

extension WatchClientManager: CBCentralManagerDelegate, CBPeripheralDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn {
            central.scanForPeripherals(
                withServices: [CBUUID(string: WatchBridgeConstants.bleServiceUUID)],
                options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
            )
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        connectedPeripheral = peripheral
        peripheral.delegate = self
        central.stopScan()
        central.connect(peripheral, options: nil)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices([CBUUID(string: WatchBridgeConstants.bleServiceUUID)])
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        rxWriteChar = nil
        bulkChar = nil
        updateTransportMode()
        central.scanForPeripherals(withServices: [CBUUID(string: WatchBridgeConstants.bleServiceUUID)], options: nil)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let services = peripheral.services else { return }
        for service in services {
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard let chars = service.characteristics else { return }
        for char in chars {
            let uuid = char.uuid.uuidString.uppercased()
            if uuid == WatchBridgeConstants.txNotifyCharUUID {
                peripheral.setNotifyValue(true, for: char)
            } else if uuid == WatchBridgeConstants.rxWriteCharUUID {
                rxWriteChar = char
            } else if uuid == WatchBridgeConstants.bulkSyncCharUUID {
                bulkChar = char
                peripheral.setNotifyValue(true, for: char)
            }
        }
        updateTransportMode()
        sendHandshake()
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let data = characteristic.value, let full = reassembler.append(frame: data) else { return }
        if let env = try? decoder.decode(BridgeEnvelope.self, from: full) {
            DispatchQueue.main.async { [weak self] in
                self?.handleEnvelope(env)
            }
        }
    }
}
