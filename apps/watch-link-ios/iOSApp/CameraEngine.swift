import AVFoundation
import CoreImage
import Photos
import SwiftUI

/// All capture configuration, JPEG encoding and capture requests run on the same queue.
final class CameraEngine: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, AVCapturePhotoCaptureDelegate {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "watch.camera.capture", qos: .userInitiated)
    private let video = AVCaptureVideoDataOutput()
    private let photo = AVCapturePhotoOutput()
    private let ci = CIContext()

    private var frame: ((Data?) -> Void)?
    private var capture: ((Bool) -> Void)?
    private var orientation = AVCaptureVideoOrientation.portrait

    func start(done: @escaping (Bool) -> Void) {
        queue.async {
            if self.session.inputs.isEmpty {
                guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                      let input = try? AVCaptureDeviceInput(device: device) else { done(false); return }
                self.session.beginConfiguration()
                self.session.sessionPreset = .photo
                let canAdd = self.session.canAddInput(input)
                if canAdd { self.session.addInput(input) }
                if canAdd && self.session.canAddOutput(self.photo) { self.session.addOutput(self.photo) }
                if canAdd && self.session.canAddOutput(self.video) {
                    self.video.alwaysDiscardsLateVideoFrames = true
                    self.video.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
                    self.session.addOutput(self.video)
                    self.video.setSampleBufferDelegate(self, queue: self.queue)
                }
                let complete = self.session.outputs.contains(self.photo) && self.session.outputs.contains(self.video)
                if !complete {
                    for output in self.session.outputs { self.session.removeOutput(output) }
                    for input in self.session.inputs { self.session.removeInput(input) }
                }
                self.session.commitConfiguration()
                guard complete else { done(false); return }
            }
            self.applyOrientation()
            if !self.session.isRunning { self.session.startRunning() }
            done(self.session.isRunning)
        }
    }

    func rotate(_ value: AVCaptureVideoOrientation) {
        queue.async { self.orientation = value; self.applyOrientation() }
    }

    private func applyOrientation() {
        for output in [video as AVCaptureOutput, photo as AVCaptureOutput] {
            if let c = output.connection(with: .video), c.isVideoOrientationSupported {
                c.videoOrientation = orientation
            }
        }
    }

    func nextFrame(_ reply: @escaping (Data?) -> Void) {
        queue.async {
            guard self.session.isRunning else { reply(nil); return }
            self.frame = reply
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard let reply = frame else { return }
        frame = nil
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { reply(nil); return }
        autoreleasepool {
            let image = CIImage(cvPixelBuffer: buffer)
            let scale = 200 / max(image.extent.width, image.extent.height)
            let thumbnail = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            guard let cg = ci.createCGImage(thumbnail, from: thumbnail.extent) else { reply(nil); return }
            let data = UIImage(cgImage: cg).jpegData(compressionQuality: 0.42)
            reply(data.flatMap { $0.count <= 16_384 ? $0 : nil })
        }
    }

    func shoot(_ done: @escaping (Bool) -> Void) {
        queue.async {
            guard self.session.isRunning && self.capture == nil else { done(false); return }
            self.capture = done
            self.photo.capturePhoto(with: AVCapturePhotoSettings(), delegate: self)
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto image: AVCapturePhoto, error: Error?) {
        let data = error == nil ? image.fileDataRepresentation() : nil
        queue.async {
            guard let done = self.capture else { return }
            self.capture = nil
            guard let data else { done(false); return }
            PHPhotoLibrary.shared().performChanges({
                PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
            }, completionHandler: { ok, _ in done(ok) })
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings,
                     error: Error?) {
        if error != nil { queue.async { self.capture?(false); self.capture = nil } }
    }

    func stop() {
        queue.async {
            self.frame = nil
            if self.session.isRunning { self.session.stopRunning() }
        }
    }
}

final class CameraSurface: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var engine: CameraEngine?
    override func layoutSubviews() {
        super.layoutSubviews()
        guard let preview = layer as? AVCaptureVideoPreviewLayer,
              let ui = window?.windowScene?.interfaceOrientation,
              let angle = AVCaptureVideoOrientation(rawValue: ui.rawValue) else { return }
        if let c = preview.connection, c.isVideoOrientationSupported { c.videoOrientation = angle }
        engine?.rotate(angle)
    }
}

struct CameraPreview: UIViewRepresentable {
    let engine: CameraEngine
    func makeUIView(context: Context) -> CameraSurface {
        let view = CameraSurface()
        view.engine = engine
        let layer = view.layer as! AVCaptureVideoPreviewLayer
        layer.session = engine.session
        layer.videoGravity = .resizeAspect
        return view
    }
    func updateUIView(_ view: CameraSurface, context: Context) {}
}
