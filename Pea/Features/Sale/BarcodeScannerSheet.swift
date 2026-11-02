import SwiftUI
import AVFoundation
import AudioToolbox

/// 扫码：AVFoundation 直连摄像头识别条码，比识别文字更稳，
/// 也不需要第三方库。模拟器没有摄像头，会显示提示。
struct BarcodeScannerSheet: View {
    var onCode: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var permission: PermissionState = .unknown

    enum PermissionState { case unknown, granted, denied }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()

                switch permission {
                case .granted:
                    BarcodeScannerView { code in
                        onCode(code)
                        dismiss()
                    }
                    .ignoresSafeArea()
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(.white.opacity(0.9), lineWidth: 2)
                        .frame(width: 260, height: 150)
                    VStack {
                        Spacer()
                        Text("把商品条码对准取景框")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(.black.opacity(0.4), in: Capsule())
                            .padding(.bottom, 40)
                    }
                case .unknown:
                    ProgressView().tint(.white)
                case .denied:
                    VStack(spacing: 12) {
                        Image(systemName: "camera.fill")
                            .font(.system(size: 34))
                            .foregroundStyle(.white.opacity(0.7))
                        Text("没有相机权限")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                        Text("到「设置 → 豌豆 → 相机」里打开，或直接在搜索框输入货号")
                            .font(.system(size: 13))
                            .foregroundStyle(.white.opacity(0.75))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 40)
                        Button("打开设置") {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(PeaTheme.primaryDark)
                        .padding(.top, 4)
                    }
                }
            }
            .navigationTitle("扫码")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                        .tint(.white)
                }
            }
            .toolbarBackground(.black.opacity(0.5), for: .navigationBar)
        }
        .task {
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized:
                permission = .granted
            case .notDetermined:
                let granted = await AVCaptureDevice.requestAccess(for: .video)
                permission = granted ? .granted : .denied
            default:
                permission = .denied
            }
        }
    }
}

struct BarcodeScannerView: UIViewControllerRepresentable {
    var onCode: (String) -> Void

    func makeUIViewController(context: Context) -> ScannerViewController {
        let controller = ScannerViewController()
        controller.onCode = onCode
        return controller
    }

    func updateUIViewController(_ uiViewController: ScannerViewController, context: Context) {}
}

final class ScannerViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {

    var onCode: ((String) -> Void)?

    private let session = AVCaptureSession()
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var hasDelivered = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        configureSession()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // 同步启停：相机初始化约需百毫秒，换来的是不跨线程持有 AVCaptureSession，
        // 在 Swift 6 的并发检查下更安全，也不会出现会话在后台线程被释放的问题。
        guard !session.isRunning else { return }
        session.startRunning()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if session.isRunning { session.stopRunning() }
    }

    private func configureSession() {
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input)
        else { return }

        session.beginConfiguration()
        session.addInput(input)

        let output = AVCaptureMetadataOutput()
        if session.canAddOutput(output) {
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: .main)
            output.metadataObjectTypes = [
                .ean13, .ean8, .code128, .code39, .code93,
                .upce, .itf14, .qr, .pdf417, .aztec, .dataMatrix
            ]
        }
        session.commitConfiguration()

        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.videoGravity = .resizeAspectFill
        preview.frame = view.bounds
        view.layer.addSublayer(preview)
        previewLayer = preview
    }

    nonisolated func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard let object = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              let value = object.stringValue,
              !value.isEmpty
        else { return }

        Task { @MainActor in
            guard !self.hasDelivered else { return }
            self.hasDelivered = true
            AudioServicesPlaySystemSound(1104)
            self.onCode?(value)
        }
    }
}
