# FireflyTornado JavaFX UI Preset

[English](README.md) | 简体中文

当前版本：**1.2.4**。

这是一个供 Minecraft 自动更新 agent 加载的 V2 `java-helper` GUI preset。
JavaFX 窗口运行在独立 helper JVM 中，不会让 Minecraft JVM 加载 `javafx.*`。

本项目基于 Zack88604 的
[minecraft-server-updater-for656](https://github.com/Zack88604/minecraft-server-updater-for656)
项目打造，由更新器的 V2 helper API 加载和运行。

## 与 HMCL-BF656 的集成

- 独立分发的 `fireflytornado-javafx-preset-<版本>-shared-runtime.jar` 包含界面并声明所需的 JavaFX。helper 可复用启动器提供的 JavaFX 21 系列运行库，最低版本为 21.0.4。 [HMCL-BF656](https://github.com/FireflyTornado/HMCL-BF656)
- preset 仍由更新器核心选择和加载。服务端可在现有清单中通过 `variants` 发布完整平台包，并通过 `shared_runtime` 同时提供轻量包。启动器的 JavaFX 不兼容或轻量 helper 启动失败时，核心可以用同一发布的完整包及其自带运行库启动界面。

## 功能

- 独立 JavaFX helper JVM，避免污染 Minecraft 进程。
- 保留进度、速度、日志、状态插图、动画、错误帮助和关闭确认界面。
- 退出确认、失败恢复选择、维护详情和错误帮助弹窗统一相对主窗口居中；靠近屏幕边缘时调整位置，在所在显示器可用区域内保留 24px 边距。弹窗可超出主窗口范围，各自保留适合内容的尺寸。
- 上述弹窗右上角的“×”只关闭当前弹窗，不选择退出、重试或可信版本启动。关闭退出确认时解除确认期间的暂停，让原更新流程继续。
- 配合新版核心在上方显示网络等待、重试和验证状态；收到新字节后恢复普通文件计数文案，续传和重下方式保留在日志中。速度栏只显示速度，连续 2 秒没有新字节时显示 `0 KB/s`，即使没有收到新的状态回调也会归零。失败时保留当前文件进度并显示零速度。
- 失败选择框提供“回退到可信版本”“重试更新”和“退出”。重试需要支持 `requestRetryUpdate()` 的新版核心，会重新获取清单并保留已完成的更新及原始回滚备份。
- 自 1.2.3 起，配合新版 `minecraft-server-updater-for656` 核心支持维护模式：全部更新源维护时在主界面显示简短操作提示，不自动弹窗；状态区右上角显示“查看详情”，点击后显示服务端完整维护消息、“可信版本启动”和“退出”。前者由核心回滚并校验可信缓存后启动；退出或直接关闭主窗口保留已完成的修改，不启动 Minecraft。普通失败时该位置仍显示“获取帮助”。已开始的整轮更新及自动重试继续执行，手动重试重新检查维护。
- 维护主界面采用固定两行提示；维护弹窗按当前屏幕可用高度限制尺寸，长维护消息可滚动查看全部内容，插画和操作按钮保留在滚动区域之外。
- 可信版本按钮在默认且聚焦状态下也保留交互反馈：悬停时蓝色变亮，按下时蓝色变深。维护弹窗和普通失败弹窗均生效。
- 完整平台包内嵌 OpenJFX 模块，并带有对应的 SHA-256 校验值。
- helper 无法启动或异常退出时，由更新器的 V2 adapter 接管 Swing 回退。

## 构建

要求 JDK 17 或更高版本。Windows：

```bat
build.bat
```

构建所需的 updater API 契约保存在本项目的 `provided-api/`，仅用于编译，不会打入
preset JAR。

OpenJFX 依赖缓存在 `lib/javafx/`，缺失时从 Maven Central 限时下载。四个平台的 12 个模块都按固定 SHA-256 校验，哈希以通过上游 OpenPGP 签名核验的产物为准。缺少固定值或校验不符时，构建会中止。
依赖缓存 `lib/`、临时构建目录 `build/` 和发布产物 `dist/` 均由 Git 忽略。

直接运行 `build.bat` 或 `./build.ps1`，从 `metadata/META-INF/mc-update-gui.properties` 读取版本号，一次生成下列五个包。

```text
fireflytornado-javafx-preset-1.2.4-win.jar
fireflytornado-javafx-preset-1.2.4-linux.jar
fireflytornado-javafx-preset-1.2.4-mac.jar
fireflytornado-javafx-preset-1.2.4-mac-aarch64.jar
fireflytornado-javafx-preset-1.2.4-shared-runtime.jar
```

发布时读取 `dist/current.json`。`directory` 是当前产物目录，相对于 `dist/`，`artifacts` 列出五个文件及其 SHA-256。整组通过校验后才切换清单，切换前的构建失败会保留上一组。成功切换后清理旧构建产物。

## 安装

手动安装时，根据启动 Minecraft 所用 JVM 的系统和架构选择对应的完整平台包，复制到游戏目录：

```text
<game-dir>/.mc-update/gui-presets/
```

删除 `<game-dir>/.mc-update/gui-selection.properties` 可让更新器在下次启动时重新显示
GUI 选择器。首次选择外部 preset 时，更新器会显示外部代码风险确认。

## 平台与运行时

| 操作系统 | JVM 架构 | OpenJFX classifier / 文件名后缀 |
|----------|----------|-------------------------------|
| Windows | x64（`amd64` / `x86_64`） | `win` |
| Linux | x64（`amd64` / `x86_64`） | `linux` |
| macOS | x64（`amd64` / `x86_64`） | `mac` |
| macOS | ARM64（`aarch64` / `arm64`） | `mac-aarch64` |

- JavaFX 版本为 21.0.4，helper 最低需要 Java 17。
- 完整包内嵌对应平台的 `javafx-base`、`javafx-graphics` 和 `javafx-controls`。通用轻量包使用 BF656 提供的 JavaFX 21 系列模块，最低版本为 21.0.4。
- updater API 是 provided 依赖，不会重复打入 preset。
- 完整包支持上表所列平台；Linux ARM64、原生 Windows ARM64 和 32 位运行时暂未提供。
- 所有产物可在同一台机器上构建。仍需在目标系统和 JVM 架构上验证 helper 启动，并满足 JavaFX 的系统依赖要求。
- 完整平台包的元数据声明 `target-os` 和 `target-arch`，供更新器核心和服务端验证。

## 服务端分发

支持 `/api/v3/gui-preset` 的更新器可以按客户端 JVM 平台选择服务端发布的归档。
在 `generation.gui_preset.variants` 中配置准备发布的平台，允许只发布 Windows。
客户端在 `mc-update.properties` 中设置 `server-gui=recommended` 或
`server-gui=required` 以启用服务端 preset。更新器尝试加载服务端 preset 时，若找不到兼容包，可回退到 Swing。
保留可选的 `file` 字段可向旧客户端提供单包入口。

## 许可证与署名

本项目代码以及从上游项目派生的内容按照 MIT License 发布，详见 [LICENSE](LICENSE)
和 [NOTICE](NOTICE)。上游版权声明会随源代码和构建产物保留。

完整平台包内嵌 OpenJFX 二进制。OpenJFX 使用 GPLv2 with Classpath Exception；
相关许可文本会打包到 `META-INF/licenses/openjfx/`。依赖、源码获取地址和商标声明见
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
