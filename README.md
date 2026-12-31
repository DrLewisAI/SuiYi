<div align="center">

<img src="App/Assets.xcassets/BrandMark.imageset/BrandMark.png" alt="随译 · SuiYi" width="84">

# 随译 · SuiYi

**简体中文** | [English](README_EN.md)

**跨越语言，直接聊出母语人味。**

面向 **TikTok、X、YouTube、Reddit、Instagram、Facebook** 评论、发帖与私聊的跨语言输入法<br>
**即时交流 · 准确有人味 · 开源免费 · 隐私自己掌控**

[**▶ 在线演示官网（中文）**](https://drlewisai.github.io/SuiYi/) · [**Live Demo (English)**](https://drlewisai.github.io/SuiYi/?lang=en) · [**关注作者 X (@DrLewisAI)**](https://x.com/DrLewisAI) · [**Releases 下载**](https://github.com/DrLewisAI/SuiYi/releases) · [**MIT License**](LICENSE)

</div>

> 机器翻译只管把意思翻对，随译只关心这句像不像你会亲口发出去的话。
>
> 打平时说的大白话，先预览、不满意就换个说法——什么时候发送，始终由你决定。

<p align="center">
  <a href="https://drlewisai.github.io/SuiYi/">
    <img src="docs/media/poster-main.jpg" alt="随译 · SuiYi 手机端交互预览：打「太牛了！这是咋弄的呀？好厉害哦」，Helium 直接生成地道英语表达" width="900">
  </a>
</p>
<p align="center">
  <sub>点击预览图前往 <a href="https://drlewisai.github.io/SuiYi/">中文在线演示官网</a>（或 <a href="https://drlewisai.github.io/SuiYi/?lang=en">English Live Demo</a>），直接观看 5 组手机与桌面实录视频、点选体验「人味一句试看」</sub>
</p>

---

## 一眼看懂：生硬机翻 vs 随译人味

平时在评论区或私聊里，我们不写书面语——我们发感叹、甩梗、撒娇、追问教程。随译内置 **Helium 网感模型**与多语种支持，接得住语气和情绪，也支持一键 **「换个说法」** 挑最顺口的一版。

| 场景 / 语向 | 你平时会打的话 | 生硬机翻 | 随译 Helium 本土表达（支持一键换说法） |
| --- | --- | --- | --- |
| **TikTok / YouTube 评论**<br>中 → 英 | 太牛了！这是咋弄的呀？好厉害哦 | Too awesome! How was this made? Very impressive. | **Wait how did you pull this off?? This is insane!**<br>*换说法：Next level!! Drop the tutorial rn, I need to know!* |
| **X / TikTok 夸夸**<br>中 → 英 | 牛逼！这也太丝滑了，棒棒的 | Awesome! This is also too silky smooth, great. | **No way, that transition is butter smooth!! 🔥**<br>*换说法：Cleanest thing I’ve seen all day—actually so sick!* |
| **IG / FB 私聊**<br>中 → 英 | 好的呀，马上过来，么么哒 | Okay, coming right over, kiss kiss. | **Okayy heading over rn, love ya! 💕**<br>*换说法：Sounds good! On my way, xoxo ✨* |
| **Reddit / X 热评**<br>中 → 英 | 笑死我了，这也太绝了吧！ | Laughed me to death, this is too extreme! | **I’m literally crying 😂 this is unmatched!**<br>*换说法：Nah I actually just lost it lmao* |
| **IG / YouTube 互动**<br>英 → 法 | No way, this looks so good! | Pas possible, ceci a l’air si bon ! | **Nan mais c’est trop beau !** |
| **FB / Reddit 交流**<br>越 → 中 | Đỉnh quá trời ơi, làm sao vậy? | 非常顶级天哪，怎么这样？ | **太牛了吧，这是咋弄的呀？** |

Mac 与 iPhone 的「翻译偏好」同样支持 **自然、外贸、客服、社媒、忠实** 五种风格，并内置 **青瓷、海盐、暮紫、莓果、日落、石墨** 六套原生皮肤。以上译文仅供效果参考，涉及金额、订单号、时区、交期与承诺，发出前请务必自行核对。

---

## 随译是什么，绝不做什么

一款装进系统里的输入法，边界比功能更重要。随译坚持**本地优先、按需直连、开源可审**：

| 随译是什么 | 随译绝不做什么 |
| --- | --- |
| **本机离线拼音输入法**：Mac / iPhone 基于 Rime 全拼与万象词表，切分、纠错、常用词库全部在本机运算，不联网也能流畅打字。 | **绝不上传击键或扫描隐私**：不收集按键轨迹，不读取通讯录，不暗中抓取其他应用的历史聊天或账号。 |
| **按需确认才发当前一句**：默认选完中文并主动触发翻译后，才将当前这一句直连你选的服务商（改写时附上本句先前译文用于去重）。 | **绝不藏中间服务器、广告或埋点**：无开发者后端中转，无广告、无统计 SDK、无云端遥测或自动上传故障日志。 |
| **个人密钥只留在你手里**：密钥仅存本机系统钥匙串（Mac / iPhone）、凭据管理器（Windows）或 Keystore（安卓），随时可分项清空。 | **绝不捆绑账号或偷偷切付费**：不含共享额度，不替你登录账号；Mac 本机订阅任务失败也不会自动回退到付费 API。 |
| **MIT 开源免费，版本边界透明**：自写代码 MIT 开源可查，正式版、测试版、自签状态与未测项目全部如实标注。 | **绝不回避安全限制**：社区构建未经商店公证，敏感场景（密码框、支付信息、真实客户机密）请勿使用联网翻译。 |

> 完整的数据流向、本地目录与一键清理说明见 [隐私与数据说明](PRIVACY.md)。Mac 还可按 [本机订阅接入说明](LOCAL_EDITORS.md) 使用已登录的 Antigravity 订阅工具（Codex、Claude Code 目前仅预留接口）；Windows / 安卓测试版采用轻量拼音词库，详见 [测试版源码、隐私与依赖](https://github.com/DrLewisAI/SuiYi/tree/ports-v0.1.0-beta.2/Ports)。

---

## 下载与体验

| 平台 | 当前状态 | 直接下载 | 上手与说明 |
| --- | --- | --- | --- |
| **macOS**（Apple 芯片 / Intel，macOS 15+） | **1.3.2 正式版** | [**下载 Mac · DMG**](https://github.com/DrLewisAI/SuiYi/releases/download/mac-v1.3.2/SuiYi-Community-Mac-1.3.2-universal.dmg) | [Mac 快速开始](#mac-快速开始) · [版本说明](https://github.com/DrLewisAI/SuiYi/releases/tag/mac-v1.3.2) |
| **Windows**（x64，支持 32/64 位应用） | **0.1.0 Beta 2 测试版** | [**下载 Windows · EXE**](https://github.com/DrLewisAI/SuiYi/releases/download/ports-v0.1.0-beta.2/SuiYi-Windows-x64-0.1.0-dev.exe) | [Windows 测试版说明](#进阶配置与其他平台) · [测试说明](https://github.com/DrLewisAI/SuiYi/releases/tag/ports-v0.1.0-beta.2) |
| **Android**（Android 8+，ARM64 / x86_64） | **0.1.0 Beta 1 测试版** | [**下载安卓 · APK**](https://github.com/DrLewisAI/SuiYi/releases/download/ports-v0.1.0-beta.1/SuiYi-Android-0.1.0-dev.apk) | [安卓测试版说明](#进阶配置与其他平台) · [测试说明](https://github.com/DrLewisAI/SuiYi/releases/tag/ports-v0.1.0-beta.1) |
| **iPhone**（iOS 18+，搜狗式布局 + 收起键盘） | **1.5.4 仅源码** | [Mac + Xcode 自签构建](#iphone-快速开始) | [iPhone 快速开始](#iphone-快速开始) |

- **只打中文，无需注册。** Mac 可直接启用**苹果本机翻译**免费试译；需要 Helium / DeepSeek 网感改写，或在 Windows / 安卓上启用翻译，再[配置自己的 API 密钥](#翻译服务与-api-密钥)。
- 下载上表对应设备的安装包即可，无需下载 Source code；可保留你原来的输入法。键盘能接收你用它输入的内容，请只启用信任的键盘，避开密码和真实客户资料。
- **不想先装键盘？** 可直接在 [在线双语演示官网](https://drlewisai.github.io/SuiYi/) 观看完整交互演示，或下载 [先体验.html](先体验.html) 用浏览器离线打开，零安装、零密钥体验「换个说法」与填入模拟草稿。

---

## 三分钟上手

### Mac 快速开始

适用于 macOS 15 及以上，Apple 芯片与 Intel 电脑共用同一个安装包。

1. **拖入应用程序**：打开下载的 `.dmg`，将「随译社区版」拖到「应用程序」，推出磁盘映像后再从「应用程序」打开随译。
2. **安装并启用**：在「管理输入法」点 **安装并启用**；系统询问时，核对名称是「随译社区版」后再确认。
3. **试打一句**：在屏幕右上角输入法菜单选「随译社区版」，打开备忘录输入 `nihao` 按一次空格，看到「你好」就装好了。

> **首次打不开？** Mac 社区版未经 Apple 公证。如果仅提示「无法验证开发者」，请先核对下载来源为 `DrLewisAI/SuiYi` 官方 Releases；确认信任后，前往「系统设置 → 隐私与安全性」为随译点 **仍要打开**。若系统提示文件损坏或包含恶意软件，请立即停止安装。[查看 Apple 官方说明](https://support.apple.com/zh-cn/102445)
>
> **零密钥直接试翻译：** 打开随译（若停在管理页先点「完成」），进入「输入与翻译 → 翻译服务」，首选服务选 **苹果本机**，目标选 **英语**，点 **准备语言包** 下载后就能直接试译。需要 AI 网感改写时再[配置联网密钥](#翻译服务与-api-密钥)。

### 四步从拼音到地道表达

切到随译键盘，在空白文档里试打一句 **「我快到了」**。按默认设置，随译会先给出英文预览（如 `I’m almost there.`），满意后再按空格，只把选中的译文填进文档。

| 步骤 | Mac / Windows | 安卓 |
| --- | --- | --- |
| **1. 进入翻译** | 按 `⇧ 空格`（Shift + 空格） | 点键盘上的「翻译」 |
| **2. 敲全拼选中文** | 输入 `wokuaidaole`，按空格选词 | 输入拼音，点候选词 |
| **3. 空格预览 · 换个说法** | 中文选完后再按一次空格预览；Mac 点「换个说法」，Windows 按 `Tab` | 点「翻译整句」；不满意点「换个说法」 |
| **4. 确认填入** | 看到想要的版本后按空格填入 | 点「填入译文」 |

*电脑上轻按 `Shift` 切换中英文，再按 `⇧ 空格` 进出翻译。联网模式下每次「换个说法」都会保留历史版本，可用左右箭头回看且不重复请求；苹果本机翻译不提供 AI 改写。*

![外贸场景操作示意。原文的最早发货时间和无法保证到货的限制都保留在英文里。](docs/keyboard.svg)

除了日常社交评论，随译同样覆盖外贸、客服等高频工作沟通：

| 场景 | 你想说 | 英文示例 |
| --- | --- | --- |
| **外贸** | 300 件起订，报价不含运费。 | The minimum order is 300 units. Shipping is extra. |
| **客服** | 收到退货申请了，核实完再回复你。 | We’ve received your return request. We’ll get back to you once we’ve checked the details. |
| **社交** | 本来只想改个标题，结果把整篇都重写了！ | I went in to tweak the headline and somehow rewrote the whole thing! |

---

## 进阶配置与其他平台

需要配置密钥、导入个人词表、排查安装问题，或在 Windows / 安卓 / iPhone 上试用？按需展开对应说明即可：

<details>
<summary><strong>Mac 找不到键盘、检查更新与卸载</strong></summary>

- **找不到键盘**：打开「系统设置 → 键盘 → 输入法 → 编辑」，点加号，在简体中文下找「随译社区版」。如果还没有，保留已装的程序，保存工作，下次登录 Mac 后回到管理页点 **继续启用**。
- **检查更新**：打开「随译社区版 → 管理输入法 → 检查更新」。管理应用首次引导后默认每天最多自动检查一次（可关闭），仅在你点击确认后下载并验证签名与安装包，更新时保留词库和设置。
- **卸载**：先切回原来的输入法，在「管理输入法」点 **卸载**。若系统列表仍保留随译，按提示在键盘设置中选中「随译社区版」点减号移除，再回到程序完成卸载。默认保留词库与设置，也可按需选择清除。

</details>

<details>
<summary><strong>Windows 0.1.0 Beta 2 测试版更新、安装与安全提示</strong></summary>

> **测试版提示**：适用于 Windows x64 并支持 **32/64 位应用**，建议在可还原的 Windows 11 测试环境试用。该安装包未做可信代码签名；云端 CI（MSVC x64 / Win32）已通过构建、安装、64/32 位 COM 登记、`--profile` 自测与卸载检查，人工复测仅覆盖 Windows 10（19044）上的 WPS 文字（Word、Excel、PowerPoint、Chrome、写字板、记事本未在最终改动后重测，WPS 表格/演示与 32 位程序未测真实联网翻译，Windows 11 与微信未测）。如果系统或公司策略拦截，请停止安装并保留安全防护。

**Beta 2 新增与改进**：
- **支持 32 位应用**：新增 `SuiYiIME32.dll` 并在 32 位注册表登记，32 位 WPS、记事本、写字板等均可加载，与 64 位版共用词库、设置和输入法档案。
- **Shift 英文模式保持**：按 `Shift` 切到英文后，在 Word、PowerPoint、Chrome 等应用里连续输词不再被光标移动带回中文；切到其他输入法再切回仍从中文开始。
- **中文标点与数字核对**：中文模式支持 `（）《》“”……￥` 等标点（`3.5`、`12:30` 保持半角，`、` 在 `\` 键）；数字核对接受等价写法（如 `1299 元` / `1,299 yuan`、`1 月 5 日` / `January 5`、`下午两点` / `2 p.m.`、`8 折` / `20% off` 及常见时长、星期、单位换算，编号/链接/邮箱/@ 名称仍要求保留，规则属启发式请人工核对）。
- **WPS 候选窗位置修复**：对不报准确光标或自绘光标的程序参考最近点击与鼠标位置，避免候选窗停留在旧位置或跑出输入框外。

**安装与试用**：
1. 双击下载的 `.exe`，确认来源为 `DrLewisAI/SuiYi` 官方 Releases 后按向导安装（需要管理员确认）。**请保留安装包默认目录**——实测 WPS 会拦截从临时目录或普通文件夹启动的翻译程序。
2. 打开开始菜单搜索 **随译设置**，点 **为当前用户启用随译** 并确认添加。
3. 打开空白文档，按 **Win + 空格** 选「随译社区版」，输入 `nihao` 再按空格，看到「你好」即启用成功。

列表里没有随译？先到「设置 → 时间和语言 → 语言和区域」确认已添加简体中文，再回「随译设置」启用。卸载前请先切回其他输入法；Windows 卸载不会代删凭据管理器中保存的密钥，如需清除请先在「随译设置」点 **移除所选密钥**。完整测试边界与校验摘要见 [Beta 2 发布说明](https://github.com/DrLewisAI/SuiYi/releases/tag/ports-v0.1.0-beta.2)。

</details>

<details>
<summary><strong>安卓 0.1.0 Beta 1 测试版安装与安全提示</strong></summary>

> **测试版提示**：适用于 Android 8 及以上 ARM64 / x86_64 设备。测试版使用开发签名，目前仅在 Android 15 模拟器上试打验证。若系统或单位策略禁止安装，请停止，不要关闭安全防护。

1. 在安卓手机下载并打开 `.apk`，按系统提示安装，再打开 **随译社区版**。
2. 点 **打开键盘设置**，在系统列表中启用「随译社区版」；返回随译点 **选择随译社区版** 并选中它。
3. 点应用里的 **试打一句**，输入 `nihao` 按空格选出「你好」。若仍是原键盘，回到上一步确认是否已选中随译。

</details>

### 翻译服务与 API 密钥

**只需选一家服务商。** API 密钥是你自己的专用凭证，翻译与「换个说法」的费用直接计入你自己的账号，安装包不含共享额度（苹果平台若开启自动翻译，停顿、改字与重试可能产生额外费用，请先查看服务商计费规则）。

<details>
<summary><strong>展开 DeepSeek / Google AI Studio（Helium）密钥获取与三端保存步骤</strong></summary>

#### 第一步：创建并复制密钥

- **DeepSeek**：登录 [DeepSeek 开放平台](https://platform.deepseek.com/api_keys)，在 API keys 页面创建密钥（名称可填「随译」）并复制完整密钥。[官方入门说明](https://api-docs.deepseek.com/zh-cn/)
- **Google（Helium）**：登录 [Google AI Studio](https://aistudio.google.com/apikey)，选择可用项目创建并复制 API 密钥。若页面没有项目，按 [官方说明](https://ai.google.dev/gemini-api/docs/api-key?hl=zh-cn) 创建或导入项目。

> **安全提醒**：密钥只粘贴到随译的密钥栏，无需填写账号密码；不要把密钥发给别人，也不要拍进截图。

#### 第二步：在随译里保存并设为首选

密钥必须与服务对应：DeepSeek 密钥选 **DeepSeek Flash**；Google 密钥在 Mac 选 **Gemini Helium**，在 Windows 或安卓选 **Google Helium**（实际可用模型取决于你的账号）。

- **Mac**：打开「随译社区版 → 输入与翻译 → 翻译服务」，在「首选服务」选模型，粘贴密钥，点 **保存到本机钥匙串**，再点右下角 **将…设为首选**。（只改主窗口的「试用模型」不会改变系统输入法的首选。）
- **Windows**：从开始菜单打开「随译设置」，在「翻译服务」选模型，将密钥粘贴到「个人 API 密钥」，点 **保存并使用**。
- **安卓**：打开「随译社区版」，滑到「3 联网翻译（可选）」，选模型、粘贴密钥并点 **保存并使用**，确认页面显示「当前使用」及对应模型名。

**保存后输入框变空了？** 这是正常的保护行为。若请求失败，先核对密钥与服务是否匹配，再检查网络、余额和模型权限。*注：Windows 和安卓测试版已用模拟结果验证翻译流程，尚未实测真实联网翻译。*

</details>

<details>
<summary><strong>把常用词表与快捷码带过来（Mac / iPhone：yx · dh · xm · dz · cy · bq）</strong></summary>

以下能力适用于 Mac 与 iPhone，全部留在设备本机处理：

- **导入中文词表**：在「资料与偏好」选择自己导出的词表，支持 TXT、TSV、简易 CSV、搜狗 SGPU 与 Apple 文字替换 plist，先预览再确认导入。[查看词表示例](examples/words.tsv)
- **系统文字替换与范围**：Mac 可主动预览系统中文文字替换；每次新导入会替换上次导入。社区版不扫描其他应用账号，也不做跨设备同步。
- **快捷资料与表情**：在设置中手动填写常用资料后，输入快捷码会先显示自定标签，选中后才填入正文本身，不读取通讯录：
  - `yx` 邮箱 · `dh` 电话 · `xm` 姓名 · `dz` 地址 · `cy` 常用短语
  - `bq`（或 `biaoqing`）选常用表情，支持按点击顺序置顶常用表情
- **iPhone 触控与本机适应**：iPhone 支持按键偏移学习、滑动改字与手动校准，可在「触控和纠错」关闭自适应；英文表达偏好按工作与日常场景在本机分别统计。

</details>

### iPhone 快速开始

随译 iPhone 版 **1.5.4** 目前仅提供源码，需要使用 Mac 与 Xcode 自行签名安装。1.5.3–1.5.4 新增**搜狗式底部布局**（`符 / 123 / ， / 空格 / 中/英` 与拼音态左 `Shift` 键，保持空格键位不变）以及顶部右侧**一键收起键盘**按钮（不误上屏、不丢未完成草稿）。

<details>
<summary><strong>展开 iPhone 1.5.4 源码构建与启用步骤</strong></summary>

需要 iOS 18 或更新版本、Mac、Xcode、[uv](https://docs.astral.sh/uv/) 以及已安装的 Python 3.10 或更新版本。先阅读 [第三方依赖说明](THIRD_PARTY.md)，再在项目根目录执行：

```sh
uv run --offline --no-project --no-python-downloads python -I -B prepare_ios.py --fetch
uv run --offline --no-project --no-python-downloads python -I -B prepare_ios.py --check
open SuiYi.xcodeproj
```

1. 选择 **SuiYi** 方案，可先在模拟器试打。脚本会通过 curl 下载并校验固定的 15 份 iOS 依赖，`uv` 自身运行于离线模式。
2. 真机安装需要配置自己的开发团队、唯一的 `SUIYI_ID`，以及主应用与键盘扩展共用的钥匙串组；在 Xcode 选择真机设备后运行。
3. 前往「设置 → 通用 → 键盘 → 键盘 → 添加新键盘」添加「随译社区版」，长按地球键切换。只打中文时可保持「允许完全访问」关闭；使用联网翻译需用户主动开启该权限。
4. 启用联网翻译：打开随译的「翻译」，点 **DeepSeek** 或 **Helium** 填写对应密钥并点 **保存到钥匙串**，返回上一级设为「首选服务」。在键盘点「翻译」，选好中文后再次确认翻译，可左右滑动比较改写，选好后点 **填入**。

</details>

<details>
<summary><strong>在 Mac 上从源码构建（含代码目录结构）</strong></summary>

安装完整 Xcode，进入包含 `BuildMac.command` 的仓库根目录执行：

```sh
zsh BuildMac.command
```

首次构建会从 Rime 官方 GitHub 下载固定版本并校验 SHA-256，后续可离线复用。脚本生成 `dist/SuiYi-Community-Mac.dmg`，不会自动注册系统输入法。[查看 Mac 试用指南](CommunityGuide.html)

**仓库结构速览**：
- `Shared`：输入状态、纠错、个性化与翻译核心逻辑
- `Mac` / `IME`：macOS 管理应用与系统输入法扩展
- `App` / `Keyboard`：iOS 主应用与键盘扩展
- `RimeKit`：Swift 与 Rime 的桥接层

普通编译不需要 XcodeGen；如修改工程结构，请同步更新 `project.yml` 与 Xcode 工程文件。

</details>

---

## 关注作者与参与开源

- **关注作者 X**：[**@DrLewisAI**](https://x.com/DrLewisAI) — 获取随译最新进展、功能讨论与日常交流
- **在线演示**：[中文官网](https://drlewisai.github.io/SuiYi/) · [English Live Demo](https://drlewisai.github.io/SuiYi/?lang=en)
- **问题反馈**：欢迎提交 [GitHub Issues](https://github.com/DrLewisAI/SuiYi/issues)，请写明设备、版本、**虚构的试打例句**、预期与实际结果。**请勿提交真实聊天、客户资料、词库备份、订单或 API 密钥。**

**项目文档**：[隐私说明](PRIVACY.md) · [构建与测试](TESTING.md) · [本机订阅接入](LOCAL_EDITORS.md) · [贡献指南](CONTRIBUTING.md) · [安全反馈](SECURITY.md) · [更新记录](CHANGELOG.md) · [第三方组件与署名](THIRD_PARTY.md) · [离线演示](先体验.html)

> **About SuiYi (English)**: SuiYi is an open-source Pinyin and cross-language keyboard for macOS, Windows, Android, and iPhone — type naturally in your own language, preview and rephrase native-sounding replies, and stay in full control of your privacy and API keys.
>
> Explore the interactive bilingual showcase at **[drlewisai.github.io/SuiYi/?lang=en](https://drlewisai.github.io/SuiYi/?lang=en)** and follow the author on X at **[@DrLewisAI](https://x.com/DrLewisAI)**.

---

## 许可与致谢

随译自写代码采用 [MIT](LICENSE) 许可。Rime 引擎（`librime`）与 `librime-octagram` 各自保留 **BSD** 许可，万象词典与语法数据适用 **CC BY 4.0** 许可。再分发前请阅读 [第三方来源、署名和加工说明](THIRD_PARTY.md)。

---

<p align="center"><sub>让语言不再成为情绪的阻隔——装好随译，像自己一样去聊。</sub></p>
