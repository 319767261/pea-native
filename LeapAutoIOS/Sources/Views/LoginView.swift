import SwiftUI
import UIKit
import Combine

struct LoginView: View {
    @EnvironmentObject private var store: LeapStore

    @State private var phone = ""
    @State private var code = ""
    @State private var countdown = 0
    @State private var showingImport = false
    @FocusState private var focus: Field?

    private enum Field { case phone, code }

    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var phoneOK: Bool { phone.filter(\.isNumber).count == 11 }
    private var codeOK: Bool { code.filter(\.isNumber).count >= 4 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                if let error = store.errorText {
                    errorBanner(error)
                }
                inputCard
                loginButton
                riskCard
                importEntry
            }
            .padding(.horizontal, 18)
            .padding(.top, 28)
            .padding(.bottom, 40)
        }
        .background(Theme.bg.ignoresSafeArea())
        .scrollDismissesKeyboard(.interactively)
        .onReceive(timer) { _ in
            if countdown > 0 { countdown -= 1 }
        }
        .sheet(isPresented: $showingImport) {
            ImportView()
                .environmentObject(store)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("零跑助手")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(Theme.ink)
            Text("用零跑账号登录，查看车况、远程控车")
                .font(.system(size: 13))
                .foregroundStyle(Theme.muted)
        }
    }

    private func errorBanner(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 13, weight: .semibold))
            Text(text)
                .font(.system(size: 12))
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Theme.danger)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.danger.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var inputCard: some View {
        Card {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Text("+86")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Theme.muted)
                    TextField("手机号", text: $phone)
                        .keyboardType(.numberPad)
                        .textContentType(.telephoneNumber)
                        .font(.system(size: 17, weight: .medium))
                        .focused($focus, equals: .phone)
                        .onChange(of: phone) { _, new in
                            let digits = String(new.filter(\.isNumber).prefix(11))
                            if digits != new { phone = digits }
                            store.errorText = nil
                        }
                }
                .padding(.vertical, 4)

                Divider().padding(.vertical, 12)

                HStack(spacing: 10) {
                    TextField("短信验证码", text: $code)
                        .keyboardType(.numberPad)
                        .textContentType(.oneTimeCode)
                        .font(.system(size: 17, weight: .medium))
                        .focused($focus, equals: .code)
                        .onChange(of: code) { _, new in
                            let digits = String(new.filter(\.isNumber).prefix(6))
                            if digits != new { code = digits }
                            store.errorText = nil
                        }

                    Button {
                        focus = nil
                        countdown = 60
                        Task { await store.sendSms(phone: phone) }
                    } label: {
                        Text(countdown > 0 ? "\(countdown) 秒" : "获取验证码")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(countdown > 0 ? Theme.muted : Theme.accent)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Theme.accentSoft, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(!phoneOK || countdown > 0 || store.busy)
                    .opacity(phoneOK && countdown == 0 ? 1 : 0.5)
                }
                .padding(.vertical, 4)
            }
        }
    }

    private var loginButton: some View {
        Button {
            focus = nil
            Task { await store.login(phone: phone, code: code, smDeviceId: nil) }
        } label: {
            HStack(spacing: 8) {
                if store.busy { ProgressView().tint(.white) }
                Text(store.busy ? "登录中…" : "登录")
            }
        }
        .buttonStyle(PrimaryButtonStyle())
        .disabled(!phoneOK || !codeOK || store.busy)
        .opacity(phoneOK && codeOK ? 1 : 0.55)
    }

    private var riskCard: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: "info.circle.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.warn)
            Text("零跑登录接口要校验数美设备指纹（smDeviceId），iOS 上没有这个 SDK，服务端大概率返回 100132 直接拒绝。验证码能收到是正常的——发码接口不校验指纹。")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.warnSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var importEntry: some View {
        Button {
            showingImport = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: store.needsImport ? "arrow.down.doc.fill" : "doc.on.clipboard")
                    .font(.system(size: 12, weight: .semibold))
                Text(store.needsImport ? "导入登录态（粘贴抓包内容即可）" : "导入登录态（从别的设备搬一次会话）")
                    .font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(store.needsImport ? .white : Theme.accent)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(
                store.needsImport ? Theme.accent : Theme.accentSoft.opacity(0.6),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 凭据导入

struct ImportView: View {
    @EnvironmentObject private var store: LeapStore
    @Environment(\.dismiss) private var dismiss

    @State private var deviceId = ""
    @State private var phone = ""
    @State private var raw = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    instructions

                    Card {
                        VStack(alignment: .leading, spacing: 8) {
                            label("粘贴抓包内容或登录响应")
                            TextEditor(text: $raw)
                                .font(.system(size: 12, design: .monospaced))
                                .frame(minHeight: 170)
                                .scrollContentBackground(.hidden)
                                .padding(8)
                                .background(Theme.bg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            Text("整段粘贴就行，token / accountId / refreshToken / deviceID 会自动识别。")
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.muted)
                        }
                    }

                    Card {
                        VStack(alignment: .leading, spacing: 10) {
                            label("设备 ID（32 位，可留空自动识别）")
                            TextField("留空则从上面的内容里找", text: $deviceId)
                                .font(.system(size: 14, design: .monospaced))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .padding(10)
                                .background(Theme.bg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                            label("手机号（可选，旧 token 续期要用）")
                            TextField("11 位手机号", text: $phone)
                                .keyboardType(.numberPad)
                                .font(.system(size: 14))
                                .padding(10)
                                .background(Theme.bg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }

                    if let error = store.errorText {
                        Text(error)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.danger)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Button {
                        Task {
                            await store.importCredentials(raw: raw, deviceId: deviceId, phone: phone)
                            if store.phase == .loggedIn { dismiss() }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            if store.busy { ProgressView().tint(.white) }
                            Text(store.busy ? "验证中…" : "导入并登录")
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(store.busy || raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    Button {
                        if let text = UIPasteboard.general.string { raw = text }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "doc.on.clipboard")
                            Text("从剪贴板粘贴")
                        }
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.accent)
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                }
                .padding(18)
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("导入登录态")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .onAppear { store.errorText = nil }
    }

    private var instructions: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("需要一次真实登录的凭据")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.ink)
            ForEach(Array(steps.enumerated()), id: \.offset) { index, text in
                HStack(alignment: .top, spacing: 8) {
                    Text("\(index + 1)")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Theme.accent)
                        .frame(width: 16, height: 16)
                        .background(Theme.accentSoft, in: Circle())
                    Text(text)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.accentSoft.opacity(0.45), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var steps: [String] {
        [
            "在能正常登录的设备上装好抓包工具（iPhone 可用 Thor / Stream，装好根证书并信任）。",
            "打开零跑 App 完整登录一次，在抓包记录里找 appuser.leapmotor.cn 下 check_login_with_phone 的请求。",
            "把这条请求和它的响应一起复制（含请求头里的 APPImei 和响应里的 token、accountId、refreshToken）。",
            "回到这里粘贴，点导入。成功后旧 token 会自动续期，不用再登。"
        ]
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Theme.muted)
    }
}
