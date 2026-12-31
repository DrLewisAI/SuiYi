<div align="center">

<img src="App/Assets.xcassets/BrandMark.imageset/BrandMark.png" alt="SuiYi · 随译" width="84">

# SuiYi · 随译

[简体中文](README.md) | **English**

**Type in your language. Sound like a native.**

A cross-language keyboard for **TikTok, X, YouTube, Reddit, Instagram, and Facebook** comments, posts, and DMs<br>
**Instant Chat · Human Tone · Free & Open Source · Your Privacy, Your Keys**

[**▶ Live Demo (English)**](https://drlewisai.github.io/SuiYi/?lang=en) · [**中文官网**](https://drlewisai.github.io/SuiYi/) · [**Follow @DrLewisAI on X**](https://x.com/DrLewisAI) · [**Releases**](https://github.com/DrLewisAI/SuiYi/releases) · [**MIT License**](LICENSE)

</div>

> Machine translators only care about being technically right. SuiYi cares about sounding like something you would actually send.
>
> Type the way you naturally talk, preview first, rephrase until it clicks — when to hit send is always up to you.

<p align="center">
  <a href="https://drlewisai.github.io/SuiYi/?lang=en">
    <img src="docs/media/poster-main.jpg" alt="SuiYi mobile preview: typing casual Chinese ('太牛了！这是咋弄的呀？好厉害哦') and getting natural English phrasing with Helium" width="900">
  </a>
</p>
<p align="center">
  <sub>Click the preview to open the <a href="https://drlewisai.github.io/SuiYi/?lang=en">English Live Demo</a> (or <a href="https://drlewisai.github.io/SuiYi/">中文在线演示官网</a>) — watch 5 mobile & desktop walkthrough clips and test one-tap "Try the Human Tone" examples.</sub>
</p>

---

## Human Tone Contrast: Machine Translation vs. SuiYi

Nobody writes textbook prose in a comment thread or DM — we react, joke, hype people up, and ask how something was made. SuiYi combines its built-in **Helium** social-native style with multi-language support so your actual voice survives translation, plus one-tap **Rephrase** to pick the take that feels most like you.

| Context / Direction | What you actually type | Stiff machine translation | SuiYi Helium native phrasing (with one-tap Rephrase) |
| --- | --- | --- | --- |
| **TikTok / YouTube Comment**<br>ZH → EN | 太牛了！这是咋弄的呀？好厉害哦 | Too awesome! How was this made? Very impressive. | **Wait how did you pull this off?? This is insane!**<br>*Rephrase: Next level!! Drop the tutorial rn, I need to know!* |
| **X / TikTok Hype**<br>ZH → EN | 牛逼！这也太丝滑了，棒棒的 | Awesome! This is also too silky smooth, great. | **No way, that transition is butter smooth!! 🔥**<br>*Rephrase: Cleanest thing I’ve seen all day—actually so sick!* |
| **IG / FB DM**<br>ZH → EN | 好的呀，马上过来，么么哒 | Okay, coming right over, kiss kiss. | **Okayy heading over rn, love ya! 💕**<br>*Rephrase: Sounds good! On my way, xoxo ✨* |
| **Reddit / X Reply**<br>ZH → EN | 笑死我了，这也太绝了吧！ | Laughed me to death, this is too extreme! | **I’m literally crying 😂 this is unmatched!**<br>*Rephrase: Nah I actually just lost it lmao* |
| **IG / YouTube Reply**<br>EN → FR | No way, this looks so good! | Pas possible, ceci a l’air si bon ! | **Nan mais c’est trop beau !** |
| **FB / Reddit Chat**<br>VI → ZH | Đỉnh quá trời ơi, làm sao vậy? | 非常顶级天哪，怎么这样？ | **太牛了吧，这是咋弄的呀？** |

Mac and iPhone Translation Preferences also support five tones — **Natural, Trade, Support, Social, and Faithful** (`自然、外贸、客服、社媒、忠实`) — plus six native themes: **Celadon, Sea Salt, Dusk, Berry, Sunset, and Graphite**. Output above is illustrative; always double-check amounts, order numbers, time zones, deadlines, and commitments before hitting send.

---

## What SuiYi Is — And What It Never Does

For a keyboard installed at the OS level, boundaries matter more than features. SuiYi sticks to **local-first typing, direct on-demand requests, and inspectable open source**:

| What SuiYi Is | What SuiYi Never Does |
| --- | --- |
| **An offline local Pinyin keyboard**: On Mac and iPhone, Rime full Pinyin and the Wanxiang lexicon handle segmentation, typo correction, and everyday vocabulary 100% locally — smooth typing even without internet. | **Never uploads keystrokes or scrapes personal data**: No keystroke logging, no Contacts access, and no silent reading of chat histories or accounts from other apps. |
| **On-demand, one sentence at a time**: By default, only the single sentence you finish and explicitly trigger to translate goes straight to your chosen provider (Rephrase also sends that sentence's prior takes solely to avoid duplicates). | **Never hides a middleman server, ads, or telemetry**: No developer backend relay, no ads, no analytics SDK, no cloud telemetry, and no automatic crash-log uploads. |
| **Your API keys stay in your own hands**: Keys live strictly in OS Keychain (Mac / iPhone), Windows Credential Manager, or Android Keystore, and can be cleared individually whenever you want. | **Never bundles accounts or silently switches to paid APIs**: No shared quotas and no signing in for you; on Mac, if a local subscription tool fails, SuiYi will not silently fall back to a paid API. |
| **MIT open source with candid release boundaries**: Original code is MIT-licensed and open to audit; stable builds, betas, self-signing status, and untested paths are all stated plainly. | **Never hides security trade-offs**: Community builds are not store-notarized. Never use online translation for passwords, payment details, or confidential client data. |

> Full data flows, local directories, and one-click cleanup guides are in [Privacy & Data Policy](PRIVACY.md). On Mac, you can also connect an already signed-in Antigravity subscription tool via [Local Subscription Setup](LOCAL_EDITORS.md) (Codex and Claude Code currently have reserved interfaces only). The Windows and Android betas use a lightweight Pinyin lexicon — see [Beta Source, Privacy & Dependencies](https://github.com/DrLewisAI/SuiYi/tree/ports-v0.1.0-beta.2/Ports).

---

## Downloads

| Platform | Current Status | Direct Download | Setup & Notes |
| --- | --- | --- | --- |
| **macOS** (Apple Silicon & Intel, macOS 15+) | **1.3.2 Stable** | [**Download Mac · DMG**](https://github.com/DrLewisAI/SuiYi/releases/download/mac-v1.3.2/SuiYi-Community-Mac-1.3.2-universal.dmg) | [macOS Quick Start](#macos-quick-start) · [Release Notes](https://github.com/DrLewisAI/SuiYi/releases/tag/mac-v1.3.2) |
| **Windows** (x64, 32 & 64-bit apps) | **0.1.0 Beta 2** | [**Download Windows · EXE**](https://github.com/DrLewisAI/SuiYi/releases/download/ports-v0.1.0-beta.2/SuiYi-Windows-x64-0.1.0-dev.exe) | [Windows Beta Notes](#advanced-setup-and-other-platforms) · [Beta 2 Notes](https://github.com/DrLewisAI/SuiYi/releases/tag/ports-v0.1.0-beta.2) |
| **Android** (Android 8+, ARM64 / x86_64) | **0.1.0 Beta 1** | [**Download Android · APK**](https://github.com/DrLewisAI/SuiYi/releases/download/ports-v0.1.0-beta.1/SuiYi-Android-0.1.0-dev.apk) | [Android Beta Notes](#advanced-setup-and-other-platforms) · [Beta Notes](https://github.com/DrLewisAI/SuiYi/releases/tag/ports-v0.1.0-beta.1) |
| **iPhone** (iOS 18+, Sogou-style layout + dismiss key) | **1.5.4 Source only** | [Build with Mac + Xcode](#iphone-quick-start) | [iPhone Quick Start](#iphone-quick-start) |

- **Typing Chinese requires zero sign-up.** On Mac, you can also enable **Apple on-device translation** for free offline trials. When you want Helium / DeepSeek social-native rephrasing — or translation on Windows or Android — [add your own API key](#translation-services-and-api-keys).
- Download only the installer for your device (no need for `Source code`), and keep your existing input methods installed. Any keyboard sees what you type through it — only enable keyboards you trust, and keep passwords and real client records out of online translation.
- **Want to try it before installing?** Explore the [English Live Demo](https://drlewisai.github.io/SuiYi/?lang=en) in your browser, or download [先体验.html](先体验.html) to open an offline interactive preview locally with zero installation and no API key.

---

## 3-Minute Quick Start

### macOS Quick Start

For macOS 15 or later — one universal `.dmg` covers both Apple Silicon and Intel Macs. *(The current in-app UI is in Chinese; exact menu labels are noted in parentheses below.)*

1. **Drag to Applications**: Open the downloaded `.dmg`, drag **SuiYi Community** (`随译社区版`) into **Applications**, eject the disk image, and launch SuiYi from Applications.
2. **Install & Enable**: In **Manage Input Method** (`管理输入法`), click **Install & Enable** (`安装并启用`). When macOS prompts you, confirm the name reads **随译社区版** before approving.
3. **Type a test phrase**: Pick **随译社区版** from the input menu in the top-right menu bar, open Notes, type `nihao`, and press `Space`. Seeing `你好` confirms setup worked.

> **Blocked on first launch?** macOS community builds are **not Apple-notarized**. If macOS only warns that the developer cannot be verified, verify your download came from official `DrLewisAI/SuiYi` Releases; once you trust it, open **System Settings → Privacy & Security** and click **Open Anyway** for SuiYi. If macOS warns that the file is damaged or contains malware, stop immediately. [Read Apple's official guide](https://support.apple.com/en-us/102445)
>
> **Try translation with zero API key:** Open SuiYi (click **Done** / `完成` if still on onboarding), go to **Input & Translation → Translation Service** (`输入与翻译 → 翻译服务`), set Primary Service to **Apple On-Device** (`苹果本机`) and target language to **English** (`英语`), then click **Prepare Language Pack** (`准备语言包`). When you're ready for AI social-native rephrasing, [set up an online API key](#translation-services-and-api-keys).

### 4-Step Keystroke Rhythm

Switch to SuiYi and type **「我快到了」** in a blank document. By default, SuiYi previews the English output first (e.g., `I’m almost there.`); press `Space` again only when you like it, inserting just the selected translation.

| Step | macOS / Windows | Android |
| --- | --- | --- |
| **1. Enter translate mode** | Press `⇧ Space` (`Shift + Space`) | Tap **Translate** (`翻译`) on the keyboard |
| **2. Type Pinyin & pick Chinese** | Type `wokuaidaole`, press `Space` to commit Chinese | Type Pinyin and tap candidates |
| **3. Space to preview · Rephrase** | Press `Space` again to preview; click **Rephrase** (`换个说法`) on Mac, or press `Tab` on Windows | Tap **Translate Sentence** (`翻译整句`); tap **Rephrase** (`换个说法`) to cycle takes |
| **4. Confirm & insert** | Press `Space` once you see the version you want | Tap **Insert** (`填入译文`) |

*Tap `Shift` on desktop to toggle Chinese/English; press `⇧ Space` again to enter or exit translate mode. In online mode, every Rephrase is saved in sentence history so you can step backward/forward with the arrow keys without repeating an API call. Apple on-device translation does not provide AI rephrasing.*

![Trade communication example showing earliest ship date and non-guaranteed delivery constraints accurately preserved in English.](docs/keyboard.svg)

Beyond social comments and DMs, SuiYi handles everyday work communication just as cleanly:

| Scenario | What you type | English output example |
| --- | --- | --- |
| **Trade** | 300 件起订，报价不含运费。 | The minimum order is 300 units. Shipping is extra. |
| **Support** | 收到退货申请了，核实完再回复你。 | We’ve received your return request. We’ll get back to you once we’ve checked the details. |
| **Social** | 本来只想改个标题，结果把整篇都重写了！ | I went in to tweak the headline and somehow rewrote the whole thing! |

---

## Advanced Setup and Other Platforms

Need to configure an API key, import your personal lexicon, troubleshoot macOS, or try Windows, Android, or iPhone? Expand only what you need:

<details>
<summary><strong>macOS: Missing Keyboard, Updates & Uninstalling</strong></summary>

- **Keyboard not showing up**: Go to **System Settings → Keyboard → Text Input → Input Sources → Edit**, click `+`, and look for **随译社区版** under Simplified Chinese. If it still isn't listed, keep the app installed, save your work, log out and back in, then open Manage Input Method and click **Continue Setup** (`继续启用`).
- **Checking for updates**: Open **SuiYi Community → Manage Input Method → Check for Updates** (`管理输入法 → 检查更新`). After initial onboarding, the manager checks at most once a day by default (can be turned off), and only downloads and verifies signatures and packages after you confirm. Updates keep your lexicon and settings intact.
- **Uninstalling**: Switch back to your previous input source first, then click **Uninstall** (`卸载`) in Manage Input Method. If SuiYi still appears in system Input Sources, select **随译社区版** and click `-` as prompted, then return to the app to finish. Lexicon and settings are kept by default, with an option to clear them.

</details>

<details>
<summary><strong>Windows 0.1.0 Beta 2: What’s New, Install & Security Notice</strong></summary>

> **Beta notice**: For Windows x64 with **32 & 64-bit app support** — best tested on a restorable Windows 11 environment. This `.exe` is **unsigned** (no trusted code-signing certificate). GitHub Actions CI (MSVC x64 & Win32) passed core/TSF tests, installer install, 64/32-bit COM registration, `--profile` self-checks, and uninstall on this exact build; manual checks covered Windows 10 (19044) with WPS Writer only (Word, Excel, PowerPoint, Chrome, WordPad, and Notepad were not re-tested after the final change; WPS Spreadsheets/Presentation translation, live online translation in 32-bit apps, Windows 11, and WeChat were not tested). If Windows or your organization's policy blocks it, stop and leave your security protections enabled.

**What’s new in Beta 2**:
- **32-bit app support**: Adds `SuiYiIME32.dll` with 32-bit registry registration so 32-bit WPS, Notepad, and WordPad can load SuiYi, sharing the same lexicon, settings, and IME profile as 64-bit.
- **Persistent Shift English mode**: After pressing `Shift` to switch to English in Word, PowerPoint, Chrome, etc., cursor movement no longer bounces you back to Chinese; switching to another IME and back still starts in Chinese.
- **Chinese punctuation & equivalent number checks**: Supports Chinese punctuation (`（）《》“”……￥`) while keeping `3.5` and `12:30` half-width (`、` is on `\`). Number verification accepts equivalent forms (`1299 元` / `1,299 yuan`, `1 月 5 日` / `January 5`, `下午两点` / `2 p.m.`, `8 折` / `20% off`, durations, weekdays, and unit conversions) while still preserving IDs, URLs, emails, and `@` handles (heuristic — always review before sending).
- **WPS candidate window positioning**: Uses recent click and cursor coordinates for apps that misreport or custom-draw the caret, preventing the candidate bar from sticking to stale positions or drifting outside the text box.

**Install & try**:
1. Double-click the downloaded `.exe` after confirming it came from official `DrLewisAI/SuiYi` Releases, then follow the wizard (requires administrator approval). **Keep the default install folder** — in testing, WPS blocks translator processes launched from temporary or ordinary folders.
2. Open the Start Menu, search for **随译设置** (SuiYi Settings), click **Enable SuiYi for current user** (`为当前用户启用随译`), and confirm.
3. Open a blank document, press **Win + Space** to pick **随译社区版**, type `nihao`, and press `Space`. Seeing `你好` confirms it's active.

Not listed under keyboards? Open **Settings → Time & Language → Language & Region**, make sure Simplified Chinese is added, then re-enable in **随译设置**. Switch back to another input method before uninstalling; Windows uninstall does not delete keys stored in Credential Manager, so click **Remove Selected Key** (`移除所选密钥`) in **随译设置** first if you want them wiped. See the [Beta 2 Release Notes](https://github.com/DrLewisAI/SuiYi/releases/tag/ports-v0.1.0-beta.2) for full verification boundaries and checksums.

</details>

<details>
<summary><strong>Android 0.1.0 Beta 1: Install & Security Notice</strong></summary>

> **Beta notice**: For Android 8+ on ARM64 or x86_64 devices. This beta uses a **development signature** and has so far been verified only on an Android 15 emulator. If system or company policy blocks installation, stop and do not disable security protections.

1. Download and open the `.apk` on your Android device, install when prompted, then launch **随译社区版**.
2. Tap **Open Keyboard Settings** (`打开键盘设置`) and enable **随译社区版** in the system list; return to SuiYi, tap **Select SuiYi Community** (`选择随译社区版`), and choose it.
3. Tap **Try a Sentence** (`试打一句`), type `nihao`, and press `Space` to pick `你好`. If your old keyboard still shows up, repeat Step 2 and confirm SuiYi is selected.

</details>

### Translation Services and API Keys

**You only need one provider.** Your API key is your own private credential — translation and Rephrase costs are billed directly to your account, and installers ship with no shared quota. *(On Apple platforms, turning on auto-translate means pauses, edits, and retries can trigger extra calls; check your provider's pricing first.)*

<details>
<summary><strong>Get a DeepSeek or Google AI Studio (Helium) Key & Save It on Mac / Windows / Android</strong></summary>

#### Step 1: Create and copy your key

- **DeepSeek**: Sign in to the [DeepSeek Open Platform](https://platform.deepseek.com/api_keys), create a key (for example named `SuiYi`), and copy the full key. [Official quickstart](https://api-docs.deepseek.com/)
- **Google (Helium)**: Sign in to [Google AI Studio](https://aistudio.google.com/apikey), select an available project, and create and copy an API key. If no project exists yet, follow [Google's API key guide](https://ai.google.dev/gemini-api/docs/api-key) to create or import one.

> **Security reminder**: Paste your key only into SuiYi's key field — no account password is ever needed. Never share your key or let it appear in screenshots.

#### Step 2: Save in SuiYi and set as primary

Your key must match the chosen service: pick **DeepSeek Flash** for a DeepSeek key; pick **Gemini Helium** on Mac or **Google Helium** on Windows/Android for a Google key *(actual available models depend on your account)*.

- **macOS**: Open **SuiYi Community → Input & Translation → Translation Service** (`输入与翻译 → 翻译服务`), choose your model under **Primary Service** (`首选服务`), paste your key, click **Save to Local Keychain** (`保存到本机钥匙串`), then click **Set as Primary** (`将…设为首选`) in the bottom-right. *(Changing only the trial model in the main window does not update the system input method's primary engine.)*
- **Windows**: Open **随译设置** from the Start Menu, select the model under **Translation Service** (`翻译服务`), paste the key into **Personal API Key** (`个人 API 密钥`), and click **Save & Use** (`保存并使用`).
- **Android**: Open **随译社区版**, scroll to **3 Online Translation (Optional)** (`3 联网翻译（可选）`), select the model, paste your key, and tap **Save & Use** (`保存并使用`), verifying the page shows **Active** (`当前使用`) next to your chosen model.

**Input box went blank after saving?** That's intentional protection. If requests fail, check that your key matches the selected service, then check your network, credit balance, and model access. *Note: Translation flows on the Windows and Android betas have been tested with mocked responses, not yet live online calls.*

</details>

<details>
<summary><strong>Custom Lexicon & Quick Snippets (macOS / iPhone: yx · dh · xm · dz · cy · bq)</strong></summary>

Available on Mac and iPhone, running 100% locally on your device:

- **Import Chinese word lists**: Open **Data & Preferences** (`资料与偏好`) to import your own exported lexicon — supports TXT, TSV, simple CSV, Sogou SGPU, and Apple Text Replacement `.plist`, with preview before committing. [View sample word list](examples/words.tsv)
- **System text replacements & scope**: On Mac, you can explicitly preview macOS Chinese text replacements; each new import replaces the previous one. SuiYi Community does not scan other apps' accounts or sync across devices.
- **Quick snippets & emoji**: After manually entering frequent info in Settings, typing a trigger shows your custom label first and inserts the actual text only when you pick it — without touching Contacts:
  - `yx` email · `dh` phone · `xm` name · `dz` address · `cy` frequent phrases
  - `bq` (or `biaoqing`) opens your emoji picker and pins favorites by tap order
- **iPhone touch & local adaptation**: Supports key-offset learning, swipe-to-edit, and manual calibration (adaptive touch can be turned off in **Touch & Correction** / `触控和纠错`). English phrasing preferences are learned locally and kept separate for work vs. everyday chat.

</details>

### iPhone Quick Start

SuiYi for iPhone **1.5.4** is currently **source-only** — build and self-sign it with a Mac and Xcode. Versions 1.5.3–1.5.4 add a **Sogou-style bottom row** (`符 / 123 / ， / Space / 中/英` plus a left-hand `Shift` key in Pinyin mode, keeping the exact Space key position) and a top-right **dismiss-keyboard** button that hides the keyboard without committing or losing unfinished drafts.

<details>
<summary><strong>Build & Enable iPhone 1.5.4 from Source</strong></summary>

Requires iOS 18+, a Mac, Xcode, [uv](https://docs.astral.sh/uv/), and Python 3.10+. Read [Third-Party Dependencies](THIRD_PARTY.md) first, then run from the repository root:

```sh
uv run --offline --no-project --no-python-downloads python -I -B prepare_ios.py --fetch
uv run --offline --no-project --no-python-downloads python -I -B prepare_ios.py --check
open SuiYi.xcodeproj
```

1. Select the **SuiYi** scheme to test in the iOS Simulator first. The script fetches and checksum-verifies 15 pinned iOS dependencies via `curl` while `uv` itself runs strictly offline.
2. Installing on a physical iPhone requires your own Development Team, a unique `SUIYI_ID`, and a shared Keychain access group for the host app and keyboard extension; select your device in Xcode and run.
3. Go to **Settings → General → Keyboard → Keyboards → Add New Keyboard** and add **随译社区版**, then long-press the globe key to switch. For Chinese-only typing, leave **Allow Full Access** off; online translation requires turning it on yourself.
4. To enable online translation, open **Translation** (`翻译`) in the SuiYi app, pick **DeepSeek** or **Helium**, enter your key, tap **Save to Keychain** (`保存到钥匙串`), and return to set it as your **Primary Service** (`首选服务`). On the keyboard, tap **Translate** (`翻译`), pick your Chinese candidates, trigger translation, swipe left/right to compare rephrases, and tap **Insert** (`填入`).

</details>

<details>
<summary><strong>Build for macOS from Source (with Repository Layout)</strong></summary>

Install full Xcode, then run from the repository root containing `BuildMac.command`:

```sh
zsh BuildMac.command
```

The first build downloads pinned Rime releases from official GitHub and verifies SHA-256; subsequent builds work offline. It outputs `dist/SuiYi-Community-Mac.dmg` without auto-registering the system input method. [View macOS Trial Guide](CommunityGuide.html)

**Repository layout at a glance**:
- `Shared`: Core input state, typo correction, personalization, and translation logic
- `Mac` / `IME`: macOS manager app and system input method extension
- `App` / `Keyboard`: iOS host app and keyboard extension
- `RimeKit`: Swift-to-Rime bridge layer

XcodeGen is not needed for normal builds; if you change the project structure, update both `project.yml` and the Xcode project file together.

</details>

---

## Author, Community & License

- **Follow on X**: [**@DrLewisAI**](https://x.com/DrLewisAI) — release updates, natural-tone discussions, and direct feedback
- **Live Demo**: [English Live Demo](https://drlewisai.github.io/SuiYi/?lang=en) · [中文官网](https://drlewisai.github.io/SuiYi/)
- **Bug Reports & Feedback**: Open a [GitHub Issue](https://github.com/DrLewisAI/SuiYi/issues) including your device, version, **fictional test sentences**, and expected vs. actual behavior. **Never upload real chats, client records, lexicon backups, order details, or API keys.**

**Project Docs**: [Privacy](PRIVACY.md) · [Build & Testing](TESTING.md) · [Local Subscriptions](LOCAL_EDITORS.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [Changelog](CHANGELOG.md) · [Third-Party Attribution](THIRD_PARTY.md) · [Offline Demo](先体验.html)

SuiYi's original code is released under the [MIT License](LICENSE). The Rime engine (`librime`) and `librime-octagram` retain their respective **BSD** licenses, and Wanxiang dictionary and grammar data is licensed under **CC BY 4.0**. Please review [Third-Party Sources, Attribution & Processing](THIRD_PARTY.md) before redistributing.

---

<p align="center"><sub>Language shouldn’t flatten your voice — install SuiYi and talk like yourself.</sub></p>
