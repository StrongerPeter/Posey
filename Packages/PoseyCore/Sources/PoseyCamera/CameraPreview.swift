#if canImport(UIKit)
import AVFoundation
import SwiftUI
import UIKit

/// Full-bleed mirrored front camera preview (aspect fill).
public struct CameraPreview: UIViewRepresentable {
    private let camera: LiveCamera

    public init(camera: LiveCamera) {
        self.camera = camera
    }

    public func makeUIView(context: Context) -> CameraPreviewView {
        let view = CameraPreviewView()
        view.camera = camera
        view.previewLayer.session = camera.worker.session
        camera.previewView = view
        view.configureConnection()
        return view
    }

    public func updateUIView(_ view: CameraPreviewView, context: Context) {
        if view.camera !== camera {
            view.camera = camera
            view.previewLayer.session = camera.worker.session
            camera.previewView = view
            view.configureConnection()
        }
    }
}

/// The view behind `CameraPreview`: its backing layer is the preview layer.
public final class CameraPreviewView: UIView {
    weak var camera: LiveCamera?

    public override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        previewLayer.videoGravity = .resizeAspectFill
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    public override func layoutSubviews() {
        super.layoutSubviews()
        configureConnection()
        camera?.previewDidLayout(bounds.size)
    }

    /// Same transform as the video-data connection: portrait (90°) and mirrored. The connection only exists once
    /// the session has its input, so this is called again after the camera starts.
    private var coordinator: AVCaptureDevice.RotationCoordinator?

    func configureConnection() {
        // Ask the system which rotation makes this camera upright for a portrait screen, and use it for both the
        // preview and the frames sent for body tracking, so the two always agree.
        if coordinator == nil, let device = camera?.worker.device {
            coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: previewLayer)
        }
        if let coordinator {
            let angle = coordinator.videoRotationAngleForHorizonLevelPreview
            if angle != CaptureWorker.portraitAngle {
                print("POSEY portrait angle \(CaptureWorker.portraitAngle) -> \(angle) (capture says \(coordinator.videoRotationAngleForHorizonLevelCapture))")
                CaptureWorker.portraitAngle = angle
                camera?.worker.applyAngle()
            }
        }
        if let c = previewLayer.connection {
            CaptureWorker.makePortraitMirrored(c)
        }
    }

    private var keeper: Timer?

    /// The preview layer's connection can be rebuilt by the session after we set it (which shows the picture on
    /// its side), so keep re-applying the portrait, mirrored transform while the view is on screen.
    public override func didMoveToWindow() {
        super.didMoveToWindow()
        keeper?.invalidate()
        guard window != nil else { keeper = nil; return }
        var ticks = 0
        keeper = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.configureConnection()
            ticks += 1
            if ticks % 10 == 1, let c = self.previewLayer.connection {
                print("POSEY preview angle=\(c.videoRotationAngle) mirrored=\(c.isVideoMirrored) supports90=\(c.isVideoRotationAngleSupported(90)) bounds=\(self.bounds.size)")
            } else if ticks % 10 == 1 {
                print("POSEY preview has no connection yet")
            }
        }
    }
}
#endif
