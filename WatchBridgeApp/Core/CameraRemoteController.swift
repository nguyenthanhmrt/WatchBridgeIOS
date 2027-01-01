import Foundation
import AVFoundation
import UIKit
import Photos

/// Drives the iPhone camera for Camera Remote on Apple Watch (watchOS 26.5):
/// - Streams compressed JPEG preview frames over Wi-Fi LAN / BLE Bulk channel
/// - Captures full-resolution photos on remote shutter or 3-second countdown
final class CameraRemoteController: NSObject, ObservableObject {
    @Published private(set) var isRunning: Bool = false
    @Published private(set) var isUsingFrontCamera: Bool = false
    @Published private(set) var isFlashEnabled: Bool = false
    @Published private(set) var countdownSeconds: Int = 0
    @Published private(set) var lastCapturedImage: UIImage?
    @Published private(set) var statusText: String = "Camera Remote sẵn sàng"

    let session = AVCaptureSession()
    var onPreviewFrameReady: ((CameraFramePayload) -> Void)?

    private let sessionQueue = DispatchQueue(label: "com.watchbridge.ios15.camera", qos: .userInitiated)
    private let videoOutput = AVCaptureVideoDataOutput()
    private let photoOutput = AVCapturePhotoOutput()
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private var lastFrameSentAt: TimeInterval = 0
    private var isConfigured = false

    func startSession() {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            if !self.isConfigured {
                self.configureSession(useFront: self.isUsingFrontCamera)
            }
            if !self.session.isRunning {
                self.session.startRunning()
                DispatchQueue.main.async {
                    self.isRunning = true
                    self.statusText = "Đang truyền khung hình sang Apple Watch"
                }
            }
        }
    }

    func stopSession() {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            if self.session.isRunning {
                self.session.stopRunning()
                DispatchQueue.main.async {
                    self.isRunning = false
                    self.statusText = "Đã tắt xem trước Camera"
                }
            }
        }
    }

    func flipCamera() {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            let nextFront = !self.isUsingFrontCamera
            self.configureSession(useFront: nextFront)
            DispatchQueue.main.async {
                self.isUsingFrontCamera = nextFront
            }
        }
    }

    func toggleFlash() {
        DispatchQueue.main.async {
            self.isFlashEnabled.toggle()
        }
    }

    func triggerCapture(withTimer3s: Bool) {
        if withTimer3s {
            DispatchQueue.main.async {
                self.countdownSeconds = 3
                self.statusText = "Hẹn giờ chụp 3 giây..."
            }
            for step in 1...3 {
                DispatchQueue.main.asyncAfter(deadline: .now() + Double(step)) { [weak self] in
                    guard let self = self else { return }
                    let remaining = 3 - step
                    self.countdownSeconds = remaining
                    if remaining == 0 {
                        self.capturePhotoNow()
                    }
                }
            }
        } else {
            capturePhotoNow()
        }
    }

    private func capturePhotoNow() {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            if !self.session.isRunning {
                self.configureSession(useFront: self.isUsingFrontCamera)
                self.session.startRunning()
            }
            let settings = AVCapturePhotoSettings()
            if self.photoOutput.supportedFlashModes.contains(.on) {
                settings.flashMode = self.isFlashEnabled ? .on : .off
            }
            self.photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }

    private func configureSession(useFront: Bool) {
        session.beginConfiguration()
        session.sessionPreset = .photo

        for input in session.inputs {
            session.removeInput(input)
        }

        let position: AVCaptureDevice.Position = useFront ? .front : .back
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            session.commitConfiguration()
            DispatchQueue.main.async {
                self.statusText = "Không truy cập được Camera iPhone"
            }
            return
        }
        session.addInput(input)

        if !session.outputs.contains(videoOutput) {
            videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            videoOutput.alwaysDiscardsLateVideoFrames = true
            videoOutput.setSampleBufferDelegate(self, queue: sessionQueue)
            if session.canAddOutput(videoOutput) {
                session.addOutput(videoOutput)
            }
        }

        if !session.outputs.contains(photoOutput), session.canAddOutput(photoOutput) {
            session.addOutput(photoOutput)
        }

        session.commitConfiguration()
        isConfigured = true
    }
}

extension CameraRemoteController: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        let now = Date().timeIntervalSince1970
        // Throttle preview frames to ~4 FPS to preserve BLE/Wi-Fi battery
        guard now - lastFrameSentAt >= 0.25 else { return }
        lastFrameSentAt = now

        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        let scaled = ciImage.transformed(by: CGAffineTransform(scaleX: 0.22, y: 0.22))
        guard let cgImage = ciContext.createCGImage(scaled, from: scaled.extent) else { return }

        let uiImage = UIImage(cgImage: cgImage, scale: 1.0, orientation: .right)
        guard let jpeg = uiImage.jpegData(compressionQuality: 0.42) else { return }

        let payload = CameraFramePayload(
            jpegBase64: jpeg.base64EncodedString(),
            width: Int(uiImage.size.width),
            height: Int(uiImage.size.height)
        )
        DispatchQueue.main.async { [weak self] in
            self?.onPreviewFrameReady?(payload)
        }
    }
}

extension CameraRemoteController: AVCapturePhotoCaptureDelegate {
    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: Error?
    ) {
        guard error == nil, let data = photo.fileDataRepresentation(), let image = UIImage(data: data) else {
            DispatchQueue.main.async {
                self.statusText = "Chụp ảnh thất bại"
            }
            return
        }

        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            if status == .authorized || status == .limited {
                PHPhotoLibrary.shared().performChanges {
                    let req = PHAssetCreationRequest.forAsset()
                    req.addResource(with: .photo, data: data, options: nil)
                }
            }
        }

        DispatchQueue.main.async {
            self.lastCapturedImage = image
            self.statusText = "Đã chụp & lưu ảnh vào Thư viện!"
        }
    }
}
