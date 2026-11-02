import SwiftUI
import PeaCore

struct MeView: View {
    @Environment(AppStore.self) private var store
    @State private var showingStockValue = false
    @State private var showingCategories = false
    @State private var showingAbout = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    header
                    statsRow

                    PeaCard(padding: 0) {
                        VStack(spacing: 0) {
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
                                rowLabel("数据健康", detail: "备份与快照", icon: "externaldrive.badge.checkmark", tint: PeaTheme.success)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    PeaCard(padding: 0) {
                        VStack(spacing: 0) {
                            row("关于豌豆", icon: "info.circle", tint: PeaTheme.muted) {
                                showingAbout = true
                            }
                        }
                    }

                    Text("豌豆 · 原生版 \(AppInfo.version)（Build \(AppInfo.build)）")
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
                    Text("服装门店进销存 · 数据全在本机")
                        .font(.system(size: 11))
                        .foregroundStyle(PeaTheme.muted)
                }
                Spacer()
            }
        }
    }

    private var statsRow: some View {
        PeaCard {
            HStack(spacing: 0) {
                item("商品", "\(store.ledger.products.count)")
                Divider().frame(height: 28)
                item("流水", "\(store.ledger.sales.count)")
                Divider().frame(height: 28)
                item("费用", "\(store.ledger.expenses.count)")
                Divider().frame(height: 28)
                item("库存", "\(store.ledger.totalStockQuantity) 件")
            }
        }
    }

    private func item(_ title: String, _ value: String) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(PeaTheme.ink)
                .monospacedDigit()
            Text(title).font(.system(size: 10)).foregroundStyle(PeaTheme.muted)
        }
        .frame(maxWidth: .infinity)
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
                            Text("豌豆 · 原生版").font(.system(size: 17, weight: .bold))
                            Text("版本 \(AppInfo.version)（Build \(AppInfo.build)）")
                                .font(.system(size: 12))
                                .foregroundStyle(PeaTheme.muted)
                            Text("iOS 27 · SwiftUI · SwiftData-free 本地 JSON 存储")
                                .font(.system(size: 12))
                                .foregroundStyle(PeaTheme.muted)
                        }
                    }

                    PeaCard {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("数据在哪").font(.system(size: 14, weight: .semibold))
                            Text("全部存在这台 iPhone 的 App 沙盒里，不上传、不联网、不需要账号。卸载 App 会一并删除，重要数据请用「数据健康 → 导出备份」存到「文件」里。")
                                .font(.system(size: 12))
                                .foregroundStyle(PeaTheme.muted)
                                .lineSpacing(3)
                        }
                    }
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
