-- Onimusha: Way of the Sword | REFramework, TDB 82
-- SaveDataManager.Helper holds two live HashSet<Guid>s. PlayerStatus holds
-- their serialized arrays. Use the graph/stage getters for unboxed IDs:
-- a Guid[] element can be printed, but is boxed and fails HashSet.Contains.
-- Graph AreaX 0/1 = basic / advanced. Enhancement data order differs from
-- the menu: weapon, armour, gauntlet. The four Level bands contain 43/43/24
-- stages in this build. Discover the actual stage boundaries from the data.
-- Do not invoke the helpers' recalcAll, updateParam or setToSaveData from
-- UpdateMotion. On this build recalcAll -> updateParam -> Array.Clear faults
-- in play. Stage full Guid[] buffers and let the game rebuild stats on load.
-- Only Apply writes game data. No file-slot or currency operations.

local CONFIG = "onimusha_save_editor.json"
local EMPTY = "00000000-0000-0000-0000-000000000000"
local SETTINGS = { "中文", "英文" }
local LANGS = { zh = "SimplelifiedChinese", en = "English" }
local ok, options = pcall(json.load_file, CONFIG)
local lang = ok and type(options) == "table" and options.language == "en" and "en" or "zh"
local function tr(zh, en) return lang == "en" and en or zh end
local function check(cond, zh, en)
    if not cond then error(tr(zh, en), 0) end
    return cond
end
local function copy(t)
    local r = {}
    for k, v in pairs(t) do r[k] = v end
    return r
end
local function same(a, b)
    for k, v in pairs(a) do if b[k] ~= v then return false end end
    for k, v in pairs(b) do if a[k] ~= v then return false end end
    return true
end
local function key(id) return id:call("ToString()") end
local function singleton(name) return sdk.get_managed_singleton("app." .. name) end
local function context()
    local sm, pm = singleton("SaveDataManager"), singleton("PlayerManager")
    local player = pm and pm:call("getControllingPlayer")
    local entity = player and player:call("get_CharacterEntity")
    check(sm and entity and not singleton("GameFlowManager"):call("get_IsTitleStable"),
        "请先进入游戏并载入角色。", "Load a character in the game first.")
    check(not sm:call("get_IsAnySaveFunctionRunning") and not sm:call("get_IsSaveCoreSystemRunning")
        and not sm:call("get_IsAutoSaveRunning"), "正在读写存档，请稍后重试。", "Save data is busy. Try again shortly.")
    local data, helper = sm:call("get_UserSaveData"), sm:call("get_Helper")
    local status = data:call("get_PlayerStatus")
    local uid = tostring(data:call("get_UserSystemParam"):get_field("UniqueID"))
    local skill, equip = helper:call("get_SkillTree"), helper:call("get_Enhancement")
    local function part(owner, field, saved)
        return { owner = owner, set = owner:get_field(field),
            saved = function() return status:get_field(saved) end }
    end
    return {
        uid = uid, stamp = table.concat({uid, data:get_address(), status:get_address(),
            entity:get_address(), skill:get_address(), equip:get_address()}, "/"),
        skill = part(skill, "_ActivatedNodes", "ActivatedNodes"),
        equip = part(equip, "_ActivatedStageList", "ActivatedEnhancementStage"),
        setting = singleton("VariousDataManager"):call("get_Setting"),
        growth = equip:call("getPlGrowthData"),
    }
end

local function read_ids(arr)
    local ids = {}
    for i = 0, arr:get_size() - 1 do
        local k = key(arr:get_element(i))
        if k ~= EMPTY then
            check(not ids[k], "发现重复的存档条目。", "Duplicate entry in the save data.")
            ids[k] = true
        end
    end
    return ids
end
local function active(part)
    local size = part.set:call("get_Count")
    if size == 0 then return {} end
    local arr = sdk.create_managed_array("System.Guid", size):add_ref()
    part.set:call("CopyTo(System.Guid[])", arr)
    return read_ids(arr)
end

local text_method = sdk.find_type_definition("via.gui.message"):get_method("get(System.Guid, via.Language)")
local function message(id, language)
    local code = sdk.find_type_definition("via.Language"):get_field(LANGS[language]):get_data(nil)
    local s = text_method:call(nil, id, code) or ""
    return (s:gsub("\r", ""):gsub("<[^>]*>", ""):gsub("　", " "):gsub("%s+$", ""))
end
local function localized(id)
    return { zh = message(id, "zh"), en = message(id, "en") }
end
local function entry_name(row)
    local name = row.name[lang]
    return name ~= "" and name or ("#" .. row.effect)
end

-- Keep only ordinary Lua values in the menu. The second return value contains
-- live Guid values and is used only inside the current UpdateMotion callback.
local function capture(c)
    local m = { stamp = c.stamp, uid = c.uid, base = {}, equipment = {}, trees = { {}, {} },
        ids = { equip = active(c.equip), skill = active(c.skill) } }
    local live = {}
    local function register(id, kind)
        local k = key(id)
        check(k ~= EMPTY and not live[k], "节点或强化阶段编号异常。", "Invalid or duplicate progression ID.")
        local enabled = m.ids[kind][k] == true
        check(c[kind].set:call("Contains(System.Guid)", id) == enabled,
            "无法确认当前解锁状态。", "Unable to verify the current unlock state.")
        live[k] = { id = id, kind = kind }
        m.base[k] = enabled
        return k
    end
    local groups = c.growth:get_field("_BaseGrowthParamData"):get_field("_EnhancementStageDataList")
    local equip_gui = c.setting:call("get_GUIEquipmentEnhanceData")
    for _, index in ipairs({1, 0, 2}) do
        local list = groups:get_element(index):get_field("_EnhancementStageDataList")
        local group = { index = index, rows = {}, ends = {}, effects = {} }
        local last
        for j = 0, list:get_size() - 1 do
            local stage = list:get_element(j)
            local level = stage:call("get_Level")
            if last and last ~= level then group.ends[#group.ends + 1] = j end
            last = level
            group.rows[j + 1] = register(stage:call("get_Guid"), "equip")
            local items, effects = stage:get_field("_EnhancementItem"), {}
            for n = 0, items:get_size() - 1 do
                local effect = items:get_element(n):call("get_Effect")
                effects[#effects + 1] = localized(equip_gui:call("getNameIdFromEffectType", effect))
            end
            group.effects[j + 1] = effects
        end
        check(#group.rows > 0, "强化数据尚未就绪。", "Equipment data is not ready.")
        group.ends[#group.ends + 1] = #group.rows
        m.equipment[#m.equipment + 1] = group
    end
    local gui = c.setting:call("get_SkillTree_GUI")
    local graph = c.setting:call("get_SkillTree_PL000"):get_field("_Nodes")
    for i = 0, graph:get_size() - 1 do
        local node = graph:get_element(i)
        local tree = m.trees[node:call("get_AreaX") + 1]
        if tree then
            local param = c.growth:call("getParam", node:call("get_GrowthParamGuid"))
            local effect = param:call("get_NodeEffect")
            local row = gui:call("getData(app.SkillTreeNodeEnum.EFFECT_Fixed)", effect)
            local story = node:get_field("_StoryId")
            tree[#tree + 1] = {
                key = register(node:call("get_Id"), "skill"), effect = effect,
                x = node:call("get_GridX"), y = node:call("get_GridY"),
                story = story and story:get_size() > 0, fixed = not node:call("get_IsResettable"),
                name = localized(row:call("get_MsgName")), tip = localized(gui:call("getMsgExplain", row)),
            }
        end
    end
    for _, tree in ipairs(m.trees) do
        check(#tree > 0, "能力树尚未就绪。", "Ability tree is not ready.")
        table.sort(tree, function(a, b) return a.x < b.x or (a.x == b.x and a.y < b.y) end)
    end
    m.draft = copy(m.base)
    return m, live
end

local function level(group, states)
    local total, gap = 0, false
    for i, k in ipairs(group.rows) do
        if states[k] then
            total = total + 1
            if total ~= i then gap = true end
        end
    end
    return total, gap
end
local function set_level(m, group, n)
    n = math.min(#group.rows, math.max(0, math.floor(n)))
    for i, k in ipairs(group.rows) do m.draft[k] = i <= n end
end
local function changed(m)
    local delta, total = {}, 0
    for k, value in pairs(m.base) do
        if value ~= m.draft[k] then
            delta[k], total = m.draft[k], total + 1
        end
    end
    return delta, total
end
local function backup_path(uid)
    return "onimusha_save_editor_last_" .. uid .. ".json"
end
local function read_backup(m)
    local success, b = pcall(json.load_file, backup_path(m.uid))
    if not success or type(b) ~= "table" or b.uid ~= m.uid or b.version ~= 1
        or type(b.before) ~= "table" or type(b.after) ~= "table" or not next(b.before) then return nil end
    for k, v in pairs(b.before) do
        if type(v) ~= "boolean" or b.after[k] ~= (not v) or m.base[k] ~= b.after[k] then return nil end
    end
    return b.before
end
local function backup(m, delta)
    local before = {}
    for k in pairs(delta) do before[k] = m.base[k] end
    local path = backup_path(m.uid)
    local b = { version = 1, uid = m.uid, before = before, after = delta }
    local saved = json.dump_file(path, b) and json.load_file(path)
    check(saved and saved.uid == m.uid and type(saved.before) == "table" and type(saved.after) == "table"
        and same(saved.before, before) and same(saved.after, delta),
        "备份写入失败，未应用修改。", "Could not verify the backup. No changes applied.")
end

-- Edit membership only. Normal purchase and refund actions can affect currency,
-- materials and unrelated nodes. Keep every ID outside the requested delta.
local function verify(part, expected)
    check(same(active(part), expected) and same(read_ids(part.saved()), expected),
        "游戏内进度和存档数据不一致。", "The in-game and serialized IDs do not match.")
end
-- Keep game-owned Guid[] references intact. Copying a complete buffer
-- also clears the old tail when stages are removed. Guid[]:Set is a no-op
-- on this build, but System.Array.Copy works in both directions.
local ARRAY_COPY = sdk.find_type_definition("System.Array"):get_method("Copy(System.Array, System.Array, System.Int32)")
local function copy_ids(source, dest)
    assert(ARRAY_COPY and source:get_size() == dest:get_size(), "Invalid Guid[] copy")
    ARRAY_COPY:call(nil, source, dest, source:get_size())
end
local function commit(c, m, live, delta)
    local affected, expected = {}, { equip = copy(m.ids.equip), skill = copy(m.ids.skill) }
    for k, value in pairs(delta) do
        local kind = live[k].kind
        affected[kind] = true
        expected[kind][k] = value or nil
    end
    -- Save the exact order of all IDs for rollback, including unknown entries.
    local previous, staged, written = {}, {}, {}
    for kind in pairs(affected) do
        local part = c[kind]
        local dest = part.saved()
        local size, n = dest:get_size(), 0
        for _ in pairs(expected[kind]) do n = n + 1 end
        check(n <= size, "存档没有足够的条目空间。", "Insufficient save capacity.")
        previous[kind] = sdk.create_managed_array("System.Guid", size):add_ref()
        staged[kind] = sdk.create_managed_array("System.Guid", size):add_ref()
        copy_ids(dest, previous[kind])
        check(same(read_ids(previous[kind]), read_ids(dest)), "存档数据预检失败。", "Save buffer preflight failed.")
    end
    local function membership(states)
        for k in pairs(delta) do
            local entry = live[k]
            local set = c[entry.kind].set
            if set:call("Contains(System.Guid)", entry.id) ~= states[k] then
                local method = states[k] and "Add(System.Guid)" or "Remove(System.Guid)"
                check(set:call(method, entry.id), "修改激活列表失败。", "Failed to change an active ID.")
            end
        end
    end
    backup(m, delta)
    local success, err = pcall(function()
        membership(delta)
        for kind in pairs(affected) do
            local part = c[kind]
            part.set:call("CopyTo(System.Guid[])", staged[kind])
            check(same(read_ids(staged[kind]), expected[kind]), "激活列表校验失败。", "Active IDs failed verification.")
            written[kind] = true
            copy_ids(staged[kind], part.saved())
            verify(part, expected[kind])
        end
    end)
    if not success then
        local restored, reason = pcall(function()
            membership(m.base)
            for kind in pairs(affected) do
                local part = c[kind]
                if written[kind] then copy_ids(previous[kind], part.saved()) end
                assert(same(active(part), m.ids[kind]) and same(read_ids(part.saved()), read_ids(previous[kind])))
            end
        end)
        if not restored then
            log.error("[OnimushaSaveEditor] " .. tostring(err) .. " / " .. tostring(reason))
            error(tr("回滚未通过校验。请勿保存，重新读取之前的游戏存档。",
                "Rollback could not be verified. Reload your previous game save without saving."), 0)
        end
        error(tr("已撤销本次写入。", "Changes rolled back. ") .. tostring(err), 0)
    end
    m.ids = expected
    for k, v in pairs(delta) do m.base[k] = v end
    m.draft = copy(m.base)
end

local model, request, notice, failed
local page, search, filter, sheet = 1, "", 1, 1
local PER_PAGE = 12
-- The upgrade menu and skill effects are separate caches. Reading a changed
-- GUID back does not prove that the currently loaded character has new stats.
local function read_caches(c, current)
    local gui = singleton("GUIManager")
    for i, group in ipairs(current.equipment) do
        local view = gui:call("getEquipmentUpgradeStepData", i - 1)
        if view then
            group.display = view:get_field("CurrentStep")
            if group.display ~= level(group, current.base) then current.pending = true end
        end
    end
    for _, tree in ipairs(current.trees) do
        for _, row in ipairs(tree) do
            local on = c.skill.owner:call("getParam(app.SkillTreeNodeEnum.EFFECT_Fixed)", row.effect)
            if type(on) == "boolean" and on ~= current.base[row.key] then
                row.pending, current.pending = true, true
            end
        end
    end
end
local function process(action)
    local c = context()
    local current, live = capture(c)
    if action == "apply" then
        check(model and model.stamp == current.stamp and same(model.base, current.base)
            and same(model.ids.skill, current.ids.skill) and same(model.ids.equip, current.ids.equip),
            "角色或进度已变化，请重新读取后再编辑。", "Character or progress changed. Refresh before editing.")
        local delta, total = changed(model)
        if total == 0 then return end
        for _, group in ipairs(current.equipment) do
            local _, gap = level(group, model.draft)
            if gap then
                for _, k in ipairs(group.rows) do
                    check(delta[k] == nil, "强化阶段必须连续。", "Upgrades must be consecutive.")
                end
            end
        end
        commit(c, current, live, delta)
        notice = tr("已核对激活列表与待保存数据，尚未写入存档槽。", "Verified in memory. No save slot has been written.")
    else
        notice = nil
    end
    pcall(read_caches, c, current)
    current.undo = read_backup(current)
    model = current
end

-- No polling or repeat writes. All live objects are acquired on the game thread.
re.on_pre_application_entry("UpdateMotion", function()
    if not request then return end
    local action = request
    request, failed = nil, false
    local success, err = pcall(process, action)
    if not success then
        notice, failed = tostring(err), true
        if action == "read" then model = nil end
        log.error("[OnimushaSaveEditor] " .. notice)
    end
end)

local function label(text, id) return text .. "###ose_" .. id end
local function line(text, color)
    imgui.text_colored((text:gsub("%%", "%%%%")), color)
end
local GOLD, GREY, GREEN, RED = 0xff64cdff, 0xffacacac, 0xff86e698, 0xff8080ff
local function group_name(group)
    if group.index == 0 then return tr("刀", "Katana") end
    if group.index == 1 then return tr("装束", "Outfit") end
    return tr("笼手", "Gauntlet")
end
local function state_label(on)
    return on and tr("解锁", "Unlock") or tr("锁定", "Lock")
end
local function edit()
    notice, failed = nil, false
end
local function draw_equipment(m)
    line(tr("按累计段数调整，数字按钮可跳到各阶段末尾。", "Choose a stage count or jump to a tier boundary."), GREY)
    for _, group in ipairs(m.equipment) do
        local id = tostring(group.index)
        local old, gap = level(group, m.base)
        local n = level(group, m.draft)
        imgui.separator()
        local title = group_name(group) .. "    " .. old .. " / " .. #group.rows
        if n ~= old then title = title .. "   →   " .. n end
        if group.display and group.display ~= old then
            title = title .. tr("    游戏菜单仍为 ", "    Game menu still shows ") .. group.display
        end
        line(title, n == old and GREEN or GOLD)
        if gap then
            line(tr("当前强化不连续，调整会从第一段开始重排。", "A gap exists. Editing fills stages from the start."), GOLD)
        end
        imgui.set_next_item_width(235)
        local moved, value = imgui.slider_int("##ose_stage" .. id, n, 0, #group.rows, "%d / " .. #group.rows)
        imgui.same_line()
        if imgui.small_button("-##ose_minus" .. id) then value, moved = n - 1, true end
        imgui.same_line()
        if imgui.small_button("+##ose_plus" .. id) then value, moved = n + 1, true end
        if imgui.small_button("0##ose_min" .. id) then value, moved = 0, true end
        for _, finish in ipairs(group.ends) do
            imgui.same_line()
            if imgui.small_button(finish .. "##ose_end" .. id .. "_" .. finish) then
                value, moved = finish, true
            end
        end
        imgui.same_line()
        if imgui.small_button(label(tr("还原", "Revert"), "revert" .. id)) then
            for _, k in ipairs(group.rows) do m.draft[k] = m.base[k] end
            edit()
        elseif moved then
            set_level(m, group, value)
            edit()
        end
        local effects = group.effects[level(group, m.draft)]
        if effects and imgui.tree_node(label(tr("该段强化效果", "Effects at this stage"), "effects" .. id)) then
            for _, effect in ipairs(effects) do imgui.text(effect[lang]) end
            imgui.tree_pop()
        end
    end
end
local function count_on(tree, states)
    local n = 0
    for _, row in ipairs(tree) do if states[row.key] then n = n + 1 end end
    return n
end
local function draw_tree(m, tree)
    local count = count_on(tree, m.draft)
    line(tr("已选解锁  ", "Unlocked  ") .. count .. " / " .. #tree, GREEN)
    imgui.set_next_item_width(190)
    local typed, input = imgui.input_text(label(tr("搜索", "Search"), "search"), search)
    search = input
    if typed then sheet = 1 end
    imgui.same_line()
    if imgui.small_button(label(tr("清空", "Clear"), "clear")) then search, sheet = "", 1 end
    imgui.set_next_item_width(145)
    local filtered, mode = imgui.combo(label(tr("筛选", "Show"), "filter"), filter,
        tr({"全部", "已解锁", "未解锁", "待修改"}, {"All", "Unlocked", "Locked", "Edited"}))
    if filtered then sheet = 1 end
    filter = mode
    local visible, needle = {}, search:lower()
    for _, row in ipairs(tree) do
        local k = row.key
        if (filter == 1 or (filter == 2 and m.draft[k]) or (filter == 3 and not m.draft[k])
            or (filter == 4 and m.base[k] ~= m.draft[k])) and entry_name(row):lower():find(needle, 1, true) then
            visible[#visible + 1] = row
        end
    end
    if #visible == 0 then
        line(tr("没有匹配的节点。", "No matching abilities."), GREY)
        return
    end
    local pages = math.ceil(#visible / PER_PAGE)
    sheet = math.min(sheet, pages)
    if pages > 1 then
        if imgui.small_button(label(tr("上一页", "Previous"), "prev")) then sheet = math.max(1, sheet - 1) end
        imgui.same_line()
        imgui.text(sheet .. " / " .. pages)
        imgui.same_line()
        if imgui.small_button(label(tr("下一页", "Next"), "next")) then sheet = math.min(pages, sheet + 1) end
    end
    local bulk
    if imgui.small_button(label(tr("解锁全部匹配项", "Unlock all matches"), "bulk_on")) then bulk = true end
    imgui.same_line()
    if imgui.small_button(label(tr("锁定全部匹配项", "Lock all matches"), "bulk_off")) then bulk = false end
    imgui.same_line()
    imgui.text("(" .. #visible .. ")")
    if bulk ~= nil then
        for _, row in ipairs(visible) do
            if bulk or not (row.fixed or row.story) then m.draft[row.key] = bulk end
        end
        edit()
    end
    line(tr("批量锁定跳过剧情节点和原版不可重置的节点。", "Bulk lock skips story and non-resettable abilities."), GREY)
    imgui.separator()
    for i = (sheet - 1) * PER_PAGE + 1, math.min(sheet * PER_PAGE, #visible) do
        local row = visible[i]
        local k = row.key
        local title = entry_name(row)
        if row.pending then title = title .. tr("  [待刷新]", "  [Pending reload]") end
        if row.story then title = title .. tr("  [剧情]", "  [Story]") end
        if row.fixed then title = title .. tr("  [原版不可重置]", "  [Non-resettable]") end
        local pressed, on = imgui.checkbox(label(title, k), m.draft[k])
        if pressed then m.draft[k] = on; edit() end
        if imgui.is_item_hovered(0) and row.tip[lang] ~= "" then
            imgui.begin_tooltip()
            imgui.text(row.tip[lang])
            imgui.end_tooltip()
        end
        if m.base[k] ~= m.draft[k] then
            imgui.same_line()
            line("  " .. state_label(m.draft[k]), GOLD)
        end
    end
end

local function preview(m, delta)
    for _, group in ipairs(m.equipment) do
        local old, n = level(group, m.base), level(group, m.draft)
        if old ~= n then imgui.text(group_name(group) .. "   " .. old .. " → " .. n) end
    end
    for _, tree in ipairs(m.trees) do
        for _, row in ipairs(tree) do
            local v = delta[row.key]
            if v ~= nil then
                imgui.text(state_label(v) .. "   " .. entry_name(row))
            end
        end
    end
end
local function toolbar(m)
    local delta, total = changed(m)
    if total > 0 then
        line(tr("待修改条目  ", "Pending changes  ") .. total, GOLD)
        local warn = false
        for _, tree in ipairs(m.trees) do
            for _, row in ipairs(tree) do
                if delta[row.key] ~= nil and (row.story or row.fixed) then warn = true end
            end
        end
        if warn then
            line(tr("涉及剧情或固定能力，可能影响流程或被剧情重设。", "Story or fixed abilities may affect progression or be reset by the story."), GOLD)
        end
        if imgui.button(label(tr("应用更改", "Apply changes"), "apply")) then request = "apply" end
        imgui.same_line()
        if imgui.button(label(tr("放弃更改", "Discard edits"), "discard")) then
            m.draft = copy(m.base)
            edit()
        end
        if imgui.tree_node(label(tr("核对更改", "Review changes"), "preview")) then
            preview(m, delta)
            imgui.tree_pop()
        end
    else
        if imgui.button(label(tr("重新读取", "Refresh"), "refresh")) then request = "read" end
        if m.undo then
            imgui.same_line()
            if imgui.button(label(tr("撤销上次应用", "Undo last apply"), "undo")) then
                for k, v in pairs(m.undo) do m.draft[k] = v end
                edit()
                notice = tr("已载入上次修改前的值。点击应用后生效。", "Previous values staged. Apply to restore them.")
            end
        end
    end
end
local opened = false
re.on_draw_ui(function()
    if not imgui.tree_node(label(tr("鬼武者存档编辑器", "Onimusha Save Editor"), "root")) then
        opened = false
        return
    end
    if not opened and not request and (not model or (not failed and select(2, changed(model)) == 0)) then
        request = "read"
    end
    opened = true
    imgui.set_next_item_width(135)
    local switched, selection = imgui.combo(label(tr("语言", "Language"), "lang"),
        lang == "zh" and 1 or 2, tr(SETTINGS, {"Chinese", "English"}))
    if switched then
        lang = selection == 2 and "en" or "zh"
        pcall(json.dump_file, CONFIG, {language = lang})
        search, sheet = "", 1
        if not failed then notice = nil end
    end
    if notice then line(notice, failed and RED or GREEN) end
    if request then
        imgui.text(tr("正在处理…", "Working..."))
    elseif model then
        if model.pending then
            line(tr("游戏菜单或能力效果尚未刷新。", "The game menu or ability effects have not refreshed."), GOLD)
        end
        line(tr("应用后请另存到新槽位，再读新档刷新属性。", "After applying, save to a new slot and reload that save to refresh stats."), GOLD)
        line(tr("只调整勾选的节点，不自动补齐前置能力。", "Edits do not grant prerequisites automatically."), GREY)
        toolbar(model)
        imgui.separator()
        imgui.set_next_item_width(185)
        local moved, index = imgui.combo(label(tr("编辑类别", "Category"), "page"), page,
            tr({"装备强化", "基本能力", "强化能力"}, {"Equipment", "Basic abilities", "Enhanced abilities"}))
        if moved then page, search, filter, sheet = index, "", 1, 1 end
        if page == 1 then draw_equipment(model) else draw_tree(model, model.trees[page - 1]) end
    elseif imgui.button(label(tr("读取当前存档", "Read current save"), "read")) then
        request = "read"
    end
    imgui.tree_pop()
end)
