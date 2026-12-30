<div align="center">

<img src="App/Assets.xcassets/BrandMark.imageset/BrandMark.png" alt="随译" width="76">

# 随译 · SuiYi

**在原来的输入框里打中文，挑一句合适的英文，按空格填入。**

A native Pinyin keyboard for Mac and iPhone. Write in Chinese, compare English rewrites, and insert only the one you pick.

[离线体验](#离线体验) · [Mac 快速开始](#mac-快速开始) · [iPhone 快速开始](#iphone-快速开始) · [翻译服务](#翻译服务) · [隐私说明](PRIVACY.md)

</div>

![外贸场景的操作示意。中文里的最早发货时间和不保证到货的限制都保留在英文里。](docs/keyboard.svg)

随译把 Rime 全拼和翻译放进同一块键盘。给客户报交期、处理售后、给海外朋友回消息时，你可以留在当前应用，用中文打草稿，比较几种英文说法，再决定哪一句适合发出去。

> **[Mac 社区版 1.3.2 下载](https://github.com/a632057588/SuiYi/releases/tag/mac-v1.3.2)** · macOS 15+ · Apple 芯片与 Intel · 未经 Apple 公证<br>
> iOS 1.5.2 提供源码，需要自行签名。上图为操作示意，译文为示例。

## 从拼音到英文

| 操作 | Mac | iPhone |
| --- | --- | --- |
| 进入翻译 | 按 ⇧ 空格 | 点「翻译」 |
| 写好中文 | 全拼输入，空格选词 | 全拼输入，点候选或空格选词 |
| 查看译文 | 选完中文后再按空格 | 点「翻译」确认本句 |
| 调整语气 | 点「换个说法」，用左右箭头比较 | 点「换个说法」，滑动译文或点箭头 |
| 填入当前版本 | 按空格或点「填入」 | 点「填入」或在拼音布局按空格 |

默认按需翻译。普通中文输入在设备上完成。联网改写每次生成一个新版本，翻回旧版本不重复请求。填入后，由你决定何时发送。

**同样是回消息，场景不同，表达也不同。** 在「翻译偏好」里可选择自然、外贸、客服、社媒或忠实。以下为中译英示例。

| 场景 | 你想说 | 可以这样写 |
| --- | --- | --- |
| 外贸 | 300 件起订，报价不含运费。 | The minimum order is 300 units. Shipping is extra. |
| 客服 | 收到退货申请了，核实完再回复你。 | We’ve received your return request. We’ll get back to you once we’ve checked the details. |
| 社交 | 本来只想改个标题，结果把整篇都重写了！ | I went in to tweak the headline and somehow rewrote the whole thing! |

联网英译会在本机检查部分金额、订单号、链接和账号。发现不一致时保留原文。**时区、交期、单位和承诺仍需人工核对。**

## 离线体验

只想看看操作手感，可以下载 [先体验.html](先体验.html) 后用浏览器打开。选一个场景，点「换个说法」，把喜欢的版本填入模拟草稿。无需登录、安装键盘或填写密钥。页面用预置例句演示，不会调用模型。

## Mac 快速开始

**已装 1.3.1？** 打开「随译社区版 → 管理输入法 → 检查更新」，确认下载并更新即可。新版翻译窗在输入拼音时显示候选，选好字后在同一位置显示翻译提示。短句占一行，长译文点右侧箭头展开。

[**下载 Mac 安装包 · 96.5 MiB**](https://github.com/a632057588/SuiYi/releases/download/mac-v1.3.2/SuiYi-Community-Mac-1.3.2-universal.dmg) · [查看版本与校验文件](https://github.com/a632057588/SuiYi/releases/tag/mac-v1.3.2)

适用于 macOS 15 及以上，支持 Apple 芯片和 Intel。双击打开 DMG，把「随译社区版」拖到「应用程序」。推出磁盘映像，从「应用程序」打开随译。无需安装 Xcode。

1. **首次打开**　这是未经 Apple 公证的社区版。若系统提示无法验证开发者，请先核对来源和文件。确认信任后，可在「系统设置 → 隐私与安全性」为这款应用选择「仍要打开」。若系统提示损坏或有恶意软件，请停止。请勿关闭系统安全保护。
2. **启用键盘**　点「安装并启用」，在 macOS 单独询问是否允许添加输入法时核对完整名称「随译社区版」。键盘能访问你通过它输入的内容。已有输入法可以保留。
3. **试打**　在空白文本框输入 `nihao`，按一次空格选出「你好」。轻按 Shift 切换中英文，按 ⇧ 空格进出翻译。默认用 Apple 本机翻译，首次使用可能需要下载语言包。联网模型需自己配置。
4. **找不到输入源**　到「系统设置 → 键盘 → 输入法 → 编辑」点加号，在简体中文中查找。没有列出「随译社区版」时，保留已安装的程序，保存工作并在下次登录 Mac 后点「继续启用」。

### 管理安装、更新与卸载

- 只有完整名称匹配时才继续添加。部分 Mac 第一次需要重新登录，[Apple 开发者技术支持也记录了这个问题](https://developer.apple.com/forums/thread/775526)。随译不会替你注销或清理系统缓存。
- 管理应用会检查正式版更新，可关闭自动检查。确认下载后验证安装包，更新时保留输入习惯。后续版本仍可能要求再次确认。
- 点「管理输入法 → 卸载」。若系统仍保留键盘，按提示到键盘设置中只选「随译社区版」，点减号移除，再回到程序确认卸载。默认保留词库和设置。

<details>
<summary>开发者从源码构建</summary>

安装完整 Xcode，进入包含 `BuildMac.command` 的项目目录执行

```sh
zsh BuildMac.command
```

首次构建从 Rime 官方 GitHub 下载固定版本并校验，后续可离线复用。脚本生成 `dist/SuiYi-Community-Mac.dmg`，不注册系统输入法。[使用说明](CommunityGuide.html)
</details>

## iPhone 快速开始

需要 iOS 18 或更新版本、Mac、Xcode、[uv](https://docs.astral.sh/uv/) 和已安装的 Python 3.10 或更新版本。先阅读[依赖说明](THIRD_PARTY.md)，再在项目根目录执行以下命令。

```sh
uv run --offline --no-project --no-python-downloads python -I -B prepare_ios.py --fetch
uv run --offline --no-project --no-python-downloads python -I -B prepare_ios.py --check
open SuiYi.xcodeproj
```

1. 选择 **SuiYi** 方案，可先在模拟器试打。脚本通过 curl 下载并校验固定的 15 份 iOS 依赖。uv 自身使用离线模式。
2. 真机安装需要自己的开发团队、唯一的 `SUIYI_ID` 和主应用与扩展共用的钥匙串组。在 Xcode 选择设备后运行。
3. 到「设置 → 通用 → 键盘 → 键盘 → 添加新键盘」添加「随译社区版」，长按地球键切换。只用中文输入时可以保持「允许完全访问」关闭。联网翻译需要用户主动开启此权限。

## 翻译服务

| 服务 | 可用位置 | 准备方式 |
| --- | --- | --- |
| Apple 本机翻译 | Mac、iPhone | 默认选择。提前下载语言包，无需服务密钥 |
| Google Gemini、DeepSeek | Mac、iPhone | 在随译设置中填写自己的 API 密钥。支持的模型以本机菜单为准 |
| Antigravity / Helium | Mac 系统输入法 | 另行安装、登录官方工具，按[接入说明](LOCAL_EDITORS.md)配置。订阅通道按需确认，失败不会自动转用付费 API |
| Codex、Claude Code | 开发者扩展点 | 仅预留接口，尚未接入登录和真实翻译 |

程序不附带开发者的密钥、登录凭据或可共享的套餐用量。调用本机安装的订阅工具仍可能联网并留下会话。选择外部服务会向服务商发送本句和翻译要求，改写会附带本句已有的版本。自动翻译可选，停顿、改字和重试都可能产生费用。[查看数据流与清除方法](PRIVACY.md)

## 把常用词带过来

- 在「资料与偏好」选择自己导出的中文词表，支持 TXT、TSV、简易 CSV、搜狗 SGPU 和 Apple 文字替换 plist。先预览再确认。[查看词表示例](examples/words.tsv)
- Mac 可主动预览系统中文文字替换。每次新导入会替换上次导入。社区版不扫描其他应用账号，也不跨设备同步。
- iPhone 支持按键偏移学习、滑动改字和手动校准。可在「触控和纠错」关闭自适应。英文表达偏好按工作与日常场景在本机分别统计。
- 邮箱、电话等快捷资料由你手动填写。输入快捷码后先显示标签，选中再填入。输入 `bq` 可选常用表情。

## 参与开发

欢迎贡献虚构的误触样例、翻译对照和编辑器适配。复现问题时请说明平台、版本、原始拼音、期望与实际结果，**请勿提交真实聊天、客户资料、词库备份、订单或密钥**。

[构建与测试](TESTING.md) · [本机订阅接口](LOCAL_EDITORS.md) · [贡献指南](CONTRIBUTING.md) · [安全反馈](SECURITY.md) · [更新记录](CHANGELOG.md)

`Shared` 包含输入状态、纠错、个性化与翻译。Mac 端使用 `Mac` 和 `IME`，iOS 端使用 `App` 和 `Keyboard`。`RimeKit` 连接 Swift 与 Rime。普通编译不需要 XcodeGen，修改项目结构时请同步更新 `project.yml` 和工程文件。

## 许可

随译自写代码采用 [MIT](LICENSE)。万象词典与语法数据适用 CC BY 4.0，Rime 引擎与其他依赖保留各自许可。再分发前请阅读[第三方来源、署名和加工说明](THIRD_PARTY.md)。
