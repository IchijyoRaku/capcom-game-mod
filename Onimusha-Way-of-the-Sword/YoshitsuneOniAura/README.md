# 源义经鬼化特效（Yoshitsune Oni Aura）

让主角在鬼化时使用源义经第三阶段的鬼气、变身爆发、刀身附魔和暗红色挥刀轨迹。常态和鬼化各有一套独立设置，默认只在鬼化时启用。

这是对 SLEEP 的 [Yoshitsune Oni Armour](https://www.nexusmods.com/onimushawayofthesword/mods/279) 的特效增强。想让铠甲和手脚在动作结束时平滑消失，可搭配[部件显隐脚本](../YoshitsuneOniFades/)。

## 安装

1. 为《鬼武者》安装 [REFramework](https://www.nexusmods.com/onimushawayofthesword/mods/54)。
2. 打开 [yoshitsune_oni_aura.lua](./yoshitsune_oni_aura.lua)，点击 **Download raw file** 下载脚本。
3. 将脚本放入游戏目录下的 `reframework/autorun/`，启动游戏。

## 设置

打开 REFramework 面板，进入 **Script Generated UI → 源义经鬼化特效**。可在 **语言** 中切换简体中文和英文。

| 选项 | 用法 |
| --- | --- |
| 鬼化 / 常态 | 分别控制头部、面具口部、胸口、双肩、双臂和双腿。想在常态显示特效，先勾选 **启用常态特效**。 |
| 面具和胸口同步出现 | 跳过原过场中的延迟，让这两处鬼气和肩部、腿部同时出现。 |
| 进入鬼化时爆发 | 变身时播放冲击波和气焰，去除地面裂纹和碎石。 |
| 源义经刀身附魔 / 暗红挥刀轨迹 | 可分别替换刀身和刀轨，也可各自保留原版效果。常态下还可选 **仅气焰时附魔**。 |
| 刀身附魔位置 | 按毫米微调三个轴。Z 轴默认 −92 毫米，负值靠近刀柄，正值靠近刀尖。 |
| 鬼化配色 | **明亮鬼化金** 只调整身体和爆发，保留刀身和刀轨的配色。环境光照强度默认 10%，调到 0% 可关闭照明。 |

设置自动保存到 `reframework/data/yoshitsune_oni_aura.json`。

## 卸载

退出游戏后删除 `reframework/autorun/yoshitsune_oni_aura.lua`。如需清除设置，再删除对应的 JSON 文件。
