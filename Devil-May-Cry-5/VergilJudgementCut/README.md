# 维吉尔简单次元斩（Vergil Easy Judgement Cut）

调整维吉尔完美次元斩的松键判定、连续次数上限和伤害倍率。地面和空中均可使用。

## 安装

1. 确保《鬼泣 5》已安装 REFramework。
2. 打开 [VergilJudgementCut.lua](./VergilJudgementCut.lua)，点击 **Download raw file**，将脚本放入游戏目录下的 `reframework/autorun/`。
3. 将 [fonts](./fonts/) 中的 [中文字体](./fonts/VergilJudgementCut-CN.otf) 和 [字体许可](./fonts/VergilJudgementCut-CN.LICENSE.txt) 放入 `reframework/fonts/`。
4. 启动游戏，打开 REFramework 的 **Script Generated UI**，展开 **Vergil - Judgement Cut**。

菜单默认显示英文，在 **Language** 中选择 **Chinese** 即可切换为简体中文。语言和参数自动保存在 `reframework/data/VergilJudgementCut.json`，与其他脚本互不影响。

## 参数

| 设置 | 范围 | 默认值 |
| --- | --- | --- |
| 完美判定 | 4～120 帧 | 30 帧 |
| 连续完美次元斩上限 | 3～99 次 | 30 次 |
| 伤害倍率 | 1～5 倍，步进 0.1 | 1 倍 |

判定从原版完美窗口开启时开始计算。设为 4 帧时沿用原版时机，原本更长的判定不会缩短。每次仍需手动按住并松开攻击键。

伤害倍率作用于玩家操控的维吉尔使用的普通、魔人及完美次元斩的各段伤害，不影响「次元斩·绝」。

**恢复默认** 会设为 30 帧、30 次、1 倍。**恢复原版** 会恢复各动作原本的判定、3 次上限及 1 倍伤害。升级时保留已有的自定义参数。

## 卸载

移除该脚本和对应的字体文件即可。若想清除设置，再删除对应的 JSON 配置文件。
