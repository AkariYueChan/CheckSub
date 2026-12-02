# Changelog

## 1.3.1 · 2026-12-03 · Build 16

### 简体中文

- 修复桌面小组件在月末停留在旧日期的问题。组件会准备今天和随后七天的排期，每天向 macOS 请求新时间线。
- 在「应用程序」中原位替换 CheckSub 时，旧的小组件进程会退出，由 macOS 在已有位置加载新版。若仍显示旧日期，可在「账本 → 桌面小组件…」点击「重新同步」。
- 本地小组件改由前台应用请求「下载」文件夹权限。临时签名随构建变化，升级后 macOS 可能再次询问是否允许访问。

### English

- Fixed desktop widgets getting stuck at a month boundary. They prepare entries for today and the next seven days and request a fresh timeline daily.
- When CheckSub is replaced in place in Applications, the old widget process exits so macOS can load the new version in the existing desktop position. If the date is still stale, choose **Ledger → Desktop Widget… → Sync Again**.
- The foreground app now requests Downloads access for local widget sharing. Because this build is ad-hoc signed, macOS may ask for permission again after an upgrade.

## 1.3.0 · 2026-11-29 · Build 14

- One Mac app now supports English and Simplified Chinese. It follows macOS by default and remembers a manual choice in Settings.
- The subscription editor, payment controls, calendar and widgets use the selected language. User-entered text and SQL backup formats are preserved.

## 1.2.0 · 2026-11-29 · Build 13

- English interface for the Mac app, calendar events, payment methods, and desktop widgets. Existing ledger data and SQL backups retain their original text and identifiers.
- The month toolbar wraps on narrow windows. Subscription cards wrap payment details, filter labels are clickable, and payment-method tiles leave room for longer names.
- English documentation, interactive browser demo, and five screenshots from the Mac app.

## 1.1.0 · 2026-11-29 · Build 12

- 「纵览 → 月历」可将所选月份的扣款、到期和提醒合并为系统日历全天事件，识别并跳过已有日程。
- 付款方式新增 Apple Pay，可选填付款卡与末四位。旧账本升级保留已绑定的付款方式。
- SQL 备份升级为 v2，保留跨设备使用的日历标识，Mac 和在线演示均可导入原有 v1 备份。
- 桌面小组件增加重新同步操作。排期文件无法读取时会请求系统在约半小时后重试；临时签名版的系统限制与恢复步骤见 README。

## 1.0.1 · 2026-11-28 · Build 11

- 纵览中的「刷新汇率」会显示本次核对时间。报价发布日期与上次相同时，按钮下方会提示「已核对，报价日期未变」。
- 刷新时会向报价服务重新请求数据。如果部分来源暂时不可用，已获取的报价会用于换算，失败的来源继续使用本机缓存，并可以在原处重试。

## 1.0.0 · 2026-11-28 · Build 10

- 主窗口标题栏在 CheckSub 名称右上角显示当前版本号。
- 改善深色模式下新增订阅、编辑订阅和付款方式弹窗的对比度。Logo 选择行、付款方式、分类和卡组织增加悬停、按压与选中反馈。
- 付款表单逐项更新错误提示与数量。补全银行卡的卡组织后，对应提示会消失；仍未填对的尾号继续显示错误。取消编辑会保留上一次保存的值。
- 「移除提醒日」改用文字按钮并扩大点击区。选择已有分类后才能删除。点击缺填提示可以直接定位到对应字段。
- 常规续费与一次性付清改用横向单选项。付款方式支持点选后按回车保存，订阅编辑保留自动保存。
- 提供内含「应用程序」快捷方式的拖拽安装 DMG，以及同版本应用 ZIP、SHA-256 校验清单。
- GitHub 发行目录提供完整 macOS 工程与打包脚本，移除本机开发路径，并随包收录项目及第三方许可。

## 1.4.4

- 修正深浅主题切换时的工具栏配色，提高导航、新增与主题切换按钮的可见性。
- 到期日可直接从订阅表单选择、取消或移除。新增到期日持久化、未完成草稿和嵌套付款方式的界面回归。

## 1.4.3

- 修复打开示例账本后窗口突然变大、难以缩小的问题；增加紧凑窗口布局与调整大小的回归检查。

## 1.4.2

- 改善示例账本切换月份时的响应，增加往返切月后明细与总额恢复的回归检查。

## 1.4.1

- 改善支出占比图、金额说明与图例的布局。桌面小组件为每条订阅事件增加独立底色，补充两种尺寸与深浅外观的测试。

## 1.4

- 纵览汇总卡用环形图展示支出构成，图下逐项列出分类和占比。
- 更新「全部」页的卡片操作、筛选与删除按钮，统一图标、边框和交互反馈。

## 1.3

- 调整品牌选择器、订阅表单和付款方式面板的排布，补充通过英文、中文搜索和选取 SVG 的回归测试。

## 1.2

- 调整 Mac 窗口中的字号、筛选栏、表单及桌面小组件布局，改善横屏窗口的可读性。

## 1.1

- 提供原生 Mac 订阅账本、自动保存、按月纵览和组合筛选，支持付款方式、多币种换算、SQL 备份迁移及桌面小组件。
