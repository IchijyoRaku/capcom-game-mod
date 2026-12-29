# 源义经鬼化部件显隐（Yoshitsune Oni Fades）

修复退出鬼化时整套铠甲突然消失的问题，也能让蓄力攻击后的手甲、受身后的腿甲平滑淡出。完整鬼化和局部动作的时间可以分别调整。

本脚本经原作者 SLEEP 书面许可，基于 [Yoshitsune Oni Armour](https://www.nexusmods.com/onimushawayofthesword/mods/279) 的过渡代码改编。原代码版权归 SLEEP 所有。可单独使用，也可与[源义经鬼化特效](../YoshitsuneOniAura/)搭配。

## 安装

1. 为《鬼武者》安装 [REFramework](https://www.nexusmods.com/onimushawayofthesword/mods/54)。
2. 打开 [yoshitsune_oni_fades.lua](./yoshitsune_oni_fades.lua)，点击 **Download raw file** 下载脚本。
3. 将脚本放入游戏目录下的 `reframework/autorun/`，启动游戏。
4. 如果原铠甲脚本中有 **Smooth Awakening**，请关闭该选项，避免两个脚本同时控制显隐。然后在 **Script Generated UI → 源义经鬼化渐变** 中勾选 **启用鬼化渐变**。

## 设置

首次运行时会尝试从 `yoshitsune_oni_armour.json` 导入旧设置。下表为没有旧设置时的默认值。菜单支持简体中文和英文。

| 选项 | 默认值 | 作用 |
| --- | ---: | --- |
| 进入鬼化渐显 | 0 毫秒 | 进入完整鬼化时立即显示铠甲。调大可让铠甲逐渐显现。 |
| 退出鬼化渐隐 | 600 毫秒 | 时间越长，铠甲越早开始淡出，以便在游戏隐藏模型前完成。 |
| 手部显示上限 / 腿部显示上限 | 各 0 毫秒 | 0 表示跟随游戏动作。设为正值可以限制部件从出现到开始淡出的最长时间。 |
| 手部渐隐 / 腿部渐隐 | 各 240 毫秒 | 分别控制手甲和腿甲淡出所需的时间。设为 0 会立即消失。 |

如果鬼气已经散去，手甲或腿甲还在，先给对应部位设置一个显示上限，再逐步调小。调得过短会让部件在蓄力或受身途中消失。修改从下一次动作起生效。

设置自动保存到 `reframework/data/yoshitsune_oni_fades.json`。

## 卸载

退出游戏后删除 `reframework/autorun/yoshitsune_oni_fades.lua`。如需清除设置，再删除对应的 JSON 文件。
