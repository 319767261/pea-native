import SwiftUI
import UIKit
import PeaCore

/// 首次启动 / 激活码失效时挡在最前面的那一页。
///
/// 这一页只做两件事：告诉用户「这台设备的码是多少」，以及「把收到的码填进来」。
/// 没有跳过、没有试用期——没有码就是进不去，这是整个防护里唯一真正有效的一环。
struct ActivationView: View {

    @State private var license = LicenseState.shared
    @State private var input = ""
    @State private var errorText: String?
    @State private var working = false
    @State private var justCopied = false
    @FocusState private var inputFocused: Bool

    private var cleanedCount: Int {
        ActivationCode.normalize(input).count
    }

    private var canSubmit: Bool {
        cleanedCount == 18 && !working
    }

    var body: some View {
        ZStack {
            PeaTheme.background.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 16) {
                    header
                    deviceCard
                    inputCard
                    footnote
                }
                .padding(.horizontal, 20)
                .padding(.top, 36)
                .padding(.bottom, 40)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .onAppear {
            // 上一次因为过期被踢回来时，把原因说清楚，别让人一头雾水
            errorText = license.lastError
        }
    }

    // MARK: 头部

    private var header: some View {
        VStack(spacing: 10) {
            Image(systemName: "leaf.circle.fill")
                .font(.system(size: 54))
                .foregroundStyle(PeaTheme.primaryGradient)
                .padding(.bottom, 2)

            Text("豌豆")
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .foregroundStyle(PeaTheme.ink)

            Text("激活这台设备后开始记账")
                .font(.system(size: 14))
                .foregroundStyle(PeaTheme.muted)
        }
        .padding(.bottom, 8)
    }

    // MARK: 设备码

    private var deviceCard: some View {
        PeaCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "iphone.gen3")
                        .font(.system(size: 12, weight: .semibold))
                    Text("这台设备的授权码")
                        .font(.system(size: 13, weight: .semibold))
                    Spacer(minLength: 8)
                    Button {
                        UIPasteboard.general.string = license.deviceCode
                        withAnimation(.easeOut(duration: 0.2)) { justCopied = true }
                        Task { @MainActor in
                            try? await Task.sleep(for: .seconds(1.6))
                            withAnimation(.easeOut(duration: 0.2)) { justCopied = false }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: justCopied ? "checkmark" : "doc.on.doc")
                            Text(justCopied ? "已复制" : "复制")
                        }
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(PeaTheme.primaryDark)
                    }
                    .buttonStyle(.plain)
                }
                .foregroundStyle(PeaTheme.muted)

                Text(license.deviceCode)
                    .font(.system(size: 25, weight: .bold, design: .monospaced))
                    .foregroundStyle(PeaTheme.ink)
                    .textSelection(.enabled)
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)

                Text("把这串码发给开发者，换取一个只属于这台手机的激活码。")
                    .font(.system(size: 11))
                    .foregroundStyle(PeaTheme.muted)
            }
        }
    }

    // MARK: 输入

    private var inputCard: some View {
        PeaCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("输入激活码")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(PeaTheme.muted)

                TextField("270101-A1B2C3-D4E5F6", text: $input)
                    .font(.system(size: 17, weight: .semibold, design: .monospaced))
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .keyboardType(.asciiCapable)
                    .submitLabel(.done)
                    .focused($inputFocused)
                    .onSubmit { if canSubmit { submit() } }
                    .onChange(of: input) { _, _ in
                        if errorText != nil { errorText = nil }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 13)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(PeaTheme.primarySoft)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(errorText == nil ? PeaTheme.line : PeaTheme.danger, lineWidth: 1)
                    )

                HStack(spacing: 8) {
                    Text("已输入 \(cleanedCount) / 18 位")
                        .font(.system(size: 11))
                        .foregroundStyle(cleanedCount == 18 ? PeaTheme.success : PeaTheme.muted)
                    Spacer(minLength: 4)
                    if !input.isEmpty {
                        Button("清空") { input = "" }
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(PeaTheme.muted)
                            .buttonStyle(.plain)
                    }
                    Button("粘贴") { paste() }
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(PeaTheme.primaryDark)
                        .buttonStyle(.plain)
                }

                Button {
                    submit()
                } label: {
                    Group {
                        if working {
                            ProgressView().tint(.white)
                        } else {
                            Text("激活")
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(PeaPrimaryButtonStyle())
                .disabled(!canSubmit)
                .opacity(canSubmit ? 1 : 0.55)

                if let errorText {
                    Label(errorText, systemImage: "exclamationmark.circle.fill")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(PeaTheme.danger)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: 脚注

    private var footnote: some View {
        VStack(spacing: 6) {
            if !BuildGuard.official {
                Label("这个安装包不是官方发行的版本，激活码可能对不上。", systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(PeaTheme.warning)
                    .multilineTextAlignment(.center)
                    .padding(.bottom, 2)
            }
            Text("激活码与设备绑定，换手机需要重新获取；删除重装不用重新激活。")
                .font(.system(size: 11))
                .foregroundStyle(PeaTheme.muted)
                .multilineTextAlignment(.center)
            Text("账本数据全部存在本机，激活只校验授权，不上传任何经营数据。")
                .font(.system(size: 11))
                .foregroundStyle(PeaTheme.muted)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 4)
    }

    // MARK: 动作

    private func paste() {
        guard let text = UIPasteboard.general.string, !text.isEmpty else { return }
        input = text
    }

    private func submit() {
        inputFocused = false
        errorText = nil
        working = true

        Task { @MainActor in
            // 验签是微秒级的，但一下子跳过去会让人以为没生效
            try? await Task.sleep(for: .milliseconds(220))
            do {
                try license.activate(input)
            } catch {
                errorText = error.localizedDescription
            }
            working = false
        }
    }
}
