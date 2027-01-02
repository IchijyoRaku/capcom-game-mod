# 但丁皇家护卫（Dante Royal Guard）

分别调整但丁皇家护卫的完美防御与完美释放判定。两种判定可独立于动作时长持续，还能调整防御范围和愤怒槽获取量。

## 安装

1. 确保《鬼泣 5》已安装 REFramework。
2. 打开 [DanteRoyalGuard.lua](./DanteRoyalGuard.lua)，点击 **Download raw file**，将脚本放入游戏目录下的 `reframework/autorun/`。
3. 将 [fonts](./fonts/) 中的 [中文字体](./fonts/DanteRoyalGuard-CN.otf) 和 [字体许可](./fonts/DanteRoyalGuard-CN.LICENSE.txt) 放入 `reframework/fonts/`。
4. 启动游戏，打开 REFramework 的 **Script Generated UI**，展开 **Dante - Royal Guard**。

菜单默认显示英文，在 **Language** 中选择 **Chinese** 即可切换为简体中文。语言和参数自动保存在 `reframework/data/DanteRoyalGuard.json`，与其他脚本互不影响。

## 判定设置

- 完美防御与完美释放分别设置为 5～120 帧，默认均为 24 帧。
- 每项都有独立的「动作结束后保留判定」开关，默认开启。关闭后，判定最迟在对应动作结束时终止。
- 「防御所有攻击」默认开启，允许防御和释放应对通常不可防御的攻击。

## 愤怒槽

勾选「调整愤怒槽获取量」后可选择模式。默认关闭，消耗量不变。

| 模式 | 作用 | 范围 | 默认值 |
| --- | --- | --- | --- |
| 保底模式 | 每次增加至少指定格数，原本高于保底值的增量不变。 | 1～10 格 | 1 格 |
| 倍率模式 | 将原本的增量乘以指定倍率。 | 1～10 倍 | 2 倍 |

格数以满级愤怒槽的十格为基准，上限沿用游戏设定。**恢复默认** 使用脚本预设，**恢复原版** 关闭额外效果并把两项判定调回 5 帧。

## 卸载

移除该脚本和对应的字体文件即可。若想清除设置，再删除对应的 JSON 配置文件。
