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
            Text("零跑服务端登录会校验设备指纹（数美 SDK），iOS 上没有这个组件，可能提示安全验证失败。若被拒绝，点下面的「用凭据登录」导入一次会话即可。")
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
                Image(systemName: "doc.on.clipboard")
                    .font(.system(size: 12, weight: .semibold))
                Text("用凭据登录（从 Android 版导入会话）")
                    .font(.system(size: 13, weight: .medium))
            }
            .foregroundStyle(Theme.accent)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(Theme.accentSoft.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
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
                    Text("在 Android 版登录后，把登录接口的响应（含 token、refreshToken）和那台手机的 deviceId 填进来。deviceId 不对，token 里绑定的设备对不上，会直接 401。")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)

                    Card {
                        VStack(alignment: .leading, spacing: 10) {
                            label("设备 ID（32 位）")
                            TextField("例如 3f2a9c…", text: $deviceId)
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

                    Card {
                        VStack(alignment: .leading, spacing: 8) {
                            label("登录响应 JSON")
                            TextEditor(text: $raw)
                                .font(.system(size: 12, design: .monospaced))
                                .frame(minHeight: 170)
                                .scrollContentBackground(.hidden)
                                .padding(8)
                                .background(Theme.bg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            Text("整段粘贴即可，会自动找出 accountId / token / refreshToken。")
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.muted)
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

                    Button("从剪贴板粘贴") {
                        if let text = UIPasteboard.general.string { raw = text }
                    }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.accent)
                    .frame(maxWidth: .infinity)
                }
                .padding(18)
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("用凭据登录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .onAppear { store.errorText = nil }
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Theme.muted)
    }
}
