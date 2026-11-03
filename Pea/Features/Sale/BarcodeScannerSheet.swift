import SwiftUI
import AVFoundation

/// 扫码：AVFoundation 直连摄像头识别条码，比识别文字更稳，也不需要第三方库。
///
/// 相机只占中间一块取景框，不再铺满整屏。铺满时画面里全是墙、货架和地面，
/// 条码在其中很小；框住之后人会自然把手机凑近，条码占画面的比例大了，
/// 解码成功率随之上升——这比任何参数调优都管用。
struct BarcodeScannerSheet: View {
    var onCode: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var permission: PermissionState = .unknown
    @State private var torchOn = false

    enum PermissionState { case unknown, granted, denied }

    /// 有没有闪光灯（模拟器和部分 iPad 没有），没有就不摆这个按钮
    private let hasTorch: Bool =
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)?.hasTorch ?? false

    var body: some View {
        NavigationStack {
            ZStack {
                backdrop

                switch permission {
                case .granted:
                    scannerContent
                case .unknown:
                    ProgressView().tint(.white)
                case .denied:
                    deniedContent
                }
            }
            .navigationTitle("扫码")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                        .font(.system(size: 15, weight: .medium))
                        .tint(.white.opacity(0.9))
                }
            }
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

    // MARK: 背景

    private var backdrop: some View {
        ZStack {
            Color(red: 0.043, green: 0.055, blue: 0.043).ignoresSafeArea()
            // 取景框背后一团很淡的豌豆绿，深色底不至于死板
            RadialGradient(
                colors: [PeaTheme.primary.opacity(0.15), .clear],
                center: .center,
                startRadius: 8,
                endRadius: 280
            )
            .frame(width: 520, height: 520)
            .offset(y: -30)
            .blur(radius: 16)
            .allowsHitTesting(false)
        }
    }

    // MARK: 取景

    private var scannerContent: some View {
        GeometryReader { geo in
            let width = min(geo.size.width - 48, 400)
            VStack(spacing: 0) {
                Spacer(minLength: 8)

                VStack(spacing: 5) {
                    Text("把条码放进框里")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.92))
                    Text("停一下就好，识别到自动填入")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.white.opacity(0.42))
                }

                viewfinder(width: width)
                    .padding(.top, 20)

                tips
                    .padding(.top, 16)

                footer
                    .padding(.top, 26)

                Spacer(minLength: 8)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.vertical, 10)
        }
    }

    private func viewfinder(width: CGFloat) -> some View {
        let height = width * 0.66
        return ZStack {
            BarcodeScannerView(
                onCode: { code in
                    onCode(code)
                    dismiss()
                },
                torchOn: torchOn
            )
            ScanSweep()
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(.white.opacity(0.16), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(0.45), radius: 22, y: 10)
    }

    private var tips: some View {
        VStack(spacing: 18) {
            HStack(spacing: 6) {
                Image(systemName: "hand.tap")
                Text("轻点对焦")
                Text("·").opacity(0.35)
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                Text("双指放大")
            }
            .font(.system(size: 12, weight: .regular))
            .foregroundStyle(.white.opacity(0.36))

            if hasTorch {
                Button {
                    torchOn.toggle()
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: torchOn ? "flashlight.on.fill" : "flashlight.off.fill")
                            .font(.system(size: 14, weight: .semibold))
                        Text(torchOn ? "手电筒已开" : "手电筒")
                            .font(.system(size: 13.5, weight: .medium))
                    }
                    .foregroundStyle(torchOn ? PeaTheme.ink : Color.white.opacity(0.88))
                    .padding(.horizontal, 17)
                    .padding(.vertical, 10)
                    .background {
                        Capsule().fill(torchOn ? PeaTheme.primary : Color.white.opacity(0.09))
                    }
                    .overlay {
                        Capsule()
                            .strokeBorder(Color.white.opacity(torchOn ? 0 : 0.14), lineWidth: 1)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var footer: some View {
        Text(hasTorch
             ? "扫不出来？把手机拿远一点再试，或者打开手电筒"
             : "扫不出来？把手机拿远一点，等画面清楚再对准")
            .font(.system(size: 11.5))
            .foregroundStyle(.white.opacity(0.28))
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
    }

    // MARK: 没有权限

    private var deniedContent: some View {
        VStack(spacing: 13) {
            ZStack {
                Circle()
                    .fill(.white.opacity(0.06))
                    .frame(width: 78, height: 78)
                Image(systemName: "camera.metering.unknown")
                    .font(.system(size: 30, weight: .light))
                    .foregroundStyle(.white.opacity(0.6))
            }
            .padding(.bottom, 2)

            Text("没有相机权限")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)

            Text("到「设置 → 豌豆 → 相机」里打开，\n或者直接在搜索框输入货号")
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.5))
                .multilineTextAlignment(.center)
                .lineSpacing(3)

            Button("打开设置") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .font(.system(size: 14, weight: .semibold))
            .buttonStyle(.borderedProminent)
            .tint(PeaTheme.primary)
            .foregroundStyle(PeaTheme.ink)
            .padding(.top, 10)
        }
        .padding(.horizontal, 32)
    }
}

/// 取景框里来回扫的一道细光：只用来表示「在识别」，
/// 不参与命中测试，免得挡住点按对焦。
private struct ScanSweep: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            let inset: CGFloat = 14
            let travel = max(geo.size.height - inset * 2, 1)
            LinearGradient(
                colors: [.clear, PeaTheme.primary.opacity(0.7), .clear],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(height: 1.5)
            .shadow(color: PeaTheme.primary.opacity(0.55), radius: 4)
            .offset(y: inset + travel * phase)
        }
        .opacity(reduceMotion ? 0.4 : 1)
        .allowsHitTesting(false)
        .onAppear {
            guard !reduceMotion else { return }
            // 全程 2 秒一个来回：太快像故障，太慢看不出在动
            withAnimation(.easeInOut(duration: 2).repeatForever(autoreverses: true)) {
                phase = 1
            }
        }
    }
}

struct BarcodeScannerView: UIViewControllerRepresentable {
    var onCode: (String) -> Void
    var torchOn: Bool

    func makeUIViewController(context: Context) -> ScannerViewController {
        let controller = ScannerViewController()
        controller.onCode = onCode
        return controller
    }

    func updateUIViewController(_ uiViewController: ScannerViewController, context: Context) {
        uiViewController.setTorch(torchOn)
    }
}

/// 码框中心离画面中心有多远。`bounds` 是 0…1 的归一化坐标，
/// 1D 码跨整行时 midX 接近 0.5，比较的是纵向偏移。
private func offCenterDistance(_ rect: CGRect) -> CGFloat {
    let dx = rect.midX - 0.5
    let dy = rect.midY - 0.5
    return dx * dx + dy * dy
}

final class ScannerViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {

    var onCode: ((String) -> Void)?

    private let session = AVCaptureSession()
    /// 识别回调不放主队列：主线程在滚列表、跑动画时，回调排队会让人以为「扫不上」
    private let scanQueue = DispatchQueue(label: "com.wandou.pos.scan", qos: .userInitiated)
    private var device: AVCaptureDevice?
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var hasDelivered = false
    private var wantsTorch = false
    private var focusBox: UIView?
    private var zoomStart: CGFloat = 1
    private var zoomCeiling: CGFloat = 4
    private var preferredZoom: CGFloat = 1
    private var hasUserZoomed = false
    private var skippedNudges = 0
    private var refocusTimer: Timer?

    /// 只留条码：去掉 PDF417 和 Aztec，这两种几乎不会出现在服装吊牌上，
    /// 每少一种，每帧就少跑一遍二维检测。
    private static let wantedTypes: [AVMetadataObject.ObjectType] = [
        .ean13, .ean8, .upce, .code128, .code39, .code93, .itf14, .qr, .dataMatrix
    ]

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        configureSession()
        addGestures()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        hasDelivered = false
        ScanFeedback.shared.prepare()
        applyTorch()
        // 同步启停：相机初始化约需百毫秒，换来的是不跨线程持有 AVCaptureSession，
        // 在 Swift 6 的并发检查下更安全，也不会出现会话在后台线程被释放的问题。
        guard !session.isRunning else { return }
        session.startRunning()
        // 个别机型 startRunning 之后会把倍数打回 1，补一次；用户自己捏过就不动
        applyPreferredZoom()
        startRefocusTimer()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        refocusTimer?.invalidate()
        refocusTimer = nil
        // 关灯要在停会话之前：会话一停，设备就归还了，手电筒会一直亮到超时
        setTorch(false)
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
        // 1080p 而不是 720p：服装吊牌上的 EAN-13 只有 3 厘米出头，
        // 40 厘米外每个模块在 720p 上落不到 1 个像素，解码器根本无从下手。
        // 换成 1080p，同样的距离每个模块多一半像素，这是「扫不出来」的头号原因。
        if session.canSetSessionPreset(.hd1920x1080) {
            session.sessionPreset = .hd1920x1080
        } else if session.canSetSessionPreset(.hd1280x720) {
            session.sessionPreset = .hd1280x720
        }
        session.addInput(input)

        let output = AVCaptureMetadataOutput()
        if session.canAddOutput(output) {
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: scanQueue)
            let usable = Self.wantedTypes.filter { output.availableMetadataObjectTypes.contains($0) }
            output.metadataObjectTypes = usable.isEmpty ? output.availableMetadataObjectTypes : usable
        }
        session.commitConfiguration()

        tuneCamera(camera)

        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.videoGravity = .resizeAspectFill
        preview.frame = view.bounds
        view.layer.addSublayer(preview)
        previewLayer = preview
    }

    /// 有些机型会话启动后会把倍数复位成 1，这里补回来；
    /// 用户自己捏过就不动，免得抢他的操作。
    private func applyPreferredZoom() {
        guard !hasUserZoomed, let device,
              abs(device.videoZoomFactor - preferredZoom) > 0.05 else { return }
        do {
            try device.lockForConfiguration()
            device.videoZoomFactor = preferredZoom
            device.unlockForConfiguration()
        } catch {
        }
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
            // 默认抬到 1.5 倍。广角 1 倍时条码在画面里只占很小一块，
            // 抬高一点等于把传感器中间那块直接裁出来用——条码每个模块能分到的
            // 像素跟着涨一半，而画面还是 1080p，不用插值。
            // 上限卡在 upscaleThreshold：超过这个倍数就是硬放大，只会更糊。
            let threshold = max(1, camera.activeFormat.videoZoomFactorUpscaleThreshold)
            zoomCeiling = min(threshold, camera.activeFormat.videoMaxZoomFactor)
            preferredZoom = min(1.5, zoomCeiling)
            camera.videoZoomFactor = preferredZoom
            camera.unlockForConfiguration()
        } catch {
            // 参数设置失败不影响扫码，保持默认行为即可
        }
    }

    // MARK: 手电筒

    func setTorch(_ on: Bool) {
        wantsTorch = on
        applyTorch()
    }

    private func applyTorch() {
        guard let device, device.hasTorch, device.torchMode != (wantsTorch ? .on : .off) else { return }
        do {
            try device.lockForConfiguration()
            device.torchMode = wantsTorch ? .on : .off
            device.unlockForConfiguration()
        } catch {
            // 开不了灯不影响识别，保持现状
        }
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
            hasUserZoomed = true
        case .changed:
            // 上限卡在「真裁切」的边界内，再往上就是插值放大，画面只会更糊
            let limit = max(zoomCeiling, device.videoZoomFactor)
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
        box.isUserInteractionEnabled = false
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
        // 镜头正在自己走对焦行程时插一脚，只会把它打断又重来，
        // 看起来就是「一直在对，一直扫不出来」。连让三轮都还在动，说明它自己
        // 找不到落点（多半是距离超出近端行程），这时才强制搜一遍。
        if device.isAdjustingFocus {
            skippedNudges += 1
            if skippedNudges < 3 { return }
        }
        skippedNudges = 0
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
        let codes = metadataObjects
            .compactMap { $0 as? AVMetadataMachineReadableCodeObject }
            .filter { ($0.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines).count ?? 0) >= 3 }

        guard !codes.isEmpty else { return }

        // 一屏里同时出现几个码时，取离画面中心最近的那个：
        // 数组第一个是系统检测完成的先后顺序，跟用户对着谁没关系。
        let best = codes.min { lhs, rhs in
            offCenterDistance(lhs.bounds) < offCenterDistance(rhs.bounds)
        }
        guard let raw = best?.stringValue else { return }
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)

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
