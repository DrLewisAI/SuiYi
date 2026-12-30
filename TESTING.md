# 第一轮内测手册

## 开发者复测

用 `CostReplayTests` 对照连续选词、短暂停顿、拼音候选阶段停顿和分段慢打。用 `UsageTests` 检查预算跨月、收据、取消、并发和过期预览。网络由测试替身接管。测试只在临时模拟器运行，避免真实输入和真实密钥。

准备好 iOS 依赖后，在同一台临时模拟器依次运行两个版本的 `EverydayReplayTests/testEverydayInput`，保存完整测试日志。对比旧版时也要使用相同的测试文件，输入法代码保持旧版原样。测试只用虚构短句、拼音和模拟触点，不调用翻译接口。完整拼音、漏键、相邻换序、邻键误触、邻键加漏键和重复键各有 60 条。候选命中指按一次空格写入指定文字。

```sh
uv run --offline --no-project python Tools/compare_typing.py old.log new.log --set SYDAILY --out comparison.csv
```

脚本会检查样本是否完整、是否重复以及两个版本实际收到的字母是否相同。输入数据偏重错拼，结果不能直接代表日常准确率。请同时核对原先打对、更新后变错的样本。社区版的辅助词表与个人版不同，两套结果应分别记录。

再用相同的 `RapidTypingTests` 跑 64 句、每句 8 种输入。用 `HabitReplayTests` 检查主动改按 0、2、5 次后的表现。每轮分别核对 288 次偏按和 96 次按对的情况。每个样本都重建临时学习档案。输出按空格后的实际结果评分，不把候选栏里出现过的字算成直接命中。

```sh
uv run --offline --no-project python Tools/compare_typing.py old.log new.log --set SYNEW --out rapid.csv
uv run --offline --no-project python Tools/compare_typing.py old.log new.log --set SYHABIT --out habits.csv
```

## 设计参考

- 拼音纠错参考 [librime 的编辑距离与换序处理](https://github.com/rime/librime/blob/master/src/rime/dict/corrector.cc) 和 [Fcitx libime 的键位邻接表](https://github.com/fcitx/libime/blob/master/src/libime/pinyin/pinyincorrectionprofile.cpp)。随译结合现有拼音索引、按键边缘距离和整句搭配，单独评估漏键与邻键同时发生的情况。
- 手机按键的个人偏移参考 [Google 关于键位个性化的公开研究](https://research.google/pubs/spatial-model-personalization-in-gboard/)。随译按样本量限制局部统计的影响，同时用已确认的邻键改按方向修正候选。可分别运行 `HabitReplayTests`、`RapidTypingTests` 和 `ThumbMotionTests`，检查训练前后、混合错拼和快速滑键。合成触点不能代替真人快打。
- 近期选词参考 [小麦注音的用户选词模型](https://github.com/openvanilla/McBopomofo/blob/master/Source/Engine/UserOverrideModel.cpp)。随译的临时记录只调整已有候选的位置，切换输入框后不沿用。
- 英译细节检查参考 [Translate Toolkit 的过滤器](https://docs.translatehouse.org/projects/translate-toolkit/en/stable-3.5.x/api/filters.html)，仅核对一部分明确的文本标识和金额，不代表对整句意思做过验证。

这些是设计参考。本次改动没有复制上述项目的实现，也没有增加运行时依赖。

建议先找 5–8 人，每人用约 10 分钟。在空白备忘录中试用，使用虚构订单和本页样例。不要把测试文字发给实际客户。联网试译需要自己的 API 额度。

## 每人都试

1. 初次打开，先试打「你好」，再按提示添加输入法。确认能切回原来的键盘。
2. 打全拼 kuajingdianshang，按空格。检查得到「跨境电商」，前面没有多余符号或字母。
3. 输入一行有错字的拼音，移动光标、退格、选字。切到英文输入 SKU，再切回中文。试试翻译进出时是否还在原位置。
4. 设置两个手填邮箱，使用 demo-a@example.invalid 和 demo-b@example.invalid，标签取「工作」和「备用」。快捷码都选 yx。普通空格应选中文。点第二个标签一次，再输入 yx，核对排序。删除其中一个后检查它不再出现。
5. 在「皮肤表情」里换色、切换圆角、置顶 📦。输入 bq 选中它，再尝试删除、撤销。换肤后检查按键边缘和底部空格。
6. 导入 examples/words.tsv，看是否列出词频和推荐领域。先取消，确认没有改动。再次导入后选「报价单」，尝试移除导入。
7. 在按需模式输入原文，尚未确认前不应产生联网翻译。选择一个联网服务后试译一句，换个说法，再回看第 1 版，选择第 2 版。输入框应该只有最终版本一份。已有版本来回切换不应再次请求。
8. 在翻译途中移动光标或换一个窗口。旧请求不能把文字填入另一个对话。断网时正常中文仍应可用。

## 任选一个真实工作场景

| 角色 | 试译原文 | 核对要点 |
| --- | --- | --- |
| 外贸业务 | 这份报价不含运费，300 件起订。预计 7 月 12 日发货，交期还要再确认。 | 否定、数量、预计与承诺的区别 |
| 跨境客服 | 我们已经收到申请，还在核实。核实前暂时不能承诺退款。 | 不要变成已退款或一定退款 |
| 社媒运营 | 本来只想改个标题，结果把整篇文章都重写了！ | 实际结果不能被改写成只有意图，语气应像真人 |
| 跨国沟通 | 你那边周二上午 9 点方便吗？要不我们改到周三？ | 时区、问句与备选日期都要保留 |

## 反馈

可以直接打开同目录的「内测反馈.html」，生成一段可复制的文字。只收集系统大版本、平台、使用场景、是否完成、评分和脱敏复现步骤。请先预览，再自行发给邀请人。没有数据自动上传。

严重阻断包括隐私资料误填、错窗口、数据丢失、应用无法启动和输入法崩溃。遇到任何一个都请停止使用当前版本，先切回系统输入法。
