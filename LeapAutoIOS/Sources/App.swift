import SwiftUI

@main
struct LeapApp: App {
    @StateObject private var store = LeapStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var store: LeapStore

    var body: some View {
        Group {
            switch store.phase {
            case .checking:
                ZStack {
                    Theme.bg.ignoresSafeArea()
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("正在读取会话…")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.muted)
                    }
                }
            case .loggedOut:
                LoginView()
            case .loggedIn:
                HomeView()
            }
        }
        .task { await store.bootstrap() }
    }
}

enum Theme {
    static let bg = Color(red: 0.955, green: 0.965, blue: 0.975)
    static let card = Color.white
    static let ink = Color(red: 0.11, green: 0.13, blue: 0.17)
    static let muted = Color(red: 0.44, green: 0.48, blue: 0.54)
    static let line = Color(red: 0.89, green: 0.90, blue: 0.92)
    static let accent = Color(red: 0.09, green: 0.43, blue: 0.50)
    static let accentSoft = Color(red: 0.87, green: 0.94, blue: 0.95)
    static let success = Color(red: 0.16, green: 0.60, blue: 0.42)
    static let warn = Color(red: 0.85, green: 0.52, blue: 0.10)
    static let warnSoft = Color(red: 0.99, green: 0.95, blue: 0.87)
    static let danger = Color(red: 0.80, green: 0.24, blue: 0.24)
}

struct Card<Content: View>: View {
    var padding: CGFloat = 14
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Theme.line, lineWidth: 0.7)
            )
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
            .background(Theme.accent.opacity(configuration.isPressed ? 0.8 : 1), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
    }
}
