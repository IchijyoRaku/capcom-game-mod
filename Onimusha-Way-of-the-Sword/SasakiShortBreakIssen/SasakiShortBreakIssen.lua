-- 佐佐木岩流（异形）头、胸和祇王头部的短处决，可分部位开关。
-- EnemyNameData 确认 EM503_00。核对 Em503CharacterUnique 的两个选择函数后可知，
-- 正式战首次处决会同时按部位选择配对动作和伤害表。两处都走普通分支，
-- 不写 Em503ContextUnique 的已处决标记。目标 2（祇王）由动作 71 切换至 72，
-- 让 cBlockIssenSubUnit 自行通知附属个体进入普通受击状态。
-- 动作是 PATTERN_BLOCK_ISSEN_Fixed，和 CameraWorkID、部位破坏索引不同。

local tag = "[SasakiShortBreakIssen] "
local configPath = "SasakiShortBreakIssen.json"
local saved = fs.read(configPath)
local config = saved and saved ~= "" and json.load_string(saved)
if type(config) ~= "table" then config = {} end
local settings = {
    language = config.language == "en" and "en" or "zh",
    enabled = config.enabled ~= false,
    head = config.head ~= false,
    chest = config.chest ~= false,
    gioHead = config.gioHead ~= false,
}

local languages = { zh = "简体中文", en = "English" }
local labels = {
    zh = {
        title = "佐佐木岩流短处决 (Break Issen)",
        enabled = "启用短处决",
        head = "佐佐木 - 头部",
        chest = "佐佐木 - 胸部",
        gioHead = "祇王 - 头部",
    },
    en = {
        title = "Sasaki Short Break Issen",
        enabled = "Enabled",
        head = "Sasaki - Head",
        chest = "Sasaki - Chest",
        gioHead = "Gio - Head",
    },
}

local enemy = sdk.find_type_definition("app.Em503CharacterUnique")
local result = sdk.find_type_definition("app.cSearchedGrappleInfo")
local selectAction = enemy and enemy:get_method("getBlockIssenGrappleTable(System.Int32)")
local selectDamage = enemy and enemy:get_method(
    "isEnableBlockIssenDamageDataUnique(app.user_data.BlockIssenTargetParam.PARTS_CONDITION)")
local getMode = enemy and enemy:get_method("get_CurrentMode()")
local setPattern = result and result:get_method("setGrapplePattern(System.Int32, System.Int32)")

local function enum(typeName, name)
    local t = sdk.find_type_definition(typeName)
    local field = t and t:get_field(name)
    return field and field:get_data(nil)
end

local monstrous = enum("app.Em503Mode.TYPE_Fixed", "MONSTROUS")
local blockIssen = enum("app.GrappleTableDef.GRAPPLE_TYPE_Fixed", "BLOCK_ISSEN")
local condition = "app.user_data.BlockIssenTargetParam.PARTS_CONDITION"
local subUnitDamage = enum(condition, "UNIQUE_1")
local headDamage = enum(condition, "UNIQUE_2")
local bodyDamage = enum(condition, "UNIQUE_3")
local normalDamage = enum(condition, "NONE")
if not (selectAction and selectDamage and getMode and setPattern and monstrous and blockIssen
    and subUnitDamage and headDamage and bodyDamage and normalDamage) then
    log.error(tag .. "缺少处决方法或枚举，未启用。")
    return
end

local pattern = {}
for key in ("ABCDEFGHIJKL"):gmatch(".") do
    pattern[key] = enum("app.GrappleTableDef.PATTERN_BLOCK_ISSEN_Fixed", "PATTERN_" .. key)
    if not pattern[key] then
        log.error(tag .. "缺少处决动作 PATTERN_" .. key .. "，未启用。")
        return
    end
end

-- 目标编号和伤害条件顺序不同。动作和伤害共用同一部位的设置。
local parts = {
    [0] = {
        key = "head", condition = headDamage,
        short = { [pattern.A] = pattern.B, [pattern.G] = pattern.H },
    },
    [1] = {
        key = "chest", condition = bodyDamage,
        short = { [pattern.C] = pattern.D, [pattern.I] = pattern.J },
    },
    [2] = {
        key = "gioHead", condition = subUnitDamage,
        short = { [pattern.E] = pattern.F, [pattern.K] = pattern.L },
    },
}
local damageParts = {}
for _, part in pairs(parts) do
    damageParts[part.condition] = part
end

local function useShort(part, args)
    if not part or not settings[part.key] then return false end
    local actor = sdk.to_managed_object(args[2])
    return actor and getMode:call(actor) == monstrous
end

local function beforeAction(args)
    if not settings.enabled then return end
    local part = parts[sdk.to_int64(args[3]) & 0xffffffff]
    if useShort(part, args) then
        thread.get_hook_storage().part = part
    end
end

local function afterAction(retval)
    local part = thread.get_hook_storage().part
    if not part then return retval end

    local info = sdk.to_managed_object(retval)
    local flows = info and info:call("get_GrappleInfos()")
    if not flows or flows:get_size() ~= 1 then return retval end
    local flow = flows:get_element(0)
    if not flow or flow:call("get_Type()") ~= blockIssen then return retval end

    local short = part.short[flow:call("get_PatternFixedId()")]
    if short then
        -- 原生方法的参数依次是动作编号、流程下标。双方共用这次查询结果。
        setPattern:call(info, short, 0)
        log.info(tag .. labels[settings.language][part.key] .. " -> " .. short)
    end
    return retval
end

local function beforeDamage(args)
    if not settings.enabled then return end
    local part = damageParts[sdk.to_int64(args[3]) & 0xffffffff]
    if useShort(part, args) then
        -- 只让首次专用条件不成立，原生查表继续处理部位破坏和普通伤害。
        args[3] = sdk.to_ptr(normalDamage)
    end
end

sdk.hook(selectAction, beforeAction, afterAction)
sdk.hook(selectDamage, beforeDamage, function(retval) return retval end)

local function checkbox(key)
    local label = labels[settings.language][key]
    local changed, value = imgui.checkbox(label .. "###" .. key, settings[key])
    if changed then settings[key] = value end
    return changed
end

re.on_draw_ui(function()
    -- 固定控件 ID，切换语言时保留折叠状态。
    local title = labels[settings.language].title
    if not imgui.tree_node(title .. "###SasakiShortBreakIssen") then return end
    local changed, language = imgui.combo("语言 / Language", settings.language, languages)
    if changed then settings.language = language end
    if checkbox("enabled") then changed = true end
    for target = 0, 2 do
        if checkbox(parts[target].key) then changed = true end
    end
    imgui.tree_pop()

    if changed and not json.dump_file(configPath, settings) then
        log.error(tag .. "保存开关状态失败。")
    end
end)

log.info(tag .. "总开关=" .. tostring(settings.enabled))
