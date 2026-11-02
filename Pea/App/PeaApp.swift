import SwiftUI
import PeaCore

@main
struct PeaApp: App {
    @State private var store = AppStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                #if DEBUG
                .task {
                    // 首次运行时放一点样例数据，方便在模拟器里看效果；
                    // 有真实数据时不会触发。
                    if store.ledger.products.isEmpty { SampleData.seed(into: store) }
                }
                #endif
        }
    }
}

struct RootView: View {
    @Environment(AppStore.self) private var store
    @State private var cloudOffer: CloudOffer?

    var body: some View {
        @Bindable var store = store
        TabView(selection: $store.selectedTab) {
            Tab(AppTab.home.title, systemImage: AppTab.home.icon, value: .home) {
                HomeView()
            }
            Tab(AppTab.products.title, systemImage: AppTab.products.icon, value: .products) {
                ProductsView()
            }
            Tab(AppTab.reports.title, systemImage: AppTab.reports.icon, value: .reports) {
                ReportsView()
            }
            Tab(AppTab.me.title, systemImage: AppTab.me.icon, value: .me) {
                MeView()
            }
        }
        .tint(PeaTheme.primaryDark)
        .overlay(alignment: .top) {
            if let toast = store.toast {
                ToastBanner(message: toast)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .task(id: toast.id) {
                        try? await Task.sleep(for: .seconds(toast.kind == .failure ? 4 : 2.4))
                        withAnimation(.easeOut(duration: 0.25)) { store.toast = nil }
                    }
            }
        }
        .animation(.spring(duration: 0.32), value: store.toast)
        .overlay(alignment: .bottom) {
            if let failure = store.storageFailure {
                StorageFailureBar(text: failure)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }
        }
        .task { offerCloudRestoreIfNeeded() }
        .overlay {
            if let offer = cloudOffer {
                PeaConfirmDialog(
                    icon: "icloud.and.arrow.down",
                    tint: PeaTheme.primaryDark,
                    title: "云端有较新的数据",
                    message: cloudOfferMessage(offer),
                    confirmTitle: "取回云端",
                    confirmTint: PeaTheme.danger,
                    onConfirm: {
                        store.applyCloudRestore(offer.ledger)
                        cloudOffer = nil
                    },
                    onCancel: { cloudOffer = nil }
                )
            }
        }
    }

    /// 启动时看云端有没有比本机新的数据。换机、重装后靠这一步把数据拿回来。
    private func offerCloudRestoreIfNeeded() {
        guard store.cloud.isLinked,
              let candidate = store.cloud.newerRemote(),
              !(candidate.ledger.products.isEmpty && candidate.ledger.sales.isEmpty)
        else { return }
        cloudOffer = CloudOffer(ledger: candidate.ledger, exportedAt: candidate.exportedAt)
    }

    private func cloudOfferMessage(_ offer: CloudOffer) -> String {
        let remote = "云端 \(PeaDate.dayTimeLabel(offer.exportedAt))：\(offer.ledger.products.count) 个商品、\(offer.ledger.sales.count) 条流水"
        let local = "本机现在：\(store.ledger.products.count) 个商品、\(store.ledger.sales.count) 条流水"
        return "\(remote)\n\(local)\n\n取回会覆盖本机数据，覆盖前先自动存一份本机快照，取错了能退回来。"
    }
}

/// 启动时云端比本机新，用在确认框上的候选数据。
private struct CloudOffer: Identifiable {
    let id = UUID()
    var ledger: Ledger
    var exportedAt: Date
}

enum AppTab: Hashable {
    case home, products, reports, me

    var title: String {
        switch self {
        case .home: return "首页"
        case .products: return "商品"
        case .reports: return "报表"
        case .me: return "我的"
        }
    }

    var icon: String {
        switch self {
        case .home: return "house"
        case .products: return "tshirt"
        case .reports: return "chart.bar"
        case .me: return "person.crop.circle"
        }
    }
}

struct ToastBanner: View {
    var message: ToastMessage

    private var tint: Color {
        switch message.kind {
        case .success: return PeaTheme.success
        case .failure: return PeaTheme.danger
        case .info: return PeaTheme.primaryDark
        }
    }

    var body: some View {
        Text(message.text)
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(.white)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tint, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .shadow(color: tint.opacity(0.28), radius: 12, y: 5)
    }
}

struct StorageFailureBar: View {
    var text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
            Text(text).font(.system(size: 12, weight: .medium))
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(PeaTheme.danger, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
