# 随译 · Windows 和 Android 开发预览

这是系统输入法的开发分支。仅验证构建和测试，不发布正式安装包。个人资料、语言习惯、签名和服务密钥不会随代码迁移。

## 已实现的第一条使用路径

- Windows x64，支持 64 位和 32 位桌面应用，使用 TSF。Win + 空格选择随译，轻按 Shift 切中英文，数字 1–5 选词，减号和等号翻候选页。按 Shift + 空格进入或退出中译英。拼音阶段按空格选词，之后按空格翻译，检查英文再按空格填入。Tab 换个说法，左右键看先前的版本，Esc 取消。
- Android 8.0 及以上，ARM64 或 x86_64。打开「随译社区版」，进入系统键盘设置启用键盘，在空白框选择它。点「翻译」进入中文草稿，选好词后点「翻译整句」，可以改写、回看和填入。仅通过模拟器开发，真实机型仍需验证。
- 共享 C++17 输入逻辑。使用本仓库的公开拼音索引、整句切分、前缀选词和误按纠错。没有打包苹果平台的 Rime 动态库。与苹果版的完整 Rime 排序和用户学习能力仍有差异。目前只支持中文译成英文，没有苹果本机翻译、订阅工具、个人词库导入或多端同步。

## 隐私与测试

离线拼音无需账号。联网翻译由使用者选择 DeepSeek Flash 或 Google Helium，需自己的 API 密钥，可能产生费用。确认翻译时发送这一句，改写还会发送最近最多三版表达。历史切换不再请求。请使用虚构样例，不要在真实客户对话或敏感场景测试。外部服务的计费、地区和数据保留以服务商为准。

Android 通过系统 Keystore 保护本地密钥，Windows 通过系统凭据管理器保存。键盘不全局监听键盘，不读取剪贴板或周围的聊天内容。在普通文本输入框测试。宿主未正确标注密码或输入权限时保护可能不完整。卸载前可在随译设置中主动移除密钥，Windows 卸载不会代删用户凭据。

## 开发者构建

在社区仓库根目录执行。需要 C++17、CMake 和 uv。脚本会按固定版本核对 nlohmann/json 的头文件、MIT 声明以及本仓库的公开词典数据。

```sh
uv run --offline --no-project python -I -B Ports/dependencies.py .build/deps
cmake -S Ports -B .build/desktop -DDEPS:PATH=.build/deps
cmake --build .build/desktop --config Release
ctest --test-dir .build/desktop --output-on-failure -C Release
```

Windows 使用 Visual Studio 2022 构建工具，安装包使用 Inno Setup 6。64 位和 32 位各构建一次，配置时分别加 `-A x64` 和 `-A Win32`，使用两个构建目录。32 位应用加载 `SuiYiIME32.dll`。可参考 [Windows 和 Android 工作流](../.github/workflows/ports.yml)。两个 Windows 服务、设置程序和两个词典文件要保持在同一安装目录。请保留安装包的默认目录，实测 WPS 会拦截从临时目录和普通文件夹启动的翻译程序。只在独立 Windows 测试环境使用系统安装程序注册，勿直接复制 DLL 到系统目录。卸载前切回系统键盘，关闭使用该输入法的应用。

Android 需要 JDK 17、SDK Platform 35、Build Tools 35.0.0、兼容的 NDK 和 zip，设置好 ANDROID_HOME 和 ANDROID_NDK_HOME 后在 macOS 或 Linux 执行

```sh
bash Ports/android/build.command "$PWD/.build/android" "$PWD/.build/deps"
```

生成的 APK 仅供开发测试。切勿提交任何测试签名容器或把它用于正式发布。GitHub 工作流仅用于开发分支，默认不上传构建产物。

## 依赖

- 字典与索引按 [数据来源](../docs/DATA.md) 和 [许可](../THIRD_PARTY.md) 使用，衍生数据按 CC BY 4.0 提供。程序自写部分遵循仓库 MIT 许可。
- [nlohmann/json 3.12.0](https://github.com/nlohmann/json/tree/v3.12.0) 用于 JSON 编解码，构建时下载并携带其 [MIT 声明](https://github.com/nlohmann/json/blob/v3.12.0/LICENSE.MIT)。
- Android 包含 NDK 的运行时声明。后续正式发布须另行核验签名、实际安装包、依赖与隐私及真机兼容性。
