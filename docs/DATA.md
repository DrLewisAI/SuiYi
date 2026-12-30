# 拼音数据的来源与重建

常规安装使用仓库中的预编译数据。下面的步骤供维护者验证来源和重建索引。请在一份独立的工作副本内运行，使用 Xcode 命令行工具、Python 3.11 或更新版本和 uv。不要把设备上的用户词库、沙盒或输入法缓存当作数据来源。

## 字词与纠错索引

万象数据固定在 [eeff2a4](https://github.com/amzxyz/rime-wanxiang-data/tree/eeff2a4d101981c99def6cb5a569e89f020120b7/dicts)。以下命令在仓库根目录执行，先按上游 Git 文件标识核对五个输入，再生成无声调全拼词典。自写的日常用语、跨境行业词汇与本地索引构建脚本都在仓库中。

```sh
set -eu
ref=eeff2a4d101981c99def6cb5a569e89f020120b7
dicts=.build/RimeSetup/downloads/dicts
mkdir -p "$dicts"
for part in zi jichu diming duoyin cuoyin; do
    curl -q -fsSL --proto '=https' --proto-redir '=https' \
      "https://raw.githubusercontent.com/amzxyz/rime-wanxiang-data/$ref/dicts/$part.dict.yaml" \
      -o "$dicts/$part.dict.yaml"
done
uv run --offline --no-project python -I -B Tools/prepare_rime.py
uv run --offline --no-project python -I -B Tools/sgpu_syllables.py "$dicts/zi.dict.yaml"
uv run --offline --no-project python -I -B Tools/build_lexicon.py
uv run --offline --no-project python -I -B Tools/build_phone_segments.py
uv run --offline --no-project python -I -B Tools/build_phone_flow.py
shasum -a 256 -c docs/DATA.sha256
```

- 无声调词典的预期 SHA-256 为 `66a60c32de539ef8b9f4d4c825b64fcec708254509bbaaf4bf3ddeed3276fb5c`。标准 Rime 数据来自 1,719,902 条输入。两端的静态词表使用同一份源词典。运行时 Rime 格式不同，重编 Rime 的 build 目录时须使用对应版本的部署器。编译时间戳和方案校验字段可以不同。
- SGPU 的 413 个音节编号由上述 zi 数据去调、规范化和按格式排序得到。只有拼音编码，不包含用户词汇。
- 辅助拼音表保留单字与常用多音节词。通用、日常两套纠错索引使用各自的分值。输入数据是固定的公开词典与项目自编词语，构建流程不读取输入历史。测试语料不参与索引生成。
- `CoreRime` 供 Mac 使用，`Vendor/RimeMobile/PhoneRime` 供 iOS 使用。不要用个人设备的目录替换它们。

## 语法模型

从 [万象 LTS](https://github.com/amzxyz/rime-wanxiang-data/releases/tag/LTS) 取得 `wanxiang-lts-zh-hans.gram`，从 [Darts-clone 的固定版本](https://github.com/s-yata/darts-clone/blob/87b71afd6cf784953e3c08f24c64203397f3b724/include/darts.h) 取得 `darts.h`。放在 `.build/grammar/`。上游 LTS 可能更新，散列不同应停止，不要跳过检查。已有的预编译模型可直接离线校验。

```sh
uv run --offline --no-project python -I -B Tools/rebuild_grammar.py --check
uv run --offline --no-project python -I -B Tools/rebuild_grammar.py \
  --zi .build/RimeSetup/downloads/dicts/zi.dict.yaml \
  --header .build/grammar/darts.h --out .build/grammar/community.gram
```

重建脚本核对原始模型、字表、编译头文件和最终产物的 SHA-256。编译器筛选上下文、量化分值，保留 9,101,285 条模型路径。结果为 48,113,708 字节。新产物只写到指定的空路径，不会覆盖应用数据。

[许可与署名](../THIRD_PARTY.md)
