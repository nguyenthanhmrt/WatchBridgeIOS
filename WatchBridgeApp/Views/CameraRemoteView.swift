import SwiftUI
import AVFoundation

struct CameraPreviewSurface: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.videoPreviewLayer.session = session
        view.videoPreviewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var videoPreviewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}

struct CameraRemoteView: View {
    @EnvironmentObject var manager: WatchBridgeManager
    @Environment(\.presentationMode) var presentationMode

    var body: some View {
        CameraRemoteContent(camera: manager.cameraController) {
            manager.cameraController.stopSession()
            manager.isShowingCameraRemoteSheet = false
            presentationMode.wrappedValue.dismiss()
        }
    }
}

private struct CameraRemoteContent: View {
    @ObservedObject var camera: CameraRemoteController
    let onClose: () -> Void

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            CameraPreviewSurface(session: camera.session)
                .ignoresSafeArea()

            VStack {
                HStack {
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.headline)
                            .padding(12)
                            .background(Color.black.opacity(0.6))
                            .foregroundColor(.white)
                            .clipShape(Circle())
                    }

                    Spacer()

                    Text(camera.statusText)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.black.opacity(0.65))
                        .foregroundColor(WatchTheme.watchOrange)
                        .clipShape(Capsule())

                    Spacer()

                    Button(action: { camera.toggleFlash() }) {
                        Image(systemName: camera.isFlashEnabled ? "bolt.fill" : "bolt.slash.fill")
                            .font(.headline)
                            .padding(12)
                            .background(Color.black.opacity(0.6))
                            .foregroundColor(camera.isFlashEnabled ? WatchTheme.watchOrange : .white)
                            .clipShape(Circle())
                    }
                }
                .padding()

                Spacer()

                if camera.countdownSeconds > 0 {
                    Text("\(camera.countdownSeconds)")
                        .font(.system(size: 84, weight: .black, design: .rounded))
                        .foregroundColor(WatchTheme.watchOrange)
                        .shadow(radius: 12)
                }

                Spacer()

                HStack(spacing: 32) {
                    if let img = camera.lastCapturedImage {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 50, height: 50)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white, lineWidth: 1.5))
                    } else {
                        RoundedRectangle(cornerRadius: 10)
                            .fill(Color.white.opacity(0.15))
                            .frame(width: 50, height: 50)
                    }

                    Button(action: { camera.triggerCapture(withTimer3s: false) }) {
                        ZStack {
                            Circle()
                                .stroke(Color.white, lineWidth: 4)
                                .frame(width: 72, height: 72)
                            Circle()
                                .fill(Color.white)
                                .frame(width: 58, height: 58)
                        }
                    }

                    Button(action: { camera.flipCamera() }) {
                        Image(systemName: "arrow.triangle.2.circlepath.camera.fill")
                            .font(.title2)
                            .padding(14)
                            .background(Color.black.opacity(0.6))
                            .foregroundColor(.white)
                            .clipShape(Circle())
                    }
                }
                .padding(.bottom, 30)
            }
        }
        .onAppear {
            camera.startSession()
        }
    }
}
