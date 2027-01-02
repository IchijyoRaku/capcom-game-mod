-- 鬼泣 5 / 快速启动，REFramework TDB 67
-- ref-skill-cli 跟踪 FlowManager：Init -> Logo -> Load -> Download -> Title。
-- updateFlowLogo 等待声音就绪和 logoSlide 播放结束。ImageSlide.pause() 会让
-- Playing 变为 false，由游戏自行回收 Logo 预制体并继续加载存档和设置。
-- ui2032GUI.updateCore 在 Title 状态查询 MenuManager.isPressAnyButton()。
-- 初始菜单交给游戏恢复上次的角色路线，仅训练场直达与训练准备指定角色。
-- 读档与启动检查通过后，在 setupDownloadToTitle 返回时处理目标。
-- updateFlowShortCut 校验训练入口。训练任务用 updateFlowTraining 末段相同的
-- setupStoryMission(true, false) 建立场景，不通过菜单触发“继续游戏”。
if reframework:get_game_name() ~= "dmc5" then return end

local flow = sdk.find_type_definition("app.FlowManager")
local title = sdk.find_type_definition("app.ui2032GUI")
local menu = sdk.find_type_definition("app.MenuManager")
local CONFIG = "DMC5QuickStart.json"
local INITIAL, MAIN, VOID = 1, 2, 3
local choices = {"Initial Menu", "Main Menu", "The Void"}
local ENTER, PICK, SETUP = 1, 2, 3
local voidChoices = {"Enter The Void", "Character Select", "Training Setup"}
local playerNames = {"Nero", "Dante", "V", "Vergil"}
local cfg = {destination = INITIAL, voidStop = ENTER, character = 1, language = "en"}
if (fs.glob(CONFIG) or {})[1] then
    local ok, data = pcall(json.load_file, CONFIG)
    if ok and type(data) == "table" and choices[data.destination] then
        cfg.destination = data.destination
        if data.language == "zh" then cfg.language = "zh" end
        if voidChoices[data.voidStop] then cfg.voidStop = data.voidStop end
        -- 旧版用路线和上次本篇角色决定训练角色，仅在迁移时读取它们。
        if playerNames[data.character] then
            cfg.character = data.character
        elseif data.route == 2 then
            cfg.character = 4
        elseif type(data.lastBase) == "number" and data.lastBase >= 0 and data.lastBase <= 2 then
            cfg.character = math.floor(data.lastBase) + 1
        end
    end
end
local function save()
    local ok, result = pcall(json.dump_file, CONFIG, cfg)
    if not ok or result == false then log.error("[DMC5QuickStart] Cannot save settings") end
end

-- 独立字体只包含本菜单所需的字形。未安装时沿用 REFramework 当前字体。
local fontOK, font = pcall(imgui.load_font, "DMC5QuickStart-CN.otf", 18,
    {0x20, 0x7E, 0x3000, 0x303F, 0x4E00, 0x9FFF, 0xFF00, 0xFFEF, 0})
local function drawMenu(zh)
    if not imgui.tree_node((zh and "鬼泣 5 - 快速启动" or "DMC5 - Quick Start") .. "###DMC5QuickStart") then return end
    local switched, lang = imgui.combo(zh and "语言" or "Language", zh and 2 or 1,
        {"English", zh and "简体中文" or "Chinese"})
    if switched then
        cfg.language = lang == 2 and "zh" or "en"
        save()
    end
    imgui.separator()
    local changed, index = imgui.combo(zh and "启动位置" or "Start at", cfg.destination,
        zh and {"初始界面", "主菜单", "训练场"} or choices)
    if changed and choices[index] then
        cfg.destination = index
        save()
    end
    if cfg.destination == VOID then
        changed, index = imgui.combo(zh and "训练场" or "The Void", cfg.voidStop,
            zh and {"直接进入训练场", "角色选择", "自定义界面"} or voidChoices)
        if changed and voidChoices[index] then cfg.voidStop = index save() end
        if cfg.voidStop == ENTER or cfg.voidStop == SETUP then
            changed, index = imgui.combo(zh and "角色" or "Character", cfg.character,
                zh and {"尼禄", "但丁", "V", "维吉尔"} or playerNames)
            if changed and playerNames[index] then cfg.character = index save() end
        end
    end
    imgui.text(zh and "下次启动时生效。所有模式均跳过启动标志。"
        or "Applies on next launch. All modes skip the logos.")
    imgui.tree_pop()
end

re.on_draw_ui(function()
    local zh = cfg.language == "zh"
    local useFont = zh and fontOK and font
    if useFont then imgui.push_font(font) end
    drawMenu(zh)
    if useFont then imgui.pop_font() end
end)

-- 固定本次启动的去向，在菜单中修改选项不会中途转场。
local destination, voidStop = cfg.destination, cfg.voidStop
local function enum(name, key)
    return sdk.find_type_definition(name):get_field(key):get_data(nil)
end
local LOGO = enum("app.FlowManager.FlowID", "Logo")
local UPDATE = enum("app.FlowManager.FlowState", "Update")
local PRESS = enum("app.ui2032GUI.State", "Title")
local SELECT = enum("app.ui2032GUI.State", "Menu")
local function flowID(name) return enum("app.FlowManager.FlowID", name) end
local function state(name) return enum("app.FlowManager.FlowState", name) end
local DOWNLOAD, TITLE, SHORTCUT = flowID("Download"), flowID("Title"), flowID("ShortCut")
local MAIN_MENU, TRAINING_MENU, GAME = flowID("MainMenu"), flowID("Training"), flowID("Game")
local LOAD, WAIT = state("Load"), state("Wait")
local ENV_MAIN = enum("app.FlowManager.EnvState", "MainMenu")
local ENV_WAIT = enum("app.FlowManager.EnvState", "Wait")
local TRAINING = enum("app.GameManager.Mode", "Training")
local STORY = enum("app.GameManager.Mode", "Story")
local MISSION = enum("app.GameManager", "TrainingMissionNo")
local REQUEST = enum("app.GameManager.ShortCutRequest", "Training")
local VERGIL = enum("app.PlayerID", "VergilPL")
local VERGIL_MENU = enum("app.PlayerID", "Vergil")
local NERO = enum("app.PlayerID", "Nero")
local DANTE = enum("app.PlayerID", "Dante")
local V = enum("app.PlayerID", "Gilver")
local playerIDs = {NERO, DANTE, V, VERGIL}
local trainingID = playerIDs[cfg.character]
local CLASSICAL = enum("app.menu.ModeType", "Classical")
local VERGIL_MODE = enum("app.menu.ModeType", "Vergil")
local characters = sdk.find_type_definition("app.GameManager")
local saves = sdk.find_type_definition("app.SaveDataManager")
local hasVergil = characters:get_method("isVergilModeExist()")
local started = saves:get_method("isGameStarted(app.menu.ModeType)")
local hasStory = saves:get_method("isStoryContinueData()")
local hasPalace = saves:get_method("isBloodyContinueData()")

local startup, confirmed, finished = false, false, false
local querying = false
local logoTicks = 0
local function passthrough(ret) return ret end
local step, waitFrames = "title", 0
local function advance(nextStep)
    step, waitFrames = nextStep, 0
    log.info("[DMC5QuickStart] " .. nextStep)
end
local function stop(reason)
    finished = true
    advance(reason)
end
local function skipLogo(manager)
    if not manager or manager.nowFlow ~= LOGO or manager.flowState ~= UPDATE then return end
    startup = true
    local slide = manager.logoSlide
    if not slide then return end
    slide:call("pause()")
    local object = slide:call("get_GameObject()")
    if object then object:call("set_DrawSelf(System.Boolean)", false) end
end

-- 初始化创建 Logo 的当帧就隐藏，防止先显示一帧。若组件随后自行开始播放，
-- 在流程检查 Playing 前再次停止。只作用于 FlowManager 持有的启动幻灯片。
sdk.hook(flow:get_method("updateFlowInit()"), function(args)
    if not finished then thread.get_hook_storage().boot = sdk.to_managed_object(args[2]) end
end, function(ret)
    skipLogo(thread.get_hook_storage().boot)
    return ret
end, true)

sdk.hook(flow:get_method("updateFlowLogo()"), function(args)
    if finished then return end
    local manager = sdk.to_managed_object(args[2])
    if not manager then return end
    if manager.flowState == UPDATE then
        logoTicks = logoTicks + 1
        skipLogo(manager)
    elseif logoTicks > 0 then
        log.info("[DMC5QuickStart] Logo finished after " .. logoTicks .. " updates")
        logoTicks = 0
    end
end, passthrough, true)

-- 只在本次启动的存档检查完成后分流。保留已有的继续记录和外部请求。
local function setPlayer(game, id)
    game:set_field("PlayingID", id)
    game:call("set_IsVergilModePlay(System.Boolean)", id == VERGIL)
    game:call("updatePlayerPadInput()")
end

local function hasStarted(mode)
    if mode == VERGIL_MODE and not hasVergil:call(nil) then return false end
    return started:call(nil, mode)
end

local function routeAfterLoad(f)
    if f.nowFlow ~= DOWNLOAD or f.nextFlow ~= TITLE then return end
    local game = sdk.get_managed_singleton("app.GameManager")
    if not game or game.shortCutExecuteParam ~= 0 or game.shortCutRequestParam ~= 0 then return end
    -- 共用菜单和原生选人页不指定路线，也不受隐藏的角色选项影响。
    if destination == MAIN or voidStop == PICK then
        if not hasStarted(CLASSICAL) and not hasStarted(VERGIL_MODE) then return end
    elseif not hasStarted(trainingID == VERGIL and VERGIL_MODE or CLASSICAL) then
        log.info("[DMC5QuickStart] Training character unavailable, keeping title")
        return
    end
    if destination == MAIN then
        game:call("set_gameMode(app.GameManager.Mode)", STORY)
        f:set_field("isMainMenuNormal", true)
        f:set_field("isMainMenuShortCut", false)
        f:set_field("SelectModeIndex", 0)
        f:set_field("reqEnvState", ENV_MAIN)
        f:set_field("nextFlow", MAIN_MENU)
        f:set_field("nowFlow", SHORTCUT)
        f:set_field("flowState", LOAD)
        stop("Loading Main Menu")
        return
    end
    if hasStory:call(nil) or hasPalace:call(nil) then
        log.info("[DMC5QuickStart] Continue data present, keeping title")
        return
    end
    -- PC 版的快捷入口直接读取待执行参数。原生代码消费参数并检查模式及资源。
    game:set_field("shortCutExecuteNo", -1)
    game:set_field("shortCutExecuteParam", REQUEST)
    f:call("setupShortCutFlow()")
    advance("Training shortcut")
end

local function afterFlow(name, expected, fn)
    sdk.hook(flow:get_method(name), function(args)
        if startup and not finished and destination ~= INITIAL and step == expected then
            thread.get_hook_storage().quickFlow = sdk.to_managed_object(args[2])
        end
    end, function(ret)
        local obj = thread.get_hook_storage().quickFlow
        if obj then
            local ok, err = pcall(fn, obj)
            if not ok then stop("Route stopped - " .. tostring(err)) end
        end
        return ret
    end, true)
end

afterFlow("setupDownloadToTitle()", "title", routeAfterLoad)
afterFlow("updateFlowShortCut()", "Training shortcut", function(f)
    if f.nowFlow ~= SHORTCUT or f.flowState ~= LOAD then return end
    if f.nextFlow ~= TRAINING_MENU then return stop("Native fallback") end
    if voidStop == PICK then return stop("Character Select") end
    local game = sdk.get_managed_singleton("app.GameManager")
    local id = trainingID
    setPlayer(game, id)
    game:call("set_gameMode(app.GameManager.Mode)", TRAINING)
    game:call("set_missionNo(System.Int32)", MISSION)
    f:call("resetPlayerSelected(app.PlayerID)", id == VERGIL and VERGIL_MENU or id)
    f:set_field("isEnterFromMain", true)
    f:set_field("isStoryContinuePlay", false)
    if voidStop == SETUP then
        f:set_field("nowFlow", TRAINING_MENU)
        f:set_field("flowState", WAIT)
        return stop("Training Setup")
    end
    f:set_field("reqEnvState", ENV_WAIT)
    f:set_field("nextFlow", GAME)
    f:set_field("nowFlow", GAME)
    f:call("setupStoryMission(System.Boolean, System.Boolean)", true, false)
    stop("Loading The Void, player " .. id)
end)

-- 初始界面及不可用时的回退才会出现标题按键提示。
sdk.hook(title:get_method("updateCore()"), function(args)
    if not startup or finished then return end
    local ui = sdk.to_managed_object(args[2])
    if not ui then return end
    if ui.state == SELECT then
        stop("Initial menu ready")
    elseif ui.state == PRESS and not confirmed then
        querying = true
    end
end, function(ret)
    querying = false
    return ret
end, true)

re.on_frame(function()
    if not startup or finished then return end
    waitFrames = waitFrames + 1
    if waitFrames > 18000 then stop("Timed out at " .. step) end
end)

sdk.hook(menu:get_method("isPressAnyButton()"), function() end, function(ret)
    if not querying then return ret end
    querying, confirmed = false, true
    log.info("[DMC5QuickStart] Confirmed title prompt")
    return sdk.to_ptr(1)
end, true)
