import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// 系统文件选择器的 UIKit 封装，专门用来稳定地拿到用户选中的文件。
///
/// 为什么不用 SwiftUI 的 `.fileImporter`：它嵌在 `NavigationStack` 的子页面里时，
/// 选择器能正常弹出，但用户点完文件回调经常不触发（页面因此毫无反应）。
/// 这里直接包 `UIDocumentPickerViewController`，delegate 一定会被调用。
///
/// `asCopy: true` 让系统先把文件复制进 App 自己的临时目录再交付，
/// 得到的 URL 不需要 `startAccessingSecurityScopedResource()` 就能直接读，
/// 也不会因为 iCloud 文件没下载完而读到空数据。
struct BackupDocumentPicker: UIViewControllerRepresentable {

    /// 用户选中了某个文件（已完成复制，可直接读取）
    var onPick: (URL) -> Void
    /// 用户点了取消，或选择器被下滑关闭
    var onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick, onCancel: onCancel)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        // 放宽到「任意数据文件」：备份从「文件」App、微信、iCloud 转存过来时
        // 扩展名可能被改掉，限定太死会让文件在列表里点不动。
        let types: [UTType] = [.json, .plainText, .data]
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        picker.allowsMultipleSelection = false
        picker.shouldShowFileExtensions = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private let onPick: (URL) -> Void
        private let onCancel: () -> Void

        init(onPick: @escaping (URL) -> Void, onCancel: @escaping () -> Void) {
            self.onPick = onPick
            self.onCancel = onCancel
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let url = urls.first else {
                onCancel()
                return
            }
            onPick(url)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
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
