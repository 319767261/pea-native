import SwiftUI
import AVFoundation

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
                        Text("对准取景框 · 轻点屏幕对焦 · 双指缩放")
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
    private var device: AVCaptureDevice?
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var metadataOutput: AVCaptureMetadataOutput?
    private var hasDelivered = false
    private var focusBox: UIView?
    private var zoomStart: CGFloat = 1
    private var refocusTimer: Timer?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        configureSession()
        addGestures()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
        updateRegionOfInterest()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        hasDelivered = false
        ScanFeedback.shared.prepare()
        // 同步启停：相机初始化约需百毫秒，换来的是不跨线程持有 AVCaptureSession，
        // 在 Swift 6 的并发检查下更安全，也不会出现会话在后台线程被释放的问题。
        guard !session.isRunning else { return }
        session.startRunning()
        startRefocusTimer()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        refocusTimer?.invalidate()
        refocusTimer = nil
        if session.isRunning { session.stopRunning() }
    }

    // MARK: 采集配置

    private func configureSession() {
        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
                ?? AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: camera),
              session.canAddInput(input)
        else { return }

        device = camera

        session.beginConfiguration()
        // 720p 足够解条码，帧率更稳；4K 只会拖慢每帧的检测耗时
        if session.canSetSessionPreset(.hd1280x720) {
            session.sessionPreset = .hd1280x720
        }
        session.addInput(input)

        let output = AVCaptureMetadataOutput()
        if session.canAddOutput(output) {
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: .main)
            output.metadataObjectTypes = [
                .ean13, .ean8, .code128, .code39, .code93,
                .upce, .itf14, .qr, .pdf417, .aztec, .dataMatrix
            ]
            metadataOutput = output
        }
        session.commitConfiguration()

        tuneCamera(camera)

        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.videoGravity = .resizeAspectFill
        preview.frame = view.bounds
        view.layer.addSublayer(preview)
        previewLayer = preview
    }

    /// 对焦是这里最慢的一环，集中把参数压到「近距离、连续、少抖动」。
    private func tuneCamera(_ camera: AVCaptureDevice) {
        do {
            try camera.lockForConfiguration()

            // 条码基本都在 10–30cm：把对焦行程压到近端，省掉一次全程搜索，
            // 这是「举起来就能扫」和「对半天对不上」的主要差别。
            if camera.isAutoFocusRangeRestrictionSupported {
                camera.autoFocusRangeRestriction = .near
            }
            if camera.isFocusModeSupported(.continuousAutoFocus) {
                camera.focusMode = .continuousAutoFocus
            }
            if camera.isFocusPointOfInterestSupported {
                camera.focusPointOfInterest = CGPoint(x: 0.5, y: 0.5)
            }
            // 关掉对焦呼吸，避免镜头来回拉风箱
            if camera.isSmoothAutoFocusSupported {
                camera.isSmoothAutoFocusEnabled = true
            }
            if camera.isExposureModeSupported(.continuousAutoExposure) {
                camera.exposureMode = .continuousAutoExposure
            }
            // 店里灯光偏暗时，系统会在需要时自动提亮，比手动开手电温和
            if camera.isLowLightBoostSupported {
                camera.automaticallyEnablesLowLightBoostWhenAvailable = true
            }
            camera.videoZoomFactor = 1
            camera.unlockForConfiguration()
        } catch {
            // 参数设置失败不影响扫码，保持默认行为即可
        }
    }

    /// 只扫取景框附近：检测面积小了，每帧的耗时随之下降；
    /// 放宽到取景框的 1.5 倍，给手抖和条码偏移留余量。
    private func updateRegionOfInterest() {
        guard let previewLayer, let metadataOutput else { return }
        let bounds = view.bounds
        guard bounds.width > 40, bounds.height > 40 else { return }
        let width = min(bounds.width, 390)
        let height = min(bounds.height, 225)
        let rect = CGRect(
            x: bounds.midX - width / 2,
            y: bounds.midY - height / 2,
            width: width,
            height: height
        )
        metadataOutput.rectOfInterest = previewLayer.metadataOutputRectConverted(fromLayerRect: rect)
    }

    // MARK: 对焦交互

    private func addGestures() {
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        view.addGestureRecognizer(tap)

        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
        view.addGestureRecognizer(pinch)
    }

    @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
        guard let device, let previewLayer else { return }
        let point = gesture.location(in: view)
        let devicePoint = previewLayer.captureDevicePointConverted(fromLayerPoint: point)

        do {
            try device.lockForConfiguration()
            if device.isFocusPointOfInterestSupported, device.isFocusModeSupported(.autoFocus) {
                device.focusPointOfInterest = devicePoint
                device.focusMode = .autoFocus
            }
            // 曝光模式只有 locked / continuousAutoExposure，没有「单次自动」；
            // 点测光后保持连续自动曝光，1.4 秒后由 resumeTracking 恢复常态。
            if device.isExposurePointOfInterestSupported, device.isExposureModeSupported(.continuousAutoExposure) {
                device.exposurePointOfInterest = devicePoint
                device.exposureMode = .continuousAutoExposure
            }
            // 手动点的位置可能是远处，先放开近端限制
            if device.isAutoFocusRangeRestrictionSupported {
                device.autoFocusRangeRestriction = .none
            }
            device.unlockForConfiguration()
        } catch {
            return
        }

        showFocusBox(at: point)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.4))
            self.resumeTracking()
        }
    }

    @objc private func handlePinch(_ gesture: UIPinchGestureRecognizer) {
        guard let device else { return }
        switch gesture.state {
        case .began:
            zoomStart = device.videoZoomFactor
        case .changed:
            let limit = min(6, device.activeFormat.videoMaxZoomFactor)
            let target = min(max(zoomStart * gesture.scale, 1), limit)
            do {
                try device.lockForConfiguration()
                device.videoZoomFactor = target
                device.unlockForConfiguration()
            } catch {
            }
        default:
            break
        }
    }

    private func showFocusBox(at point: CGPoint) {
        focusBox?.removeFromSuperview()
        let size: CGFloat = 76
        let box = UIView(frame: CGRect(x: point.x - size / 2, y: point.y - size / 2, width: size, height: size))
        box.layer.borderColor = UIColor(red: 0.686, green: 0.839, blue: 0.416, alpha: 1).cgColor
        box.layer.borderWidth = 1.5
        box.layer.cornerRadius = 6
        box.alpha = 0
        view.addSubview(box)
        focusBox = box
        UIView.animate(withDuration: 0.16, animations: {
            box.alpha = 1
            box.transform = CGAffineTransform(scaleX: 1.12, y: 1.12)
        }, completion: { _ in
            UIView.animate(withDuration: 0.25, delay: 0.7, options: [], animations: {
                box.alpha = 0
                box.transform = .identity
            }, completion: { _ in
                box.removeFromSuperview()
            })
        })
    }

    // MARK: 自动重对焦

    private func startRefocusTimer() {
        refocusTimer?.invalidate()
        // 3 秒还没扫到，说明可能卡在「太近对不上」或「角度偏了」，
        // 这时强制走一次全程搜索，比让连续对焦自己慢慢恢复更快。
        refocusTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.nudgeFocus() }
        }
    }

    private func nudgeFocus() {
        guard let device, !hasDelivered, view.window != nil else { return }
        do {
            try device.lockForConfiguration()
            if device.isAutoFocusRangeRestrictionSupported {
                device.autoFocusRangeRestriction = .none
            }
            if device.isFocusModeSupported(.autoFocus) {
                device.focusMode = .autoFocus
            }
            device.unlockForConfiguration()
        } catch {
            return
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.2))
            self.resumeTracking()
        }
    }

    /// 回到「近距离优先 + 连续对焦」的常态，避免一直停在手动点位
    private func resumeTracking() {
        guard let device else { return }
        do {
            try device.lockForConfiguration()
            if device.isAutoFocusRangeRestrictionSupported {
                device.autoFocusRangeRestriction = .near
            }
            if device.isFocusModeSupported(.continuousAutoFocus) {
                device.focusMode = .continuousAutoFocus
            }
            if device.isExposureModeSupported(.continuousAutoExposure) {
                device.exposureMode = .continuousAutoExposure
            }
            device.unlockForConfiguration()
        } catch {
        }
    }

    // MARK: 识别回调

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
            self.refocusTimer?.invalidate()
            self.refocusTimer = nil
            ScanFeedback.shared.success()
            self.onCode?(value)
        }
    }
}
