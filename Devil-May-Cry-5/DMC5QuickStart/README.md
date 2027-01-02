# 快速启动（Skip Logo Quick Start Void）

跳过《鬼泣 5》启动时的 Logo 和标题按键提示。启动目标可选初始界面、主菜单或训练场。游戏仍会加载存档并检查资源。

## 安装

1. 确保《鬼泣 5》已安装 REFramework。
2. 打开 [DMC5QuickStart.lua](./DMC5QuickStart.lua)，点击 **Download raw file**，将脚本放入游戏目录下的 `reframework/autorun/`。
3. 将 [fonts](./fonts/) 中的 [中文字体](./fonts/DMC5QuickStart-CN.otf) 和 [字体许可](./fonts/DMC5QuickStart-CN.LICENSE.txt) 放入 `reframework/fonts/`。
4. 启动游戏，打开 REFramework 的 **Script Generated UI**，展开 **DMC5 - Quick Start**。

菜单默认显示英文，在 **Language** 中选择 **Chinese** 即可切换为简体中文。语言和参数自动保存在 `reframework/data/DMC5QuickStart.json`，与其他脚本互不影响。

## 启动目标

在 **Start at（启动位置）** 中选择目标，下次启动游戏时生效。

| 目标 | 行为 |
| --- | --- |
| Initial Menu（默认） | 停在初始界面，由游戏决定显示本篇还是维吉尔。 |
| Main Menu | 直接加载共用主菜单。 |
| The Void | 通过游戏的快捷入口进入训练流程。 |

选择 **The Void** 后可设置停靠位置。

- **Enter The Void** 为默认选项，直接加载训练场。
- **Character Select** 停在游戏的角色选择界面，保留原生光标和选人操作。
- **Training Setup** 停在训练前的自定义界面，方便调整装备。

直接进入和自定义界面可以指定尼禄、但丁、V 或维吉尔。若模式未解锁、所需存档不可用，或进入训练场可能影响已有的剧情或血宫续玩记录，脚本会保留游戏的启动界面供你处理。

## 卸载

移除该脚本和对应的字体文件即可。若想清除设置，再删除对应的 JSON 配置文件。
