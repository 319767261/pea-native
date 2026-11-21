import SwiftUI
import PeaCore

@main
struct PeaApp: App {
    @State private var store = AppStore()

    init() {
        // 放在 App 初始化里跑，保证任何界面出现之前结论已定：
        // 激活页要靠它决定要不要提示「非官方安装包」。
        BuildGuard.check()
    }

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
    @Environment(\.scenePhase) private var scenePhase
    @State private var license = LicenseState.shared

    var body: some View {
        Group {
            if license.activated {
                tabs
            } else {
                ActivationView()
            }
        }
        .animation(.easeInOut(duration: 0.28), value: license.activated)
        .onChange(of: scenePhase) { _, phase in
            // 授权到期是在后台悄悄发生的，回到前台重验一次，
            // 免得在里面记了半天账才发现该激活了。
            if phase == .active { license.reload() }
        }
    }

    @ViewBuilder
    private var tabs: some View {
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
    }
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
