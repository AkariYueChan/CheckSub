# 第三方组件与素材

CheckSub 自有代码和本项目编写的文档采用 [MIT License](LICENSE)。随项目分发的第三方代码、字体解析代码、图标和标识按各自的授权与署名条件使用。

| 内容 | 随附文件与来源 |
| --- | --- |
| CPython 3.13.15、标准库及内置扩展 | [Python 许可](Runtime/macOS/LICENSE.txt)、[构建版本](Runtime/macOS/VERSIONS.txt)、[上游归档附带的依赖许可文本](Runtime/macOS/licenses/) |
| macOS arm64 Python 构建 | [python-build-standalone 20260814](https://github.com/astral-sh/python-build-standalone/releases/tag/20260814)。本项目包含运行所需的头文件、动态库和标准库。对应上游完整构建名为 `cpython-3.13.15+20260814-aarch64-apple-darwin-pgo+lto-full.tar.zst`，其 `PYTHON.json` 记录扩展和依赖的归属。 |
| LunaSVG 和 PlutoVG | [LunaSVG MIT 许可](Vendor/LunaSVG/LICENSE)、[PlutoVG MIT 许可](Vendor/LunaSVG/plutovg/LICENSE)。内嵌 FreeType 派生代码的附加条件见 [FTL.TXT](Vendor/LunaSVG/plutovg/source/FTL.TXT)。其他嵌入文件保留其源码中的许可声明。 |
| 品牌图标与产品标识 | [来源与版本](App/resources/SOURCES.txt)、[素材集合许可文本](App/resources/LICENSE.txt)。每个图标的下载来源、提供方及已有的专属许可记录在 SQLite 图标库的 `brands.provenance` 字段。 |

图标素材集合的许可证与品牌方持有的商标权分别适用。复用或单独发布某个品牌的图标时，请查阅该条目的来源和品牌使用规范。

### 图标库中的单项条款

本版保留 7,689 条内置图标记录。其中 1,219 条没有填写单项 `license` 字段，部分条目标有自定义、署名或相同方式共享等许可。以下 8 条明确标有非商业（NC）或禁止演绎（ND）条件。项目的 MIT 许可不授予这些素材额外的使用权。

| 图标 | 库内标识 | 条目记录的许可 |
| --- | --- | --- |
| GameBanana | `gamebanana` | CC-BY-NC-ND-4.0 |
| JPEG | `jpeg` | CC-BY-ND-4.0 |
| Launchpad | `launchpad` | CC-BY-ND-2.0 |
| PyCQA | `pycqa` | CC-BY-NC-ND-4.0 |
| Robot Framework | `robotframework` | CC-BY-NC-SA-4.0 |
| Slint | `slint` | CC-BY-ND-4.0 |
| Snapcraft | `snapcraft` | CC-BY-ND-2.0 |
| Vue.js | `vuedotjs` | CC-BY-NC-SA-4.0 |

可在仓库根目录查看任意条目记录的许可、出处及品牌使用指引。将查询中的 `gamebanana` 换成所需标识即可。

```sh
sqlite3 -readonly App/resources/logos.sqlite3 \
  "SELECT en, json_extract(provenance,'$.license'), json_extract(provenance,'$.source'), json_extract(provenance,'$.guidelines') FROM brands WHERE id='gamebanana';"
```

应用包的 `Contents/Resources/licenses/` 存放项目许可及运行库许可；图标的许可和来源位于 `Contents/Resources/App/resources/`。
