# 鬼武者存档编辑器（Onimusha Save Editor）

调整当前角色的装束、刀和笼手强化进度，解锁或锁定基本能力与强化能力节点。支持按名称搜索、筛选、批量编辑和修改预览。

**请先备份原存档。** 脚本修改当前载入的角色数据。应用后请在游戏内另存到新槽位，再读取新存档，让属性和菜单显示刷新。

## 安装

1. 为《鬼武者》安装 [REFramework](https://www.nexusmods.com/onimushawayofthesword/mods/54)。
2. 打开 [onimusha_save_editor.lua](./onimusha_save_editor.lua)，点击 **Download raw file** 下载脚本。
3. 将脚本放入游戏目录下的 `reframework/autorun/`，启动游戏。

## 使用

1. 载入角色，等游戏读写存档结束。打开 REFramework 面板，进入 **Script Generated UI → 鬼武者存档编辑器**。菜单支持简体中文和英文。
2. 在 **编辑类别** 中选择装备或能力。装备可按段微调或跳到强化等级分界点。能力可逐项勾选，也可对所有匹配搜索和筛选条件的节点批量操作。
3. 展开 **核对更改**，确认后点击 **应用更改**。如果还没应用，可以点击 **放弃更改**。
4. 在游戏中**另存到新槽位并重新读档**。确认属性、装备和能力正常后再继续游玩。

脚本不会自动补齐前置能力。批量锁定会跳过剧情节点和原版不可重置的节点，手动修改这些节点可能影响剧情进度。

## 撤销上次应用

当上次修改的条目仍与应用后的状态一致时，菜单会显示 **撤销上次应用**。点击后，原值会进入待修改列表。核对后再次点击 **应用更改** 才会恢复这些条目。

`reframework/data/onimusha_save_editor_last_<uid>.json` 只记录该角色上一次修改的条目，不能代替完整存档备份。

## 卸载

退出游戏后删除 `reframework/autorun/onimusha_save_editor.lua`。如需清除语言设置，可删除 `reframework/data/onimusha_save_editor.json`。卸载脚本不会撤销已经存入游戏槽位的修改。
