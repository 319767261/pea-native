import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// 直接向「当前最上层控制器」弹系统文件选择器。
///
/// 走过的两条弯路，是为了不再踩第三次：
/// 1. SwiftUI 的 `.fileImporter`——挂在被 NavigationStack 推入的子页面时，
///    选择器能弹、能选中，但回调不触发，界面看起来毫无反应。
/// 2. 把 `UIDocumentPickerViewController` 塞进 SwiftUI 的 `.sheet`——选择器由
///    独立进程托管，嵌在 sheet 的子控制器层级里时，委托方法同样可能不回调。
/// 所以这里不再借任何 SwiftUI 容器，直接 `present`，走 UIKit 的常规路径。
///
/// `asCopy: true` 让系统先把文件复制进 App 沙盒再交付，读文件不需要
/// 安全作用域授权，也不会读到未下载完的 iCloud 占位文件。
@MainActor
enum BackupPicker {

    /// 选择器与它的 delegate 必须被强引用住，否则会被提前回收，回调就永远不来。
    private static var activeDelegate: PickerDelegate?

    static func present(onPick: @escaping (URL) -> Void, onCancel: @escaping () -> Void) {
        guard let host = topViewController() else {
            onCancel()
            return
        }
        // 放宽到「任意数据文件」：备份经微信、iCloud、AirDrop 转过一手后
        // 扩展名可能被改掉，限定太死会让文件在列表里点不动。
        let types: [UTType] = [.json, .plainText, .data]
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        picker.allowsMultipleSelection = false
        picker.shouldShowFileExtensions = true

        let delegate = PickerDelegate(onPick: onPick, onCancel: onCancel)
        activeDelegate = delegate
        picker.delegate = delegate
        host.present(picker, animated: true)
    }

    fileprivate static func finish() {
        activeDelegate = nil
    }

    fileprivate static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.first { $0.activationState == .foregroundActive }?.windows.first { $0.isKeyWindow }
            ?? scenes.first?.windows.first { $0.isKeyWindow }
            ?? scenes.first?.windows.first
        return topmost(from: window?.rootViewController)
    }

    private static func topmost(from controller: UIViewController?) -> UIViewController? {
        guard let controller else { return nil }
        if let presented = controller.presentedViewController, !presented.isBeingDismissed {
            return topmost(from: presented)
        }
        if let navigation = controller as? UINavigationController {
            return topmost(from: navigation.visibleViewController)
        }
        if let tab = controller as? UITabBarController {
            return topmost(from: tab.selectedViewController)
        }
        return controller
    }

    final class PickerDelegate: NSObject, UIDocumentPickerDelegate {
        private let onPick: (URL) -> Void
        private let onCancel: () -> Void

        init(onPick: @escaping (URL) -> Void, onCancel: @escaping () -> Void) {
            self.onPick = onPick
            self.onCancel = onCancel
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            let url = urls.first
            BackupPicker.finish()
            if let url {
                onPick(url)
            } else {
                onCancel()
            }
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            BackupPicker.finish()
            onCancel()
        }
    }
}

/// 选一个文件夹（不是文件）。用于把账本同步进 iCloud 云盘。
///
/// 与文件选择器同一套做法：直接 present 到最上层控制器、delegate 强引用住。
/// `asCopy` 必须为 false——文件夹不能被复制进沙盒，要的就是原位置的书签。
@MainActor
enum FolderPicker {

    private static var activeDelegate: FolderDelegate?

    static func present(onPick: @escaping (URL) -> Void, onCancel: @escaping () -> Void) {
        guard let host = BackupPicker.topViewController() else {
            onCancel()
            return
        }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
        picker.allowsMultipleSelection = false

        let delegate = FolderDelegate(onPick: onPick, onCancel: onCancel)
        activeDelegate = delegate
        picker.delegate = delegate
        host.present(picker, animated: true)
    }

    fileprivate static func finish() {
        activeDelegate = nil
    }

    final class FolderDelegate: NSObject, UIDocumentPickerDelegate {
        private let onPick: (URL) -> Void
        private let onCancel: () -> Void

        init(onPick: @escaping (URL) -> Void, onCancel: @escaping () -> Void) {
            self.onPick = onPick
            self.onCancel = onCancel
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            let url = urls.first
            FolderPicker.finish()
            if let url {
                onPick(url)
            } else {
                onCancel()
            }
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            FolderPicker.finish()
            onCancel()
        }
    }
}

/// App 内的居中确认弹窗。用纯 SwiftUI 画，不走系统的 alert / confirmationDialog，
/// 这样不会因为「文件选择器正在关闭」而被系统吞掉。
struct PeaConfirmDialog: View {
    var icon: String = "exclamationmark.triangle.fill"
    var tint: Color = PeaTheme.warning
    var title: String
    var message: String
    var confirmTitle: String
    var confirmTint: Color = PeaTheme.danger
    var onConfirm: () -> Void
    var onCancel: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.3)
                .ignoresSafeArea()
                .onTapGesture { onCancel() }

            VStack(spacing: 0) {
                VStack(spacing: 10) {
                    Image(systemName: icon)
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(tint)
                        .frame(width: 52, height: 52)
                        .background(tint.opacity(0.13), in: Circle())

                    Text(title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(PeaTheme.ink)
                        .multilineTextAlignment(.center)

                    Text(message)
                        .font(.system(size: 12.5))
                        .foregroundStyle(PeaTheme.muted)
                        .multilineTextAlignment(.center)
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 20)
                .padding(.top, 22)
                .padding(.bottom, 18)

                Divider()

                HStack(spacing: 0) {
                    Button {
                        onCancel()
                    } label: {
                        Text("取消")
                            .font(.system(size: 15))
                            .foregroundStyle(PeaTheme.muted)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Divider().frame(height: 48)

                    Button {
                        onConfirm()
                    } label: {
                        Text(confirmTitle)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(confirmTint)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: 320)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
            )
            .shadow(color: .black.opacity(0.2), radius: 26, y: 12)
            .padding(.horizontal, 36)
        }
    }
}
