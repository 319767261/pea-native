import SwiftUI
import UIKit

/// 「我的 → 授权」：让用户随时能看到自己是什么状态、什么时候到期、设备码是多少。
///
/// 设备码在这里也放一份，是为了应付一种很实际的情况：
/// 想给第二台手机（比如店里的备用机）开权限，得先拿到那台机器的码。
struct LicenseView: View {
    @State private var license = LicenseState.shared
    @State private var copied = false

    private var expiryText: String {
        guard let expiry = license.expiry else { return "—" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy 年 M 月 d 日"
        return f.string(from: expiry)
    }

    private var daysLeft: Int? {
        guard let expiry = license.expiry else { return nil }
        let today = Calendar.current.startOfDay(for: .now)
        return Calendar.current.dateComponents([.day], from: today, to: expiry).day
    }

    private var kindText: String {
        switch license.kind {
        case .device: return "绑定本机"
        case .owner: return "通用授权"
        case nil: return "—"
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                statusCard
                deviceCard
                noteCard
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .background(PeaTheme.background)
        .navigationTitle("授权")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var statusCard: some View {
        PeaCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: license.activated ? "checkmark.seal.fill" : "exclamationmark.seal")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(license.activated ? PeaTheme.success : PeaTheme.warning)
                    Text(license.activated ? "已激活" : "未激活")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(PeaTheme.ink)
                    Spacer(minLength: 0)
                    if let days = daysLeft, days >= 0 {
                        StatPill(
                            text: days > 30 ? "剩 \(days) 天" : "仅剩 \(days) 天",
                            tint: days > 30 ? PeaTheme.success : PeaTheme.warning
                        )
                    }
                }

                Divider()

                detailRow("授权方式", kindText)
                detailRow("到期日", expiryText)
                detailRow("版本", "\(AppInfo.version)（Build \(AppInfo.build)）")
                detailRow("安装包", BuildGuard.official ? "官方发行" : "已修改")
            }
        }
    }

    private var deviceCard: some View {
        PeaCard {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 6) {
                    Image(systemName: "iphone.gen3")
                        .font(.system(size: 12, weight: .semibold))
                    Text("本机设备码")
                        .font(.system(size: 13, weight: .semibold))
                    Spacer(minLength: 8)
                    Button {
                        UIPasteboard.general.string = license.deviceCode
                        copied = true
                        Task { @MainActor in
                            try? await Task.sleep(for: .seconds(1.6))
                            copied = false
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            Text(copied ? "已复制" : "复制")
                        }
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(PeaTheme.primaryDark)
                    }
                    .buttonStyle(.plain)
                }
                .foregroundStyle(PeaTheme.muted)

                Text(license.deviceCode)
                    .font(.system(size: 22, weight: .bold, design: .monospaced))
                    .foregroundStyle(PeaTheme.ink)
                    .textSelection(.enabled)

                Text("新增设备、换手机时，把这串码发过来换取新激活码。")
                    .font(.system(size: 11))
                    .foregroundStyle(PeaTheme.muted)
            }
        }
    }

    private var noteCard: some View {
        PeaCard {
            VStack(alignment: .leading, spacing: 7) {
                Text("关于续期")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(PeaTheme.ink)
                bullet("删除 App 重装不需要重新激活，授权记录存在系统钥匙串里。")
                bullet("换新手机需要重新获取激活码，旧手机上的码不会跟着迁移。")
                bullet("激活只校验授权，账本数据始终保存在本机，不联网、不上传。")
            }
        }
    }

    private func detailRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(.system(size: 13)).foregroundStyle(PeaTheme.muted)
            Spacer()
            Text(value)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(PeaTheme.ink)
                .multilineTextAlignment(.trailing)
        }
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text("·").font(.system(size: 12, weight: .bold)).foregroundStyle(PeaTheme.primaryDark)
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(PeaTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
