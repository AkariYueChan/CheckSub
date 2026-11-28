# CheckSub 维护指南

本仓库维护 Apple Silicon 上的原生 macOS 应用及桌面小组件。主方案是 `CheckSub Mac`，部署目标为 macOS 26。日常构建、测试和发行命令见 [README](README.md)。

## 定位改动

- Mac 窗口、导航、筛选、金额展示与操作按钮位于 `Mac/`。订阅编辑、付款方式、图标选择与数据桥接位于 `Native/`。
- 计费和数据库逻辑集中在 `App/`。修改字段时，一起检查旧账本迁移、SQL 导入导出、原生表单和自动保存。`ios_backend.py` 是嵌入式 Python 的入口，文件名由原生桥接引用。
- `Shared/Upcoming.swift` 定义应用与小组件共用的排期契约。涉及到期、扣款或提醒规则的修改，应核对月末、闰年、自定义天数、一次性付清和时区边界。
- `App/resources/logos.sqlite3` 是随附的图标目录。内置标识用于关联订阅与备份；新增图标时保留来源、品牌标识和深浅色显示信息。

## 验证与发布

- 使用临时账本和合成付款数据。原生 UI 测试在 Debug 下通过 `-CheckSubUITest <UUID>` 启用独立账本；命令行运行时使用 README 中的测试 Bundle ID。
- 计费或导入导出变更运行 Python 测试；界面和小组件变更运行相应的 Xcode 测试。调整自绘按钮时，在深浅两种主题检查静止、悬停、按下、选中、禁用和键盘操作。
- 发行时同步 `Mac/Info.plist` 与 `Mac/Widget/Info.plist` 的版本及构建号，更新修改日志和 README 下载链接，然后运行 `python3 scripts/release.py`。
- 公开目录只使用内置图标库与合成示例。个人账本、SQL 备份、自定义图标、签名私钥、开发团队凭据、Xcode 用户状态和测试报告留在本地。
- 项目代码使用根目录 MIT 许可；保留随附依赖与品牌图标的原始许可和公开署名。相关索引见 [第三方声明](THIRD_PARTY_NOTICES.md)。
