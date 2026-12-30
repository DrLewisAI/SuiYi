# <img src="App/Assets.xcassets/BrandMark.imageset/BrandMark.png" alt="" width="36"> 随译 · SuiYi

**打中文，选一句地道的英文填回聊天框。** 先预览，想换个说法就再选一版，什么时候发送由你决定。

| 点击下载 | 版本 | 安装 |
| --- | --- | --- |
| [**Mac · DMG**](https://github.com/a632057588/SuiYi/releases/download/mac-v1.3.2/SuiYi-Community-Mac-1.3.2-universal.dmg) | 正式版 | [教程](#mac-快速开始) |
| [**Windows · EXE**](https://github.com/a632057588/SuiYi/releases/download/ports-v0.1.0-beta.1/SuiYi-Windows-x64-0.1.0-dev.exe) | **测试版** | [教程](#windows-快速开始) |
| [**安卓 · APK**](https://github.com/a632057588/SuiYi/releases/download/ports-v0.1.0-beta.1/SuiYi-Android-0.1.0-dev.apk) | **测试版** | [教程](#安卓快速开始) |

**只打中文，无需注册。** Mac 可用苹果本机翻译。Windows 和安卓需要[配置 API 密钥](#翻译服务)才能翻译。[试译第一句](#从拼音到英文)

[Mac 1.3.2 版本说明](https://github.com/a632057588/SuiYi/releases/tag/mac-v1.3.2) · [Windows 和安卓 0.1.0 Beta 1 测试说明](https://github.com/a632057588/SuiYi/releases/tag/ports-v0.1.0-beta.1) · [iPhone 仅提供源码](#iphone-快速开始) · [免安装演示](#离线体验)

## 先装好键盘

下载上表里对应设备的安装包即可，无需下载 Source code。可以保留原来的输入法。键盘能接收你用它输入的内容，请只启用信任的键盘，避开密码和真实客户资料。

### Mac 快速开始

适用于 macOS 15 及以上，Apple 芯片和 Intel 电脑用同一个安装包。

1. 打开下载的 `.dmg`，把「随译社区版」拖到「应用程序」。推出磁盘映像，再从「应用程序」打开随译。
2. 在「管理输入法」点 **安装并启用**。系统询问时，核对名称是「随译社区版」后再确认。
3. 在屏幕右上角输入法菜单选「随译社区版」。打开备忘录，输入 `nihao`，按一次空格，看到「你好」就装好了。

**第一次打不开？** Mac 版未经 Apple 公证。如果只提示无法验证开发者，请先核对下载来源。确认信任后，可到「系统设置 → 隐私与安全性」为随译点「仍要打开」。如果提示文件损坏或有恶意软件，请停止安装。[查看 Apple 说明](https://support.apple.com/zh-cn/102445)

**想直接试翻译？** 打开随译，如果看到管理页，先点「完成」。点「输入与翻译 → 翻译服务」。首选服务选「苹果本机」，目标选「英语」，点「准备语言包」，按提示下载后就能[试译](#从拼音到英文)。需要 AI 改写时再[配置联网翻译](#翻译服务)。

<details>
<summary>Mac 找不到键盘、更新或卸载</summary>

- 找不到随译时，打开「系统设置 → 键盘 → 输入法 → 编辑」，点加号，在简体中文下找「随译社区版」。如果还没有，保留已装的程序，保存工作，下次登录 Mac 后回到管理页点「继续启用」。
- 更新时打开「随译社区版 → 管理输入法 → 检查更新」。确认下载后会验证安装包，保留输入习惯。自动检查可关闭。
- 卸载前先切回原来的输入法，在「管理输入法」点「卸载」。如果系统仍保留随译，按提示在键盘设置中选中「随译社区版」，点减号移除，再回到程序完成卸载。默认保留词库和设置。

</details>

### Windows 快速开始

**测试版提示**　仅适用于 Windows x64，建议在可还原的 Windows 11 电脑上试用。这个 EXE 未做可信代码签名，也还没有在实体电脑验证。云端试打用的是同一份代码生成的另一款安装包。如果系统或公司策略拦截，请停止安装，保留安全防护。

1. 双击下载的 `.exe`。确认来源可信后，按安装向导操作。安装需要管理员确认。
2. 打开开始菜单，搜索 **随译设置**。打开后点「为当前用户启用随译」，确认添加。
3. 打开记事本，按 **Win + 空格** 选「随译社区版」。输入 `nihao` 再按空格，看到「你好」就成功了。

列表里没有随译？先到「设置 → 时间和语言 → 语言和区域」确认已添加简体中文，再回到「随译设置」启用。卸载前先切回其他输入法。要一并删除密钥，请先在「随译设置」点「移除所选密钥」。

### 安卓快速开始

适用于 Android 8 及以上的 ARM64 或 x86_64 设备。测试版使用开发签名，只在 Android 15 模拟器上试打过。若系统或单位策略禁止安装，请停止，不要关闭防护。

1. 在安卓手机上下载并打开 `.apk`，按系统提示安装，再打开 **随译社区版**。
2. 点「打开键盘设置」，在系统列表中启用「随译社区版」。返回随译，点「选择随译社区版」，再从列表里选中它。
3. 点应用里的「试打一句」，输入 `nihao`，按空格选出「你好」。如果还是原来的键盘，回到上一步，检查是否已选中随译。

## 翻译服务

### 第一步　选一家服务，复制密钥

**只需选一家。** API 密钥是服务商给你的一串专用字符。随译用它请求翻译，费用算在你自己的账号上。安装包不含共享额度。翻译和「换个说法」都可能收费，请先查看服务商的计费说明。

- **DeepSeek**　登录 [DeepSeek 开放平台](https://platform.deepseek.com/api_keys)，在 API keys 页面创建密钥。名称可以填「随译」，创建后复制完整密钥。[官方入门说明](https://api-docs.deepseek.com/zh-cn/)
- **Google**　登录 [Google AI Studio](https://aistudio.google.com/apikey)，选择可用项目，创建并复制 API 密钥。如果页面没有项目，按[官方说明](https://ai.google.dev/gemini-api/docs/api-key?hl=zh-cn)创建或导入项目。

**密钥只粘贴到随译的密钥栏。** 无需填写登录密码。不要把密钥发给别人，也不要把它拍进截图。

### 第二步　在随译里保存并选用

密钥和服务要对应。DeepSeek 的密钥选 **DeepSeek Flash**。Google 的密钥在 Mac 选 **Gemini Helium**，在 Windows 或安卓选 **Google Helium**。实际可用模型取决于你的账号。

- **Mac**　打开「随译社区版 → 输入与翻译 → 翻译服务」。在「首选服务」选模型，粘贴密钥，点「保存到本机钥匙串」，再点右下角 **将…设为首选**。只改主窗口的「试用模型」不会改变系统输入法的首选。
- **Windows**　从开始菜单打开「随译设置」，在「翻译服务」选模型，把密钥粘贴到「个人 API 密钥」，点 **保存并使用**。
- **安卓**　打开「随译社区版」，往下滑到「3 联网翻译（可选）」。选模型，粘贴密钥，点 **保存并使用**，确认页面显示「当前使用」和你选的模型名。

**保存后输入框空了？** 这是正常的。请用下面的例句试译。若请求失败，先核对密钥和服务是否匹配，再检查网络、余额和模型权限。Windows 和安卓已用模拟结果验证翻译流程，尚未实测真实联网翻译。

## 从拼音到英文

先选中随译键盘，在空白文档里试一句 **「我快到了」**。按默认设置，随译会先显示英文预览，例如 **I’m almost there.** 确认后只把选中的英文写进文档。

| 操作 | Mac 和 Windows | 安卓 |
| --- | --- | --- |
| 进入翻译 | 按 **Shift + 空格** | 点键盘上的「翻译」 |
| 写中文 | 输入 `wokuaidaole`，按空格选词 | 输入拼音，点候选词 |
| 看英文 | 确认中文选完了，再按一次空格 | 点「翻译整句」 |
| 想换个说法 | Mac 点「换个说法」，Windows 按 Tab | 点「换个说法」 |
| 填回输入框 | 看到想要的译文后按空格 | 点「填入译文」 |

电脑上轻按 Shift 切换中英文，再按 Shift + 空格进出翻译。联网模式下每次改写会生成一版，可以用左右箭头找回旧版，回看不重复请求。苹果本机翻译不提供 AI 改写。

![外贸场景操作示意。原文的最早发货时间和无法保证到货的限制都保留在英文里。](docs/keyboard.svg)

### 三个常见场景

| 场景 | 你想说 | 英文示例 |
| --- | --- | --- |
| 外贸 | 300 件起订，报价不含运费。 | The minimum order is 300 units. Shipping is extra. |
| 客服 | 收到退货申请了，核实完再回复你。 | We’ve received your return request. We’ll get back to you once we’ve checked the details. |
| 社交 | 本来只想改个标题，结果把整篇都重写了！ | I went in to tweak the headline and somehow rewrote the whole thing! |

Mac 和 iPhone 的「翻译偏好」可选自然、外贸、客服、社媒或忠实。示例仅供参考。发出前请核对金额、订单号、时区、交期和承诺。

## 离线体验

只想看看怎么操作？下载 [先体验.html](先体验.html)，用浏览器打开。选一个场景，点「换个说法」，把喜欢的版本填入模拟草稿。页面使用预置例句，无需安装键盘、登录或提供密钥。

## 隐私与平台差异

- 中文拼音在本机处理。联网翻译会把当前句子和翻译要求交给所选服务商，改写还会附上本句的先前译文。苹果平台可选自动翻译，停顿、改字和重试可能产生额外费用。
- Mac 和 iPhone 使用 Rime 全拼，密钥保存在本机钥匙串。Mac 系统输入法还可按[接入说明](LOCAL_EDITORS.md)使用已登录的 Antigravity 订阅工具。订阅与 API 额度可能不同，订阅失败不会自动转付费 API。Codex、Claude Code 目前只预留接口。[苹果平台隐私说明](PRIVACY.md)
- Windows 和安卓测试版使用轻量拼音词库，暂不支持完整 Rime 排序、个人词库导入或同步。Windows 用系统凭据管理器保存密钥，安卓用系统 Keystore 保护密钥。[测试版源码、隐私与依赖](https://github.com/a632057588/SuiYi/tree/ports-v0.1.0-beta.1/Ports)

## 把常用词带过来

以下功能适用于 Mac 和 iPhone。

- 在「资料与偏好」选择自己导出的中文词表，支持 TXT、TSV、简易 CSV、搜狗 SGPU 和 Apple 文字替换 plist。先预览再确认。[查看词表示例](examples/words.tsv)
- Mac 可主动预览系统中文文字替换。每次新导入会替换上次导入。社区版不扫描其他应用账号，也不跨设备同步。
- iPhone 支持按键偏移学习、滑动改字和手动校准。可在「触控和纠错」关闭自适应。英文表达偏好按工作与日常场景在本机分别统计。
- 邮箱、电话等快捷资料由你手动填写。输入快捷码后先显示标签，选中再填入。输入 `bq` 可选常用表情。

## iPhone 快速开始

随译 iPhone 版 1.5.2 目前仅提供源码，需要用 Mac 和 Xcode 自行签名安装。

<details>
<summary>展开 iPhone 构建和启用步骤</summary>

需要 iOS 18 或更新版本、Mac、Xcode、[uv](https://docs.astral.sh/uv/) 和已安装的 Python 3.10 或更新版本。先阅读[依赖说明](THIRD_PARTY.md)，再在项目根目录执行以下命令。

```sh
uv run --offline --no-project --no-python-downloads python -I -B prepare_ios.py --fetch
uv run --offline --no-project --no-python-downloads python -I -B prepare_ios.py --check
open SuiYi.xcodeproj
```

1. 选择 **SuiYi** 方案，可先在模拟器试打。脚本通过 curl 下载并校验固定的 15 份 iOS 依赖。uv 自身使用离线模式。
2. 真机安装需要自己的开发团队、唯一的 `SUIYI_ID` 和主应用与扩展共用的钥匙串组。在 Xcode 选择设备后运行。
3. 到「设置 → 通用 → 键盘 → 键盘 → 添加新键盘」添加「随译社区版」，长按地球键切换。只用中文输入时可以保持「允许完全访问」关闭。联网翻译需要用户主动开启此权限。
4. 要用联网翻译，打开随译的「翻译」，点「DeepSeek」或「Helium」，填写对应密钥并点「保存到钥匙串」，回到上一级选「首选服务」。键盘上点「翻译」，选好中文后再次确认翻译。可左右滑动比较改写，选好后点「填入」。

</details>

## 参与开发

SuiYi is a Pinyin keyboard for Mac, Windows, Android and iPhone. Write in Chinese, compare English rewrites and insert the one you choose.

遇到问题可以[提交反馈](https://github.com/a632057588/SuiYi/issues)。请说明设备、版本、虚构的试打例句、预期与实际结果。**请勿提交真实聊天、客户资料、词库备份、订单或密钥**。

[构建与测试](TESTING.md) · [本机订阅接口](LOCAL_EDITORS.md) · [贡献指南](CONTRIBUTING.md) · [安全反馈](SECURITY.md) · [更新记录](CHANGELOG.md)

`Shared` 包含输入状态、纠错、个性化与翻译。Mac 端使用 `Mac` 和 `IME`，iOS 端使用 `App` 和 `Keyboard`。`RimeKit` 连接 Swift 与 Rime。普通编译不需要 XcodeGen，修改项目结构时请同步更新 `project.yml` 和工程文件。

<details>
<summary>在 Mac 上从源码构建</summary>

安装完整 Xcode，进入包含 `BuildMac.command` 的项目目录执行

```sh
zsh BuildMac.command
```

首次构建从 Rime 官方 GitHub 下载固定版本并校验，后续可离线复用。脚本生成 `dist/SuiYi-Community-Mac.dmg`，不注册系统输入法。[使用说明](CommunityGuide.html)

</details>

## 许可

随译自写代码采用 [MIT](LICENSE)。万象词典与语法数据适用 CC BY 4.0，Rime 引擎与其他依赖保留各自许可。再分发前请阅读[第三方来源、署名和加工说明](THIRD_PARTY.md)。
