# 佐佐木岩流短处决（Sasaki Short Break Issen）

在《鬼武者》（Onimusha: Way of the Sword）中，异形佐佐木岩流正式战的首次处决会播放较长的特殊动画。启用本 Mod 后，选中部位从第一次处决起就会使用游戏自带的短版动作和对应的伤害判定。

仅对异形佐佐木岩流及其附属个体祇王生效。原始形态和其他敌人保持原样。脚本不屏蔽台词，短处决时可能听到原始形态的语音。

## 安装

1. 确保游戏已安装 REFramework。
2. 打开 [SasakiShortBreakIssen.lua](./SasakiShortBreakIssen.lua)，点击右上角的 **Download raw file** 下载脚本。
3. 将脚本放入游戏目录下的 `reframework/autorun/`，启动游戏。

## 设置

打开 REFramework 面板，进入 **Script Generated UI**，展开 **佐佐木岩流短处决 (Break Issen)**。可用 **语言 / Language** 切换简体中文和英文。

| 开关 | 作用 |
| --- | --- |
| 启用短处决 | 总开关。关闭后恢复游戏原有的处决选择，保留各部位设置。 |
| 佐佐木 - 头部 | 对异形佐佐木的头部使用短处决。 |
| 佐佐木 - 胸部 | 对异形佐佐木的胸部使用短处决。 |
| 祇王 - 头部 | 对附属个体祇王的头部使用短处决。 |

四个开关默认全部开启。语言和开关设置自动保存到 `reframework/data/SasakiShortBreakIssen.json`。

## 卸载

退出游戏后删除 `reframework/autorun/SasakiShortBreakIssen.lua`。如需清除设置，再删除对应的 JSON 文件。
