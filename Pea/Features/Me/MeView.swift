import SwiftUI
import PeaCore

struct MeView: View {
    @Environment(AppStore.self) private var store
    @State private var showingStockValue = false
    @State private var showingCategories = false
    @State private var showingAbout = false
    @State private var backup = BackupSettings.shared
    @State private var license = LicenseState.shared

    /// 顶部小字：剩余天数，让人一眼知道什么时候该续
    private var licenseDetail: String {
        guard license.activated, let expiry = license.expiry else { return "未激活" }
        let today = Calendar.current.startOfDay(for: .now)
        let days = Calendar.current.dateComponents([.day], from: today, to: expiry).day ?? 0
        if days < 0 { return "已到期" }
        return days > 30 ? "剩 \(days) 天" : "仅剩 \(days) 天"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    header
                    statsRow

                    PeaCard(padding: 0) {
                        VStack(spacing: 0) {
                            NavigationLink {
                                MembersView()
                            } label: {
                                rowLabel(
                                    "会员管理",
                                    detail: "\(store.ledger.members.count) 人",
                                    icon: "person.2.fill",
                                    tint: PeaTheme.warning
                                )
                            }
                            .buttonStyle(.plain)
                            Divider().padding(.leading, 52)
                            row("库存金额", icon: "banknote", tint: PeaTheme.primaryDark) {
                                showingStockValue = true
                            }
                            Divider().padding(.leading, 52)
                            row("分类管理", icon: "tag", tint: PeaTheme.violet) {
                                showingCategories = true
                            }
                            Divider().padding(.leading, 52)
                            NavigationLink {
                                DataHealthView()
                            } label: {
                                rowLabel("数据健康", detail: backup.summaryText, icon: "externaldrive.badge.checkmark", tint: PeaTheme.success)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    PeaCard(padding: 0) {
                        VStack(spacing: 0) {
                            NavigationLink {
                                LicenseView()
                            } label: {
                                rowLabel("授权", detail: licenseDetail, icon: "checkmark.seal", tint: PeaTheme.primaryDark)
                            }
                            .buttonStyle(.plain)
                            Divider().padding(.leading, 52)
                            row("关于豌豆", icon: "info.circle", tint: PeaTheme.muted) {
                                showingAbout = true
                            }
                        }
                    }

                    Text("豌豆 · 小熊版 \(AppInfo.version)（Build \(AppInfo.build)）")
                        .font(.system(size: 11))
                        .foregroundStyle(PeaTheme.muted)
                        .padding(.top, 4)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(PeaTheme.background)
            .navigationTitle("我的")
            .sheet(isPresented: $showingStockValue) { StockValueSheet() }
            .sheet(isPresented: $showingCategories) { CategorySheet() }
            .sheet(isPresented: $showingAbout) { AboutSheet() }
        }
    }

    private var header: some View {
        PeaCard {
            HStack(spacing: 12) {
                Image(systemName: "leaf.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .background(PeaTheme.primaryGradient, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text("豌豆").font(.system(size: 18, weight: .bold))
                }
                Spacer()
            }
        }
    }

    private var statsRow: some View {
        PeaCard(padding: 0) {
            HStack(spacing: 0) {
                statItem("商品", "\(store.ledger.products.count)", .productsAll)
                Divider().frame(height: 28)
                statItem("流水", "\(store.ledger.sales.count)", .reportSales)
                Divider().frame(height: 28)
                statItem("费用", "\(store.ledger.expenses.count)", .reportExpenses)
                Divider().frame(height: 28)
                statItem("库存", "\(store.ledger.totalStockQuantity) 件", .productsLowStock)
            }
            .padding(.vertical, 12)
        }
    }

    /// 统计格本身就是入口：点商品去商品页，点流水/费用去对应报表，点库存按库存升序看。
    private func statItem(_ title: String, _ value: String, _ target: TabJump.Target) -> some View {
        Button {
            let jump = TabJump(target: target)
            store.jump = jump
            store.selectedTab = jump.tab
        } label: {
            VStack(spacing: 3) {
                Text(value)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(PeaTheme.ink)
                    .monospacedDigit()
                Text(title).font(.system(size: 10)).foregroundStyle(PeaTheme.muted)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(StatTapStyle())
    }

    private func row(_ title: String, icon: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            rowLabel(title, detail: nil, icon: icon, tint: tint)
        }
        .buttonStyle(.plain)
    }

    private func rowLabel(_ title: String, detail: String?, icon: String, tint: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            Text(title)
                .font(.system(size: 15))
                .foregroundStyle(PeaTheme.ink)
            Spacer()
            if let detail {
                Text(detail).font(.system(size: 12)).foregroundStyle(PeaTheme.muted)
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(PeaTheme.muted.opacity(0.6))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}

struct AboutSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    PeaCard {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("豌豆 · 小熊版").font(.system(size: 17, weight: .bold))
                            Text("版本 \(AppInfo.version)（Build \(AppInfo.build)）")
                                .font(.system(size: 12))
                                .foregroundStyle(PeaTheme.muted)
                            Text("iOS · SwiftUI")
                                .font(.system(size: 12))
                                .foregroundStyle(PeaTheme.muted)
                        }
                    }

                    DedicationCard()
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background(PeaTheme.background)
            .navigationTitle("关于")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

enum AppInfo {
    static var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }
    static var build: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    }
}

/// 统计格的按压反馈：整块淡绿底 + 轻微缩放，松手复原。
/// 不加这个的话，四格看起来只是数字，用户不知道能点。
struct StatTapStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(configuration.isPressed ? PeaTheme.primarySoft : .clear)
            )
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
