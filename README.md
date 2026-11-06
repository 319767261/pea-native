# 豌豆 · 原生版（iOS 27）

把网页版（v1.14，HTML + localStorage）从底层重写成 iOS 27 原生应用：SwiftUI + Swift 6，
界面语言、业务流程、金额口径与网页版保持一致。

> **编译用最新 SDK，最低支持 iOS 18。** 玻璃材质从 iOS 26 起由系统强制生效：导航栏、
> 标签栏、弹窗、按钮全部使用系统控件，代码里不手绘毛玻璃，也不使用已被 iOS 27 SDK
> 忽略的 `UIDesignRequiresCompatibility` 兼容开关。所以在 iOS 27 手机上拿到的就是原生新外观；
> 把最低版本压到 18，只是为了在旧设备和较低版本 SDK 的构建机上也能编过。

---

## 一、当前状态

| 层 | 内容 | 验证方式 |
|---|---|---|
| `Packages/PeaCore` | 数据模型、金额、销售/退货/进货/费用/盘点、报表聚合、备份编解码 | **已在 Linux 上用 Swift 6.2 真实编译，50 个单测全部通过** |
| `Pea/` | SwiftUI 界面：四个 Tab + 九个弹窗 | 已通过 `swiftc -parse` 语法解析；**尚未在 Xcode 里编译过**（本机无 macOS / iOS SDK） |
| `Pea.xcodeproj` | 工程文件（Xcode 16+ 的目录同步格式，新增文件不用手动加） | 已用 `pbxproj` 解析器校验，target 与产品类型识别正常 |

需要说清楚的边界：**SwiftUI 这一层我没有编译过，第一次在 Xcode 里打开很可能有少量类型或 API 报错需要修**。
核心业务逻辑相反——它是真正跑过测试的，金额、退货池、报表口径这几处最关键的地方有 50 条断言兜底。

---

## 二、怎么编译

### 方式 A：自己的 Mac（推荐）

1. 装 **Xcode 27**（Apple 芯片 Mac，macOS 26.6 以上；Intel Mac 从 macOS 27 起已不支持）
2. 双击 `Pea.xcodeproj`
3. 选中 `Pea` target → Signing & Capabilities → 填自己的 Apple ID 团队
4. 连上 iPhone（iOS 27），⌘R 运行

第一次编译可能会报几处 SwiftUI 类型推断错误，按提示加显式类型即可，核心层不受影响。

打包未签名 IPA：

```bash
./Scripts/build-unsigned.sh
# 产出 Pea-unsigned.ipa，再用 Sideloadly / 爱思助手重签
```

### 方式 B：GitHub Actions（没有 Mac 也能出包）

仓库已带 `.github/workflows/build-unsigned-ipa.yml`：push 到 `main` 后自动在
`macos-26` 镜像上编译、跑单测、产出未签名 IPA（Artifact 里下载，保留 14 天）。

私有仓库每月有免费额度；公开仓库免费。产物同样需要自己重签才能装。

### 方式 C：XcodeGen

不想用我手写的工程文件，可以：

```bash
brew install xcodegen
xcodegen generate     # 读 project.yml 重新生成 Pea.xcodeproj
```

---

## 三、目录

```
PeaNative/
├── Pea.xcodeproj/                 # 可直接打开的工程
├── project.yml                    # XcodeGen 备用描述
├── Pea/
│   ├── App/                       # 入口、全局状态、样例数据
│   ├── Design/PeaTheme.swift      # 配色、圆角、按钮样式
│   ├── Features/
│   │   ├── Home/                  # 首页：今日卡片、快捷入口、累计、最近成交
│   │   ├── Sale/                  # 开单、扫码
│   │   ├── Products/              # 商品、进货、退货、费用、盘点、库存金额、条码、分类
│   │   ├── Reports/               # 报表 + 自绘日历
│   │   └── Me/                    # 我的、数据健康
│   └── Resources/Assets.xcassets  # 图标与强调色
├── Packages/PeaCore/              # 纯逻辑包（可独立 swift test）
│   ├── Sources/PeaCore/{Model,Engine,Reporting,Support}
│   └── Tests/PeaCoreTests/        # 50 个单测
└── Scripts/build-unsigned.sh
```

---

## 四、几个关键设计

**金额用 `Decimal`，不用 `Double`。**
网页版用 JS 浮点数 + `toFixed(2)`，`0.1 + 0.2` 这类误差靠四舍五入掩盖。原生版 `Money` 内部是
`Decimal`，每次运算后统一到「分」，并且 Codable 序列化成字符串（`"1284.00"`），
存盘再读回来不会掉精度。测试 `testArithmeticRoundsToCent` 专门盯这一点。

**业务逻辑与界面完全分离。**
`PeaCore` 不 import SwiftUI/UIKit，只依赖 Foundation。好处是它能在 Linux 上编译和测试——
这也是我能在这个环境里给出「真跑过」结论的原因。界面层只负责取值和调用。

**没用 SwiftData，用的是「整体 JSON + 原子写入 + 快照」。**
单店数据量级很小（4 万条销售约 7MB），整体读写比维护一套 ORM 映射更简单、更不容易在
升级时把数据搞坏。写入用 `.atomic`，快照保留最近 30 份，导入前自动留底。
如果以后要做多店/多设备同步，再换 SwiftData + CloudKit 也不迟，`Ledger` 是纯值类型，迁移成本可控。

**能直接读网页版的备份文件。**
网页版（v1.x）导出的是 `{ app:"clothing-pos", data:{...} }`，与原生格式有三处不同：
商品 id 是自增字符串、金额是浮点数字、时间是毫秒时间戳。`WebBackupImporter` 负责换算——
id 用确定性哈希转成 UUID（同一串永远得到同一个值，流水不会指错商品），金额逐条转成
定点 Decimal，时间除以 1000。导入入口在「我的 → 数据健康 → 导入备份」，选网页版导出的
那个 `.json` 即可，7 个单元测试锁住了这些转换规则。

**库存成本是「成交那一刻的快照」。**
销售记录里存了当时的 `cost`，之后进货价变动不会改写历史毛利——与网页版一致，
测试 `testSaleKeepsCostSnapshotAfterPriceChange` 锁住了这个行为。

**退货池按「已卖未退」反推。**
不是从库存表里找，而是从销售流水减去退货流水，得到可退数量。商品被删除后仍能用货号退货，
`testReturnWorksAfterProductDeleted` 覆盖了这条。

---

## 五、与网页版的功能对照

| 功能 | 网页版 v1.14 | 原生版 |
|---|---|---|
| 首页今日营业额 / 单量 / 件数 / 退货 | ✅ | ✅ |
| 累计毛利 / 净利 / 费用 | ✅ | ✅ |
| 最近成交列表 | ✅ | ✅ |
| 今日卡片「退货 N 件」直达退货流水 | — | ✅ |
| 销售开单：搜索、改价、改量、优惠、毛利、连续开单 | ✅ | ✅ |
| 扫码开单 | 调用原生桥接 | ✅ AVFoundation 直连 |
| 扫码取景 | 全屏铺满 | ✅ 中间取景框 + 手电筒开关 |
| 扫码成功反馈 | — | ✅ 自录音效（静音键也能听见） |
| 商品增删改、分类筛选、搜索、低库存标红 | ✅ | ✅ |
| 条码展示 / 复制货号 | ✅ | ✅ Code128 + 复制 |
| 进货入库 | ✅ | ✅ |
| 进货扫未知条码自动建档 | ✅ | ✅ 扫码后现场填名称/售价/进价入库 |
| 销售退货（可退池、上限） | ✅ | ✅ |
| 费用记一笔 / 编辑 / 删除 | ✅ | ✅ |
| 库存盘点（分类条、分组卡片、差异高亮、固定底栏） | ✅ | ✅ |
| 库存金额 | ✅ | ✅ |
| 报表：日结 / 流水 / 排行 + 柱状图 | ✅ | ✅ Swift Charts |
| 自绘日历选区间 | ✅ | ✅ |
| 日结点开当天明细 | ✅ | ✅ 展开销售/退货/进货/费用四段 |
| 数据健康：导出 / 导入 | ✅ | ✅ |
| 服务器备份（局域网 / Tailscale） | — | ✅ 自动上传 + 换机恢复 |
| 实时同步（长连接推送） | — | ✅ 另一台改了一秒内同步 |
| 编辑锁（防止两台同时开单） | — | ✅ 占锁 + 超时自动释放 |
| 分类管理 | ✅ | ✅ |
| 液态玻璃 | — | 系统控件自动提供 |

---

## 六、下一步

1. 真机装一次，从开单 → 报表退货流水 → 改件数/撤销退货走一遍，确认数字对得上。
2. 真机跑一遍开单与扫码，确认相机权限文案、玻璃材质在浅色与深色下的对比度。
3. 加 Widget（今日营业额）与 App Intents（对着 Siri 说「今天卖了多少」）。
4. 需要多设备同步时，把 `Ledger` 迁到 SwiftData + CloudKit。
