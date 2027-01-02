-- 鬼泣 5 / 但丁皇家护卫，REFramework TDB 67
-- ref-skill-cli 实测：RG_Block.Start -> Loop -> Return，松键会清空原生计时器。
-- HitController.checkGuard 先检查 tempStatus.prevData 的 Guard 位。必须在角色更新中
-- 用 add 逐帧申请，让原生 swap 在下一次碰撞前提交。guardCheck 另检查按键、动作标签及 royalBlockTimer。只在判定期间补齐条件。
-- RG_[Air]Release.Reception 的 RoyalRelease 约 5 帧，随后仅剩 GuardRelease。
-- setDamageHit 检查接招标签及轨道，成功时写 Release=Royal 并给伤害包加 0x200。
-- Reception 结束后不再有自动转场，需请求地面/空中 Royal 节点。原生
-- RoyalGuardReleaseAction.start 负责计算威力并重置 Release，保留其原生结算。
-- addRoyalGauge(Single, Boolean) 统一处理增减和封顶。满级 30000 点共 10 格，
-- 低等级上限为 12000/21000，仍按满级的每格 3000 点计算。
if reframework:get_game_name() ~= "dmc5" then return end

local CONFIG = "DanteRoyalGuard.json"
local MIN_FRAMES, MAX_FRAMES, DEFAULT_FRAMES = 5, 120, 24
local function clamp(value)
    return math.max(MIN_FRAMES, math.min(MAX_FRAMES, math.floor(tonumber(value) or DEFAULT_FRAMES)))
end

local function gaugeAmount(value, multiplier)
    local scale = multiplier and 10 or 1
    local n = tonumber(value) or (multiplier and 2 or 1)
    return math.floor(math.max(1, math.min(10, n)) * scale + 0.5) / scale
end

local ok, saved = pcall(json.load_file, CONFIG)
if not ok or type(saved) ~= "table" then saved = {} end
local cfg = {
    language = saved.language == "zh" and "zh" or "en",
    frames = clamp(saved.frames), -- 兼容第一版
    release = clamp(saved.release),
    keepBlock = saved.keepBlock ~= false,
    keepRelease = saved.keepRelease ~= false,
    allAttacks = saved.allAttacks ~= false,
    gaugeEnabled = saved.gaugeEnabled == true,
    gaugeMode = saved.gaugeMode == 2 and 2 or 1,
    gaugeMinimum = math.floor(gaugeAmount(saved.gaugeMinimum, false)),
    gaugeMultiplier = gaugeAmount(saved.gaugeMultiplier, true),
}
local dirty = false
local function save()
    if not dirty then return end
    local success, result = pcall(json.dump_file, CONFIG, cfg)
    if success and result ~= false then
        dirty = false
    else
        log.error("[DanteRoyalGuard] Could not save " .. CONFIG)
    end
end

local function constant(typeName, field)
    return sdk.find_type_definition(typeName):get_field(field):get_data(nil)
end
local ctrlName = "app.player.pl0100.RoyalGuardController"
local ctrlType = sdk.find_type_definition(ctrlName)
local danteType = sdk.find_type_definition("app.PlayerDante")
local TEMP_GUARD = constant("app.character.Character.TempStatus", "Guard")
local trackType = sdk.find_type_definition("app.player.pl0100.DanteRoyalGuardTrack")
local RG = constant("app.PlayerDante.StyleType", "RoyalGuard")
local STYLE = constant("app.PadInput", "Style")
local ROYAL = constant(ctrlName .. ".ReleaseType", "Royal")
local NORMAL = constant(ctrlName .. ".ReleaseType", "Normal")
local GUARD = constant("app.HitController.GuardTypeEnum", "Guard")
-- 来自 guardCheck / setDamageHit 的第 0 层 FSM 标签哈希，已在实机比对。
local BLOCK_TAG, RELEASE_TAG = 0x74b2fecd, 0xfa095f18
local isTag = danteType:get_method("isTag(System.UInt32, System.UInt32)")
local setAction = danteType:get_method("setActionFullName(System.String, System.UInt32, System.Single, System.Single, via.motion.InterpolationMode, via.motion.InterpolationCurve, System.Boolean, System.Boolean, System.Boolean, app.GameModel.ActionPriority)")
local setTimer = ctrlType:get_method("set_royalBlockTimer(System.Single)")
local GAUGE_UNIT = ctrlType:get_field("MAX_ROYALGAUGE"):get_data(nil) / 10
-- TDB 67 下直接挂 addRoyalGauge 可能跳到异常分支。已确认该函数的调用点
-- 都在 guardCheck 和 RoyalGuardController.update 内，分别按每次调用前后的差值处理。
local function startGauge(ctrl)
    if not ctrl then return end
    local h = thread.get_hook_storage()
    h.gaugeCtrl = ctrl
    h.gaugeBefore = ctrl:call("get_currentRoyalGauge()")
end

local function finishGauge(ret)
    if not cfg.gaugeEnabled then return ret end
    local h = thread.get_hook_storage()
    local ctrl = h.gaugeCtrl
    if not ctrl then return ret end
    local current = ctrl:call("get_currentRoyalGauge()")
    local gain = current - h.gaugeBefore
    if gain <= 0 then return ret end
    local p = ctrl:call("get_cachedDante()")
    if not p or p:get_field("IsEnemyDante") or not p:call("get_isManuallyControlled()") then return ret end

    local adjusted = cfg.gaugeMode == 1 and math.max(gain, cfg.gaugeMinimum * GAUGE_UNIT)
        or gain * cfg.gaugeMultiplier
    local target = math.min(ctrl:call("get_maxRoyalGauge()"), h.gaugeBefore + adjusted)
    if target > current then ctrl:call("set_currentRoyalGauge(System.Single)", target + 0.0) end
    return ret
end

local function isPlayer(p)
    return p and not p:get_field("IsEnemyDante") and p:call("get_isManuallyControlled()")
        and p:call("get_currentStyle()") == RG and not p:call("isDead()")
end

local state = {}
local function reset()
    state = { left = 0, prev = "", last = "-" }
end
reset()

local function enter(s, kind, frames)
    s.kind, s.left = kind, frames
end

-- 只认实际进入的动作，不把被取消的输入、皇家反击或普通释放误认成防御。
local function advance(s, action, dt)
    s.left = math.max(0, s.left - dt)
    local reception = action == "RoyalGuard.RG_Release.Reception"
        or action == "RoyalGuard.RG_AirRelease.Reception"
    local start = action == "RoyalGuard.RG_Block.Start" or action == "RoyalGuard.RG_AirBlock.Start"
        or (action:match("^RoyalGuard%.RG_%w*Block%.Loop$") and not s.prev:match("^RoyalGuard%.RG_%w*Block%."))
    if action ~= s.prev then
        if reception then
            enter(s, "Release", (cfg.keepRelease or cfg.allAttacks or cfg.release > MIN_FRAMES) and cfg.release or 0)
        elseif start then
            enter(s, "Block", (cfg.keepBlock or cfg.allAttacks or cfg.frames > MIN_FRAMES) and cfg.frames or 0)
        elseif action:find("RoyalGuard.RG_DevilCounter", 1, true) == 1
            or action:match("^RoyalGuard%.RG_%w*Release%.Royal$") then
            s.left = 0
        end
    end
    if s.kind == "Release" and not cfg.keepRelease and not reception then s.left = 0 end
    if s.kind == "Block" and not cfg.keepBlock and not action:match("^RoyalGuard%.RG_%w*Block%.") then
        s.left = 0
    end
    s.prev = action
end

-- 不调用 swap，它会连带提交并清空角色的其他临时状态。窗口到期停止续写，
-- 额外的一帧 prevData 仍须经过下方 playerFor 的时间、风格、按键及动作检查。
local function refresh(p)
    state.track = nil
    if state.left <= 0 then return end
    if state.kind == "Block" and cfg.keepBlock then
        local status = p:call("get_tempStatus()")
        if status then status:call("add(System.UInt64)", TEMP_GUARD) end
    elseif state.kind == "Release" then
        local track = p:call("get_royalGuardTrack()")
        if track then
            state.track = track:get_address()
            track:set_field("RoyalRelease", true)
        end
    end
end

-- 轨道的 updateInitialize 每帧会清除三个布尔值。只给当前玩家续写完美释放，
-- 不能提前赋值给 Release，后者决定普通释放的伤害和能量结算。
local function beforeClear(args)
    if state.left <= 0 or not state.track then return end
    local t = sdk.to_managed_object(args[2])
    if t and t:get_address() == state.track then thread.get_hook_storage().rg = t end
end

local function afterClear(ret)
    local t = thread.get_hook_storage().rg
    if t and state.left > 0 and t:get_address() == state.track then
        t:set_field("RoyalRelease", true)
    end
    return ret
end

local function update(args)
    local ctrl = sdk.to_managed_object(args[2])
    local p = ctrl and ctrl:call("get_cachedDante()")
    if not p or p:get_field("IsEnemyDante") then return end
    if cfg.gaugeEnabled then startGauge(ctrl) end
    local id = p:get_address()
    if not isPlayer(p) then
        if id == state.id then reset() end
        return
    end
    if id ~= state.id or state.ctrl ~= ctrl:get_address() then
        reset()
        state.id, state.ctrl = id, ctrl:get_address()
    end
    local dt = math.max(0, p:call("get_deltaTime()"))
    local name = p:call("get_nowActionNameFull()") or ""
    state.catchInfo = nil
    advance(state, name, dt)
    refresh(p)
    if state.reaction then
        state.reactionTime = state.reactionTime - dt
        if state.reactionTime <= 0 then state.reaction = nil end
    end
    -- 若切换动作被其他逻辑拒绝，避免下一次普通释放沿用上次的完美判定。
    if state.pending then
        if ctrl.Release ~= ROYAL then
            state.pending = nil
        else
            state.pending = state.pending - dt
            if state.pending <= 0 then
                ctrl:set_field("Release", NORMAL)
                state.pending = nil
            end
        end
    end
end

local function playerFor(args, kind)
    if state.left <= 0 or state.kind ~= kind then return end
    local p = sdk.to_managed_object(args[2])
    if not p or p:get_address() ~= state.id or not isPlayer(p) then return end
    local c = p:get_field("RoyalGuardCtrl")
    if c and c:get_address() == state.ctrl then return p, c end
end

-- 只在目标函数执行期间替换本地但丁第 0 层的标签数组。保留其他全部标签，
-- post 中恢复同一个数组，不全局 hook 调用频繁的 GameModel.isTag。
local function addTag(p, tag, h)
    if isTag:call(p, tag, 0) then return true end
    local cache = p:get_field("NodeTagCache")
    local list = cache and cache.TreeTagList[0]
    local old = list and list.Tags
    if not list then return false end
    local count = old and #old or 0
    local tags = sdk.create_managed_array("System.UInt32", count + 1):add_ref()
    for i = 0, count - 1 do tags[i] = old[i] end
    tags[count] = sdk.create_uint32(tag)
    h.list, h.old, h.tags = list, old, tags
    list:set_field("Tags", tags)
    return true
end

local function restoreTag(h)
    if h.list and h.list.Tags == h.tags then h.list:set_field("Tags", h.old) end
end

local function beforeBlock(args)
    if cfg.gaugeEnabled then
        local dante = sdk.to_managed_object(args[2])
        if dante then startGauge(dante:get_field("RoyalGuardCtrl")) end
    end
    local p, c = playerFor(args, "Block")
    if not p then return end
    local pad = p:call("get_padInput()")
    if not pad then return end
    local buttons = pad:call("get_buttonOnFlags()")
    local held = (buttons & STYLE) ~= 0
    local h = thread.get_hook_storage()
    if cfg.keepBlock then
        if not addTag(p, BLOCK_TAG, h) then return end
    elseif not held then return end
    if not held then
        h.pad, h.buttons = pad, buttons
        pad:call("set_buttonOnFlags(System.UInt32)", buttons | STYLE)
    end
    h.ctrl, h.timer = c, c:call("get_royalBlockTimer()")
    -- System.Single 必须传浮点数。
    if h.timer <= 0 then setTimer:call(c, state.left + 0.0) end
end

local function afterBlock(retval)
    local h = thread.get_hook_storage()
    restoreTag(h)
    if h.pad then h.pad:call("set_buttonOnFlags(System.UInt32)", h.buttons) end
    if h.ctrl then
        if h.timer <= 0 then setTimer:call(h.ctrl, h.timer + 0.0) end
        if (sdk.to_int64(retval) & 0xffffffff) == GUARD then
            state.last = "Royal Block"
            if not cfg.keepBlock then state.left = 0 end
        end
    end
    return finishGauge(retval)
end

local function beforeRelease(args)
    local p, c = playerFor(args, "Release")
    if not p or c.Release ~= NORMAL then return end
    local track = p:call("get_royalGuardTrack()")
    local info = sdk.to_managed_object(args[3])
    if not track or not info then return end
    local receiving = isTag:call(p, RELEASE_TAG, 0)
    local h = thread.get_hook_storage()
    if not receiving and (not cfg.keepRelease or not addTag(p, RELEASE_TAG, h)) then return end
    h.p, h.c, h.info, h.late = p, c, info, not receiving
    h.track, h.original = track, track.RoyalRelease
    if not h.original then track:set_field("RoyalRelease", true) end
end

local function requestRelease(p, info, s)
    s.reaction, s.reactionTime = info:get_address(), 2
    s.pending = 4
    local action = p:call("isGround()") and "RoyalGuard.RG_Release.Royal"
        or "RoyalGuard.RG_AirRelease.Royal"
    -- 走原版动作请求队列，避免在受击回调中立即切换状态机。
    setAction:call(p, action, 0, 0.0, 0.0, 0, 0, false, false, false, 0)
    s.last = "Royal Release (extended)"
end

local function afterRelease(retval)
    local h = thread.get_hook_storage()
    restoreTag(h)
    if not h.track then return retval end
    if not h.original then h.track:set_field("RoyalRelease", false) end
    if h.c.Release ~= ROYAL or (h.info.Flag & 0x200) == 0 then return retval end
    state.left, state.track, state.last = 0, nil, "Royal Release"
    if h.late then requestRelease(h.p, h.info, state) end
    return retval
end

-- 仅让刚成功的那一份伤害包通过原版释放的受击反应检查。
local function beforeReaction(args)
    if not state.reaction then return end
    local p = sdk.to_managed_object(args[2])
    local info = sdk.to_managed_object(args[3])
    if p and p:get_address() == state.id and info and info:get_address() == state.reaction then
        addTag(p, RELEASE_TAG, thread.get_hook_storage())
        state.reaction = nil
    end
end

sdk.hook(trackType:get_method("updateInitialize()"), beforeClear, afterClear)
sdk.hook(ctrlType:get_method("update(System.Single)"), update, finishGauge)
sdk.hook(danteType:get_method("guardCheck(app.HitController.DamageInfo)"), beforeBlock, afterBlock)
sdk.hook(danteType:get_method("setDamageHit(app.HitController.DamageInfo)"), beforeRelease, afterRelease)
sdk.hook(danteType:get_method("setDamageReaction(app.HitController.DamageInfo)"), beforeReaction, function(ret)
    restoreTag(thread.get_hook_storage())
    return ret
end)

local function currentWindow() return state end

-- damageProc 的顺序是 checkGuard -> hitSetting/setDamageHit -> checkDamageCatch。
-- 保留原生计算，只有被 NoGuard、角度等前置检查挡掉的攻击才补调 onGuard。
-- 不能修改共享 AttackUserData，否则同一攻击打到其他角色时也会被改写。
local hitType = sdk.find_type_definition("app.HitController")
local NO_GUARD = constant("app.HitController.GuardTypeEnum", "NoGuard")
local NO_CATCH = constant("app.HitController.CatchReactionEnum", "NoReaction")
local CATCH = constant("app.AttackUserData.AttackFlagEnum", "Catch")
local function target(args, s)
    if not s.id then return end
    local hc = sdk.to_managed_object(args[2])
    local p = hc and hc:call("get_cachedCharacter()")
    if not p or p:get_address() ~= s.id or not isPlayer(p) then return end
    local c = p:get_field("RoyalGuardCtrl")
    if not c or c:get_address() ~= s.ctrl then return end
    local info = sdk.to_managed_object(args[3])
    if info then return hc, p, c, info end
end

local function beforeCheck(args)
    if not cfg.allAttacks then return end
    local s = currentWindow()
    if not s or s.left <= 0 then return end
    local hc, p, c, info = target(args, s)
    if not hc then return end
    local attack = info:call("get_AttackUserData()")
    if not attack then return end
    local catch = (attack.AttackFlag & CATCH) ~= 0
    -- 单纯探测范围的碰撞没有攻击效果，不能拿来充能。
    if not catch and info:call("isCheckHit()") then return end
    if catch then s.catchInfo = info:get_address() end
    if s.kind ~= "Block" then return end
    local h = thread.get_hook_storage()
    h.dante, h.hit, h.info = p, hc, info
end

local function afterCheck(ret)
    local h = thread.get_hook_storage()
    if not h.dante or (sdk.to_int64(ret) & 0xffffffff) ~= NO_GUARD then return ret end
    -- onGuard 会调用已挂接的 guardCheck，成功时一并处理 DamageRate。
    local result = h.dante:call("onGuard(app.HitController.DamageInfo)", h.info)
    if result ~= GUARD then return ret end
    h.hit:call("updateGuardCounter(app.HitController.DamageInfo)", h.info)
    return sdk.to_ptr(GUARD)
end

local function beforeCatch(args)
    if not cfg.allAttacks then return end
    local s = currentWindow()
    if not s or not s.catchInfo then return end
    local hc, p, c, info = target(args, s)
    if not hc or info:get_address() ~= s.catchInfo then return end
    s.catchInfo = nil
    local blocked = info.GuardType == GUARD
    local released = c.Release == ROYAL and (info.Flag & 0x200) ~= 0
    -- 只走抓取检查、不派发普通受击事件的攻击也能触发完美释放。
    if not blocked and not released and s.kind == "Release" and s.left > 0 and c.Release == NORMAL then
        c:set_field("Release", ROYAL)
        info:set_field("Flag", info.Flag | 0x200)
        s.left, s.track = 0, nil
        requestRelease(p, info, s)
        released = true
    end
    if blocked or released then
        thread.get_hook_storage().preventCatch = true
        return sdk.PreHookResult.SKIP_ORIGINAL
    end
end

local function afterCatch(ret)
    if thread.get_hook_storage().preventCatch then return sdk.to_ptr(NO_CATCH) end
    return ret
end

sdk.hook(hitType:get_method("checkGuard(app.HitController.DamageInfo)"), beforeCheck, afterCheck)
sdk.hook(hitType:get_method("checkDamageCatch(app.HitController.DamageInfo)"), beforeCatch, afterCatch)

local function control(zh, label, key, keep)
    local changed, value = imgui.slider_int(label .. (zh and "（帧）" or " (frames)"), cfg[key], MIN_FRAMES, MAX_FRAMES)
    if changed then cfg[key], dirty = clamp(value), true end
    local active = imgui.is_item_active()
    changed, value = imgui.checkbox((zh and "动作结束后保留判定##" or "Keep after animation##") .. key, cfg[keep])
    if changed then cfg[keep], dirty = value, true end
    return active
end

local gaugeModes = { "Minimum gain", "Multiplier" }
local function gaugeControls(zh)
    local changed, value = imgui.checkbox(zh and "调整愤怒槽获取量" or "Royal Gauge gain", cfg.gaugeEnabled)
    if changed then cfg.gaugeEnabled, dirty = value, true end
    if not cfg.gaugeEnabled then return false end

    changed, value = imgui.combo(zh and "获取模式" or "Gain mode", cfg.gaugeMode,
        zh and {"保底模式", "倍率模式"} or gaugeModes)
    if changed then cfg.gaugeMode, dirty = value, true end
    if cfg.gaugeMode == 1 then
        changed, value = imgui.slider_int(zh and "保底格数" or "Minimum (bars)", cfg.gaugeMinimum, 1, 10)
        if changed then cfg.gaugeMinimum, dirty = math.floor(gaugeAmount(value, false)), true end
    else
        changed, value = imgui.slider_float(zh and "获取倍率" or "Gain multiplier", cfg.gaugeMultiplier, 1.0, 10.0, "%.1fx")
        if changed then cfg.gaugeMultiplier, dirty = gaugeAmount(value, true), true end
    end
    return imgui.is_item_active()
end

local function resetGauge()
    cfg.gaugeEnabled, cfg.gaugeMode = false, 1
    cfg.gaugeMinimum, cfg.gaugeMultiplier = 1, 2.0
end

local successCN = {
    ["Royal Block"] = "完美防御",
    ["Royal Release"] = "完美释放",
    ["Royal Release (extended)"] = "完美释放（延长判定）",
}

-- 独立字体只包含本菜单所需的字形。未安装时沿用 REFramework 当前字体。
local fontOK, font = pcall(imgui.load_font, "DanteRoyalGuard-CN.otf", 18,
    {0x20, 0x7E, 0x3000, 0x303F, 0x4E00, 0x9FFF, 0xFF00, 0xFFEF, 0})
local function drawMenu(zh)
    if not imgui.tree_node((zh and "但丁 - 皇家护卫" or "Dante - Royal Guard") .. "###DanteRoyalGuard") then return end
    local switched, lang = imgui.combo(zh and "语言" or "Language", zh and 2 or 1,
        {"English", zh and "简体中文" or "Chinese"})
    if switched then
        cfg.language = lang == 2 and "zh" or "en"
        dirty = true
    end
    imgui.separator()
    local a = control(zh, zh and "完美防御" or "Royal Block", "frames", "keepBlock")
    imgui.separator()
    local b = control(zh, zh and "完美释放" or "Royal Release", "release", "keepRelease")
    imgui.separator()
    local changed, enabled = imgui.checkbox(zh and "防御所有攻击" or "Guard all attacks", cfg.allAttacks)
    if changed then
        cfg.allAttacks, dirty = enabled, true
        state.catchInfo = nil
    end
    imgui.separator()
    local adjustingGauge = gaugeControls(zh)
    imgui.separator()
    if imgui.button(zh and "恢复默认" or "Reset defaults") then
        cfg.frames, cfg.release = DEFAULT_FRAMES, DEFAULT_FRAMES
        cfg.keepBlock, cfg.keepRelease, cfg.allAttacks = true, true, true
        resetGauge()
        reset()
        dirty = true
    end
    imgui.same_line()
    if imgui.button(zh and "恢复原版" or "Restore original") then
        cfg.frames, cfg.release = MIN_FRAMES, MIN_FRAMES
        cfg.keepBlock, cfg.keepRelease, cfg.allAttacks = false, false, false
        resetGauge()
        reset()
        dirty = true
    end
    if state.left > 0 then
        local kind = zh and (state.kind == "Block" and "防御" or "释放") or state.kind
        imgui.text(string.format(zh and "%s剩余 %.0f 帧" or "%s: %.0f frames left", kind, math.ceil(state.left)))
    else
        imgui.text(zh and "判定已结束" or "Window closed")
    end
    imgui.text(zh and ("上次成功：" .. (successCN[state.last] or "-")) or ("Last success: " .. state.last))
    if not a and not b and not adjustingGauge then save() end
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
