import SwiftUI
import AVFoundation

/// The camera runs only while this view is on screen.
struct MirrorPage: View {
    @EnvironmentObject var prefs: Prefs
    @State private var access = AVCaptureDevice.authorizationStatus(for: .video)
    @AppStorage("camera") private var camera = ""
    var body: some View {
        if access == .authorized {
            let all = CameraView.devices()
            if all.isEmpty { EmptyNote(title: "No camera found", detail: "Connect a camera and open this page again.", button: nil) } else {
                CameraView(id: camera, flip: prefs.c.mirrorFlip).clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(alignment: .bottomTrailing) { HStack(spacing: 6) {
                        if all.count > 1 { Menu { ForEach(all, id: \.uniqueID) { d in Button(d.localizedName) { camera = d.uniqueID } } } label: { Image(systemName: "web.camera") }.menuStyle(.button).menuIndicator(.hidden).buttonStyle(PillStyle(height: 30, round: true, fill: .black.opacity(0.45), ink: .white)) }
                        Button { prefs.c.mirrorFlip.toggle() } label: { Image(systemName: "arrow.left.and.right.righttriangle.left.righttriangle.right") }.buttonStyle(PillStyle(height: 30, round: true, fill: .black.opacity(0.45), ink: .white)).accessibilityLabel(T("Flip")) }.padding(10) }
                    .padding(.init(top: 6, leading: 18, bottom: 18, trailing: 18))
            }
        } else { EmptyNote(title: "See yourself before a call", detail: "The camera is on only while this page is open. Nothing is recorded.", button: access == .notDetermined ? "Allow camera…" : "Open Settings") {
            if access == .notDetermined { AVCaptureDevice.requestAccess(for: .video) { _ in DispatchQueue.main.async { access = AVCaptureDevice.authorizationStatus(for: .video) } } } else { Permission.camera.openSettings() } } }
    }
}
struct CameraView: NSViewRepresentable {
    var id: String, flip: Bool
    static func devices() -> [AVCaptureDevice] { AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera], mediaType: .video, position: .unspecified).devices }
    func makeNSView(context: Context) -> V { V() }
    func updateNSView(_ v: V, context: Context) { v.show(id, flip) }
    static func dismantleNSView(_ v: V, coordinator: ()) { v.stop() }
    final class V: NSView {
        private let session = AVCaptureSession(), queue = DispatchQueue(label: "app.opennotch.camera"); private var shown: String?, layer2: AVCaptureVideoPreviewLayer
        /// The privacy light ignores the camera while opennotch itself is the one using it.
        nonisolated(unsafe) static var inUse = false
        init() { layer2 = AVCaptureVideoPreviewLayer(session: session); super.init(frame: .zero); wantsLayer = true; layer2.videoGravity = .resizeAspectFill; layer?.addSublayer(layer2) }
        required init?(coder: NSCoder) { nil }
        override func layout() { super.layout(); CATransaction.begin(); CATransaction.setDisableActions(true); layer2.frame = bounds; CATransaction.commit() }
        func show(_ id: String, _ flip: Bool) {
            if let c = layer2.connection, c.isVideoMirroringSupported { c.automaticallyAdjustsVideoMirroring = false; c.isVideoMirrored = flip }
            guard shown != id else { return }; shown = id; V.inUse = true
            let s = session, d = CameraView.devices().first { $0.uniqueID == id } ?? AVCaptureDevice.default(for: .video)
            queue.async { s.beginConfiguration(); s.inputs.forEach(s.removeInput); s.sessionPreset = .medium; if let d, let i = try? AVCaptureDeviceInput(device: d), s.canAddInput(i) { s.addInput(i) }; s.commitConfiguration(); s.startRunning()
                DispatchQueue.main.async { [weak self] in if let c = self?.layer2.connection, c.isVideoMirroringSupported { c.automaticallyAdjustsVideoMirroring = false; c.isVideoMirrored = flip } } }
        }
        func stop() { let s = session; queue.async { s.stopRunning(); s.inputs.forEach(s.removeInput); DispatchQueue.main.asyncAfter(deadline: .now() + 1) { V.inUse = false } } }
    }
}
