# CheckSub 订阅账本（Mac 版）

**简体中文** · [English](README.md)

CheckSub 是一款把订阅账本保存在 Mac 本机的应用。打开「纵览」，就能看到本月有哪些订阅要扣费、从哪张卡或哪个钱包付款，以及按所选币种折算的总金额。简体中文和英文共用同一个应用、同一本账。

**版本 1.3.1 · 构建 16 · 适用于 Apple 芯片 Mac · 需要 macOS 26 或更高版本**

[下载 DMG 安装包](https://github.com/AkariYueChan/CheckSub/releases/download/v1.3.1/CheckSub-1.3.1-macOS-arm64.dmg) · [下载 ZIP 压缩包](https://github.com/AkariYueChan/CheckSub/releases/download/v1.3.1/CheckSub-1.3.1-macOS-arm64.zip) · [体验网页版演示](https://akariyuechan.github.io/CheckSub/) · [查看更新日志](CHANGELOG.md)

**1.3.1 更新**　桌面小组件会提前准备今天及随后七天的排期，跨月也能按日更新。原位覆盖安装时，macOS 可以在原来的位置刷新小组件。

## 界面语言

首次启动时，CheckSub 会按照 macOS 首选语言的顺序选择中文或英文。打开 **CheckSub → 设置…**（⌘,），可以选择「跟随系统」「简体中文」或「English」。选择会保存在这台 Mac 上。切换语言时，你填写的订阅名称、分类、备注和付款信息都保留原文。

## 安装与升级

打开 DMG，把 **CheckSub** 拖到 **Applications（应用程序）**，推出磁盘映像，再从「应用程序」启动。ZIP 内含同一款应用。本版使用本地临时签名（ad-hoc），未经过 Apple 公证。

要校验下载文件，将 DMG、ZIP 和校验文件放在同一目录，在该目录运行下方命令。[下载 SHA256SUMS](https://github.com/AkariYueChan/CheckSub/releases/download/v1.3.1/SHA256SUMS)

```sh
shasum -a 256 -c SHA256SUMS
```

从 1.1.0、1.2.0 或 1.3.0 升级后，新版会继续使用原来的账本，应用标识和账本格式保持兼容。如果你使用的是 1.0.x，并希望保留回退到旧版的选择，请在升级前用旧版导出一份 SQL 备份。

## 查看和管理每月订阅

以下是早期 Mac 版本的简体中文实机截图。「纵览」里的 4 笔示例扣款合计 208 元。在「全部」按「创作工具」筛选后，可以看到 3 项订阅。

![纵览页面展示本月计划扣款、分类占比、月历和扣款明细](docs/images/zh-CN/demo-overview.png)

![深色模式的全部订阅页面，包含筛选条件、付款方式和编辑、删除按钮](docs/images/zh-CN/demo-subscriptions.png)

<details>
<summary>查看新增订阅和付款方式的表单截图</summary>

![新增每月 68 元人民币的 Netflix 订阅](docs/images/zh-CN/subscription.png)

![每 45 天配送一次咖啡豆，并设置到期日](docs/images/zh-CN/demo-custom-cycle.png)

![示例付款方式使用尾号 2468 的 JCB 卡](docs/images/zh-CN/payment.png)

</details>

按 **⌘N** 新增订阅。常规续费可以选月付、季付、年付，或自定义为每 45 天等周期，再填写首次扣款日，按需设置到期日。一次性付清的订阅需填写付款日和到期日。两种订阅都可以添加提醒日期、分类、图标和付款方式。必填项有效后，表单会自动保存。

- **本月计划扣款**按扣款日期汇总。季费和年费在实际安排扣款的月份计入。一次性付清的订阅可以选择在付款月全额计入，也可以仅展示到到期日。
- **付款方式**支持银行卡、Apple Pay、支付宝、微信支付、PayPal 和礼品卡。Apple Pay 可以单独使用，也可以填写实际扣款卡及尾号后四位。
- **显示币种**将不同币种的支出折算到同一个总额，在最终金额处四舍五入。支持人民币（CNY）、美元（USD）、港币（HKD）、澳门币（MOP）、新台币（TWD）等。联网可更新汇率，离线时可使用缓存汇率。
- 在「**全部**」中，可以按分类、扣款月份或年份、到期截止日期和付款方式筛选订阅。挑选图标时，既可以搜索英文名称或中文别名，也可以添加自己的图标。

## 将一个月的订阅添加到系统日历

在「纵览」选好月份，点击月历旁的「**添加到日历**」。首次使用时，允许 CheckSub 完全访问日历，以便识别已经添加过的日程。新日程写入可写的默认日历。之后可以在 **系统设置 → 隐私与安全性 → 日历** 中调整权限。

同一订阅在同一天的扣款、到期和提醒会合并为一条全天日程。日程包含订阅名称、事项类型和返回该月份账本的链接。金额、卡号尾数和备注保存在账本中。再次添加同一个月时，CheckSub 会跳过已有的匹配日程。如果你在账本中改了日期，或在系统日历中把日程移到了其他月份，可以在系统日历中编辑或删除原来的日程。

## 备份与小组件

### SQL 备份

在「全部」页面顶部点击「**导出**」，可以保存 SQL 备份，也可以通过隔空投送（AirDrop）发送到另一台 Mac。恢复时点击「**导入…**」，选择备份并确认替换。CheckSub 会先校验备份，再替换本机账本。备份以明文保存，其中包含订阅备注、付款方式等个人账本信息。

CheckSub 支持导入 v1 和 v2 格式，导出使用 v2，并保留跨设备识别日历事项的标识。若在旧版应用中改过订阅名称或首次扣款日，再导入其 v1 备份，该订阅可能会生成新的日历标识。

### 桌面小组件

升级时请在「应用程序」中原位替换 CheckSub，推出 DMG，再打开已安装的应用。先把旧版移到废纸篓会中断系统对桌面小组件的识别。1.3.1 起，应用会在升级后重新登记并请求刷新。若桌面仍显示旧日期，请使用「账本 → 桌面小组件… → 重新同步」。如果 macOS 已经移除了桌面实例，可以从小组件图库重新添加。

本地临时签名会随构建变化，旧版本的下载授权可能无法用于新版，即使系统设置中开关仍显示开启。遇到这种情况，可以退出 CheckSub，在终端运行 `tccutil reset SystemPolicyDownloadsFolder app.checksub.ledger`，然后从「应用程序」打开新版，在系统提示中允许访问「下载」。此命令只重置 CheckSub 的这一项权限。

中号和大号小组件会列出从今天到本月底**即将扣费**或**即将到期**的订阅。小组件扩展随应用安装，位于 `CheckSub.app/Contents/PlugIns/`。使用本发行版时，打开 **账本 → 桌面小组件…**，点击「**开启本地小组件**」，再从 macOS 小组件图库添加 CheckSub。

开启共享后，应用会将订阅名称和排期规则写入 `~/Downloads/CheckSub Widget/upcoming-v1.json`。关闭共享会清除这份快照。手动选择的语言单独保存在同目录的 `interface-language.txt` 中，内容为 `en` 或 `zh-Hans`。选择「跟随系统」会移除该文件。

macOS 决定桌面小组件的刷新时间，小组件会在刷新时采用所选语言。如果扩展无法读取语言文件，就会跟随系统。小组件图库、系统菜单、文件选择器和权限提示使用 macOS 的语言。

**小组件没有显示订阅时**，回到 **账本 → 桌面小组件…** 检查共享是否开启，然后点击「**重新同步**」。这也会重建被误删的快照。如果 **系统设置 → 隐私与安全性 → 文件与文件夹** 中列出了 CheckSub 的「下载」文件夹权限，请启用后重试。macOS 会分别控制主应用写入和扩展读取的权限。扩展读取受限时，仍可在应用内的月历查看排期。

自行使用开发团队签名构建时，为应用和小组件两个目标配置同一个已注册的 App Group。将 `CHECKSUB_MAC_APP_GROUP` 设为该标识，清空 `CHECKSUB_MAC_ENTITLEMENTS_SUFFIX` 以使用团队权限配置，然后选择匹配的签名身份与描述文件。两个目标即可使用系统管理的共享容器。[Apple 的 App Groups 配置文档](https://developer.apple.com/documentation/xcode/configuring-app-groups)

## 构建与测试

在 Xcode 26 中打开 `CheckSub.xcodeproj`，选择 **CheckSub Mac → My Mac** 并运行。应用使用 SwiftUI，随包提供 CPython、SQLite 支持、图标库和 SVG 渲染器。

```sh
python3 -B -m unittest discover -s Tests -p 'test_*.py'
xcodebuild test -project CheckSub.xcodeproj -scheme 'CheckSub Mac' \
  -destination 'platform=macOS,arch=arm64' -parallel-testing-enabled NO \
  CHECKSUB_BUNDLE_BASE=app.checksub.ledger.publictest
```

Python 测试需要 Python 3.11 或更高版本。原生界面测试使用独立的临时账本，需要在有界面自动化权限的 Mac 桌面会话中运行。也可以单独检查小组件排期和日历导出规则。

```sh
xcrun swiftc -parse-as-library Shared/Upcoming.swift Tests/WidgetRules.swift \
  -o "$TMPDIR/checksub-widget-rules"
"$TMPDIR/checksub-widget-rules"
xcrun swiftc -parse-as-library Shared/Upcoming.swift Mac/MacCalendarExport.swift Tests/CalendarExportRules.swift \
  -o "$TMPDIR/checksub-calendar-rules"
"$TMPDIR/checksub-calendar-rules"
```

运行 `python3 scripts/release.py` 可构建 Release 应用、校验签名和内置图标库，并在 `dist/` 中生成 DMG、ZIP 和校验文件。打包脚本通过 Finder 设置并验证拖入「应用程序」的安装布局。

## 源码与许可

原生应用、计费和存储、小组件分别位于对应的源码目录。[Mac 界面](Mac/) · [原生表单与数据桥接](Native/) · [计费与存储](App/) · [共享排期逻辑](Shared/) · [小组件](Widget/)

CheckSub 源码和文档采用 MIT 许可证。随包依赖与品牌素材各自遵循原有条款，其中八个图标条目标有非商业使用或禁止演绎的限制。[MIT 许可证](LICENSE) · [第三方声明](THIRD_PARTY_NOTICES.md)
