import Foundation
import CryptoKit

/// 判断当前跑的是不是我们自己打出去的那个包。
///
/// 做法：构建时算一次 `Assets.car` 的摘要写进 Info.plist 的 `PeaBuildSeal`，
/// 运行起来再算一遍比对。换图标、换名字、整体重新打包都会让资源变，
/// 摘要自然对不上。
///
/// **只识别，不拦截。** 重签工具在少数情况下会改动包内资源，
/// 一旦硬拦就把自己锁在门外，代价远大于收益。真正拦人的是激活码：
/// 包被改了、被人拿去卖，买家装的是一份没有码的包，照样进不去。
enum BuildGuard {

    private(set) static var official = true
    private(set) static var seal = "—"
    private(set) static var bundleIdentifier = "—"

    static func check() {
        bundleIdentifier = Bundle.main.bundleIdentifier ?? "—"

        // 包名是最便宜的一道门：改包名重签的人，这一步就露了
        if bundleIdentifier != "com.wandou.pos" {
            official = false
        }

        guard let expected = Bundle.main.object(forInfoDictionaryKey: "PeaBuildSeal") as? String,
              expected.count >= 8 else {
            // 没写摘要（本地调试包）就不做资源比对，避免误伤
            return
        }
        seal = expected

        guard let actual = assetsDigest() else { return }
        if actual != expected {
            official = false
        }
    }

    private static func assetsDigest() -> String? {
        guard let url = Bundle.main.url(forResource: "Assets", withExtension: "car"),
              let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        let digest = SHA256.hash(data: data)
        return digest.prefix(4).map { String(format: "%02x", $0) }.joined().uppercased()
    }
}
