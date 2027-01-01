import Foundation
import CoreBluetooth
import Combine

/// CoreBluetooth GATT Peripheral on iPhone iOS 15.8.
/// Acts as an independent low-energy bridge so watchOS 26.5 can connect directly
/// without relying on Apple's version-locked NanoRegistry / WatchConnectivity.
final class BLEPeripheralEngine: NSObject, ObservableObject {
    @Published private(set) var bluetoothState: CBManagerState = .unknown
    @Published private(set) var isAdvertising: Bool = false
    @Published private(set) var subscribedCentralCount: Int = 0
    @Published private(set) var negotiatedMTU: Int = 160

    var onEnvelopeReceived: ((BridgeEnvelope) -> Void)?
    var onLog: ((String) -> Void)?

    private var peripheralManager: CBPeripheralManager?
    private let queue = DispatchQueue(label: "com.watchbridge.ios15.ble", qos: .userInitiated)

    private var txCharacteristic: CBMutableCharacteristic?
    private var rxCharacteristic: CBMutableCharacteristic?
    private var bulkCharacteristic: CBMutableCharacteristic?
    private var subscribedCentrals: [CBCentral] = []

    private var pendingChunks: [(data: Data, isBulk: Bool)] = []
    private let reassembler = BLEFrameReassembler()
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private var isServicePublished = false

    override init() {
        super.init()
    }

    func start() {
        queue.async { [weak self] in
            guard let self = self, self.peripheralManager == nil else { return }
            self.peripheralManager = CBPeripheralManager(
                delegate: self,
                queue: self.queue,
                options: [
                    CBPeripheralManagerOptionRestoreIdentifierKey: "com.watchbridge.ios15.peripheral",
                    CBPeripheralManagerOptionShowPowerAlertKey: true
                ]
            )
            self.emitLog("BLE GATT Peripheral khởi tạo (iOS 15.8 Background Restore)")
        }
    }

    func stop() {
        queue.async { [weak self] in
            guard let self = self else { return }
            self.peripheralManager?.stopAdvertising()
            DispatchQueue.main.async {
                self.isAdvertising = false
            }
            self.emitLog("BLE GATT đã tạm dừng quảng bá")
        }
    }

    func send(envelope: BridgeEnvelope, useBulkChannel: Bool = false) {
        queue.async { [weak self] in
            guard let self = self else { return }
            guard !self.subscribedCentrals.isEmpty else { return }
            guard let raw = try? self.encoder.encode(envelope) else { return }

            let mtu = self.subscribedCentrals.map { $0.maximumUpdateValueLength }.min() ?? 160
            let safeMTU = max(20, min(mtu, 480))
            DispatchQueue.main.async {
                self.negotiatedMTU = safeMTU
            }

            let frames = BLEFrameCodec.split(raw, maxChunkSize: safeMTU)
            for frame in frames {
                self.pendingChunks.append((data: frame, isBulk: useBulkChannel))
            }
            self.drainPendingQueue()
        }
    }

    private func publishServiceIfNeeded() {
        guard let pm = peripheralManager, pm.state == .poweredOn else { return }
        if !isServicePublished {
            let serviceUUID = CBUUID(string: WatchBridgeConstants.bleServiceUUID)
            let txUUID = CBUUID(string: WatchBridgeConstants.txNotifyCharUUID)
            let rxUUID = CBUUID(string: WatchBridgeConstants.rxWriteCharUUID)
            let bulkUUID = CBUUID(string: WatchBridgeConstants.bulkSyncCharUUID)

            let tx = CBMutableCharacteristic(
                type: txUUID,
                properties: [.notify, .read],
                value: nil,
                permissions: [.readable]
            )
            let rx = CBMutableCharacteristic(
                type: rxUUID,
                properties: [.write, .writeWithoutResponse],
                value: nil,
                permissions: [.writeable]
            )
            let bulk = CBMutableCharacteristic(
                type: bulkUUID,
                properties: [.notify, .writeWithoutResponse],
                value: nil,
                permissions: [.readable, .writeable]
            )

            let service = CBMutableService(type: serviceUUID, primary: true)
            service.characteristics = [tx, rx, bulk]

            txCharacteristic = tx
            rxCharacteristic = rx
            bulkCharacteristic = bulk
            pm.add(service)
            isServicePublished = true
        }

        if !pm.isAdvertising {
            pm.startAdvertising([
                CBAdvertisementDataLocalNameKey: "WatchBridge-iOS15",
                CBAdvertisementDataServiceUUIDsKey: [CBUUID(string: WatchBridgeConstants.bleServiceUUID)]
            ])
        }
    }

    private func drainPendingQueue() {
        guard let pm = peripheralManager, pm.state == .poweredOn else { return }
        while !pendingChunks.isEmpty {
            let item = pendingChunks[0]
            guard let char = item.isBulk ? bulkCharacteristic : txCharacteristic else {
                pendingChunks.removeFirst()
                continue
            }
            let sent = pm.updateValue(item.data, for: char, onSubscribedCentrals: nil)
            if sent {
                pendingChunks.removeFirst()
            } else {
                // Wait for peripheralManagerIsReady(toUpdateSubscribers:)
                break
            }
        }
    }

    private func emitLog(_ text: String) {
        DispatchQueue.main.async { [weak self] in
            self?.onLog?(text)
        }
    }
}

extension BLEPeripheralEngine: CBPeripheralManagerDelegate {
    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        DispatchQueue.main.async {
            self.bluetoothState = peripheral.state
        }
        switch peripheral.state {
        case .poweredOn:
            emitLog("Bluetooth đã bật — bắt đầu quảng bá dịch vụ WatchBridge GATT")
            publishServiceIfNeeded()
        case .poweredOff:
            DispatchQueue.main.async {
                self.isAdvertising = false
                self.subscribedCentralCount = 0
            }
            emitLog("Bluetooth đang tắt")
        case .unauthorized:
            emitLog("Thiếu quyền Bluetooth — hãy bật trong Cài đặt iPhone")
        default:
            break
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, willRestoreState dict: [String: Any]) {
        emitLog("Khôi phục phiên BLE nền từ iOS 15.8")
    }

    func peripheralManagerDidStartAdvertising(_ peripheral: CBPeripheralManager, error: Error?) {
        if let error = error {
            emitLog("Lỗi quảng bá BLE: \(error.localizedDescription)")
            return
        }
        DispatchQueue.main.async {
            self.isAdvertising = true
        }
        emitLog("Đang quảng bá BLE cho Apple Watch watchOS 26.5")
    }

    func peripheralManager(
        _ peripheral: CBPeripheralManager,
        central: CBCentral,
        didSubscribeTo characteristic: CBCharacteristic
    ) {
        if !subscribedCentrals.contains(where: { $0.identifier == central.identifier }) {
            subscribedCentrals.append(central)
        }
        let mtu = central.maximumUpdateValueLength
        DispatchQueue.main.async {
            self.subscribedCentralCount = self.subscribedCentrals.count
            self.negotiatedMTU = mtu
        }
        emitLog("Apple Watch đã đăng ký kênh BLE (MTU: \(mtu) bytes)")
    }

    func peripheralManager(
        _ peripheral: CBPeripheralManager,
        central: CBCentral,
        didUnsubscribeFrom characteristic: CBCharacteristic
    ) {
        subscribedCentrals.removeAll { $0.identifier == central.identifier }
        DispatchQueue.main.async {
            self.subscribedCentralCount = self.subscribedCentrals.count
        }
        emitLog("Apple Watch đã ngắt đăng ký kênh BLE")
    }

    func peripheralManagerIsReady(toUpdateSubscribers peripheral: CBPeripheralManager) {
        drainPendingQueue()
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        for req in requests {
            if let data = req.value, let fullData = reassembler.append(frame: data) {
                if let envelope = try? decoder.decode(BridgeEnvelope.self, from: fullData) {
                    DispatchQueue.main.async { [weak self] in
                        self?.onEnvelopeReceived?(envelope)
                    }
                }
            }
            peripheral.respond(to: req, withResult: .success)
        }
    }
}
