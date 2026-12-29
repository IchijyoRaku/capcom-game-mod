-- Yoshitsune Oni Aura | Onimusha: Way of the Sword, REFramework Lua
-- In-game trace: epvr_em514_00.pfb -> 31_epvs_em514_prg -> UNIQUE1 (2194329472).
-- One looping EFX contains all 24 emitters, including the mouth, shoulders and legs.
-- Its EPV uses Spine_0 with no offset. Bind a private EffectPlayer to the visible
-- skeleton so the normal body can be hidden and the boss's effects stay untouched.
-- TDB 82: comparing the live Spawn instances to their type-17 EFX descriptors
-- revealed a private delay range (+44/+48) and countdown (+70) per emitter.
-- Chest starts at 326/330 ticks, mask at 333. Never edit the EFX descriptors.
-- epvr_em514_00: bank 60, ID 10 = the transform burst (000, Spine_2).
-- Read the 46 emitter names at descriptor +0x28 on the live 000 instance.
-- PauseStart allocates Spawn before tick zero. Hold only the ground emitters
-- on the player's copy, then Resume so even the central crack never spawns.
-- Bank 05, SOUL_BOOST = Yoshitsune's blade (005, weapon Base). Gm800_000's
-- one-frame flag stops just the native enchantment while its replacement runs.
-- Blade_SCL_00..03 run from Z +0.103 to +0.734 in weapon root space.
-- The 005 emitters resolve Base on their immediate parent, bypassing the
-- EffectPlayer's local offset if parented directly to the weapon skeleton.
-- Main katana trail: em514 motion bank 60, ID 102, 010 / ONI_Boost, VFX_Attack.
-- Player swings use range 50-0, bank 71 (0/100) or a SoulBoostTrail Vfx.
-- Prepare 010 on its own, before 005 can suppress the native enchantment.
-- Each form owns its players, including their readiness and fade state.
-- cAttackWeak3 and cAttackStrong3 also emit a player-root slash (71-200
-- in Oni form). On the heavy finisher it begins several ticks after the blade.
-- EffectPlayer.Color multiplies the entire private player. Each individually
-- tinted body part gets a separate, masked instance of 001 only when needed.
-- epvr_pl000_Wep 05-22: 003 slot 2 is the sustained EffectLight (400 lm),
-- slot 3 is the initial flash. LightID.owner links each child PointLight
-- to its controller. The controller resets Intensity, but the player's alpha
-- scales the actual PointLight RGB linearly. Use a private light-only player.

local EFX = "Art/VFX/EffectEditor/Enemy/em514/19_em514_00_"
local SLOT = "app.cPlayerGameObjectSupporter.PLAYER_GAME_OBJECT"
local function enum(type_name, field)
    return sdk.find_type_definition(type_name):get_field(field):get_data(nil)
end
local BODY = enum(SLOT, "BODY")
local ONI_BODY = enum(SLOT, "BODY_ONI_CHANGE")
local ALL = enum("app.PlayerDef.ONI_TYPE", "ALL")
local START = enum("via.effect.PlayerAction", "Start")
local PAUSE_START = enum("via.effect.PlayerAction", "PauseStart")
local RESUME = enum("via.effect.PlayerAction", "Resume")
local KILL = enum("via.effect.PlayerAction", "Kill")
local FINISH = enum("via.effect.PlayerAction", "Finish")
local GAME_OBJECT = sdk.find_type_definition("via.GameObject")
local CREATE = GAME_OBJECT:get_method("create(System.String)")
local DESTROY = GAME_OBJECT:get_method("destroy(via.GameObject)")
local EFFECT_PLAYER = sdk.typeof("via.effect.EffectPlayer")
local HIDE_BOOST = enum("app.Gm800_000.CONTINUE_FLAG", "DISABLE_SOUL_BOOST_EFFECT")

local CONFIG = "yoshitsune_oni_aura.json"
local PARTS = {
    { "head",      { zh = "头部", en = "Head" },         { 0 } },
    { "mask",      { zh = "面具口部", en = "Mask" },     { 10, 11 } },
    { "chest",     { zh = "胸口", en = "Chest" },        { 1, 2, 3, 4, 5 } },
    { "shoulders", { zh = "双肩", en = "Shoulders" },    { 14, 15, 20, 21 } },
    { "arms",      { zh = "双臂", en = "Forearms" },     { 6, 7, 16, 17, 22, 23 } },
    { "legs",      { zh = "双腿", en = "Legs" },         { 8, 9, 12, 13, 18, 19 } },
}
local loaded, saved = pcall(json.load_file, CONFIG)
if not loaded or type(saved) ~= "table" then saved = {} end
local function setting(src, key, default)
    if type(src[key]) == "boolean" then return src[key] end
    return default
end

local BLADE_AXES = {
    -- Key, slider label, limit and default in millimetres.
    { "z", { zh = "Z 轴（刀身前后）", en = "Z (along blade)" }, 300, -92 },
    { "x", { zh = "X 轴（刀面内偏移）", en = "X (across blade)" }, 100, 0 },
    { "y", { zh = "Y 轴（刀面两侧）", en = "Y (side to side)" }, 100, 0 },
}
local function offset_mm(value, axis)
    if type(value) ~= "number" or value ~= value then return axis[4] end
    local limit = axis[3]
    return math.max(-limit, math.min(limit, math.floor(value + 0.5)))
end

-- Import the old flat set into two independent profiles, preserving false values.
local function profile(src, is_oni)
    if type(src) ~= "table" then src = saved end
    local p = {
        sync = setting(src, "sync", true),
        blade = setting(src, "blade", is_oni),
        bladeOffsetMm = {},
        trail = setting(src, "trail", is_oni),
        hideTrail = setting(src, "hideTrail", true),
        hideOriginal = setting(src, "hideOriginal", true),
    }
    for _, part in ipairs(PARTS) do
        p[part[1]] = setting(src, part[1], true)
    end
    local offset = type(src.bladeOffsetMm) == "table" and src.bladeOffsetMm or {}
    for _, axis in ipairs(BLADE_AXES) do
        p.bladeOffsetMm[axis[1]] = offset_mm(offset[axis[1]], axis)
    end
    return p
end
-- Store RGB in the low 24 bits of via.Color (ABGR). A missing body part
-- inherits the body tint, while explicit white keeps the original effect.
local WHITE = 0xffffff
-- The original 71-200 colors look orange on the dimmer body particles.
-- Use #FFE548 with #FFF49A highlights, packed as BBGGRR.
local ONI_GOLD = { body = 0x48e5ff, burst = 0x9af4ff, glow = 70, light = 10 }
local WEAPON_LIGHT = "Art/VFX/EffectEditor/Weapon/WP00_000/19_wp000_000_003.efx"
local COLOR = sdk.find_type_definition("via.Color")
local function read_colors(src)
    if type(src) ~= "table" then src = {} end
    local function rgb(key)
        local value = src[key]
        if type(value) == "number" and math.tointeger(value) and value >= 0 and value <= WHITE then
            return math.tointeger(value)
        end
    end
    local colors = { enabled = setting(src, "enabled", true) }
    local glow = type(src.bodyGlow) == "number" and math.tointeger(src.bodyGlow) or 0
    colors.bodyGlow = math.max(0, math.min(100, glow))
    for _, key in ipairs({ "body", "blade", "trail", "burst" }) do
        colors[key] = rgb(key) or WHITE
    end
    -- Migrate the retired weapon overlays without adding a second body pass.
    local overlay = src.glowMode == 2 or src.glowMode == 3 or src.glowMode == 4
    local light = type(src.lightStrength) == "number" and math.tointeger(src.lightStrength)
    colors.lightStrength = math.max(0, math.min(100, light or ONI_GOLD.light))
    if overlay then colors.bodyGlow = 0 end
    for _, part in ipairs(PARTS) do colors[part[1]] = rgb(part[1]) end
    return colors
end
local cfg = {
    language = saved.language == "en" and "en" or "zh",
    enabled = setting(saved, "enabled", true),
    normal = setting(saved, "normal", false),
    normalParts = profile(saved.normalParts, false),
    oniParts = profile(saved.oniParts, true),
    oniColors = read_colors(saved.oniColors),
    burst = setting(saved, "burst", true),
    boostOnly = setting(saved, "boostOnly", true),
}

local status = cfg.enabled and "Waiting for player" or "Off"
local save_failed, save_pending = false, false
local function save_config()
    local ok, written = pcall(json.dump_file, CONFIG, cfg)
    save_failed, save_pending = not ok or not written, false
end
local aura = { name = "YoshitsuneOniAura", id = "001", joint = "Spine_0", mask = 0 }
local highlight = { name = "YoshitsuneOniHighlight", id = aura.id, joint = aura.joint, mask = 0 }
local layers = {}
local burst = { name = "YoshitsuneOniBurst", id = "000", joint = "Spine_2" }
local function weapon_set(prefix)
    return {
        blade = { name = prefix .. "Blade", id = "005", joint = "root", isBlade = true },
        trail = { name = prefix .. "Trail", id = "010", joint = "VFX_Attack",
            groupName = "ONI_Boost", isTrail = true },
    }
end
local weapons = {
    [cfg.normalParts] = weapon_set("YoshitsuneNormal"),
    [cfg.oniParts] = weapon_set("YoshitsuneOni"),
}
local active_weapon
local OEM = sdk.typeof("via.effect.script.ObjectEffectManager2")
local hidden = {}
local owner, previous_oni, pending_burst
local color_error

-- Slot 2 is 0.7 m along local Z. Center one light on the upper body and
-- share the same amount of light between both shins to limit overlap.
local function make_light(joint, y, z, gain)
    return {
        name = "YoshitsuneOniLight_" .. joint, joint = joint, mask = 0,
        lightOffset = Vector3f.new(0, y, z - 0.7), gain = gain,
    }
end
local upper_light = make_light("Spine_2", 0.068, 0.200, 1)
local lights = {
    upper_light, make_light("L_Shin", 0, -0.040, 0.5), make_light("R_Shin", 0, -0.040, 0.5),
}
local light_error

-- The engine creates these private Spawn blocks only on the first Start.
-- Offset from the owning emitter, in EFX index order, used as a layout check.
local SPAWN_OFFSETS = {
    0x490, 0x4a8, 0x4a8, 0x468, 0x478, 0x488, 0x488, 0x488,
    0x490, 0x490, 0x498, 0x498, 0x498, 0x498, 0x498, 0x498,
    0x4a0, 0x4a0, 0x4a0, 0x4a0, 0x4a0, 0x4a0, 0x4a0, 0x4a0,
}
-- 003 has a root without a Spawn module, followed by 17 emitters.
local LIGHT_OFFSETS = {
    false, 0x498, 0x440, 0x440, 0x468, 0x460, 0x460, 0x470, 0x468,
    0x470, 0x470, 0x470, 0x478, 0x478, 0x498, 0x470, 0x470, 0x470,
}
local LIGHT_DELAYS = { 0, 5, 15, 5, 15, 15, 5, 15, 15, 15, 15, 5, 5, 5, 5, 15, 15, 15 }
-- 000, zero-based index -> Spawn offset, native delay, descriptor name ID.
-- Keep the shockwave, air pressure, airborne smoke, light and body particles.
local BURST_GROUND = {
    [0]  = { 0x450,  0, 0x6a9b06f8 }, -- inner rocks
    [1]  = { 0x458,  4, 0xf43ee84c }, -- ring of crack decals
    [2]  = { 0x448,  0, 0x28171301 }, -- central crack decal
    [5]  = { 0x458,  0, 0x9a333095 }, -- outer rocks
    [7]  = { 0x460,  1, 0x455f9605 }, -- alternate debris
    [8]  = { 0x458,  1, 0x32983351 }, -- ground fragments, fine to large
    [9]  = { 0x470,  1, 0xc45a65be },
    [10] = { 0x458,  3, 0x7f573a9f },
    [11] = { 0x4b0,  0, 0x1fea3168 },
    [20] = { 0x510, 10, 0x4afd8d3f }, -- red ground impact smoke
}
local U16 = sdk.find_type_definition("System.UInt16")
local U32 = sdk.find_type_definition("System.UInt32")
local U64 = sdk.find_type_definition("System.UInt64")
local HOLD = 30000 -- Below the signed 16-bit limit, refreshed during long sessions.
local function read64(address)
    return sdk.get_native_field(sdk.to_ptr(address), U64, "m_value")
end

local function original_delay(i)
    if i >= 1 and i <= 4 then return 326, 326 end
    if i == 5 then return 330, 330 end
    if i == 10 or i == 11 then return 333, 333 end
    if i == 16 or i == 17 then return 0, 5 end
    return 0, 0
end

-- Validate the entire set before writing anything. Pointers never survive a tick.
local function private_spawns(fx)
    local player = fx.player
    local offsets = fx ~= burst and (fx.lightOffset and LIGHT_OFFSETS or SPAWN_OFFSETS)
    local count = fx == burst and 46 or #offsets
    assert(sdk.get_tdb_version() == 82 and player:get_type_definition():get_size() == 0x370,
        "Unsupported EffectPlayer version")
    assert(player:call("get_EmitterInstanceNum") == count and player:read_dword(0x128) == count,
        "Unexpected emitter count")
    local array = player:read_qword(0x120)
    assert(array > 0x10000 and array < 0x800000000000 and array % 8 == 0, "Missing emitter array")
    local blocks, base = {}, nil
    for i = 0, count - 1 do
        local emitter = read64(array + i * 8)
        assert(emitter > 0x10000 and emitter < 0x800000000000 and emitter % 8 == 0, "Missing emitter")
        local descriptor = read64(emitter)
        base = base or descriptor
        assert(read64(emitter + 0x10) == player:get_address() and descriptor == base + 0x70 * i,
            "Wrong emitter owner or order")
        local ground = fx == burst and BURST_GROUND[i]
        local offset = ground and ground[1] or (offsets and offsets[i + 1])
        if offset then
            local spawn = read64(emitter + 0x1b0)
            assert(spawn == emitter + offset, "Unexpected Spawn layout")
            local low, high = original_delay(i)
            if ground then
                assert(descriptor > 0x10000 and descriptor < 0x800000000000 and
                    (read64(descriptor + 0x38) & 0xffffffff) == ground[3], "Unexpected ground emitter")
                low, high = ground[2], ground[2]
            elseif fx.lightOffset then
                low, high = LIGHT_DELAYS[i + 1], LIGHT_DELAYS[i + 1]
            end
            local range = read64(spawn + 0x44)
            assert(range == (low | (high << 32)) or range == 0 or range == (HOLD | (HOLD << 32))
                or (fx == upper_light and i == 2 and (range == (326 | (326 << 32))
                    or range == (333 | (333 << 32)))), "Unrecognized Spawn delay")
            blocks[i] = spawn
        end
    end
    return blocks
end

-- Configure the next Start while stopped. For disabled parts, keep the first
-- emission pending. Renew just that private countdown well before it expires.
local function set_delay(fx, spawn, enabled, low, high, renew)
    if not enabled then
        fx.refresh = 600
        low, high = HOLD, HOLD
    end
    if renew then
        if not enabled and (read64(spawn + 0x70) & 0xffff) < HOLD // 2 then
            sdk.set_native_field(sdk.to_ptr(spawn + 0x70), U16, "m_value", HOLD)
        end
    elseif read64(spawn + 0x44) ~= (low | (high << 32)) then
        sdk.set_native_field(sdk.to_ptr(spawn + 0x44), U32, "m_value", low)
        sdk.set_native_field(sdk.to_ptr(spawn + 0x48), U32, "m_value", high)
    end
end

local function apply_parts(fx, renew)
    local blocks = private_spawns(fx)
    fx.refresh = nil
    if fx == burst then
        for i in pairs(BURST_GROUND) do
            set_delay(fx, blocks[i], false, 0, 0, renew)
        end
        return
    end
    if fx.lightOffset then
        -- Root has no Spawn. Suppress the flash and all visible weapon particles.
        for i = 1, #LIGHT_OFFSETS - 1 do
            set_delay(fx, blocks[i], i == 2, fx.delay, fx.delay, renew)
        end
        return
    end
    for i, part in ipairs(PARTS) do
        local enabled = (fx.mask & (1 << (i - 1))) ~= 0
        for _, i in ipairs(part[3]) do
            local low, high = original_delay(i)
            if fx.sync and low > 0 then low, high = 0, 0 end
            set_delay(fx, blocks[i], enabled, low, high, renew)
        end
    end
end

-- Each effect owns its own holder. Reuse the player on subsequent starts.
local function stop(fx)
    if not fx.playing and not fx.fading then return end
    fx.playing, fx.priming, fx.fading = false, false, false
    if fx.object and fx.object:call("get_Valid") then
        fx.object:call("set_DrawSelf", false)
        if fx.player and fx.player:call("get_Valid") then fx.player:call("set_Action", KILL) end
    end
end

local function dispose(fx)
    pcall(stop, fx)
    if fx.object and fx.object:call("get_Valid") then
        pcall(DESTROY.call, DESTROY, nil, fx.object)
    end
    if fx.anchor and fx.anchor:call("get_Valid") then
        pcall(DESTROY.call, DESTROY, nil, fx.anchor)
    end
    local old = fx.resource
    fx.object, fx.player, fx.parent, fx.holder, fx.resource = nil, nil, nil, nil, nil
    fx.group, fx.anchor = nil, nil
    fx.appliedColor, fx.refresh = nil, nil
    if old then old:release() end
end

-- Return native trail objects to the effect pool with their original visibility.
local function restore_trails(all)
    for key, item in pairs(hidden) do
        local obj = item.object
        if not obj:call("get_Valid") then
            hidden[key] = nil
        elseif all or item.fx:call("get_isFinished") or not item.player:call("get_Valid")
            or not item.player:call("get_Running") then
            obj:call("set_DrawSelf", true)
            hidden[key] = nil
        end
    end
end

local function select_weapon(parts)
    local next_weapon = weapons[parts]
    if active_weapon == next_weapon then return end
    if active_weapon then
        pcall(restore_trails, true)
        pcall(stop, active_weapon.trail)
        pcall(stop, active_weapon.blade)
    end
    active_weapon = next_weapon
    if active_weapon then
        active_weapon.trail.error, active_weapon.blade.error = nil, nil
    end
end

local function reset()
    pcall(restore_trails, true)
    for _, weapon in pairs(weapons) do
        pcall(dispose, weapon.trail)
        pcall(dispose, weapon.blade)
    end
    active_weapon = nil
    for _, fx in ipairs({ aura, highlight, burst }) do pcall(dispose, fx) end
    for _, fx in pairs(layers) do pcall(dispose, fx) end
    for _, fx in ipairs(lights) do pcall(dispose, fx) end
    light_error = nil
    layers = {}
    owner, previous_oni, pending_burst = nil, nil, nil
end

local function valid(fx)
    return fx.object and fx.object:call("get_Valid") and fx.player and fx.player:call("get_Valid")
        and (not fx.isBlade or (fx.anchor and fx.anchor:call("get_Valid")))
end

local function write_color(player, abgr)
    local color = ValueType.new(COLOR)
    color:write_dword(0, abgr)
    player:call("set_Color", color)
end

-- Set the initial color before AutoStart, then update only on changes.
-- An unmodified player already has the white multiplier.
local function tint(fx, rgb)
    fx.tint = rgb or WHITE
    local abgr = ((fx.opacity or 255) << 24) | fx.tint
    if not fx.player or (fx.appliedColor or 0xffffffff) == abgr then return end
    if not fx.player:call("get_Valid") then return end
    local ok, err = pcall(write_color, fx.player, abgr)
    if not ok then
        if not color_error then log.error("[" .. fx.name .. "] " .. tostring(err)) end
        color_error = true
        return
    end
    fx.appliedColor = abgr
end

local function bind(fx, target)
    local parent = target:call("get_Transform")
    if not parent or not parent:call("getJointByName", fx.joint) then return false end
    local auto_start = not fx.isTrail and fx ~= burst
    if not fx.object then
        local path = fx.lightOffset and WEAPON_LIGHT or (EFX .. fx.id .. ".efx")
        fx.resource = assert(sdk.create_resource("via.effect.EffectResource", path), path):add_ref()
        fx.holder = assert(fx.resource:create_holder("via.effect.EffectResourceHolder"), "EFX holder unavailable"):add_ref()
        fx.object = assert(CREATE:call(nil, fx.name), "Could not create " .. fx.name)
        fx.object:call("set_DrawSelf", fx.mask == nil and auto_start)
    end
    local tr = fx.object:call("get_Transform")
    if fx.isBlade then
        -- Only the empty anchor follows the sword joint. Its child has no
        -- skeleton to override its offset. Quaternion.new takes w first.
        if not fx.anchor then
            fx.anchor = assert(CREATE:call(nil, fx.name .. "Anchor"), "Could not create blade anchor")
        end
        local anchor = fx.anchor:call("get_Transform")
        anchor:call("setParent", parent, false)
        anchor:call("set_ParentJoint", parent:call("getJointByName", "Base") and "Base" or fx.joint)
        anchor:call("set_LocalPosition", Vector3f.new(0, 0, 0))
        anchor:call("set_LocalRotation", Quaternion.new(1, 0, 0, 0))
        tr:call("setParent", anchor, false)
        tr:call("set_LocalPosition", fx.localPosition)
        tr:call("set_LocalRotation", Quaternion.new(1, 0, 0, 0))
    else
        tr:call("setParent", parent, false)
        tr:call("set_ParentJoint", fx.joint)
        tr:call("set_LocalPosition", fx.lightOffset or Vector3f.new(0, 0, 0))
        if fx.lightOffset then
            tr:call("set_LocalRotation", Quaternion.new(1, 0, 0, 0))
        else
            tr:call("set_LocalRotation", Quaternion.new(0, 0, 0, 1))
        end
    end
    fx.parent = target:get_address()
    if not fx.player then
        fx.player = assert(fx.object:call("createComponent", EFFECT_PLAYER), "Could not create EffectPlayer")
        if fx.groupName then
            -- Select the group before the engine allocates emitters.
            fx.group = sdk.create_instance("via.effect.GroupName"):add_ref()
            fx.group:call(".ctor")
            fx.group:call("set_Name", fx.groupName)
            fx.player:call("set_GroupEnabled", true)
            fx.player:call("setGroupNamesCount", 1)
            fx.player:call("setGroupNames", 0, fx.group)
        end
        fx.priming = fx.mask ~= nil
        tint(fx, fx.tint)
        fx.player:call("set_AutoStart", auto_start)
        fx.player:call("set_Resource", fx.holder)
        fx.playing = auto_start
    end
    return true
end

local function prepare(fx, target)
    if fx.object and not valid(fx) then
        dispose(fx)
        return false
    end
    if fx.parent ~= target:get_address() then
        if fx.playing or fx.fading then
            stop(fx) -- Kill and Start must be submitted on separate frames.
            return false
        end
        if not bind(fx, target) then return false end
    end
    return true
end

local function play(fx)
    if not fx.playing then
        if not fx.player:call("get_ReadyResource") then return false end
        if not fx.fading and fx.player:call("get_Running") then return false end
        if fx.mask ~= nil then apply_parts(fx, false) end
        fx.object:call("set_DrawSelf", true)
        fx.player:call("set_Action", START)
        fx.playing, fx.fading = true, false
    end
    return true
end

local function start(fx, target)
    return prepare(fx, target) and play(fx)
end

local function refresh_parts(fx)
    if not fx.refresh then return end
    fx.refresh = fx.refresh - 1
    if fx.refresh <= 0 then apply_parts(fx, true) end
end

local function update_layer(fx, body, mask, sync, rgb, delay)
    -- A hidden first Start allocates the private Spawn blocks before any edits.
    if fx.priming and valid(fx) then
        if fx.player:call("get_ReadyResource") and fx.player:call("get_Running") then stop(fx) end
        return false
    end
    if not body or mask == 0 then
        stop(fx)
        return true
    end
    if fx.playing and (fx.mask ~= mask or fx.sync ~= sync or fx.delay ~= delay) then
        stop(fx)
        return false
    end
    fx.mask, fx.sync, fx.delay = mask, sync, delay
    tint(fx, rgb)
    if not start(fx, body) or fx.priming then return false end
    refresh_parts(fx)
    return true
end

local function update_lights(parts, body, strength)
    local ready = true
    local upper_delay, leg_delay
    if strength > 0 and parts and body then
        if parts.head or parts.shoulders or parts.arms then
            upper_delay = 0
        elseif parts.chest or parts.mask then
            upper_delay = parts.sync and 0 or original_delay(parts.chest and 1 or 10)
        end
        if parts.legs then leg_delay = 0 end
    end
    for _, fx in ipairs(lights) do
        local delay = leg_delay
        if fx == upper_light then delay = upper_delay end
        if delay then
            -- White preserves the native gold. Only scale its light output.
            fx.opacity = math.floor(strength * fx.gain * 255 / 100 + 0.5)
            if not update_layer(fx, body, 1, true, WHITE, delay) then ready = false end
        elseif fx.playing then
            update_layer(fx, nil, 0)
        end
    end
    return ready
end

local function update_aura(parts, body, awake)
    local colors = awake and cfg.oniColors.enabled and cfg.oniColors
    local sync = parts and parts.sync
    local shared, separate, ready = 0, false, true
    for i, part in ipairs(PARTS) do
        local key, bit = part[1], 1 << (i - 1)
        local enabled = parts and parts[key]
        local custom = enabled and colors and colors[key]
        local layer = layers[key]
        if custom then
            separate = true
            if not layer and body then
                layer = { name = aura.name .. "_" .. key, id = aura.id, joint = aura.joint, mask = 0 }
                layers[key] = layer
            end
        elseif enabled then
            shared = shared | bit
        end
        if layer and not update_layer(layer, body, custom and bit or 0, sync, custom) then ready = false end
    end
    if not update_layer(aura, body, shared, sync, colors and colors.body) then ready = false end
    if not light_error then
        local ok, result = pcall(update_lights, parts, body, colors and colors.lightStrength or 0)
        if not ok then
            light_error = tostring(result)
            log.error("[YoshitsuneOniLight] " .. light_error)
            for _, fx in ipairs(lights) do pcall(dispose, fx) end
        elseif not result then
            ready = false
        end
    end
    -- The optional 001 highlight is independent of the 003 point lights.
    local strength = colors and colors.bodyGlow or 0
    local use_highlight = strength > 0
    if use_highlight or highlight.playing then
        local rgb = colors and colors.body
        if rgb == ONI_GOLD.body then rgb = ONI_GOLD.burst end
        highlight.opacity = (strength * 255 + 50) // 100
        if not update_layer(highlight, body, use_highlight and shared or 0, sync, rgb) then ready = false end
    end
    if not parts or not body then
        return parts and "Waiting for visible body" or "Waiting for full Oni form"
    end
    if shared == 0 and not separate then return "Body effects off" end
    if not ready then return "Preparing player effect" end
    return awake and "Oni aura active" or "Normal form aura active"
end

local function start_burst(body)
    if not prepare(burst, body) then return false end
    local player = burst.player
    if not player:call("get_ReadyResource") then return false end
    if not burst.playing then
        if player:call("get_Running") then return false end
        player:call("set_Action", PAUSE_START)
        burst.playing, burst.priming = true, true
        return false
    end
    if not burst.priming or not player:call("get_Paused") then return false end
    apply_parts(burst, false)
    burst.object:call("set_DrawSelf", true)
    player:call("set_Action", RESUME)
    burst.priming = false
    return true
end

local function update_burst(awake, body)
    -- Only a real transition can arm the burst. Wait briefly for the Oni mesh.
    if not awake or not cfg.burst then
        pending_burst = nil
        stop(burst)
        return
    end
    if previous_oni == false then pending_burst = 60 end
    if not pending_burst then
        if burst.playing then refresh_parts(burst) end
        return
    end
    if body and start_burst(body) then
        pending_burst = nil
    else
        pending_burst = pending_burst - 1
        if pending_burst <= 0 then
            pending_burst = nil
            stop(burst)
        end
    end
end

local function weapon_target(entity, parts)
    if not parts.blade and not parts.trail then return end
    local sb = entity:call("get_SoulBoostSupporter")
    if not sb then return end
    local gm = sb:call("getSoulBoostOwnerGimmick")
    local sword = sb:call("getSoulBoostRequestEffectFollowTarget")
    if not gm or not gm:get_type_definition():is_a("app.Gm800_000")
        or not sword or not sword:call("get_Valid") then
        return
    end
    return sword, gm, sb
end

local function update_blade(blade, parts, awake, sword, gm, sb)
    -- IsWeaponVisible controls the continuous enchantment only. A sheathed
    -- sword can still have a valid skeleton for preloading the slash trail.
    if not parts.blade or not sword or not sword:call("get_Draw") or not gm:call("get_IsWeaponVisible") then
        stop(blade)
        return
    end
    local boosted = awake or sb:call("get_IsSoulBoost")
    if not boosted and cfg.boostOnly then stop(blade) return end
    -- Bind at the selected position on first draw. Move a running enchantment
    -- without restarting its particles or changing the weapon and trail.
    local offset = parts.bladeOffsetMm
    if blade.x ~= offset.x or blade.y ~= offset.y or blade.z ~= offset.z then
        blade.localPosition = Vector3f.new(offset.x / 1000, offset.y / 1000, offset.z / 1000)
        if blade.parent == sword:get_address() and valid(blade) then
            blade.object:call("get_Transform"):call("set_LocalPosition", blade.localPosition)
        end
        blade.x, blade.y, blade.z = offset.x, offset.y, offset.z
    end
    if not start(blade, sword) then return end
    if parts.hideOriginal and boosted and blade.player:call("get_ReadyResource")
        and blade.player:call("get_Running") then
        gm:call("onContinueFlag", HIDE_BOOST)
    end
end

local function is_third_strike(character)
    local action = character:call("get_BaseCurrentAction")
    local name = action and action:get_type_definition():get_full_name():match("[^.]+$")
    return name == "cAttackWeak3" or name == "cAttackStrong3"
end

local function swing_effects(info, entity, hide_original)
    local primary, extra
    -- Soul Boost and full Oni use a dedicated list. Its entries can linger
    -- for about 90 ticks after the blade has stopped emitting.
    local support = entity:get_field("_SoulBoostTrailTrackSupporter")
    local list = support and support:get_field("_VfxList")
    if list then
        for i = 0, list:call("get_Count") - 1 do
            local entry = list:call("get_Item", i)
            local fx = entry and entry:get_field("Vfx")
            if fx and not fx:call("get_isFinishedEmitting") then
                if not hide_original then return fx end
                primary = fx
                break
            end
        end
    end
    -- Check the range tracks even when the boosted blade is already active.
    -- Only the two finishers can replace a second, player-root slash.
    local character = info:call("get_Character")
    local root = character and character:call("get_GameObject")
    local oem = root and root:call("getComponent", OEM)
    local ranges = oem and oem:get_field("CreatedEffectFromRangeTrack")
    local count = ranges and ranges:call("get_Count") or 0
    for i = 0, count - 1 do
        local range = ranges:call("get_Item", i)
        local id = range and range:get_field("Id")
        if id and not range:get_field("IsDelete") and not range:get_field("IsNoEffect") then
            local bank, slot = id:get_field("ContainerID"), id:get_field("ElementID")
            local main = not primary and ((bank == 50 and slot == 0)
                or (bank == 71 and (slot == 0 or slot == 100)))
            local secondary = ((bank == 71 and slot >= 200 and slot <= 202)
                or (bank == 60 and slot >= 170 and slot <= 172)) and is_third_strike(character)
            if main or secondary then
                local effects = range:get_field("ContainerList")
                if effects and effects:call("get_Count") > 0 then
                    local fx = effects:call("get_Item", 0)
                    if fx and not fx:call("get_isFinishedEmitting") then
                        if secondary then extra = fx else primary = fx end
                        if primary and (extra or not hide_original) then break end
                    end
                end
            end
        end
    end
    if primary or extra then return primary, extra end
    -- Motion tracks can be present before a native effect container exists.
    -- Only use an active DrawOn sample, never the entire attack animation.
    local tracks = support and support:get_field("_TrackCache")
    if tracks then
        for i = 0, tracks:call("get_Count") - 1 do
            local track = tracks:call("get_Item", i)
            if track and track:call("get_DrawOn") then return nil, nil, true end
        end
    end
end

local function hide_trail(fx)
    local players = fx:call("getAllPlayers")
    if not players then return end
    for i = 0, players:call("get_Count") - 1 do
        local p = players:call("get_Item", i)
        local obj = p and p:call("get_Valid") and p:call("get_GameObject")
        if obj and obj:call("get_Valid") and obj:call("get_DrawSelf")
            and obj:call("get_Name") == "effect_Player_00" then
            hidden[obj:get_address()] = { object = obj, player = p, fx = fx }
            obj:call("set_DrawSelf", false)
        end
    end
end

local function update_trail(trail, info, entity, parts, sword)
    if not parts.trail or not sword then
        restore_trails(true)
        stop(trail)
        return
    end
    -- Load 010 with AutoStart off even when neither form uses Blade VFX.
    if not prepare(trail, sword) then restore_trails(true) return end
    restore_trails(not parts.hideTrail)
    local primary, extra, draw = swing_effects(info, entity, parts.hideTrail)
    if not primary and not extra and not draw then
        if trail.playing and valid(trail) then
            -- Finish lets the ribbon dissipate. Start can resume it on the
            -- next combo hit even while the previous particles are fading.
            trail.player:call("set_Action", FINISH)
            trail.playing, trail.fading = false, true
        end
        return
    end
    if trail.playing and not trail.player:call("get_Running") then trail.playing = false end
    if play(trail) and parts.hideTrail and trail.player:call("get_Running") then
        if primary then hide_trail(primary) end
        if extra then hide_trail(extra) end
    end
end

-- A missing weapon or optional asset should never take down the other effects.
local function run_optional(fx, fn, ...)
    if fx.error then return end
    local ok, err = pcall(fn, ...)
    if not ok then
        fx.error = tostring(err)
        log.error("[" .. fx.name .. "] " .. fx.error)
        if fx.isTrail then pcall(restore_trails, true) end
        pcall(dispose, fx)
    end
end

local function update()
    if not cfg.enabled and not owner then return end
    local pm = sdk.get_managed_singleton("app.PlayerManager")
    local info = pm and pm:call("getControllingPlayer")
    local entity = info and info:call("get_CharacterEntity")
    if owner and (not entity or owner ~= entity:get_address()) then
        reset()
        status = cfg.enabled and "Waiting for player" or "Off"
        return
    end
    if not cfg.enabled then
        -- Preserve the private players across rapid menu toggles. A hidden
        -- priming pass must still finish before the aura can be stopped.
        select_weapon(nil)
        stop(burst)
        update_aura(nil, nil, false)
        previous_oni, pending_burst = nil, nil
        return
    end
    if not entity then status = "Waiting for player" return end
    owner = entity:get_address()
    local oni = entity:call("get_OniSupporter")
    local awake = oni and oni:call("isOniChangeModeOn", ALL)
    local parts = awake and cfg.oniParts or (cfg.normal and cfg.normalParts or nil)
    local gos = parts and entity:call("get_GameObjectSupporter")
    local body = gos and gos:call("getGameObject", awake and ONI_BODY or BODY)
    if body and (not body:call("get_Valid") or not body:call("get_Draw")) then body = nil end

    select_weapon(parts)
    local colors = awake and cfg.oniColors.enabled and cfg.oniColors
    tint(burst, colors and colors.burst)
    run_optional(burst, update_burst, awake, body)
    previous_oni = awake
    if active_weapon then
        local blade, trail = active_weapon.blade, active_weapon.trail
        local ok, sword, gm, sb = pcall(weapon_target, entity, parts)
        if not ok then
            if not active_weapon.error then log.error("[Yoshitsune weapon] " .. tostring(sword)) end
            sword = nil
        end
        active_weapon.error = not ok
        tint(trail, colors and colors.trail)
        tint(blade, colors and colors.blade)
        run_optional(trail, update_trail, trail, info, entity, parts, sword)
        run_optional(blade, update_blade, blade, parts, awake, sword, gm, sb)
    end
    status = update_aura(parts, body, awake)
end

re.on_pre_application_entry("UpdateMotion", function()
    local ok, err = pcall(update)
    if not ok then
        cfg.enabled = false
        status = "Script error. See the log for details."
        log.error("[Yoshitsune Oni Aura] " .. tostring(err))
        reset()
    end
end)

re.on_script_reset(function()
    reset()
    if save_pending then save_config() end
end)

local function color_vector(rgb)
    return Vector3f.new((rgb & 255) / 255, ((rgb >> 8) & 255) / 255, ((rgb >> 16) & 255) / 255)
end

local function channel(value)
    return math.max(0, math.min(255, math.floor(value * 255 + 0.5)))
end

local function set_body_colors(colors, body, burst_color, glow, light)
    colors.body, colors.burst = body, burst_color
    colors.bodyGlow = glow or 0
    colors.lightStrength = light or 0
    for _, part in ipairs(PARTS) do colors[part[1]] = nil end
end

local function tr(zh, en)
    if cfg.language == "en" then return en end
    return zh
end

local STATUS_ZH = {
    ["Waiting for player"] = "等待玩家角色加载",
    ["Off"] = "已关闭",
    ["Waiting for visible body"] = "等待角色模型显示",
    ["Waiting for full Oni form"] = "等待进入鬼化",
    ["Body effects off"] = "身体特效已关闭",
    ["Preparing player effect"] = "正在准备角色特效",
    ["Oni aura active"] = "鬼化特效已启用",
    ["Normal form aura active"] = "常态特效已启用",
    ["Script error. See the log for details."] = "脚本出错，详情请查看日志。",
}

local LANGUAGES = { zh = { "中文", "英文" }, en = { "Chinese", "English" } }
re.on_draw_ui(function()
    if not imgui.tree_node(tr("源义经鬼化特效", "Yoshitsune Oni Aura") .. "###YoshitsuneOniAura") then
        if save_pending then save_config() end
        return
    end
    local changed, adjusting = false, false
    imgui.set_next_item_width(150)
    local selected, index = imgui.combo(tr("语言", "Language") .. "###language",
        cfg.language == "en" and 2 or 1, LANGUAGES[cfg.language])
    if selected then
        cfg.language, changed = index == 2 and "en" or "zh", true
    end
    local function option(target, key, label)
        local id = target == cfg.oniParts and "oni" or target == cfg.normalParts and "normal"
            or target == cfg.oniColors and "colors" or "global"
        local clicked, value = imgui.checkbox(label .. "###" .. id .. "_" .. key, target[key])
        if not clicked then return end
        target[key], changed = value, true
        if target == cfg and key == "enabled" then status = value and "Waiting for player" or "Off" end
        if key == "blade" or key == "trail" then weapons[target][key].error = nil end
        if key == "burst" then burst.error = nil end
    end
    local function blade_position(offset)
        if not imgui.tree_node(tr("刀身附魔位置", "Blade VFX Position") .. "###bladePosition") then return end
        imgui.text(tr("Z 轴负值靠近刀柄，正值靠近刀尖。默认值为 -92 毫米。",
            "Negative Z moves toward the hilt, positive Z toward the tip. Default is -92 mm."))
        for _, axis in ipairs(BLADE_AXES) do
            local key, label, limit = axis[1], axis[2], axis[3]
            if imgui.button(tr(key:upper() .. " 归零", "Reset " .. key:upper())) then
                offset[key], changed = 0, true
            end
            imgui.same_line()
            local moved, value = imgui.slider_int(label[cfg.language], offset[key], -limit, limit, tr("%d 毫米", "%d mm"))
            if imgui.is_item_active() then adjusting = true end
            if moved then offset[key], changed = offset_mm(value, axis), true end
        end
        imgui.tree_pop()
    end
    local function color_menu()
        if not imgui.tree_node(tr("鬼化配色", "Oni Colors") .. "###oniColors") then return end
        local colors = cfg.oniColors
        option(colors, "enabled", tr("启用鬼化调色", "Enable Oni Tint"))
        imgui.text(tr("白色保留原色，深色会降低亮度。", "White keeps the original color. Darker colors reduce brightness."))
        if imgui.button(tr("明亮鬼化金（身体与爆发）", "Bright Oni Gold (Body and Burst)")) then
            set_body_colors(colors, ONI_GOLD.body, ONI_GOLD.burst, ONI_GOLD.glow, ONI_GOLD.light)
            light_error = nil
            changed = true
        end
        imgui.same_line()
        if imgui.button(tr("还原身体与爆发", "Reset Body and Burst")) then
            set_body_colors(colors, WHITE, WHITE)
            changed = true
        end
        if not colors.enabled then imgui.text(tr("启用鬼化调色后生效。", "Enable Oni Tint to apply these colors.")) end
        local function edit(key, label, part)
            if imgui.button((part and tr("跟随", "Inherit") or tr("原色", "Reset")) .. "##" .. key) then
                if part then colors[key] = nil else colors[key] = WHITE end
                if key == "body" then colors.bodyGlow, colors.lightStrength = 0, 0 end
                changed = true
            end
            imgui.same_line()
            imgui.set_next_item_width(175)
            local rgb = colors[key] or colors.body
            local moved, v = imgui.color_edit3(label, color_vector(rgb), 0)
            if imgui.is_item_active() then adjusting = true end
            if moved then
                colors[key] = channel(v.x) | (channel(v.y) << 8) | (channel(v.z) << 16)
                changed = true
            end
        end
        edit("body", tr("身体主色", "Body Color"))
        imgui.set_next_item_width(220)
        local moved, strength = imgui.slider_int(tr("身体高光强度", "Body Highlight Strength"), colors.bodyGlow, 0, 100, "%d%%")
        if imgui.is_item_active() then adjusting = true end
        if moved then colors.bodyGlow, changed = math.max(0, math.min(100, strength)), true end
        imgui.set_next_item_width(220)
        local adjusted, light = imgui.slider_int(tr("环境光照强度", "Light Intensity"), colors.lightStrength, 0, 100, "%d%%")
        if imgui.is_item_active() then adjusting = true end
        if adjusted then
            colors.lightStrength = math.max(0, math.min(100, light))
            light_error, changed = nil, true
        end
        imgui.text(tr("0% 关闭照明。100% 时上身与原版附魔等亮，双腿各一半。",
            "0% turns the lights off. At 100%, the upper body matches the original Blade VFX and each leg gets half."))
        if light_error then imgui.text(tr("环境光照已停用，详情请查看日志。", "Lighting disabled. See the log for details.")) end
        edit("burst", tr("鬼化爆发", "Oni Burst"))
        edit("blade", tr("刀身附魔", "Blade VFX"))
        edit("trail", tr("挥刀轨迹", "Slash Trail"))
        local match = imgui.button(tr("全部使用身体主色", "Apply Body Color to All"))
        imgui.same_line()
        local reset_all = imgui.button(tr("全部恢复原色", "Reset All Colors"))
        if match or reset_all then
            local rgb = reset_all and WHITE or colors.body
            set_body_colors(colors, rgb, rgb, reset_all and 0 or colors.bodyGlow, reset_all and 0 or colors.lightStrength)
            colors.blade, colors.trail = rgb, rgb
            changed = true
        end
        if imgui.tree_node(tr("分部位调色", "Body Part Colors") .. "###partColors") then
            imgui.text(tr("改色后独立生效，点「跟随」恢复身体主色。",
                "Each part can have its own color. Select Inherit to use the body color."))
            for _, part in ipairs(PARTS) do
                edit(part[1], part[2][cfg.language], true)
            end
            imgui.tree_pop()
        end
        if color_error then imgui.text(tr("调色失败，详情请查看日志。", "Tint failed. See the log for details.")) end
        imgui.tree_pop()
    end
    local function menu(label, parts, is_oni)
        if not imgui.tree_node(label) then return end
        if is_oni then
            color_menu()
            option(cfg, "burst", tr("进入鬼化时爆发", "Burst on Oni Transformation"))
        else
            option(cfg, "normal", tr("启用常态特效", "Enable Normal Form Effects"))
        end
        option(parts, "sync", tr("面具和胸口同步出现", "Show Mask and Chest Immediately"))
        for _, part in ipairs(PARTS) do option(parts, part[1], part[2][cfg.language]) end
        imgui.separator()
        option(parts, "blade", tr("源义经刀身附魔", "Yoshitsune's Blade VFX"))
        if parts.blade then
            if not is_oni then option(cfg, "boostOnly", tr("仅气焰时附魔", "Blade VFX Only During Soul Boost")) end
            option(parts, "hideOriginal", tr("隐藏原有刀身附魔", "Hide Original Blade VFX"))
            blade_position(parts.bladeOffsetMm)
        end
        option(parts, "trail", tr("暗红挥刀轨迹", "Dark Red Slash Trail"))
        if parts.trail then option(parts, "hideTrail", tr("隐藏原有刀轨", "Hide Original Slash Trail")) end
        if weapons[parts].error then
            imgui.text(tr("无法获取武器，详情请查看日志。", "Weapon unavailable. See the log for details."))
        end
        if weapons[parts].blade.error then
            imgui.text(tr("刀身附魔加载失败，详情请查看日志。", "Blade VFX failed to load. See the log for details."))
        end
        if weapons[parts].trail.error then
            imgui.text(tr("挥刀轨迹加载失败，详情请查看日志。", "Slash trail failed to load. See the log for details."))
        end
        imgui.tree_pop()
    end
    option(cfg, "enabled", tr("启用", "Enabled"))
    menu(tr("鬼化", "Oni Form") .. "###oniForm", cfg.oniParts, true)
    menu(tr("常态", "Normal Form") .. "###normalForm", cfg.normalParts, false)
    -- Preview every tick, but only write the file after the slider is released.
    if changed then save_pending = true end
    if save_pending and not adjusting then save_config() end
    if save_failed then imgui.text(tr("配置保存失败。", "Could not save settings.")) end
    if burst.error then imgui.text(tr("鬼化爆发加载失败，详情请查看日志。", "Oni burst failed to load. See the log for details.")) end
    imgui.text(tr(STATUS_ZH[status], status))
    imgui.tree_pop()
end)
