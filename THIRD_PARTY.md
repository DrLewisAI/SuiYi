# 第三方组件、数据与署名

随译自写代码采用 [MIT](LICENSE)。下列第三方组件和数据由各自的权利人授权。随译与这些项目及服务商没有隶属、合作或背书关系。此清单说明源码仓库的内容。若另行分发编译好的应用，还需核对实际链接的库和附带的数据，保留适用的声明、许可文本和免责声明。

## 仓库包含的数据

**词表与语言模型**　万象拼音数据项目 [amzxyz/rime-wanxiang-data](https://github.com/amzxyz/rime-wanxiang-data)，按 [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) 使用。原作者、模型及字词表来源以该项目为准。见[固定版本的许可范围](https://github.com/amzxyz/rime-wanxiang-data/blob/eeff2a4d101981c99def6cb5a569e89f020120b7/LICENSE-SCOPE.md)、[原始许可全文](Vendor/Librime/licenses/wanxiang-LICENSE.txt)和[上游声明](Vendor/Librime/licenses/wanxiang-notice.md)。本项目使用该数据集，未复制万象的程序或更新工具。

| 随译文件 | 原始材料 | 随译做的修改 |
| --- | --- | --- |
| `CoreRime/build/`、`Vendor/RimeMobile/PhoneRime/build/` | [固定版本的 dicts](https://github.com/amzxyz/rime-wanxiang-data/tree/eeff2a4d101981c99def6cb5a569e89f020120b7/dicts) 的 zi、jichu、duoyin、diming、cuoyin | 规范化为无声调全拼，加入常用词和时间表达，配置简拼、混拼与误按规则，按两端 Rime 格式分别编译 |
| 两端的 `suiyi-talk-202612.gram` | [万象 LTS 简体语法模型](https://github.com/amzxyz/rime-wanxiang-data/releases/tag/LTS)及上述 zi 字表 | 用公开字频与通用例词筛选上下文，对权重量化并重建索引。两端共享相同内容的副本 |
| `Resources/Pinyin.bin`、`Keyboard/PhoneSegments.bin`、`Keyboard/PhoneFlow.bin` | 同一份无声调词典、普通会话短语和跨境词汇 | 筛选常用词，调整多音节词的分值，生成拼写、分词和纠错索引 |

以上派生数据按 **CC BY 4.0** 提供。再分享时请保留来源链接和修改说明。数据准备与散列见[重建说明](docs/DATA.md)。本仓库没有包含雾凇拼音的字表、词表或由其字频筛选的语法模型。

## 构建时单独获取的库

**Mac**　[RIME Developers 的 librime 1.19.0](https://github.com/rime/librime/releases/tag/1.19.0) 和 [librime-octagram 57d18b9](https://github.com/lotem/librime-octagram/tree/57d18b9)，均为 BSD 3-Clause。保留 [librime 许可](Vendor/Librime/licenses/librime-LICENSE.txt)和 [Octagram 许可](Vendor/Librime/licenses/octagram-LICENSE.txt)。构建脚本从官方压缩包取出头文件和两份动态库，校验整个压缩包和各文件的 SHA-256。仓库不包含这三份文件。

**iOS**　[Hamster 固定快照](https://github.com/imfuxiao/Hamster/tree/6fdc80b2bec64dd2f15d29f60e44c78f2b27b571)提供预编译依赖的下载路径，见[文件与校验清单](ios-libraries.json)和[项目许可](Vendor/RimeMobile/PhoneRime/Licenses/Hamster-LICENSE.txt)。Hamster 自身的 MIT 许可不替代各静态库的许可。仓库没有打包这些静态库。分发 iOS 二进制前，需按实际依赖版本核对 [librime](https://github.com/rime/librime)、[Boost.Filesystem](https://www.boost.org/LICENSE_1_0.txt)、[glog](https://github.com/google/glog)、[LevelDB](https://github.com/google/leveldb)、[Marisa](https://github.com/s-yata/marisa-trie)、[OpenCC](https://github.com/BYVoid/OpenCC)、[yaml-cpp](https://github.com/jbeder/yaml-cpp) 及内嵌依赖，并随包附上所需声明。

**可选重建工具**　[Susumu Yata 的 Darts-clone](https://github.com/s-yata/darts-clone/tree/87b71afd6cf784953e3c08f24c64203397f3b724) 只在离线重建语法数据时用作编译头文件。适用 [BSD 2-Clause](https://github.com/s-yata/darts-clone/blob/87b71afd6cf784953e3c08f24c64203397f3b724/COPYING.md)。该头文件和重建工具的可执行文件均未随仓库发布。

## 格式与外部服务

搜狗 SGPU 格式兼容性的参考资料为 [imewlconverter 的解析器](https://github.com/studyzy/imewlconverter/blob/fcb36a267810b8c11400ed1157b402a8f697fb49/src/ImeWlConverter.Formats/SougouBin/SougouBinParser.cs)和 [FoxPanel 的编号定义](https://github.com/konkon-lab/FoxPanel/blob/101b9a676666b2102d466bde7a1fbf2b8fb2d7ad/components/ime/src/sogou.ts)。拼音编号序列由上述万象字表独立生成。随译在 Swift 中读取用户主动选择的导出文件，仓库不包含搜狗程序或用户词库。

Apple 翻译、Gemini、DeepSeek 与 Antigravity 由各服务商提供，使用时遵守相应服务条款。原版订阅工具须由用户自行安装并登录。仓库未分发第三方模型客户端、登录凭据或共享账号。[本机订阅工具说明](LOCAL_EDITORS.md)
