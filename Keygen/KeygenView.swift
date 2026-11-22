import SwiftUI
import UIKit
import PeaCore

/// 发码工具：输入设备码，算出对应的激活码。
///
/// 算法直接从 PeaCore 调，和 App 里验码用的是同一份代码——两边算不一致
/// 是最容易出、也最难查的故障，这里从结构上杜绝。
struct KeygenView: View {

    private static let permanentDate: Date = {
        var c = DateComponents()
        c.year = 2099
        c.month = 12
        c.day = 31
        c.hour = 12
        return Calendar.current.date(from: c) ?? Date(timeIntervalSince1970: 4_102_444_800)
    }()

    @State private var store = IssuedCodeStore.shared
    @State private var kind: ActivationCode.Kind = .device
    @State private var deviceInput = ""
    @State private var expiry = KeygenView.permanentDate
    @State private var result: String?
    @State private var resultKind: ActivationCode.Kind = .device
    @State private var errorText: String?
    @State private var copied = false
    @State private var showingClearConfirm = false
    @State private var showingExpiryPicker = false
    @FocusState private var deviceFocused: Bool

    /// 只保留十六进制字符，最多 12 位
    private var cleanDevice: String {
        let filtered = deviceInput.uppercased().filter { $0.isHexDigit }
        return String(filtered.prefix(12))
    }

    private var groupedDevice: String {
        let text = cleanDevice
        guard text.count == 12 else { return "" }
        return "\(text.prefix(4))-\(text.dropFirst(4).prefix(4))-\(text.dropFirst(8))"
    }

    private var canGenerate: Bool {
        kind == .owner || cleanDevice.count == 12
    }

    private var expiryLabel: String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: expiry)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// 今天零点，作为可选日期的下限
    private static var todayFloor: Date {
        Calendar.current.startOfDay(for: .now)
    }

    /// 日期下方那行说明：中文全称 + 还剩多少天
    private var expiryDetail: String {
        let calendar = Calendar.current
        let target = calendar.startOfDay(for: expiry)
        if target >= calendar.startOfDay(for: Self.permanentDate) {
            return "2099 年 12 月 31 日 · 永久有效，不会到期"
        }
        let days = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: .now),
            to: target
        ).day ?? 0
        if days < 0 { return "\(ActivationCode.dayText(expiry)) · 已经过期" }
        if days == 0 { return "\(ActivationCode.dayText(expiry)) · 今天到期" }
        return "\(ActivationCode.dayText(expiry)) · 还有 \(days) 天"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    warningCard
                    typeCard
                    if kind == .device { deviceCard }
                    expiryCard
                    generateButton
                    if let result { resultCard(result) }
                    historySection
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .background(PeaTheme.background)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("发码")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                if !store.items.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("清空记录") { showingClearConfirm = true }
                            .font(.system(size: 13))
                            .foregroundStyle(PeaTheme.muted)
                    }
                }
            }
            .confirmationDialog("清空所有发码记录？", isPresented: $showingClearConfirm, titleVisibility: .visible) {
                Button("清空", role: .destructive) { store.clear() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("已经发出去的码不受影响，只是这里的记录会没有。")
            }
        }
        // 系统控件（日历、粘贴提示等）跟着这个 locale 走中文，
        // 不依赖 App 是否带本地化资源。
        .environment(\.locale, Locale(identifier: "zh_Hans_CN"))
        .sheet(isPresented: $showingExpiryPicker) {
            ExpiryPickerSheet(
                expiry: $expiry,
                floor: Self.todayFloor,
                ceiling: Self.permanentDate
            )
            .presentationDetents([.height(468)])
            .presentationDragIndicator(.visible)
        }
    }

    // MARK: 顶部提示

    private var warningCard: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(PeaTheme.warning)
            Text("这个 App 里有签名密钥。只装在自己的手机上，不要转发、不要放到网盘——被人拿走就等于谁都能算码。")
                .font(.system(size: 11.5))
                .foregroundStyle(PeaTheme.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PeaTheme.warningSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: 类型

    private var typeCard: some View {
        PeaCard {
            VStack(alignment: .leading, spacing: 10) {
                Text("码的类型")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(PeaTheme.muted)

                Picker("码的类型", selection: $kind) {
                    Text("绑定设备").tag(ActivationCode.Kind.device)
                    Text("通用").tag(ActivationCode.Kind.owner)
                }
                .pickerStyle(.segmented)
                .onChange(of: kind) { _, _ in
                    result = nil
                    errorText = nil
                }

                Text(kind == .device
                     ? "只有这一台设备能用。换机、转发都用不了，给员工或家人装机用这种。"
                     : "任何设备都能用。适合自己换机、临时装机，一旦泄露就全线失效。")
                    .font(.system(size: 11))
                    .foregroundStyle(PeaTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: 设备码

    private var deviceCard: some View {
        PeaCard {
            VStack(alignment: .leading, spacing: 10) {
                Text("对方设备的授权码")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(PeaTheme.muted)

                TextField("12 位，例如 A1B2C3D4E5F6", text: $deviceInput)
                    .font(.system(size: 17, weight: .semibold, design: .monospaced))
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .keyboardType(.asciiCapable)
                    .focused($deviceFocused)
                    .onChange(of: deviceInput) { _, new in
                        let cleaned = String(new.uppercased().filter { $0.isHexDigit }.prefix(12))
                        if cleaned != new { deviceInput = cleaned }
                        errorText = nil
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(PeaTheme.primarySoft)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(PeaTheme.line, lineWidth: 0.8)
                    )

                HStack {
                    Text(groupedDevice.isEmpty ? "已输入 \(cleanDevice.count) / 12 位" : groupedDevice)
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .foregroundStyle(cleanDevice.count == 12 ? PeaTheme.success : PeaTheme.muted)
                    Spacer()
                    if !deviceInput.isEmpty {
                        Button("清空") { deviceInput = "" }
                            .font(.system(size: 12))
                            .foregroundStyle(PeaTheme.muted)
                    }
                    Button("粘贴") {
                        if let text = UIPasteboard.general.string { deviceInput = text }
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(PeaTheme.primaryDark)
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: 到期

    private var expiryCard: some View {
        PeaCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("有效期至")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(PeaTheme.muted)
                        Text(expiryLabel)
                            .font(.system(size: 22, weight: .bold, design: .monospaced))
                            .foregroundStyle(PeaTheme.ink)
                    }

                    Spacer(minLength: 8)

                    Button {
                        deviceFocused = false
                        showingExpiryPicker = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "calendar")
                                .font(.system(size: 12, weight: .semibold))
                            Text("修改")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .foregroundStyle(PeaTheme.primaryDark)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(PeaTheme.primarySoft, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Text(expiryDetail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(PeaTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    quickChip("永久") { expiry = Self.permanentDate }
                    quickChip("1 年") { expiry = Calendar.current.date(byAdding: .year, value: 1, to: .now) ?? Self.permanentDate }
                    quickChip("2 年") { expiry = Calendar.current.date(byAdding: .year, value: 2, to: .now) ?? Self.permanentDate }
                    quickChip("5 年") { expiry = Calendar.current.date(byAdding: .year, value: 5, to: .now) ?? Self.permanentDate }
                    Spacer(minLength: 0)
                }
                .padding(.top, 2)

                if let errorText {
                    Label(errorText, systemImage: "exclamationmark.circle.fill")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(PeaTheme.danger)
                }
            }
        }
    }

    private func quickChip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(PeaTheme.primaryDark)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(PeaTheme.primarySoft, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: 生成

    private var generateButton: some View {
        Button {
            deviceFocused = false
            generate()
        } label: {
            Label("生成激活码", systemImage: "key.fill")
        }
        .buttonStyle(PeaPrimaryButtonStyle())
        .disabled(!canGenerate)
        .opacity(canGenerate ? 1 : 0.55)
    }

    private func resultCard(_ code: String) -> some View {
        PeaCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("激活码")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(PeaTheme.muted)
                    Spacer()
                    Text(resultKind == .owner ? "通用" : "绑定 \(groupedDevice)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(PeaTheme.primaryDark)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(PeaTheme.primarySoft, in: Capsule())
                }

                Text(code)
                    .font(.system(size: 21, weight: .bold, design: .monospaced))
                    .foregroundStyle(PeaTheme.ink)
                    .textSelection(.enabled)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)

                Button {
                    UIPasteboard.general.string = code
                    withAnimation(.easeOut(duration: 0.2)) { copied = true }
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(1.6))
                        withAnimation(.easeOut(duration: 0.2)) { copied = false }
                    }
                } label: {
                    Label(copied ? "已复制" : "复制激活码", systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(PeaSecondaryButtonStyle())
            }
        }
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    private func generate() {
        guard canGenerate else { return }
        let device = kind == .device ? cleanDevice : ""
        guard kind == .owner || device.count == 12 else {
            errorText = "设备码要 12 位，现在只有 \(device.count) 位。"
            return
        }

        let raw = ActivationCode.generate(kind: kind, device: device, expiry: expiry)
        let display = ActivationCode.grouped(raw)

        withAnimation(.spring(duration: 0.3)) {
            result = display
            resultKind = kind
        }
        store.add(IssuedCode(
            id: UUID(),
            device: kind == .device ? device : nil,
            expiry: expiry,
            code: raw,
            createdAt: .now
        ))
        errorText = nil
    }

    // MARK: 历史

    @ViewBuilder
    private var historySection: some View {
        if !store.items.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("最近发出去的")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(PeaTheme.muted)
                    .padding(.leading, 4)
                    .padding(.top, 6)

                PeaCard(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(store.items) { item in
                            historyRow(item)
                            if item.id != store.items.last?.id {
                                Divider().padding(.leading, 14)
                            }
                        }
                    }
                }
            }
        }
    }

    private func historyRow(_ item: IssuedCode) -> some View {
        Button {
            UIPasteboard.general.string = ActivationCode.grouped(item.code)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: item.device == nil ? "infinity" : "iphone.gen3")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(item.device == nil ? PeaTheme.violet : PeaTheme.primaryDark)
                    .frame(width: 26, height: 26)
                    .background(
                        (item.device == nil ? PeaTheme.violet : PeaTheme.primaryDark).opacity(0.12),
                        in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                    )

                VStack(alignment: .leading, spacing: 3) {
                    Text(item.device.map(Self.dash) ?? "通用码")
                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                        .foregroundStyle(PeaTheme.ink)
                    Text(ActivationCode.grouped(item.code))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(PeaTheme.muted)
                }

                Spacer(minLength: 6)

                Text(Self.shortDate(item.expiry))
                    .font(.system(size: 11))
                    .foregroundStyle(PeaTheme.muted)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                UIPasteboard.general.string = ActivationCode.grouped(item.code)
            } label: {
                Label("复制激活码", systemImage: "doc.on.doc")
            }
            Button(role: .destructive) {
                store.remove(item.id)
            } label: {
                Label("删除这条", systemImage: "trash")
            }
        }
    }

    private static func dash(_ device: String) -> String {
        guard device.count == 12 else { return device }
        return "\(device.prefix(4))-\(device.dropFirst(4).prefix(4))-\(device.dropFirst(8))"
    }

    private static func shortDate(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        let year = c.year ?? 0
        let month = c.month ?? 0
        let day = c.day ?? 0
        if year >= 2099 { return "永久" }
        return String(format: "%02d/%02d/%02d", year % 100, month, day)
    }
}
