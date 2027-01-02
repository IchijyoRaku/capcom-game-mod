-- 鬼泣 5 / 维吉尔次元斩，REFramework TDB 67
-- ref-skill-cli 记录 updateChargeAttackS00Cancel：蓄力参数中的 ChargeFrame 是蓄力时间。
-- 完美松键由轨道 JudgeMentCutJR 决定，实测地面起手 4 帧、空中起手 6 帧，续斩也有差异。
-- 地空两棵动作分支都通过 JudgementCutJR_MaxCountCondition 比较当前次数和 Count (3)，
-- 达到上限才走 MAX 收招。保留原生计数、重置和奖励逻辑。
-- 次元斩由独立攻击体分段命中。通过 DamageInfo 的 AttackOwnerHitController 确认归属，
-- 只缩放本次伤害，避免改写共享 AttackUserData 或影响次元斩·绝。
if reframework:get_game_name() ~= "dmc5" then return end

local CONFIG = "VergilJudgementCut.json"
local ORIGINAL, MAX_FRAMES = 4, 120
local DEFAULT_FRAMES, DEFAULT_CUTS, DEFAULT_DAMAGE = 30, 30, 1.0
local function limits(n, low, high, scale)
    n = math.min(high, math.max(low, tonumber(n) or low))
    return math.floor(n * scale + 0.5) / scale
end

local ok, saved = pcall(json.load_file, CONFIG)
if not ok or type(saved) ~= "table" then saved = {} end
local cfg = {
    language = saved.language == "zh" and "zh" or "en",
    frames = math.floor(limits(tonumber(saved.frames) or DEFAULT_FRAMES, ORIGINAL, MAX_FRAMES, 1)),
    maxCuts = math.floor(limits(tonumber(saved.maxCuts) or DEFAULT_CUTS, 3, 99, 1)),
    damage = limits(tonumber(saved.damage) or DEFAULT_DAMAGE, 1, 5, 10)
}
local dirty = false
local function save()
    if not dirty then return end
    local success, result = pcall(json.dump_file, CONFIG, cfg)
    if success and result ~= false then
        dirty = false
    else
        log.error("[VergilJudgementCut] Could not save " .. CONFIG)
    end
end

local vergil = sdk.find_type_definition("app.PlayerVergilPL")
local condition = sdk.find_type_definition("app.fsm2.player.pl0800.JudgementCutJR_MaxCountCondition")
local hits = sdk.find_type_definition("app.HitController")
local ids = sdk.find_type_definition("app.AttackUserData.AttackIdEnum")
local attackS = sdk.find_type_definition("app.PadInput"):get_field("AttackS"):get_data(nil)
local cutIDs = {}
for _, variant in ipairs({"", "DT_", "Just_"}) do
    for index = 0, 2 do
        local name = string.format("Vergil_Yamato_%sJudgementCut_%02d_Loop", variant, index)
        cutIDs[ids:get_field(name):get_data(nil)] = true
    end
end

local function manual(p)
    return p and p:call("get_isManuallyControlled()")
end

-- 以原生窗口的首帧为零点，按游戏帧推进。只延长同一次按住后的松键，
-- 不缩短较长的原版窗口，也不把剩余时间带到下一次按键。
local owner, wasOpen, elapsed = nil, false, nil
local function resetWindow()
    owner, wasOpen, elapsed = nil, false, nil
end

local function beforeCancel(args)
    if cfg.frames == ORIGINAL then return end
    local p = sdk.to_managed_object(args[2])
    if not manual(p) then return end
    local track = p:call("get_vergilTrack()")
    local pad = p:call("get_padInput()")
    if not track or not pad then resetWindow() return end
    local id = p:get_address()
    if id ~= owner then
        resetWindow()
        owner = id
    end

    local open = track.JudgeMentCutJR
    if open and not wasOpen then
        elapsed = 0
    elseif elapsed then
        elapsed = elapsed + math.max(0, p:call("get_deltaTime()"))
        if elapsed >= cfg.frames then elapsed = nil end
    end
    wasOpen = open
    if not elapsed then return end

    if (pad:call("get_buttonReleaseFlags()") & attackS) ~= 0 then
        elapsed = nil
        if not open then
            thread.get_hook_storage().jcTrack = track
            track:set_field("JudgeMentCutJR", true)
        end
    elseif (pad:call("get_buttonOnFlags()") & attackS) == 0 then
        elapsed = nil
    end
end

local function afterCancel(ret)
    local track = thread.get_hook_storage().jcTrack
    if track then track:set_field("JudgeMentCutJR", false) end
    return ret
end

-- 只在原生条件求值时替换上限，退出时还原该节点。
local function beforeMax(args)
    if cfg.maxCuts == 3 then return end
    local node = sdk.to_managed_object(args[2])
    if not node or not manual(node:call("get_cachedVergil()")) then return end
    local h = thread.get_hook_storage()
    h.jcNode, h.jcCount = node, node.Count
    node:set_field("Count", cfg.maxCuts)
end

local function afterMax(ret)
    local h = thread.get_hook_storage()
    if h.jcNode then h.jcNode:set_field("Count", h.jcCount) end
    return ret
end

local function beforeDamage(args)
    if cfg.damage == 1 then return end
    local info = sdk.to_managed_object(args[3])
    local data = info and info:call("get_AttackUserData()")
    if not data or not cutIDs[data.AttackID] then return end
    local controller = info:call("get_AttackOwnerHitController()")
    local p = controller and controller:call("get_cachedCharacter()")
    if p and p:get_type_definition():get_full_name() == "app.PlayerVergilPL" and manual(p) then
        thread.get_hook_storage().jcDamage = info
    end
end

local function afterDamage(ret)
    local info = thread.get_hook_storage().jcDamage
    if info and info.Damage > 0 then
        info:set_field("Damage", info.Damage * cfg.damage)
    end
    return ret
end

sdk.hook(vergil:get_method("updateChargeAttackS00Cancel()"), beforeCancel, afterCancel, true)
sdk.hook(condition:get_method("evaluate(via.behaviortree.ConditionArg)"), beforeMax, afterMax, true)
sdk.hook(hits:get_method("calcDamageValue(app.HitController.DamageInfo)"), beforeDamage, afterDamage, true)

-- 独立字体只包含本菜单所需的字形。未安装时沿用 REFramework 当前字体。
local fontOK, font = pcall(imgui.load_font, "VergilJudgementCut-CN.otf", 18,
    {0x20, 0x7E, 0x3000, 0x303F, 0x4E00, 0x9FFF, 0xFF00, 0xFFEF, 0})
local function drawMenu(zh)
    if not imgui.tree_node((zh and "维吉尔 - 次元斩" or "Vergil - Judgement Cut") .. "###VergilJudgementCut") then return end
    local switched, lang = imgui.combo(zh and "语言" or "Language", zh and 2 or 1,
        {"English", zh and "简体中文" or "Chinese"})
    if switched then
        cfg.language = lang == 2 and "zh" or "en"
        dirty = true
    end
    imgui.separator()
    local changed, n = imgui.slider_int(zh and "完美判定（帧）" or "Perfect window (frames)",
        cfg.frames, ORIGINAL, MAX_FRAMES)
    local active = imgui.is_item_active()
    if changed then
        cfg.frames = math.floor(limits(n, ORIGINAL, MAX_FRAMES, 1))
        resetWindow()
        dirty = true
    end
    imgui.text(zh and "设为 4 帧时使用原版判定。原本更长的判定不会缩短。"
        or "4 = original timing. Longer native windows are preserved.")
    changed, n = imgui.slider_int(zh and "连续完美次元斩上限" or "Max consecutive perfect cuts",
        cfg.maxCuts, 3, 99)
    active = imgui.is_item_active() or active
    if changed then
        cfg.maxCuts = math.floor(limits(n, 3, 99, 1))
        dirty = true
    end
    changed, n = imgui.slider_float(zh and "伤害倍率" or "Damage multiplier", cfg.damage, 1.0, 5.0, "%.1fx")
    active = imgui.is_item_active() or active
    if changed then
        cfg.damage = limits(n, 1, 5, 10)
        dirty = true
    end
    if imgui.button(zh and "恢复默认" or "Reset defaults") then
        cfg.frames, cfg.maxCuts, cfg.damage = DEFAULT_FRAMES, DEFAULT_CUTS, DEFAULT_DAMAGE
        resetWindow()
        dirty = true
    end
    imgui.same_line()
    if imgui.button(zh and "恢复原版" or "Restore original") then
        cfg.frames, cfg.maxCuts, cfg.damage = ORIGINAL, 3, 1.0
        resetWindow()
        dirty = true
    end
    if not active then save() end
    imgui.tree_pop()
end

re.on_draw_ui(function()
    local zh = cfg.language == "zh"
    local useFont = zh and fontOK and font
    if useFont then imgui.push_font(font) end
    drawMenu(zh)
    if useFont then imgui.pop_font() end
end)
re.on_config_save(save)
re.on_script_reset(save)
