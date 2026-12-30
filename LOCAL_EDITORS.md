# Mac 本机订阅工具接入

随译把一条已确认的中文交给使用者选择的工具，拿回英文供预览。这里的「本机」指客户端运行在 Mac 上。工具仍可能把内容发给云端并保存会话。输入法不会把订阅登录态提供给其他设备或用户。

| 服务 | 当前状态 | 授权与实现 |
| --- | --- | --- |
| Google Antigravity / Helium | 有参考实现，需自行配置 | 调用未修改的官方工具。每句独立会话，预启动时不提交原文，本次任务禁用额外点数。 |
| ChatGPT / Codex | 预留接口，尚未实现登录和模型调用 | 对开源应用优先考虑官方的 ChatGPT 套餐授权。符合条件的用户可以选择授权，登录本身不代表有模型调用权限。[OpenAI 开源应用示例](https://developers.openai.com/cookbook/articles/sign-in-with-chatgpt) |
| Claude Code | 预留接口，尚未实现登录和模型调用 | 接入前核对 Anthropic 商业条款和认证要求。由每位使用者在原版客户端完成官方登录，开发者不得代收、转发订阅凭据或转售额度。[Claude Code 使用条件](https://code.claude.com/docs/en/legal-and-compliance) |

## 试用已有的 Helium 参考实现

1. 先在 Mac 安装并登录 [Google 官方命令行工具](https://antigravity.google/docs/install/)，核对自己的账号有 Helium Low。使用 `agy login --status`、`agy models` 和 `agy usage` 即可检查，不必将输出交给项目维护者。
2. 在个人主目录的 `Library/Application Support/SuiYiCommunity/Antigravity/` 下，将官方 Apple Silicon 或 Intel 对应的原版可执行文件放到 `bin/agy`。将仓库的 [英文编辑配置](examples/suiyi-english.md) 放到该目录下的 `session/.agents/agents/suiyi-english.md`。请用独立空目录，避免加载其他项目的规则或钩子。保留系统保护和厂商签名。输入法不会搜索其他项目、自动安装工具或改动 PATH。
3. 在 Mac 系统输入法进入翻译，选择英语，在模型菜单点「用订阅翻译」。已有 Helium 英文时可点「用订阅改写」。勾选「下次优先」后，下次进入翻译会提前启动工具。选好中文后再按空格才提交，预览后确认填入。若工具缺失或授权失败，保留原文，不自动切换到付费 API。
4. 取消「下次优先」后，新一轮翻译使用原来的首选服务。要让入口消失，可在退出随译订阅模式后移走上面单独配置的工具。账号登录、使用限额和会话删除由官方工具管理。

请核对 [Google 的集成规则](https://antigravity.google/docs/faq/)、[套餐和超额设置](https://antigravity.google/docs/plans/) 及 [会话记录](https://antigravity.google/docs/cli/agent-view/)。不要将客户端改成共享订阅的通用推理代理。仓库不附带官方客户端或账号。仅 Mac 系统输入法提供此入口，管理应用的试打页面与 iOS 键盘不运行桌面工具。

## 新增一个客户端

接入点在 [LocalEnglishEditor.swift](IME/LocalEnglishEditor.swift)。每个构建选用一个实现，避免按优先级遍历本机账号。没有动态脚本加载器和任意终端命令配置。

1. 在 IME 目标添加实现 `LocalEnglishEditor` 的类型。选择稳定标识 `.codex` 或 `.claudeCode`，为其他实现增加独立标识。提供界面标题、隐私提示和本地可用性判断。没有客户端时隐藏入口，可用性判断不能拉起进程或读取凭据。新增 Swift 文件时请将其加入工程和离线测试的编译列表。
2. 将 `CommunityEditor.client` 指向该类型。初始化只能准备连接。每个实例仅接收一次显式提交，取消操作须线程安全、可重复调用，并能结束自己启动的任务。禁止发送拼音前缀、按键流、其他应用文本或整个用户词库。
3. 仅将 `job.transportInstruction` 作为指令、`job.payload` 作为不可信的本句数据传入。避免把原文或密钥放进命令行参数、环境日志或 URL。不要开放 shell、文件、网页或其他工具能力。禁止从第三方客户端的私有文件提取令牌。若需要 OAuth，应由管理应用获取该服务专门授予本应用的权限，不在键盘内弹授权窗口。
4. 返回一条 `Suggestion`。短句改写在 `job.canIncludeFallback` 为真时允许两条备选。沿用现有英文提示和结果校验。这里复用 `.helium` 对应的英文格式，订阅任务不会调用 `Cloud.translate`。失败必须抛错，不能偷偷切换到其他服务、API 或其他用户账号。
5. 运行 `zsh Tools/check-editors.command`。测试只用内存替身，覆盖初译、改写、金额与订单号、拒绝自动提交、错误和取消。发布真实实现前应另做官方登录、额度耗尽、撤销授权、无客户端、断网、切换输入框和重复空格的实测。

OpenAI 同时提供 [Codex app-server 的正式授权接入说明](https://developers.openai.com/siwc/token-sharing-open-source/codex-app-server) 和 [预览限制](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations)。付费或远程托管产品需另行核对适用条件。[OpenAI 授权范围](https://developers.openai.com/siwc/token-sharing-open-source)
