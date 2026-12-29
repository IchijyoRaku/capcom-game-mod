-- Yoshitsune Oni Fades | Onimusha: Way of the Sword
-- Standalone REFramework script for the ch010_50 Oni model replacement.
-- Both full Awakening and individual Oni moves use the same per-mesh alpha pass.
-- No model edits or other Lua scripts are required.

local CFG_FILE = "yoshitsune_oni_fades.json"
local DEFAULTS = {
    armour_fade_in_ms = 0, armour_fade_ms = 600,
    arm_hold_ms = 0, arm_fade_ms = 240,
    leg_hold_ms = 0, leg_fade_ms = 240,
}
local FADE_TIMES = {
    { key = "armour_fade_in_ms", max = 2000, zh = "进入鬼化渐显", en = "Full armour fade-in",
      tip_zh = "进入完整鬼化时，铠甲从透明变为可见所需的时间。",
      tip_en = "Time for the armour to appear when entering Awakening." },
    { key = "armour_fade_ms", max = 1000, zh = "退出鬼化渐隐", en = "Full armour fade-out",
      tip_zh = "时间越长，渐隐开始得越早，以便在游戏隐藏模型前完成。",
      tip_en = "Longer fades start earlier so they finish before the game hides the model." },
    { key = "arm_hold_ms", max = 3000, zh = "手部显示上限", en = "Arm display limit",
      tip_zh = "从手部出现到开始渐隐的最长时间。设得太短可能会在蓄力中途消失。",
      tip_en = "Maximum time before the arms start fading. A short limit can hide them during a charge." },
    { key = "arm_fade_ms", max = 2000, zh = "手部渐隐", en = "Arm fade-out",
      tip_zh = "蓄力攻击等动作中，手和手甲的渐隐时长。",
      tip_en = "Fade duration for the hands and arms during moves such as charged attacks." },
    { key = "leg_hold_ms", max = 3000, zh = "腿部显示上限", en = "Leg display limit",
      tip_zh = "从腿部出现到开始渐隐的最长时间。设得太短可能会在受身中途消失。",
      tip_en = "Maximum time before the legs start fading. A short limit can hide them during a recovery." },
    { key = "leg_fade_ms", max = 2000, zh = "腿部渐隐", en = "Leg fade-out",
      tip_zh = "受身或腿部技能中，腿甲和足部的渐隐时长。",
      tip_en = "Fade duration for the legs and feet during recovery or leg skills." },
}
local function fade_ms(item, value)
    if type(value) ~= "number" or value ~= value then return DEFAULTS[item.key] end
    return math.floor(math.max(0, math.min(item.max, value)) + 0.5)
end

local function info(m) log.info("[YoshitsuneOniFades] " .. tostring(m)) end
local function load_table(path)
    local ok, data = pcall(json.load_file, path)
    if ok and type(data) == "table" then return data end
end
local cfg, fade_dirty = {}, false
local function save_cfg()
    local ok, result = pcall(json.dump_file, CFG_FILE, cfg)
    fade_dirty = false
    if not ok or result == false then info("Failed to save " .. CFG_FILE) end
end
do
    local saved = load_table(CFG_FILE)
    local migrate = saved == nil
    -- Only the first run imports settings from the combined script.
    if migrate then saved = load_table("yoshitsune_oni_armour.json") or {} end
    cfg.enabled = saved.enabled ~= false and (not migrate or saved.smooth_awakening ~= false)
    cfg.language = saved.language == "en" and "en" or "zh"
    cfg.log = saved.log == true
    for _, item in ipairs(FADE_TIMES) do
        cfg[item.key] = fade_ms(item, saved[item.key])
    end
    if migrate then save_cfg() end
end

-- Reflection wrappers.
local function try(obj, name, ...)
    if obj == nil then return false, nil end
    return pcall(obj.call, obj, name, ...)
end
local function enum_value(tn, name, fallback)
    local td = sdk.find_type_definition(tn)
    local f = td and td:get_field(name)
    local ok, v = pcall(function() return f:get_data(nil) end)
    if ok and type(v) == "number" then return v end
    info("enum " .. tn .. "." .. name .. " not found, using " .. tostring(fallback))
    return fallback
end
local PGO = "app.cPlayerGameObjectSupporter.PLAYER_GAME_OBJECT"
local T_MESH = sdk.typeof("via.render.Mesh")
local T_SETTING = sdk.typeof("app.MeshSetting")
local AI_RATE = "VFX_AfterImage_DissolveRate"
local GETF = "getMaterialFloat(System.UInt32, System.UInt32)"
local SETF = "setMaterialFloat(System.UInt32, System.UInt32, System.Single)"
local APP_TD = sdk.find_type_definition("via.Application")
local APP_FRAME_MS = APP_TD and APP_TD:get_method("get_FrameTimeMillisecond")
if APP_FRAME_MS == nil then info("via.Application.get_FrameTimeMillisecond not found, fades assume 60 fps") end
local SLOTS = {
    { id = enum_value(PGO, "BODY_ONI_CHANGE", 9),  label = "Oni body" },
    { id = enum_value(PGO, "HEAD_ONI_CHANGE", 10), label = "Oni face" },
    { id = enum_value(PGO, "HAIR_ONI_CHANGE", 11), label = "Oni hair / helmet" },
    { id = enum_value(PGO, "BODY", 1),             label = "Body" },
    { id = enum_value(PGO, "HAIR", 7),             label = "Hair" },
}
-- Oni hand skin ignores the ordinary Dissolve on its own.
local HAND_MAT = "ch010_50_00_hand_mat"
-- Oni body materials kept on during an Oni Arm move (bit 1: both hands and arms) or an Oni Leg move
-- (bit 2: both legs and feet, plus ~320 upper-body verts of onimusha_mat and ~220 waist verts of 17_mat
-- that share their materials), from the mesh's skin weights (2026-10-02).
local LIMB = { ch010_50_00_hand_mat = 1, ch010_50_00_onimusha_arm_mat = 1, ch010_50_00_onimusha_arm_cut_mat = 1,
               ch010_50_00_onimusha_mat = 2, ch010_50_00_15_leg_mat = 2, ch010_50_00_17_mat = 2, ch010_50_00_fakeao_mat = 2 }

-- Player cache keyed by address.
local player = { ent_addr = 0, ent = nil, gos = nil, oni = nil }
local ONI_ALL = enum_value("app.PlayerDef.ONI_TYPE", "ALL", 0)
local ONI_ARM = enum_value("app.PlayerDef.ONI_TYPE", "ARM", 2)
local ONI_LEG = enum_value("app.PlayerDef.ONI_TYPE", "LEG", 3)
local slot = {}   -- index -> { addr, mesh, n, first = material 0 name, hand material index, limb[m] = LIMB bits }
-- dis_m / dis_v: material + variable index of every "Dissolve" float; rate_m / rate_v: the first
-- material carrying VFX_OniMorph_BodyRate and its variable (-1 = none; Musashi's Oni face has it on
-- material 0, the masked face only on the eye materials 3 / 4 / 7). Filled once per mesh load.
-- off / off_any: materials this script switched off during an Awakening (costume slots only).
for i = 1, #SLOTS do
    slot[i] = { addr = 0, mesh = nil, n = 0, first = "", hand = -1,
                dis_m = {}, dis_v = {}, rate_m = -1, rate_v = -1, dis_last = -1,
                off = {}, off_any = false, hand_off = false, limb = {}, fade_vars = {} }
end
local body = slot[1]

local function forget(s)
    s.addr, s.go, s.mesh, s.n, s.first, s.hand = 0, nil, nil, 0, "", -1
    for k in pairs(s.dis_m) do s.dis_m[k], s.dis_v[k] = nil, nil end
    for k in pairs(s.off) do s.off[k] = nil end
    for k in pairs(s.limb) do s.limb[k] = nil end
    for k in pairs(s.fade_vars) do s.fade_vars[k] = nil end
    s.setting, s.exit_kind, s.alpha_owned = nil, nil, nil
    s.arm_rate, s.leg_rate = nil, nil
    s.rate_m, s.rate_v, s.dis_last, s.off_any, s.hand_off = -1, -1, -1, false, false
end

-- Checked on every poll: a save reload frees the old player, and a cached supporter used even
-- for a few polls after that throws c0000005 inside getGameObject (seen 2026-09-23).
local function resolve_player()
    local pm = sdk.get_managed_singleton("app.PlayerManager")
    local _, mi = try(pm, "getControllingPlayer")
    local _, ent = try(mi, "get_CharacterEntity")
    if ent == nil then
        if player.gos ~= nil then player.ent_addr, player.ent, player.gos, player.oni = 0, nil, nil, nil; for i = 1, #slot do forget(slot[i]) end end
        return false
    end
    local ea = ent:get_address()
    if ea ~= player.ent_addr then
        local _, gos = try(ent, "get_GameObjectSupporter")
        local _, oni = try(ent, "get_OniSupporter")
        player.ent_addr, player.ent, player.gos, player.oni = ea, ent, gos, oni
        for i = 1, #slot do forget(slot[i]) end
        info(string.format("player resolved entity=%x gos=%s", ea, tostring(gos ~= nil)))
    end
    return player.gos ~= nil
end

-- Slot resolve: re-read the mesh only when the slot's GameObject address changes
--    (Awakening, outfit change and area loads recreate it).
local function resolve_slot(i)
    local s = slot[i]
    local ok, go = try(player.gos, "getGameObject", SLOTS[i].id)
    if not ok or go == nil then
        if s.addr ~= 0 then forget(s) end
        return false
    end
    local addr = go:get_address()
    if addr == s.addr and s.mesh ~= nil then return true end
    forget(s)
    s.addr, s.go = addr, go
    local _, mesh = try(go, "getComponent(System.Type)", T_MESH)
    if mesh == nil then return false end
    local _, n = try(mesh, "get_MaterialNum")
    if type(n) ~= "number" or n <= 0 then return false end
    s.mesh, s.n = mesh, n
    if i <= 3 and T_SETTING then
        local found, setting = try(go, "getComponent(System.Type)", T_SETTING)
        if found then s.setting = setting end
    end
    for m = 0, n - 1 do
        local _, name = try(mesh, "getMaterialName", m)
        local l = string.lower(type(name) == "string" and name or "")
        if m == 0 then s.first = l end
        if l == HAND_MAT then s.hand = m end
        s.limb[m] = LIMB[l] or 0
        local dv, av
        local _, nv = try(mesh, "getMaterialVariableNum", m)
        for v = 0, (type(nv) == "number" and nv or 0) - 1 do
            local _, vn = try(mesh, "getMaterialVariableName", m, v)
            if vn == "Dissolve" then
                s.dis_m[#s.dis_m + 1], s.dis_v[#s.dis_v + 1] = m, v
                dv = v
            elseif vn == AI_RATE then
                av = v
            elseif i == 4 and vn == "VFX_OniMorph_ArmRate" and not s.arm_rate then
                s.arm_rate = { m, v }
            elseif i == 4 and vn == "VFX_OniMorph_LegRate" and not s.leg_rate then
                s.leg_rate = { m, v }
            elseif s.rate_v < 0 and vn == "VFX_OniMorph_BodyRate" then
                s.rate_m, s.rate_v = m, v
            end
        end
        if i <= 3 and l:find("ch010_50_", 1, true) == 1 and (dv or av) then
            s.fade_vars[m] = { dissolve = dv, after = av }
        end
    end
    if cfg.log then info(string.format("%s go=%x materials=%d first=%s", SLOTS[i].label, addr, n, s.first)) end
    return true
end

local function is_yoshitsune(s) return string.find(s.first, "ch010_", 1, true) ~= nil end

-- One material on / off with own writes: `held` says whether we switched it off.
local function set_mat(s, m, on, held)
    if (on and not held) or s.mesh == nil or m < 0 then return false end   -- nothing of ours to switch back on
    local ok, en = try(s.mesh, "getMaterialsEnable", m)
    if not ok then return held end
    if on then
        if held and not en then try(s.mesh, "setMaterialsEnable", m, true) end
        return false
    end
    if en then return try(s.mesh, "setMaterialsEnable", m, false) or held end
    return held
end

-- Smooth Awakening. Yoshitsune's armour and costume use the game's enemy / ghost shaders, which
--     have no VFX_OniMorph_* parameters, so the game's morph cannot animate them and they pop. The game
--     flips VFX_OniMorph_BodyRate on the (vanilla) Oni face 0 -> 1 when an Awakening starts and 1 -> 0
--     when it ends, then runs its own clock (measured 2026-09-23: 2.37 s in, 1.19 s out).
--     IN: entry is instant by default. A nonzero duration enables the optional fade-in.
--     The normal costume is cut when the configured fade-in finishes.
--     OUT: restore the costume under the armour at fade start. Keep the normal
--     start for shorter durations. Longer fades must finish before native hide.
local IN_TIME, IN_FROM = 2.37, 0.25
local OUT_TIME, OUT_FROM, OUT_TO = 1.19, 0.3, 0.9
-- Entry can settle on a clock. Exit waits for the native hide or a new use
-- of the body slot, so a late hide never flashes the solid armour.
local DONE_AT = 1.3
local ONI_SLOTS = { 1, 3 }       -- Oni body, Oni hair / helmet (slot indexes into SLOTS)
local EXIT_SLOTS = { 1, 2, 3 }  -- Only ch010_50 materials, including the optional mask
local COSTUME_SLOTS = { 4, 5 }   -- Body, Hair: young Yoshitsune's body and headpiece
local face = slot[2]
local morph = { ent = 0, phase = 0, t = 0.0, prev = -1.0, touched = false }   -- phase 1 = in, -1 = out

local function ramp(x, a, b)   -- 0 before a, 1 after b, smoothstep between
    if x <= a then return 0.0 end
    if x >= b then return 1.0 end
    local u = (x - a) / (b - a)
    return u * u * (3.0 - 2.0 * u)
end
local function fade_dt()
    local ok, ms
    if APP_FRAME_MS then ok, ms = pcall(APP_FRAME_MS.call, APP_FRAME_MS, nil) end
    if ok and type(ms) == "number" and ms > 0 then return math.min(ms * 0.001, 0.05) end
    return 1.0 / 60.0
end

-- Caller resolves the slot first. Never write back to an object replaced during a load.
local function end_exit(s)
    if s.exit_kind == nil then return end
    for m, v in pairs(s.fade_vars) do
        if v.old_after then try(s.mesh, SETF, m, v.after, v.old_after) end
        if v.old_dis then try(s.mesh, SETF, m, v.dissolve, v.old_dis) end
        v.old_after, v.old_dis = nil, nil
    end
    if s.alpha_owned then try(s.setting, "set_IsForceAlphaTest_AfterImageController", false) end
    s.exit_kind, s.alpha_owned, s.dis_last = nil, nil, -1
end
local function saved_float(s, m, v)
    if v == nil then return end
    local ok, value = try(s.mesh, GETF, m, v)
    if ok and type(value) == "number" then return value end
end
-- Kind 0 covers the full armour in both directions. Other kinds are limb masks.
-- Two conventions: standard Dissolve runs 1 -> 0, the afterimage rate runs 0 -> 1.
local function fade_exit(s, kind, amount, leg_amount)
    if s.exit_kind ~= kind then
        end_exit(s)
        if not next(s.fade_vars) then return end
        s.exit_kind = kind
        local ok, on = try(s.setting, "get_IsForceAlphaTest_AfterImageController")
        if ok and on == false then
            s.alpha_owned = try(s.setting, "set_IsForceAlphaTest_AfterImageController", true)
        end
        for m, v in pairs(s.fade_vars) do
            if kind == 0 or (s.limb[m] & kind) ~= 0 then
                v.old_after = saved_float(s, m, v.after)
                v.old_dis = saved_float(s, m, v.dissolve)
            end
        end
    end
    for m, v in pairs(s.fade_vars) do
        local progress = (s.limb[m] == 2 and leg_amount) or amount
        if v.old_after then try(s.mesh, SETF, m, v.after, v.old_after + (1 - v.old_after) * progress) end
        if v.old_dis then try(s.mesh, SETF, m, v.dissolve, v.old_dis * (1 - progress)) end
    end
end

local function finish_full_exit()
    morph.out, morph.hide_seen = nil, nil
    for _, i in ipairs(EXIT_SLOTS) do
        local s = slot[i]
        if s.exit_kind == 0 and resolve_slot(i) then end_exit(s) end
    end
end
local function exit_finished(x)
    if morph.out < 1 then return false end
    if not resolve_slot(1) or not is_yoshitsune(body) then return true end
    local ok, drawn = try(body.go, "get_DrawSelf")
    if ok and drawn == false then return true end
    -- The same body slot can be hidden and requested again between two polls.
    -- Hand it to the limb guard on the first frame of the new move.
    if morph.hide_seen then return true end
    if select(2, try(player.oni, "isOniChangeModeOn", ONI_ARM)) == true
        or select(2, try(player.oni, "isOniChangeModeOn", ONI_LEG)) == true then return true end
    return not ok and x >= DONE_AT
end
local function set_dissolve(s, val)
    if s.mesh == nil or s.dis_last == val then return end
    for i = 1, #s.dis_m do try(s.mesh, SETF, s.dis_m[i], s.dis_v[i], val) end
    s.dis_last = val
    morph.touched = true
end
local function set_hand(on)
    if on == not body.hand_off then return end
    body.hand_off = set_mat(body, body.hand, on, body.hand_off)
    if not on then morph.touched = true end
end
-- Whole-slot cut: off switches off every material still on; on switches back only what we switched off.
local function set_visible(s, on)
    if s.mesh == nil or on ~= s.off_any then return end
    if on then
        for m in pairs(s.off) do
            local ok, en = try(s.mesh, "getMaterialsEnable", m)
            if ok and not en then try(s.mesh, "setMaterialsEnable", m, true) end
            s.off[m] = nil
        end
        s.off_any = false
    else
        for m = 0, s.n - 1 do
            local ok, en = try(s.mesh, "getMaterialsEnable", m)
            if ok and en and try(s.mesh, "setMaterialsEnable", m, false) then s.off[m] = true end
        end
        s.off_any, morph.touched = true, true
    end
    if cfg.log then info((on and "costume shown: " or "costume cut: ") .. s.first) end
end
local function is_costume(s) return string.find(s.first, "ch010_10_", 1, true) ~= nil end
local function morph_restore()
    if not morph.touched then return end
    if resolve_player() then for i = 1, #slot do resolve_slot(i) end end   -- drop any replaced object before writing
    finish_full_exit()
    for _, i in ipairs(ONI_SLOTS) do set_dissolve(slot[i], 1.0) end
    for _, i in ipairs(COSTUME_SLOTS) do
        local s = slot[i]
        set_dissolve(s, 1.0); set_visible(s, true)
    end
    set_hand(true)
    morph.phase, morph.touched = 0, false
end
local function update_morph()
    if morph.ent ~= player.ent_addr then
        morph.ent, morph.phase, morph.t, morph.prev, morph.touched, morph.out = player.ent_addr, 0, 0.0, -1.0, false, nil
    end
    -- No Oni face (Always Oni Form switched off mid-Awakening frees it): nothing can end the
    -- transition any more, so the costume and hands come back now instead of staying cut.
    if not resolve_slot(2) or face.rate_v < 0 then
        if morph.touched then morph_restore() end
        return
    end
    -- Awakening on/off comes from the game itself (Awakening only, not charged attacks), not from the
    -- face's BodyRate: the game dips BodyRate to 0 on every model refresh and Always Oni Form pins it back
    -- to 1 later in the frame, so under its "Oni look always on" each refresh read as an Awakening end +
    -- restart and faded the armour out and back (capture 2026-10-01).
    if player.oni == nil then local _, o = try(player.ent, "get_OniSupporter"); player.oni = o end   -- retry: may be nil while loading
    local ok, awake = try(player.oni, "isOniChangeModeOn", ONI_ALL)
    if not ok or type(awake) ~= "boolean" then return end
    local rate = awake and 1.0 or 0.0
    local prev = morph.prev
    morph.prev = rate
    if prev >= 0.0 then
        if prev < 0.5 and rate >= 0.5 then
            if morph.out then finish_full_exit(); morph.phase = 0 end
            -- Release a previous limb's material values *before* the new
            -- entrance writes Dissolve. Otherwise its first frame flashes.
            if body.exit_kind and resolve_slot(1) then end_exit(body) end
            -- Always Oni Form already shows the armour (normal body hidden): no fade, it is on screen already.
            local okb, drawn = false, nil
            if resolve_slot(4) then okb, drawn = try(slot[4].go, "get_DrawSelf") end
            if okb and drawn == false then
                if cfg.log then info("awakening under Always Oni Form: no fade") end
            else
                morph.phase, morph.t = 1, 0.0
                local duration = cfg.armour_fade_in_ms * 0.001
                morph.fade_start = duration == 0 and 0 or math.min(IN_TIME * IN_FROM, IN_TIME * 0.95 - duration)
                morph.fade_end = morph.fade_start + duration
                if cfg.log then info("awakening: fade in") end
            end
        elseif prev >= 0.5 and rate < 0.5 then
            if morph.out then finish_full_exit() end
            morph.phase, morph.t, morph.hide_seen = -1, 0.0, false
            -- Snapshot once so dragging a slider cannot reverse a fade in progress.
            local duration = cfg.armour_fade_ms * 0.001
            morph.fade_start = math.min(OUT_TIME * OUT_FROM, OUT_TIME * OUT_TO - duration)
            morph.fade_end = morph.fade_start + duration
            if cfg.log then info("awakening ended: fade out") end
        end
    end
    if morph.phase == 0 then
        -- Safety net: the costume and hands never stay cut outside a transition, whatever ended it.
        -- Also when the Oni body is gone while the rate still reads high (same AOF case).
        if (slot[4].off_any or slot[5].off_any) and (rate < 0.5 or not (resolve_slot(1) and is_yoshitsune(body))) then
            for _, i in ipairs(COSTUME_SLOTS) do set_visible(slot[i], true) end
        end
        if body.hand_off then set_hand(true) end
        return
    end
    -- A normal exit can briefly keep the regular body hidden too. Only skip
    -- the fade if Always Oni Form is also holding the face's morph rate high.
    if morph.phase == -1 and morph.t > 0.1 and resolve_slot(4) then
        local okb, drawn = try(slot[4].go, "get_DrawSelf")
        local okr, fr = try(face.mesh, GETF, face.rate_m, face.rate_v)
        if okb and drawn == false and okr and type(fr) == "number" and fr >= 0.5 then
            morph_restore()
            if cfg.log then info("awakening ended under Always Oni Form: no fade") end
            return
        end
    end
    morph.t = morph.t + fade_dt()
    local armour, x, done
    if morph.phase == 1 then
        x = morph.t / IN_TIME
        armour = ramp(morph.t, morph.fade_start, morph.fade_end)
        -- Use the same alpha-tested materials in reverse so hands and heavy
        -- armour follow the slider even when plain Dissolve is ignored.
        if armour < 1 then
            morph.out, morph.touched = 1 - armour, true
        elseif morph.out then
            finish_full_exit()
        end
        done = x >= DONE_AT
    else
        x = morph.t / OUT_TIME
        morph.out, morph.touched = ramp(morph.t, morph.fade_start, morph.fade_end), true
        done = exit_finished(x)
        if done then finish_full_exit() end
    end
    local oni_body = false
    for _, i in ipairs(ONI_SLOTS) do
        if resolve_slot(i) and is_yoshitsune(slot[i]) then
            if done or (morph.phase == 1 and not next(slot[i].fade_vars)) then
                set_dissolve(slot[i], done and 1.0 or armour)
            end
            if i == 1 then oni_body = true end
        end
    end
    if oni_body then
        set_hand(morph.phase == -1 or armour >= 1 or (body.setting ~= nil and body.fade_vars[body.hand] ~= nil))
    end
    for _, i in ipairs(COSTUME_SLOTS) do
        local s = slot[i]
        if resolve_slot(i) and is_costume(s) then
            if done then
                set_dissolve(s, 1.0)
                if morph.phase == -1 then set_visible(s, true) end
            elseif morph.phase == 1 then
                set_dissolve(s, 1.0 - armour)
                set_visible(s, armour < 1)
            else
                set_visible(s, morph.t >= morph.fade_start)
            end
        end
    end
    if done then morph.phase = 0 end
end

-- Charged attacks ("arm awake", PlayerDef.ONI_TYPE.ARM). The game shows the whole Oni body object
--      (changeGameObjectVisible(BODY_ONI_CHANGE, true, ...)) and ramps VFX_OniMorph_ArmRate so the vanilla
--      shader draws only an arm. Yoshitsune's EM shaders have no ArmRate, and Dissolve does not hide them
--      in this state (play test 2026-09-30: Dissolve 0 on every material, armour still drawn), so the object
--      itself is held undrawn with set_DrawSelf(false) while the game wants it shown and the Awakening rate
--      is below 0.5. `want` is the game's own last request for the slot (hooked, player-owned only); the
--      game hides it again itself when the attack ends, and a real Awakening (rate >= 0.5, or Always Oni
--      Form pinning it at 1) gets the object back the same frame. Idle cost: nothing until the game asks
--      to show the Oni body; while shown, about seven lookups per frame (player, slots, Awakening, BodyRate, DrawSelf).
--      That whole-object hide is right only with the young Yoshitsune costume, whose limbs the game never
--      hides. On every other outfit the game hides Musashi's own arms (Oni Arm) or legs (Oni Leg, leg
--      skills) for the move and expects the Oni body to stand in for them (Nexus report 2026-10-01: limbs
--      vanished). There every Oni body material is switched off except the LIMB set for the move, read
--      from isOniChangeModeOn(ARM / LEG) and kept until their fades finish; until the
--      move type is known, all of them are off (a limb missing for a frame beats the armour flashing).
-- want_gos: the supporter that made the request, so a request from a freed player never hides the next one.
-- want_body: the Oni body object that request applies to (taken on the first frame after it).
-- addr: the Oni body object we hold undrawn, or whose materials we hold off.
-- kind: LIMB bits of the move (latched for kind_gos / kind_body); mats[m]: materials we switched off; mats_kind: kind they match.
local arm = { want = false, want_gos = 0, want_body = 0, held = false, addr = 0, log_hold = 0, log_limb = 0,
              kind = 0, kind_gos = 0, kind_body = 0, mats = {}, mats_any = false, mats_kind = 0 }
local hands, legs = {}, {}
local function reset_clock(c)
    c.age, c.active, c.rate, c.elapsed = nil, nil, nil, nil
end

-- Sample the normal player's material without writing to it. The native limb
-- morph can reverse before BODY_ONI_CHANGE is hidden. The optional limit is
-- measured from first appearance and can only advance the start of a fade.
local function limb_progress(c, active, rate_var, limit_ms, duration_ms, dt)
    if active == true and not c.active then
        c.active, c.age, c.elapsed, c.rate = true, 0, nil, nil
        c.limit = limit_ms * 0.001
    elseif active == false then
        c.active = false
    end
    if not c.age then return arm.tail and 1 or 0 end
    if not c.elapsed then
        local reverse = false
        if c.active and rate_var then
            local value = saved_float(slot[4], rate_var[1], rate_var[2])
            if value then
                reverse = c.rate and value < c.rate - 0.001
                c.rate = value
            end
        end
        c.age = c.age + dt
        if not c.active or reverse then
            c.elapsed = dt
        elseif c.limit > 0 and c.age >= c.limit then
            c.elapsed = c.age - c.limit
        else
            return 0
        end
        c.duration = duration_ms * 0.001
    else
        c.elapsed = c.elapsed + dt
    end
    return c.duration == 0 and 1 or ramp(c.elapsed, 0, c.duration)
end

local function end_limb_exit(same, show)
    if same then
        -- Hide our temporary draw before restoring the non-limb materials.
        -- A new show request owns the draw/update flags from that point on.
        if not show then
            if arm.draw_owned and not try(body.go, "set_DrawSelf", false) then return false end
            if arm.update_owned and not try(body.go, "set_UpdateSelf", false) then return false end
        end
        if body.exit_kind and body.exit_kind ~= 0 then end_exit(body) end
    end
    reset_clock(hands)
    reset_clock(legs)
    arm.tail, arm.draw_owned, arm.update_owned = nil, nil, nil
    return true
end
local function arm_release(show)
    if not arm.held and not arm.mats_any and not arm.tail then return end
    -- re-resolve first: after a reload or area change the held object may be freed. A failed lookup keeps
    -- ownership (retried next frame); only a confirmed different object drops it.
    if not resolve_player() or not resolve_slot(1) then return end
    local same = body.addr == arm.addr
    if not end_limb_exit(same, show) then return end
    if arm.mats_any then   -- also after the game hid the object: it is reused for the next Awakening
        local left = false
        for m in pairs(arm.mats) do
            local done = not same
            if same and m == body.hand and morph.phase ~= 0 then
                body.hand_off, done = true, true   -- an Awakening fade holds the hands off: hand them over
            elseif same then
                local ok, en = try(body.mesh, "getMaterialsEnable", m)
                done = ok and (en or try(body.mesh, "setMaterialsEnable", m, true))
            end
            if done then arm.mats[m] = nil else left = true end   -- failed: keep it, retry next frame
        end
        if left then return end
        arm.mats_any, arm.mats_kind = false, 0
    end
    if arm.held and same and show and not try(body.go, "set_DrawSelf", true) then return end   -- same live object: keep ownership, retry
    arm.held, arm.addr = false, 0
end
local function fade_limb(a, l)
    local kind = arm.mats_kind
    if kind <= 0 then return end
    local dt = fade_dt()
    local hand = limb_progress(hands, a, slot[4].arm_rate, cfg.arm_hold_ms, cfg.arm_fade_ms, dt)
    local leg = limb_progress(legs, l, slot[4].leg_rate, cfg.leg_hold_ms, cfg.leg_fade_ms, dt)
    if arm.tail then
        -- A late native hide must never start a second fade or flash the
        -- armour back on. Only carry over the unfinished part of a fade.
        if ((kind & 1) == 0 or hand >= 1) and ((kind & 2) == 0 or leg >= 1) then
            arm_release(false)
            return
        end
        local ok, updating = try(body.go, "get_UpdateSelf")
        if ok and not updating then arm.update_owned = try(body.go, "set_UpdateSelf", true) end
    end
    if hand > 0 or leg > 0 then
        fade_exit(body, kind, hand, leg)
    elseif body.exit_kind and body.exit_kind ~= 0 then
        end_exit(body)
    end
    if arm.tail then
        local ok, drawn = try(body.go, "get_DrawSelf")
        if ok and not drawn then arm.draw_owned = try(body.go, "set_DrawSelf", true) end
    end
end
-- Oni body materials outside the move's LIMB set off, the rest back on; only what changed since last time.
local function arm_limbs()
    if arm.mats_any and arm.addr ~= body.addr then arm_release(true) end   -- Oni body replaced mid-move
    if arm.mats_any and arm.mats_kind == arm.kind then return end
    local clean = true
    for m = 0, body.n - 1 do
        if ((body.limb[m] or 0) & arm.kind) ~= 0 then
            if arm.mats[m] then
                if try(body.mesh, "setMaterialsEnable", m, true) then arm.mats[m] = nil else clean = false end
            end
        elseif not arm.mats[m] then
            local ok, en = try(body.mesh, "getMaterialsEnable", m)
            if not ok then clean = false
            elseif en then
                if try(body.mesh, "setMaterialsEnable", m, false) then arm.mats[m] = true else clean = false end
            end
        end
    end
    -- mats_kind -1 = a call failed: run again next frame
    arm.mats_any, arm.mats_kind, arm.addr = true, clean and arm.kind or -1, body.addr
    if cfg.log and arm.log_limb < 20 then arm.log_limb = arm.log_limb + 1; info("Oni limb move: armour limited to set " .. arm.kind .. " (1 arm, 2 leg, 0 not known yet)") end
end
local guard_ok = false   -- the charged-attack guard hook below is in place
do
    local td = sdk.find_type_definition("app.cPlayerGameObjectSupporter")
    local m = td and td:get_method("changeGameObjectVisible(app.cPlayerGameObjectSupporter.PLAYER_GAME_OBJECT, System.Boolean, System.Boolean)")
    local ONI_BODY = SLOTS[1].id
    if m == nil then
        info("missing app.cPlayerGameObjectSupporter.changeGameObjectVisible (game build changed?), charged-attack guard off")
    else
        local ok, err = pcall(sdk.hook, m, function(args)
            if player.gos == nil or (sdk.to_int64(args[3]) & 0xFFFFFFFF) ~= ONI_BODY then return end
            if sdk.to_int64(args[2]) ~= player.gos:get_address() then return end
            local show = (sdk.to_int64(args[4]) & 1) == 1
            if not show then
                if morph.phase == -1 then morph.hide_seen = true end
                if arm.want and arm.mats_any and arm.mats_kind > 0 and not arm.tail
                    and cfg.enabled then
                    arm.tail = true
                end
                arm.kind = 0
                if arm.held then arm.held, arm.addr = false, 0 end
            end
            arm.want, arm.want_gos, arm.want_body = show, player.gos:get_address(), 0
        end, function(retval) return retval end)
        if not ok then info("hook failed changeGameObjectVisible: " .. tostring(err)) end
        guard_ok = ok
    end
end

re.on_frame(function()
    if not arm.want and not arm.held and not arm.mats_any and not arm.tail then return end
    if not cfg.enabled then arm_release(arm.want); return end   -- no lookups while off
    -- Identity first, before any gate: lookups that fail keep every state for a retry next frame.
    if not resolve_player() or not resolve_slot(1) then return end
    if player.gos:get_address() ~= arm.want_gos then arm.want, arm.kind = false, 0   -- request came from a freed player
    elseif arm.want_body == 0 then arm.want_body = body.addr
    elseif body.addr ~= arm.want_body then arm.want, arm.kind = false, 0 end         -- Oni body replaced: wait for a new request
    -- Normal body undrawn (Always Oni Form's Oni look, or an Awakening): no limb of Musashi's is missing.
    if (not arm.want and not arm.tail) or morph.phase ~= 0 or morph.prev >= 0.5
        or select(2, try(player.oni, "isOniChangeModeOn", ONI_ALL)) == true or not is_yoshitsune(body)
        or not resolve_slot(2) or face.rate_v < 0
        or not resolve_slot(4) or select(2, try(slot[4].go, "get_DrawSelf")) == false then
        arm_release(arm.want or morph.phase == 1 or morph.prev >= 0.5)
        return
    end
    local okr, rate = try(face.mesh, GETF, face.rate_m, face.rate_v)
    if not okr or type(rate) ~= "number" or rate >= 0.5 then arm_release(arm.want); return end
    if arm.tail then
        local same = arm.addr == body.addr and arm.kind_gos == player.gos:get_address()
        if not same or is_costume(slot[4]) then arm_release(arm.want); return end
        if not arm.want then
            if select(2, try(slot[4].go, "get_Draw")) ~= true then arm_release(false); return end
            fade_limb(false, false)
            return
        end
        end_limb_exit(true, true)   -- a second attack interrupted the fade
    end
    if not is_costume(slot[4]) then
        if arm.held then arm_release(true) end   -- outfit changed mid-move
        if arm.kind_gos ~= arm.want_gos or arm.kind_body ~= body.addr then   -- latch belongs to another player or Oni body
            reset_clock(hands)
            reset_clock(legs)
            arm.kind, arm.kind_gos, arm.kind_body = 0, arm.want_gos, body.addr
        end
        local _, a = try(player.oni, "isOniChangeModeOn", ONI_ARM)
        local _, l = try(player.oni, "isOniChangeModeOn", ONI_LEG)
        arm.kind = arm.kind | (a == true and 1 or 0) | (l == true and 2 or 0)
        arm_limbs()
        fade_limb(a, l)
        return
    end
    if arm.mats_any then arm_release(true) end   -- outfit changed mid-move
    local ok, drawn = try(body.go, "get_DrawSelf")
    if ok and drawn == true and try(body.go, "set_DrawSelf", false) then
        if not arm.held and cfg.log and arm.log_hold < 20 then arm.log_hold = arm.log_hold + 1; info("charged attack: Oni armour held undrawn") end
        arm.held, arm.addr = true, body.addr
    end
end)

-- Optional handoff to the manual piece controls. A material can be hidden by
-- both scripts. Only the last owner should turn it back on. Never share meshes.
local function transfer_piece(addr, m, show, held)
    local mask
    if arm.mats_any and addr == arm.addr and addr == body.addr then
        local kind = arm.mats_kind < 0 and arm.kind or arm.mats_kind
        if ((body.limb[m] or 0) & kind) == 0 then mask = arm.mats end
    else
        for _, i in ipairs(COSTUME_SLOTS) do
            local s = slot[i]
            if s.off_any and addr == s.addr then mask = s.off; break end
        end
    end
    if not mask then return nil end
    if show and held then
        mask[m] = true
        return false
    elseif not show and mask[m] then
        mask[m] = nil
        return true
    end
    return nil
end
_G.yoshitsune_oni_fades_transfer_piece = transfer_piece

re.on_pre_application_entry("UpdateMotion", function()
    if fade_dirty and not reframework:is_drawing_ui() then save_cfg() end
    if not cfg.enabled then
        morph.prev = -1.0
        if morph.touched then morph_restore() end
        return
    end
    if resolve_player() then update_morph() end
end)

-- After the game's material updates, including the last few fully dissolved
-- frames before it hides the Oni objects. Do not fade the player's own meshes.
re.on_frame(function()
    if morph.out and morph.out > 0 and cfg.enabled
        and resolve_player() and player.ent_addr == morph.ent then
        for _, i in ipairs(EXIT_SLOTS) do
            if resolve_slot(i) then fade_exit(slot[i], 0, morph.out) end
        end
    end
end)

re.on_script_reset(function()
    if fade_dirty then save_cfg() end
    arm_release(arm.want)
    morph_restore()
    if _G.yoshitsune_oni_fades_transfer_piece == transfer_piece then
        _G.yoshitsune_oni_fades_transfer_piece = nil
    end
end)

-- Keep widget IDs stable when the language changes.
local LANGUAGES = { zh = { "中文", "英文" }, en = { "Chinese", "English" } }
local function tr(zh, en) return cfg.language == "en" and en or zh end
local function hint(tip)
    if imgui.is_item_hovered() then imgui.set_tooltip(tip) end
end
local function fade_sliders()
    local dragging = false
    for _, item in ipairs(FADE_TIMES) do
        local key = item.key
        if key == "arm_hold_ms" then
            imgui.separator()
            imgui.text(tr("显示上限为 0 时跟随游戏动作。数值越小，渐隐开始得越早。",
                          "A limit of 0 follows the game. Shorter positive limits start fading sooner."))
        end
        imgui.set_next_item_width(210)
        local changed, value = imgui.slider_int(item[cfg.language] .. "###" .. key, cfg[key],
            0, item.max, tr("%d 毫秒", "%d ms"))
        if imgui.is_item_active() then dragging = true end
        if changed then cfg[key], fade_dirty = fade_ms(item, value), true end
        hint(item["tip_" .. cfg.language])
        if cfg[key] ~= DEFAULTS[key] then
            imgui.same_line()
            local button = imgui.small_button or imgui.button
            if button(tr("重置", "Reset") .. "###reset_" .. key) then
                cfg[key], fade_dirty = DEFAULTS[key], true
            end
        end
    end
    return dragging
end

re.on_draw_ui(function()
    if not imgui.tree_node(tr("源义经鬼化渐变", "Yoshitsune Oni Fades") .. "###YoshitsuneOniFades") then
        if fade_dirty then save_cfg() end
        return
    end
    imgui.set_next_item_width(150)
    local changed, choice = imgui.combo(tr("语言", "Language") .. "###language",
        cfg.language == "en" and 2 or 1, LANGUAGES[cfg.language])
    if changed then cfg.language, fade_dirty = choice == 2 and "en" or "zh", true end
    changed, cfg.enabled = imgui.checkbox(tr("启用鬼化渐变", "Enable Oni fades") .. "###enabled", cfg.enabled)
    if changed then fade_dirty = true end
    hint(tr("控制完整鬼化和局部鬼化的模型显隐。关闭后，部分动作可能会显示整套铠甲。",
            "Control full and partial Awakening. When disabled, limb moves may show the entire armour."))
    if cfg.enabled and not guard_ok then
        imgui.text(tr("未能监听模型显隐，手脚渐隐不可用。", "Visibility hook unavailable. Limb fades are disabled."))
    end
    imgui.separator()
    imgui.text(tr("渐变时间设为 0 时立即切换。修改从下次动作起生效。",
                  "A fade time of 0 is instant. Changes apply to the next move."))
    local dragging = fade_sliders()
    if imgui.button(tr("重置全部时间", "Reset all timings") .. "###reset_times") then
        for key, value in pairs(DEFAULTS) do cfg[key] = value end
        fade_dirty = true
    end
    if imgui.tree_node(tr("调试信息", "Diagnostics") .. "###diagnostics") then
        changed, cfg.log = imgui.checkbox(tr("记录日志", "Write a log") .. "###log", cfg.log)
        if changed then arm.log_hold, arm.log_limb, fade_dirty = 0, 0, true end
        imgui.text(player.gos and tr("已找到玩家", "Player found") or tr("等待玩家", "Waiting for player"))
        imgui.text(guard_ok and tr("显隐监听正常", "Visibility hook active") or tr("显隐监听失败", "Visibility hook unavailable"))
        local phase = morph.phase == 1 and tr("渐显", "Fading in") or
            morph.phase == -1 and tr("渐隐", "Fading out") or tr("无过渡", "Idle")
        imgui.text(tr("完整鬼化  ", "Full armour  ") .. phase)
        local kind = arm.mats_kind
        imgui.text(tr("局部鬼化  ", "Partial armour  ") .. (kind == 1 and tr("手部", "Arms") or
            kind == 2 and tr("腿部", "Legs") or kind == 3 and tr("手部和腿部", "Arms and legs") or tr("无", "None")))
        imgui.tree_pop()
    end
    if fade_dirty and not dragging then save_cfg() end
    imgui.tree_pop()
end)
