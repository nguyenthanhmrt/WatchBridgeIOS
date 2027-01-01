import Foundation
import Network
import UIKit

/// High-speed local Wi-Fi / Bonjour TCP server for Camera Remote live frames
/// and fast Health/Face sync whenever iPhone iOS 15.8 and Watch watchOS 26.5 share Wi-Fi/Hotspot.
final class LANBridgeServer: ObservableObject {
    @Published private(set) var isListening: Bool = false
    @Published private(set) var connectedPeerCount: Int = 0
    @Published private(set) var listeningPort: UInt16 = WatchBridgeConstants.lanDefaultPort

    var onEnvelopeReceived: ((BridgeEnvelope) -> Void)?
    var onLog: ((String) -> Void)?

    private var listener: NWListener?
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    private let queue = DispatchQueue(label: "com.watchbridge.ios15.lan", qos: .userInitiated)
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    func start() {
        queue.async { [weak self] in
            guard let self = self, self.listener == nil else { return }
            do {
                let params = NWParameters.tcp
                params.allowLocalEndpointReuse = true
                let port = NWEndpoint.Port(rawValue: WatchBridgeConstants.lanDefaultPort) ?? .any
                let listener = try NWListener(using: params, on: port)
                let serviceName = UIDevice.current.name
                listener.service = NWListener.Service(
                    name: serviceName,
                    type: WatchBridgeConstants.bonjourServiceType
                )

                listener.stateUpdateHandler = { [weak self] state in
                    guard let self = self else { return }
                    switch state {
                    case .ready:
                        let actualPort = listener.port?.rawValue ?? WatchBridgeConstants.lanDefaultPort
                        DispatchQueue.main.async {
                            self.isListening = true
                            self.listeningPort = actualPort
                        }
                        self.emitLog("Wi-Fi LAN Bonjour sẵn sàng cổng \(actualPort)")
                    case .failed(let error):
                        DispatchQueue.main.async {
                            self.isListening = false
                        }
                        self.emitLog("Lỗi Wi-Fi LAN: \(error.localizedDescription)")
                    default:
                        break
                    }
                }

                listener.newConnectionHandler = { [weak self] connection in
                    self?.accept(connection)
                }

                listener.start(queue: self.queue)
                self.listener = listener
            } catch {
                self.emitLog("Không khởi tạo được LAN server: \(error.localizedDescription)")
            }
        }
    }

    func stop() {
        queue.async { [weak self] in
            guard let self = self else { return }
            self.listener?.cancel()
            self.listener = nil
            self.connections.values.forEach { $0.cancel() }
            self.connections.removeAll()
            DispatchQueue.main.async {
                self.isListening = false
                self.connectedPeerCount = 0
            }
        }
    }

    func send(envelope: BridgeEnvelope) {
        queue.async { [weak self] in
            guard let self = self, !self.connections.isEmpty else { return }
            guard let body = try? self.encoder.encode(envelope) else { return }
            var lenBE = UInt32(body.count).bigEndian
            var packet = Data(bytes: &lenBE, count: 4)
            packet.append(body)

            for conn in self.connections.values {
                conn.send(content: packet, completion: .idempotent)
            }
        }
    }

    private func accept(_ connection: NWConnection) {
        let key = ObjectIdentifier(connection)
        connections[key] = connection

        connection.stateUpdateHandler = { [weak self] state in
            guard let self = self else { return }
            switch state {
            case .ready:
                DispatchQueue.main.async {
                    self.connectedPeerCount = self.connections.count
                }
                self.emitLog("Apple Watch đã kết nối Wi-Fi LAN tốc độ cao")
                self.readHeader(from: connection)
            case .failed, .cancelled:
                self.connections.removeValue(forKey: key)
                DispatchQueue.main.async {
                    self.connectedPeerCount = self.connections.count
                }
            default:
                break
            }
        }

        connection.start(queue: queue)
    }

    private func readHeader(from connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 4, maximumLength: 4) { [weak self] data, _, isComplete, error in
            guard let self = self else { return }
            if let data = data, data.count == 4, error == nil {
                let length = data.withUnsafeBytes { ptr -> UInt32 in
                    ptr.load(as: UInt32.self).bigEndian
                }
                guard length > 0, length < 2_500_000 else {
                    connection.cancel()
                    return
                }
                self.readBody(length: Int(length), from: connection)
            } else if isComplete || error != nil {
                connection.cancel()
            }
        }
    }

    private func readBody(length: Int, from connection: NWConnection) {
        connection.receive(minimumIncompleteLength: length, maximumLength: length) { [weak self] data, _, isComplete, error in
            guard let self = self else { return }
            if let data = data, data.count == length, error == nil {
                if let envelope = try? self.decoder.decode(BridgeEnvelope.self, from: data) {
                    DispatchQueue.main.async {
                        self.onEnvelopeReceived?(envelope)
                    }
                }
                self.readHeader(from: connection)
            } else if isComplete || error != nil {
                connection.cancel()
            }
        }
    }

    private func emitLog(_ text: String) {
        DispatchQueue.main.async { [weak self] in
            self?.onLog?(text)
        }
    }
}
