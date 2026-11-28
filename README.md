# CheckSub for Mac

CheckSub 是一款原生 macOS 订阅账本。选一个月份，就能看到哪些服务将要扣款、每笔使用哪种付款方式，以及按同一币种换算后的总额。账本保存在本机，应用内置 Python 与 SQLite。

**版本 1.0.0 · Apple Silicon · macOS 26 或更高版本**

[在线互动账本](https://akariyuechan.github.io/CheckSub/) · [下载拖拽安装 DMG](https://github.com/AkariYueChan/CheckSub/releases/download/v1.0.0/CheckSub-1.0.0-macOS-arm64.dmg) · [下载 ZIP](https://github.com/AkariYueChan/CheckSub/releases/download/v1.0.0/CheckSub-1.0.0-macOS-arm64.zip) · [修改日志](CHANGELOG.md)

网页从 2027 年 2 月的六项示例订阅开始。试着把 Notion Plus 的季度金额从 90 元改为 100 元，再回到纵览，当月合计会从 208 元变为 218 元。修改保存在当前浏览器，可在「账本设置」中重置。图标搜索和 SQL 备份都能离线使用，汇率采用内置快照，桌面小组件在网页中预览。

## 实机演示

以下截图来自 Mac 上实际运行的 CheckSub。演示账本里有 6 笔虚构订阅，金额和付款方式均为示例。

### 纵览 · 这个月要付多少钱？

2027 年 2 月有 4 笔计划扣款，合计 **208 元**。其中 Figma 和 Notion Plus 共 176 元，占当月支出的 84.62%。在月历中点选扣款日，可以查看当天的服务和付款方式。

![浅色模式下的 2 月纵览，显示 4 笔计划扣款、分类占比、月历和付款方式](docs/images/demo-overview.png)

### 全部订阅 · 我订了哪些创作工具？

在「全部」把分类选为「创作工具」，6 笔订阅就缩小到 3 张卡片。Figma 按月扣款，Notion Plus 按季扣款，插画素材年卡已在 2026 年 10 月付清。前两笔使用同一张 Visa 卡，年卡使用支付宝。

![深色模式下按创作工具筛选，显示 Figma、Notion Plus 和插画素材年卡](docs/images/demo-subscriptions.png)

### 自定义周期 · 每 45 天配送一次

「手冲咖啡豆」每期 68 元，从 2026 年 10 月 25 日起每 45 天扣款一次。第二次扣款落在 12 月 9 日，截止日期设为 2027 年 5 月 31 日。

<img src="docs/images/demo-custom-cycle.png" width="440" alt="手冲咖啡豆的原生编辑窗口，已填入每期 68 元、自定义 45 天、首次扣款日和截止日期">

## 安装

打开 DMG，将左侧的 **CheckSub** 拖到右侧的 **Applications（应用程序）** 文件夹，推出安装镜像，再从「应用程序」打开。ZIP 中包含同一份应用。

本版使用本机临时签名，尚未经过 Apple Developer ID 公证。下载文件的 SHA-256 可与 [SHA256SUMS](https://github.com/AkariYueChan/CheckSub/releases/download/v1.0.0/SHA256SUMS) 核对。在仓库根目录执行以下命令可以同时验证两个发行包。

```sh
(cd dist && shasum -a 256 -c SHA256SUMS)
```

## 记下第一笔订阅

1. 按 **⌘N**，填写名称与每期实付金额。选择月、季、年或自定义天数，例如每 45 天扣一次款。
2. 设置首次扣款日，再按需选择到期日、分类、付款方式、图标和提醒日。必填项有效后会自动保存，弹窗底部显示保存状态。
3. 回到「纵览」查看所选月份的计划扣款。点击月历中的日期可筛出当天明细。「全部」支持按分类、扣款年月、到期截止日和付款方式组合筛选。

| 新增月付订阅 · Netflix | 新建付款方式 · JCB 银行卡 |
| --- | --- |
| <img src="docs/images/subscription.png" width="310" alt="为 Netflix 选择品牌图标并设置每月 68 元，表单显示已自动保存"> | <img src="docs/images/payment.png" width="284" alt="新建名为旅行备用卡的付款方式，卡组织为 JCB，示例尾号 2468"> |

### 账单如何计算

- 按订阅规则生成计划扣款。季费、年费会出现在实际计划扣款的月份，每月显示的金额取决于该月是否有扣款日。
- 选择「已一次性付清」并填写到期日后，可以决定是否将实付总额计入付款当月。之后可持续查看订阅，直到到期。
- 交易币种与显示币种可以不同，支持人民币、美元、港币、澳门币、新台币等。金额输入最多两位小数，汇率换算在最终金额处舍入。汇率更新会联网，离线时可使用已有报价。
- 提醒日用于在指定日期展示提醒。订阅列表支持银行卡及其卡组织、支付宝、微信支付、礼品卡和 PayPal。内置品牌与产品图标支持中英文搜索，也可使用自定义图标。

### 迁移与小组件

在「全部」页导出 SQL 备份，可从分享面板发送到另一台设备。导入时会校验备份，确认后替换目标设备的账本。备份是明文，包含订阅、付款方式尾号、备注及自定义图标，请按个人财务资料保管。

桌面小组件提供中号和大号，显示当月至月末即将扣费或到期的订阅。本机临时签名版可在菜单「账本 → 桌面小组件…」开启排期共享，再在 macOS 的「编辑小组件」中添加 CheckSub。共享快照位于「下载/CheckSub Widget」，包含订阅名称与排期。关闭共享会移除快照。

## 从源码运行

开发环境为 Apple Silicon Mac、macOS 26 或更高版本，以及带 macOS 26 SDK 的 Xcode 26。打开 `CheckSub.xcodeproj`，选择 **CheckSub Mac → My Mac**，按 **⌘R**。运行库与品牌图标库均已随源码提供。

| 路径 | 内容 |
| --- | --- |
| [Mac](Mac/) · [Native](Native/) | SwiftUI 界面、自动保存、筛选、Python 桥接与 SVG 渲染 |
| [App](App/) | Python 计费、汇率、SQLite、SQL 迁移与图标读取；历史文件名 `ios_backend.py` 也是 Mac 桥接入口 |
| [Shared](Shared/) · [Widget](Widget/) | 应用与小组件共用的排期模型、WidgetKit 界面 |
| [Tests](Tests/) · [MacUITests](MacUITests/) | 账本与备份测试、小组件集成测试、原生界面回归 |
| [Runtime](Runtime/) · [Vendor](Vendor/) | 内置 CPython 运行库及头文件、LunaSVG 和 PlutoVG 源码 |
| [scripts](scripts/) · [dist](dist/) | 构建与拖拽安装镜像打包脚本、已校验的发行文件 |

### 测试

在仓库根目录运行。Python 测试使用 Python 3.11 或更高版本；Xcode 界面测试需要桌面会话及系统的界面自动化权限。下面的命令为测试应用使用独立的 Bundle ID。

```sh
python3 -B -m unittest discover -s Tests -p 'test_*.py'
xcodebuild test -project CheckSub.xcodeproj -scheme "CheckSub Mac" \
  -destination 'platform=macOS,arch=arm64' -parallel-testing-enabled NO \
  CHECKSUB_BUNDLE_BASE=app.checksub.ledger.publictest
```

另可独立运行排期规则用例。

```sh
xcrun swiftc -parse-as-library Shared/Upcoming.swift Tests/WidgetRules.swift \
  -o "$TMPDIR/checksub-widget-rules"
"$TMPDIR/checksub-widget-rules"
```

### 生成发行包

```sh
python3 scripts/release.py
```

脚本在临时目录生成 Release 构建，校验应用与小组件签名、图标库和安装副本，在 Finder 中写入并读回拖拽布局，最后将 DMG、ZIP 和 SHA-256 清单写入 `dist/`。打包需要本机能运行 Finder 并允许自动化。版本号与构建号取自应用及小组件的 Info.plist。

## 许可

CheckSub 自有源码和文档按 [MIT License](LICENSE) 发布。运行库、SVG 引擎和品牌图标保留各自的条款。图标库中有 8 条明确标注非商业或禁止演绎条件，明细见 [第三方声明](THIRD_PARTY_NOTICES.md)。
