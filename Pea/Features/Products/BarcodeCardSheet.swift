import SwiftUI
import CoreImage.CIFilterBuiltins
import PeaCore

/// 条码卡片：生成 Code128 图形，货号可一键复制到璞趣官方 App 使用。
struct BarcodeCardSheet: View {
    @Environment(\.dismiss) private var dismiss
    let product: Product
    @State private var copied = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                VStack(spacing: 12) {
                    if let image = BarcodeRenderer.code128(product.code) {
                        Image(uiImage: image)
                            .resizable()
                            .interpolation(.none)
                            .scaledToFit()
                            .frame(maxHeight: 96)
                    } else {
                        Text("货号里有无法编码的字符，直接复制文本使用")
                            .font(.system(size: 12))
                            .foregroundStyle(PeaTheme.muted)
                    }

                    VStack(spacing: 3) {
                        Text("[\(product.category)] \(product.name)")
                            .font(.system(size: 14, weight: .medium))
                        Text("\(product.code) · \(product.price.formatted)")
                            .font(.system(size: 12))
                            .foregroundStyle(PeaTheme.muted)
                            .monospacedDigit()
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity)
                .background(.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                Button {
                    UIPasteboard.general.string = product.code
                    copied = true
                    Task {
                        try? await Task.sleep(for: .seconds(1.6))
                        copied = false
                    }
                } label: {
                    Text(copied ? "已复制" : "复制货号")
                }
                .buttonStyle(PeaPrimaryButtonStyle())

                Text("用璞趣官方 App 直接输入或扫这个货号即可打印，豌豆不再接管蓝牙打印机。")
                    .font(.system(size: 11))
                    .foregroundStyle(PeaTheme.muted)
                    .multilineTextAlignment(.center)

                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .background(PeaTheme.background)
            .navigationTitle("条码")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

enum BarcodeRenderer {
    /// 用系统滤镜生成 Code128，不引第三方库
    static func code128(_ code: String) -> UIImage? {
        guard !code.isEmpty else { return nil }
        let filter = CIFilter.code128BarcodeGenerator()
        filter.message = Data(code.utf8)
        filter.quietSpace = 2
        guard let output = filter.outputImage else { return nil }

        let scaled = output.transformed(by: CGAffineTransform(scaleX: 6, y: 6))
        let context = CIContext()
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
