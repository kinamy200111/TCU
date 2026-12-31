--[[
================================================================================
  TCU-Auto  v1.0 WIP  —  автофарм-хаб для Shattered Bonds
--------------------------------------------------------------------------------
  Статус: WIP. Пользователь сообщил, что запустил предыдущую версию и Glock
          стрелял/попадал. Этот обновлённый файл ещё не перезапущен в Roblox.
  Цикл:
    1. Лобби       — голос за режим, телепорт на круг деплоя, Ready.
    2. Подготовка  — партнёр (SpawnPartner), Playable Protocol (50 UP),
                     EquipPlayable, прокачка Tech под требования персонажа.
    3. Фарм UP     — обычный персонаж с револьвером, пока не хватит на титана.
    4. Трансформ   — EquipPlayable + TransformWithCutsceneRequest.
    5. Бой         — CFrame-орбита + runtime Skillset/CharacterRemotes; Click
                     без синтетического combo payload.
    6. Смерть/конец матча — возврат в лобби, цикл повторяется.

  Историческая база: ShatteredBondsFarm.lua v0.14 (не считать её build validation).
  Поверх базы: кэш врагов, адаптивная орбита по размеру цели, фильтр
  абилок (CFG.AbilityOff), собственный GUI со статусом и тумблерами.

  Управление на лету: _G.TCU_AUTO_CFG — те же поля, что в CFG ниже.
  Остановка: кнопка Stop в GUI или _G.TCU_AUTO_TOKEN = "stop".
================================================================================
]]
local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService       = game:GetService("HttpService")
local RunService        = game:GetService("RunService")
local TeleportService   = game:GetService("TeleportService")
local Workspace         = workspace
local LP = Players.LocalPlayer

--============================== НАСТРОЙКИ =====================================
local CFG = {
    Mode = "Shattered Bonds",
    ForbiddenModes = {},

    -- приоритет playable: берём первый доступный по владению + требованиям
    Priority = {
        "Ultimate Giant Camcorder",
        "Ultimate Giant Amplifier",
        "Giant Stellar",
        "Giant Screen",
        "Giant Camcorder",
        "Giant Amplifier",
        "Giant Watch",
        "Camcorder Woman",
    },
    PlayableSelection = "Auto (priority)",
    WaitForTop       = true,    -- ждать топ-персонажа, а не трансформироваться в слабого
    FallbackAfterWave = 6,      -- аварийный трансформ: волна >= N и HP < 50%
    FallbackHpRatio   = 0.25,   -- ...или HP ниже этой доли

    -- модули (тумблеры в GUI их же и переключают)
    SpawnPartner = true,
    PartnerName  = "Selected",  -- выбранный в штатном Choose Unit (LP.Characters, Selected)
    BuyProtocol  = true,        -- Playable Protocol за 50 UP
    UpgradeTech  = true,
    AutoEquip    = true,
    GunFarm      = true,
    Abilities    = true,
    Click        = true,
    AutoEventQTE = true,
    Orbit        = true,
    AdaptiveOrbit = true,       -- радиус/высота под размер цели
    EnemyOrbitRadius = 120,     -- базовый радиус для ручного Enemy orbit
    EnemyOrbitHeight = 25,
    OverheadOrbitOffset = 24,   -- зазор над верхом модели цели
    FlameOrbitRadius = 95,      -- настраиваемая дистанция под Flamethrower; фактическая дальность не измерена
    FlameOrbitHeight = 12,
    NoclipOrbit  = true,        -- только в Enemy orbit; исходный CanCollide восстанавливается
    LockCamera   = false,       -- доводить камеру на цель (может мешать ручному обзору)
    AFK          = true,
    AutoAnalysis = false,
    AnalysisCategory = "All",
    AnalysisTargetLevel = 5,
    AutoUniverseLevel = false,
    UniverseLevelTarget = 3,
    AutoShopPurchase = false,
    ShopItem = "None",
    AutoLobbyPurchase = false,
    LobbyPurchaseType = "None",
    LobbyPurchaseCategory = "None",
    LobbyPurchaseItem = "None",
    AutoLobbyPartnerEquip = false,
    LobbyPartnerSelection = "None",

    -- бой
    OrbitSpeed    = 0.55,       -- угловая скорость орбиты, рад/с
    MoveSpeed     = 1300,       -- макс. скорость перепозиционирования, studs/s
    StickyTime    = 6,          -- сколько секунд держим одну цель
    AbilityRange  = 500,
    ClickRange    = 160,
    ClickInterval = 0.45,
    AbilityMinGap = 1.2,
    ShieldHpRatio = 0.6,        -- Shield держим только ниже этого HP
    FlightMode    = "Map route",
    RouteRootName = "BaseThings", -- live TCU root containing the ally spawn zone
    RouteSpawnFolderName = "NPCSpawnPosition",
    RouteZoneName = "Allies",
    RouteAltitude = 65,
    RouteMargin   = 40,

    -- абилки, которые никогда не жмём (добавь имена из Skillset)
    AbilityOff = {},

    -- служебные remote, которые не являются абилками
    Ignore = {
        ["ChangeMode"] = true, ["GreetHim"] = true, ["TackleMovement"] = true,
        ["CamcorderFx"] = true, ["CamcorderAim"] = true, ["CoreFlameFx"] = true,
        ["MousePointUpdate"] = true, ["AimControl"] = true, ["Knife Mode"] = true,
    },
    -- тяжёлые абилки: минимальный интервал между применениями, с
    Heavy = {
        ["Stomp"] = 3, ["Core Flame"] = 4, ["Tackle"] = 5, ["Slam"] = 4,
        ["Blast Barrage"] = 5, ["Sound Blast"] = 4, ["RSOD"] = 6, ["GiantDiveFx"] = 6,
        ["KnifeBlast"] = 4, ["Gravity Gun"] = 3, ["Hold"] = 2.5, ["Reload"] = 3,
        ["FlashCannon"] = 2.5, ["Core"] = 4, ["Activate"] = 4,
    },

    GunRange    = 550,
    GunInterval = 0.2,
    GunSelection = "Auto (priority)",
    GunRemoteName = "FireGun", -- live Glock observed; user reports hits; Revolver payload in historical client
    Debug       = true,
}

local function cloneConfigValue(value)
    if type(value) ~= "table" then return value end
    local copy = {}
    for key, child in pairs(value) do copy[key] = cloneConfigValue(child) end
    return copy
end
local CFG_DEFAULTS = cloneConfigValue(CFG)

local AUTO_GUN = "Auto (priority)"
local GUN_NAMES = {
    "Glock", "StunGun", "Revolver", "Small Laser Gun", "Large Laser Gun",
    "Flamethrower", "EPD",
}
local inheritedConfig = type(_G.TCU_AUTO_CFG) == "table" and _G.TCU_AUTO_CFG or nil
local LAST_GUN_PATH = "TCU_Auto/last-selection.json"
local function validGunSelection(value)
    if value == AUTO_GUN then return true end
    if type(value) ~= "string" then return false end
    for _, name in ipairs(GUN_NAMES) do
        if value == name then return true end
    end
    return false
end
local function readLastGunSelection()
    if type(readfile) ~= "function" then return nil end
    local ok, text = pcall(readfile, LAST_GUN_PATH)
    if not ok or type(text) ~= "string" then return nil end
    local decoded, data = pcall(function() return HttpService:JSONDecode(text) end)
    if not decoded or type(data) ~= "table" or data.schema ~= 1 then return nil end
    return validGunSelection(data.GunSelection) and data.GunSelection or nil
end
local function persistGunSelection(value)
    if not validGunSelection(value) or type(writefile) ~= "function" then return false end
    if type(makefolder) == "function" then pcall(makefolder, "TCU_Auto") end
    local encoded, text = pcall(function()
        return HttpService:JSONEncode({ schema = 1, GunSelection = value })
    end)
    if not encoded then return false end
    local wrote = pcall(writefile, LAST_GUN_PATH, text)
    return wrote
end
if inheritedConfig and validGunSelection(inheritedConfig.GunSelection) then
    CFG.GunSelection = inheritedConfig.GunSelection
end
local storedGunSelection = readLastGunSelection()
if storedGunSelection then CFG.GunSelection = storedGunSelection end

local CONTINUOUS_GUNS = {
    ["Flamethrower"] = true,
    ["Small Laser Gun"] = true,
    ["Large Laser Gun"] = true,
}
local POSITION_FIRE_GUNS = { Glock = true, Revolver = true }

local previousStop = _G.TCU_AUTO_STOP
if type(previousStop) == "function" then pcall(previousStop, "replaced") end
local previousUI = _G.TCU_AUTO_UI
_G.TCU_AUTO_TOKEN = "replaced"
if previousUI then pcall(function() previousUI:Destroy() end) end
if _G.TCU_AUTO_UI == previousUI then _G.TCU_AUTO_UI = nil end
local function destroyDuplicateHubGuis()
    local containers = {}
    local coreOk, coreGui = pcall(function() return game:GetService("CoreGui") end)
    if coreOk and coreGui then containers[#containers + 1] = coreGui end
    local playerGui = LP:FindFirstChildOfClass("PlayerGui")
    if playerGui then containers[#containers + 1] = playerGui end
    for _, container in ipairs(containers) do
        local okChildren, children = pcall(function() return container:GetChildren() end)
        if okChildren and type(children) == "table" then
            for _, child in ipairs(children) do
                if child.Name == "TCU_AutoGui" then
                    pcall(function() child:Destroy() end)
                end
            end
        end
    end
end
destroyDuplicateHubGuis()
_G.TCU_AUTO_CFG = CFG

--============================== ИНФРАСТРУКТУРА ================================
local RUN_ID = tostring(os.clock()) .. "_" .. tostring(math.random(1, 1e6))
_G.TCU_AUTO_TOKEN = RUN_ID
local CONNS = {}
local ui = nil
local releaseGun
local gunHeldTool = nil
local cleanupDone = false
local restoreOrbitNoclip
local state = {
    paused = true,
    phase = "?",
    movement = "idle",
    targetName = "-",
    playable = "-",
    enemyDist = 0,
    protocolStatus = "idle",
    note = "Automation paused by default; click Resume automation to start",
}
local function cleanupHub(reason)
    if cleanupDone then return end
    cleanupDone = true
    if _G.TCU_AUTO_TOKEN == RUN_ID then _G.TCU_AUTO_TOKEN = reason or "stopped" end
    if releaseGun then pcall(releaseGun) end
    if restoreOrbitNoclip then pcall(restoreOrbitNoclip) end
    for _, connection in ipairs(CONNS) do
        pcall(function()
            if typeof(connection) == "RBXScriptConnection" then connection:Disconnect() end
        end)
    end
    if ui then pcall(function() ui:Destroy() end) end
    if _G.TCU_AUTO_UI == ui then _G.TCU_AUTO_UI = nil end
    if _G.TCU_AUTO_STOP == cleanupHub then _G.TCU_AUTO_STOP = nil end
end
_G.TCU_AUTO_STOP = cleanupHub
local function alive()   return _G.TCU_AUTO_TOKEN == RUN_ID end
local function running() return alive() and not state.paused end

local Events        = ReplicatedStorage:WaitForChild("Events")
local GameValues    = Workspace:WaitForChild("GameValues")
local Technology    = GameValues:WaitForChild("Technology")
local GameStarted   = GameValues:WaitForChild("GameStarted")
local AFKCheckEvent = ReplicatedStorage:FindFirstChild("AFKCheckEvent")

local function log(...)
    if CFG.Debug then print("[TCU-Auto]", ...) end
end

local function safeFire(remote, ...)
    if not remote then return false end
    local args = { ... }
    local nargs = select("#", ...)
    local ok = pcall(function()
        if nargs == 0 then
            remote:FireServer()
        elseif nargs == 1 then
            remote:FireServer(args[1])
        elseif nargs == 2 then
            remote:FireServer(args[1], args[2])
        else
            remote:FireServer(args[1], args[2], args[3])
        end
    end)
    return ok
end

local function safeInvoke(remote, ...)
    if not remote then return nil end
    local args = { ... }
    local nargs = select("#", ...)
    local ok, res = pcall(function()
        if nargs == 0 then
            return remote:InvokeServer()
        elseif nargs == 1 then
            return remote:InvokeServer(args[1])
        elseif nargs == 2 then
            return remote:InvokeServer(args[1], args[2])
        else
            return remote:InvokeServer(args[1], args[2], args[3])
        end
    end)
    if ok then return res end
    return nil
end

--============================== ХЕЛПЕРЫ =======================================
local function getChar()
    local ch = LP.Character
    if not ch or not ch.Parent then return nil end
    local hum = ch:FindFirstChildOfClass("Humanoid")
    if not hum or hum.Health <= 0 then return nil end
    local root = ch:FindFirstChild("HumanoidRootPart")
    if not root then return nil end
    return ch, hum, root
end

local function inMatch()   return GameStarted.Value == true end
local function shopActive() return Workspace:GetAttribute("ShopActive") == true end

local function waveNum()
    local w = GameValues:FindFirstChild("Wave")
    return (w and w.Value) or 0
end

local function leaderVal(name)
    local ls = LP:FindFirstChild("leaderstats")
    local v = ls and ls:FindFirstChild(name)
    if not v then return nil end
    local ok, value = pcall(function() return tonumber(v.Value) end)
    return ok and value or nil
end

local function leaderDisplay(name)
    local value = leaderVal(name)
    return value ~= nil and tostring(value) or "?"
end

local function hasProtocol()
    if LP.Backpack:FindFirstChild("Playable Protocol") then return true end
    local ch = LP.Character
    if not ch then return false end
    if ch:FindFirstChild("Playable Protocol") then return true end
    -- A confirmed active playable morph means its Protocol has already been used this match.
    local morphName = ch:GetAttribute("MorphName")
    if type(morphName) == "string" and morphName ~= "" then
        local remotes = ReplicatedStorage:FindFirstChild("CharacterRemotes")
        if remotes and remotes:FindFirstChild(morphName) then return true end
    end
    return false
end

state.protocolPurchaseRecorded = function()
    local ch = LP.Character
    if not ch then return false end
    local purchases = ch:FindFirstChild("Purchases")
    local count = purchases and purchases:FindFirstChild("Playable Protocol")
    if count then
        local ok, value = pcall(function() return tonumber(count.Value) end)
        if ok and value and value > 0 then return true end
    end
    return false
end

local function isDeployed(ch)
    local st = ch and ch:FindFirstChild("Status")
    local d = st and st:FindFirstChild("Deployed")
    return d ~= nil and d.Value == true
end

--============================== PLAYABLE ======================================
local reqCache = nil

local function requirements()
    if reqCache then return reqCache end
    local mod = ReplicatedStorage:FindFirstChild("PlayableRequirement")
    if not mod then
        state.requirementsFailure = "ReplicatedStorage.PlayableRequirement ModuleScript missing"
        return nil
    end
    local ok, data = pcall(require, mod)
    if not ok then
        state.requirementsFailure = "PlayableRequirement require failed: " .. tostring(data)
        return nil
    end
    if type(data) ~= "table" then
        state.requirementsFailure = "PlayableRequirement returned " .. typeof(data) .. ", expected table"
        return nil
    end
    reqCache = data
    state.requirementsFailure = nil
    return data
end

local function reqOf(name)
    local data = requirements()
    if not data then return nil end
    local entry = data[name]
    if type(entry) ~= "table" then
        state.requirementsFailure = "PlayableRequirement has no table entry for " .. tostring(name)
        return nil
    end
    state.requirementsFailure = nil
    return entry
end

local function owned(name)
    local pd = LP:FindFirstChild("PlayableData")
    local v = pd and pd:FindFirstChild(name)
    return v ~= nil and v.Value == true
end

local function numericValue(valueObject)
    if not valueObject then return nil end
    local ok, value = pcall(function() return tonumber(valueObject.Value) end)
    if not ok then return nil end
    return value
end

local function levelOf(stat)
    local v = Technology:FindFirstChild(stat .. "Level") or Technology:FindFirstChild(stat)
    return numericValue(v)
end

local function techCheck(name)
    local r = reqOf(name)
    if type(r) ~= "table" then return false, state.requirementsFailure or "requirements unavailable" end
    if type(r.Tech) ~= "table" then return true end
    for key, target in pairs(r.Tech) do
        local stat = key:gsub("Level$", "")
        local required = tonumber(target)
        if not required or required < 0 then
            return false, "invalid technology requirement: " .. tostring(key)
        end
        local current = levelOf(stat)
        if current == nil then return false, "technology level missing: " .. stat end
        if current < required then
            return false, string.format("technology %s %s/%s", stat, tostring(current), tostring(required))
        end
    end
    return true
end

local function techOk(name)
    local ok = techCheck(name)
    return ok
end

local function requirementCosts(name)
    local r = reqOf(name)
    if type(r) ~= "table" then return nil, nil, state.requirementsFailure or "requirements unavailable" end
    if type(r.leaderstats) ~= "table" then return nil, nil, "leaderstats requirements missing" end
    local up = tonumber(r.leaderstats.UniversePiece)
    local resources = tonumber(r.leaderstats.Resources)
    if not up or up < 0 then return nil, nil, "UniversePiece requirement missing or invalid" end
    if not resources or resources < 0 then return nil, nil, "Resources requirement missing or invalid" end
    return up, resources
end

local function activeMode()
    local modes = GameValues:FindFirstChild("GameModes")
    if not modes then return nil end
    for _, v in ipairs(modes:GetChildren()) do
        if v:IsA("BoolValue") and v.Value == true then return v.Name end
    end
    return nil
end

local function availableModes()
    local names = {}
    local modes = GameValues:FindFirstChild("GameModes")
    if modes then
        for _, value in ipairs(modes:GetChildren()) do
            if value:IsA("BoolValue") then names[#names + 1] = value.Name end
        end
    end
    table.sort(names)
    if #names == 0 then names[1] = "Unavailable" end
    return names
end

local function modeAvailable(name)
    for _, modeName in ipairs(availableModes()) do
        if modeName == name then return true end
    end
    return false
end

local function modeOk()
    local m = activeMode()
    if m == nil then return false end
    if CFG.ForbiddenModes[m] then return false end
    -- CFG.Mode задаёт цель голосования; после старта следуем фактически выбранному режиму.
    return true
end

-- текущий активный playable (nil = обычный персонаж).
-- ВАЖНО: GameValues.Playable выставляет флаги и для NPC, поэтому проверяем
-- реального персонажа игрока (у титанов MaxHealth >= 1000).
local lastTransformName = nil

local function currentPlayable()
    local ch = LP.Character
    local hum = ch and ch:FindFirstChildOfClass("Humanoid")
    if not ch or not hum then return nil end
    local morphName = ch:GetAttribute("MorphName")
    if type(morphName) == "string" and morphName ~= "" then
        local remotes = ReplicatedStorage:FindFirstChild("CharacterRemotes")
        if remotes and remotes:FindFirstChild(morphName) then return morphName end
    end
    if hum.MaxHealth < 1000 then return nil end
    local pd = LP:FindFirstChild("PlayableData")
    if pd then
        for _, v in ipairs(pd:GetChildren()) do
            if v:IsA("BoolValue") and v:GetAttribute("Equipped") == true then
                return v.Name
            end
        end
    end
    return lastTransformName
end

-- профиль боя: дистанция орбиты и высота над целью под персонажа
local PROFILES = {
    ["Ultimate Giant Camcorder"] = { dist = 230, height = 50 },
    ["Ultimate Giant Amplifier"] = { dist = 250, height = 45 },
    ["Giant Stellar"]            = { dist = 220, height = 45 },
    ["Giant Screen"]             = { dist = 210, height = 40 },
    ["Giant Camcorder"]          = { dist = 75,  height = 20 },
    ["Giant Amplifier"]          = { dist = 95,  height = 22 },
    ["Giant Watch"]              = { dist = 95,  height = 22 },
}

local function profileOf(name)
    return PROFILES[name] or { dist = 120, height = 25 }
end

local function findGun(ch)
    local selection = CFG.GunSelection or AUTO_GUN
    local backpack = LP:FindFirstChildOfClass("Backpack") or LP:FindFirstChild("Backpack")
    if selection ~= AUTO_GUN then
        local equipped = ch and ch:FindFirstChild(selection)
        if equipped and equipped:IsA("Tool") then return equipped, true end
        local stored = backpack and backpack:FindFirstChild(selection)
        if stored and stored:IsA("Tool") then return stored, false end
        return nil, false
    end
    for _, name in ipairs(GUN_NAMES) do
        local tool = ch and ch:FindFirstChild(name)
        if tool and tool:IsA("Tool") then return tool, true end
    end
    for _, name in ipairs(GUN_NAMES) do
        local tool = backpack and backpack:FindFirstChild(name)
        if tool and tool:IsA("Tool") then return tool, false end
    end
    return nil, false
end

local function availableGuns()
    local items = { AUTO_GUN }
    local ch = LP.Character
    local backpack = LP:FindFirstChildOfClass("Backpack") or LP:FindFirstChild("Backpack")
    for _, name in ipairs(GUN_NAMES) do
        local inCharacter = ch and ch:FindFirstChild(name)
        local inBackpack = backpack and backpack:FindFirstChild(name)
        if (inCharacter and inCharacter:IsA("Tool")) or (inBackpack and inBackpack:IsA("Tool")) then
            table.insert(items, name)
        end
    end
    -- Keep a valid saved choice visible while its Tool is temporarily absent (e.g. lobby).
    local selection = CFG.GunSelection
    if type(selection) == "string" and selection ~= AUTO_GUN then
        local found = false
        for _, name in ipairs(items) do
            if name == selection then found = true break end
        end
        if not found then table.insert(items, selection) end
    end
    return items
end

local function availableAnalysisCategories()
    local items, seen = { "All" }, { All = true }
    local stats = LP:FindFirstChild("leaderstats")
    local analysis = stats and stats:FindFirstChild("Analysis")
    if analysis then
        for _, value in ipairs(analysis:GetChildren()) do
            if value:IsA("NumberValue") and not seen[value.Name] then
                seen[value.Name] = true
                items[#items + 1] = value.Name
            end
        end
    end
    local selected = CFG.AnalysisCategory
    if type(selected) == "string" and selected ~= "All" and not seen[selected] then
        items[#items + 1] = selected
    end
    table.sort(items, function(a, b)
        if a == "All" then return true elseif b == "All" then return false else return a < b end
    end)
    return items
end

local function selectedGunName(ch)
    local tool = findGun(ch)
    return tool and tool.Name or nil
end

--============================== AFK CHECK =====================================
-- Клиентский AFKPrevent: сервер шлёт OnClientEvent(правильнаяКнопка 1..3),
-- окно AFKCheckGui показывает 3 кнопки "1"/"2"/"3" (правильная — зелёная),
-- клик по кнопке шлёт FireServer(номер == правильная) и отменяет таймер 15с;
-- без ответа клиент сам шлёт FireServer(false) -> кик.
-- ВАЖНО: обработчик в игре висит на MouseButton1Click (НЕ Activated!).
-- Поэтому сначала пробуем Fire() на MouseButton1Click правильной кнопки;
-- если сигнал не сработал — вручную повторяем эффект хендлера:
-- Destroy окна (таймер увидит Parent==nil и НЕ пошлёт false) + FireServer(true).
local afkBusy = false

local function afkClickCorrect(correctIndex)
    local gui = LP.PlayerGui:FindFirstChild("AFKCheckGui")
    if not gui then return false end
    local green, byText = nil, nil
    for _, d in ipairs(gui:GetDescendants()) do
        if d:IsA("TextButton") then
            if d.BackgroundColor3 == Color3.fromRGB(46, 204, 113) then
                green = d
            end
            if correctIndex ~= nil and d.Text == tostring(correctIndex) then
                byText = d
            end
        end
    end
    local btn = byText or green
    if not btn then return false end

    log("afk answering, correct button:", btn.Text)
    -- 1) штатный путь: Fire() именно того сигнала, который слушает игра
    pcall(function() btn.MouseButton1Click:Fire() end)
    task.wait(0.25)
    -- 2) если окно ещё живо — хендлер не сработал, делаем всё вручную
    if gui.Parent ~= nil then
        gui:Destroy()
        if AFKCheckEvent then
            safeFire(AFKCheckEvent, true)
        end
        log("afk manual answer: Destroy + FireServer(true)")
    end
    return true
end

local function afkAnswerDelayed(correctIndex)
    task.spawn(function()
        if afkBusy then return end
        afkBusy = true
        task.wait(math.random(8, 18) / 10)
        if running() and CFG.AFK then
            local done = false
            for _ = 1, 16 do
                if afkClickCorrect(correctIndex) then done = true break end
                task.wait(0.25)
            end
            if not done then
                local gui = LP.PlayerGui:FindFirstChild("AFKCheckGui")
                if gui then gui:Destroy() end
                if AFKCheckEvent then safeFire(AFKCheckEvent, true) end
                log("afk last-resort answer")
            end
        end
        afkBusy = false
    end)
end

if AFKCheckEvent then
    CONNS[#CONNS + 1] = AFKCheckEvent.OnClientEvent:Connect(function(correctIndex)
        afkAnswerDelayed(correctIndex)
    end)
end

-- сторож: окно появилось (в т.ч. при переспавне/гонке) — кликаем зелёную кнопку
CONNS[#CONNS + 1] = LP.PlayerGui.ChildAdded:Connect(function(child)
    if child.Name ~= "AFKCheckGui" then return end
    task.spawn(function()
        task.wait(0.5)
        if not alive() or not CFG.AFK then return end
        if child.Parent == nil then return end -- уже закрыто штатно
        if not running() or afkBusy then return end -- пауза или уже отвечает основной handler
        afkBusy = true
        afkClickCorrect(nil)
        afkBusy = false
    end)
end)

--============================== ЦЕЛИ ==========================================
local function modelHumanoid(m)
    local h = m:FindFirstChildOfClass("Humanoid")
    if h then return h end
    for _, v in ipairs(m:GetDescendants()) do
        if v:IsA("Humanoid") then return v end
    end
    return nil
end

local function modelPos(m)
    local hrp = m:FindFirstChild("HumanoidRootPart") or m:FindFirstChild("PrimaryPart")
    if hrp and hrp:IsA("BasePart") then return hrp.Position end
    local h = modelHumanoid(m)
    if h and h.RootPart then return h.RootPart.Position end
    return nil
end

local function modelSize(m)
    local hrp = m:FindFirstChild("HumanoidRootPart") or m:FindFirstChild("PrimaryPart")
    if hrp and hrp:IsA("BasePart") then
        local s = hrp.Size
        return math.max(s.X, s.Y, s.Z)
    end
    return 10
end

local function isHostile(m)
    local st = m:FindFirstChild("Status")
    local team = st and st:FindFirstChild("Team")
    if team and team:IsA("StringValue") then
        return team.Value ~= "Alliance"
    end
    local cat = m:FindFirstChild("Category")
    local fac = cat and cat:FindFirstChild("Faction")
    if fac then return fac.Value ~= "Camcorder" end
    return false
end

-- кэш врагов: полный скан Workspace.AI не чаще раза в 0.4 с
local enemyCache = { list = {}, at = 0 }

local function refreshEnemies(now)
    if now - enemyCache.at < 0.4 then return end
    enemyCache.at = now
    local list = {}
    local ai = Workspace:FindFirstChild("AI")
    if ai then
        for _, m in ipairs(ai:GetChildren()) do
            local h = modelHumanoid(m)
            if h and h.Health > 0 and isHostile(m) then
                local p = modelPos(m)
                if p then
                    list[#list + 1] = { m = m, h = h, p = p }
                end
            end
        end
    end
    enemyCache.list = list
end

local function nearestEnemy(fromPos)
    refreshEnemies(os.clock())
    local best, bd, bp, bh
    for _, e in ipairs(enemyCache.list) do
        if e.h.Health > 0 then
            local d = (e.p - fromPos).Magnitude
            if not bd or d < bd then best, bd, bp, bh = e.m, d, e.p, e.h end
        end
    end
    return best, bd, bp, bh
end

--============================== TECH ==========================================
local TECH_ORDER = { "Enhanced Scrap", "Improved Scrap", "Normal Scrap" }

local function pickMaterial(stat)
    local req = Technology:FindFirstChild(stat .. "Requirements")
    if not req then return nil end
    for _, name in ipairs(TECH_ORDER) do
        local v = req:FindFirstChild(name)
        local amount = numericValue(v)
        if amount and amount > 0 then return name end
    end
    for _, v in ipairs(req:GetChildren()) do
        local amount = numericValue(v)
        if amount and amount > 0 then return v.Name end
    end
    return nil
end

local function upgradeTech(stat, target)
    local current = levelOf(stat)
    if current == nil then
        state.note = "technology level missing: " .. stat
        return nil
    end
    local upgradeEvent = Events:FindFirstChild("UpgradeEvent")
    if not upgradeEvent then
        state.note = "UpgradeEvent missing"
        return current
    end
    local guard = 0
    while running() and current < target and guard < 400 do
        local material = pickMaterial(stat)
        if not material then
            state.note = "technology material requirements missing: " .. stat
            return current
        end
        guard += 1
        safeFire(upgradeEvent, stat, material)
        task.wait(0.12)
        current = levelOf(stat)
        if current == nil then
            state.note = "technology level disappeared: " .. stat
            return nil
        end
    end
    return current
end

local function ensureTechFor(name)
    local r = reqOf(name)
    if type(r) ~= "table" then
        state.note = "playable requirements unavailable: " .. tostring(name)
        return false
    end
    if type(r.Tech) ~= "table" then return true end
    local allOk = true
    for key, target in pairs(r.Tech) do
        local stat = key:gsub("Level$", "")
        local required = tonumber(target)
        local current = levelOf(stat)
        local statOk = required ~= nil and required >= 0 and current ~= nil and current >= required
        if not statOk and required and current ~= nil and CFG.UpgradeTech then
            local got = upgradeTech(stat, required)
            log("tech", stat, tostring(got or "missing") .. "/" .. tostring(required))
            statOk = got ~= nil and got >= required
        elseif not statOk and current == nil then
            state.note = "technology level missing: " .. stat
        elseif not statOk and not required then
            state.note = "invalid technology requirement: " .. tostring(key)
        end
        if not statOk then
            allOk = false
        end
    end
    return allOk
end

--============================== ПАРТНЁР =======================================
local partnerSpawnedAt    = 0
local partnerRequestAt    = 0
local partnerAlive        = false
local partnerCooldownTill = 0

CONNS[#CONNS + 1] = Events.PartnerSpawned.OnClientEvent:Connect(function(model)
    partnerAlive = true
    partnerSpawnedAt = os.clock()
    partnerRequestAt = partnerSpawnedAt
    log("partner spawned")
end)

-- сервер присылает КД в секундах (у Ultimate Camcorder Strider он 200с)
CONNS[#CONNS + 1] = Events.PartnerDied.OnClientEvent:Connect(function(cd)
    partnerAlive = false
    partnerSpawnedAt = 0
    partnerRequestAt = 0
    local secs = tonumber(cd) or 120
    partnerCooldownTill = os.clock() + secs
    log("partner died, cooldown", secs)
end)

local function selectedPartnerName()
    local chars = LP:FindFirstChild("Characters")
    if not chars then return nil end
    for _, v in ipairs(chars:GetDescendants()) do
        if v:IsA("BoolValue") and v.Value == true and v:GetAttribute("Selected") == true then
            return v.Name
        end
    end
    return nil
end

local partnerConfigCache = nil
local function partnerConfigs()
    if partnerConfigCache then return partnerConfigCache end
    local modules = ReplicatedStorage:FindFirstChild("Modules")
    local module = modules and modules:FindFirstChild("PartnerSpawnModule")
    if not module then return nil end
    local ok, data = pcall(require, module)
    if ok and type(data) == "table" then
        partnerConfigCache = data
        return data
    end
    return nil
end

local function availablePartners()
    local choices, names, seen = { "Selected", "None" }, {}, {}
    local chars = LP:FindFirstChild("Characters")
    local config = partnerConfigs()
    if chars and config then
        for _, value in ipairs(chars:GetDescendants()) do
            if value:IsA("BoolValue") and value.Value == true and config[value.Name]
                and not seen[value.Name] then
                seen[value.Name] = true
                names[#names + 1] = value.Name
            end
        end
    end
    table.sort(names)
    for _, name in ipairs(names) do choices[#choices + 1] = name end
    return choices
end

local function selectedPartnerTarget()
    local selection = CFG.PartnerName
    if selection == "None" then return nil end
    if not selection or selection == "Selected" then return selectedPartnerName() end
    local chars = LP:FindFirstChild("Characters")
    local config = partnerConfigs()
    if not chars or not config or not config[selection] then return nil end
    for _, value in ipairs(chars:GetDescendants()) do
        if value:IsA("BoolValue") and value.Name == selection and value.Value == true then
            return selection
        end
    end
    return nil
end

local function partnerAliveCheck(name)
    local ai = Workspace:FindFirstChild("AI")
    if not ai then return false end
    for _, m in ipairs(ai:GetChildren()) do
        if m.Name == name then
            local h = modelHumanoid(m)
            if h and h.Health > 0 then return true end
        end
    end
    return false
end

local function spawnPartner()
    if not CFG.SpawnPartner then return end
    if not inMatch() then return end
    local name = selectedPartnerTarget()
    if not name then return end
    local config = partnerConfigs()
    local partnerInfo = config and config[name]
    if type(partnerInfo) ~= "table" then
        state.note = "partner requirements unavailable: " .. tostring(name)
        return
    end
    for statName, requiredLevel in pairs(partnerInfo.RequirementToSpawn or {}) do
        local stat = Technology:FindFirstChild(statName .. "Level") or Technology:FindFirstChild(statName)
        if not stat then
            state.note = "partner stat missing: " .. tostring(statName)
            return
        end
        local currentLevel = tonumber(stat.Value) or 0
        if currentLevel < (tonumber(requiredLevel) or math.huge) then
            state.note = string.format("partner %s needs %s %d/%d", name, statName,
                currentLevel, tonumber(requiredLevel) or 0)
            return
        end
    end
    if os.clock() < partnerCooldownTill then return end
    if partnerAliveCheck(name) then
        partnerAlive = true
        partnerSpawnedAt = os.clock()
        return
    end
    partnerAlive = false
    if os.clock() - partnerRequestAt < 5 then return end
    local ev = Events:FindFirstChild("SpawnPartner")
    if not ev then return end
    if safeFire(ev, name) then
        partnerRequestAt = os.clock()
        state.note = "partner spawn requested: " .. name
        log("partner ->", name)
    else
        state.note = "SpawnPartner remote call failed"
    end
end

--============================== ЛОББИ =========================================
local votedThisLobby = false
local readySent = 0
local voteSession = nil

local function lobbyStep()
    local ch, hum, root = getChar()
    if not ch then return end

    -- Голосуем только за наш режим и только когда голосование реально идёт
    -- (GameValues:GetAttribute("VotingActive") == true и матч ещё не начался).
    -- Одна сессия = один голос (ключ — VotingEndsAt).
    if not GameStarted.Value and GameValues:GetAttribute("VotingActive") == true then
        local endsAt = GameValues:GetAttribute("VotingEndsAt") or 0
        if not modeAvailable(CFG.Mode) then
            state.note = "selected mode unavailable: " .. tostring(CFG.Mode)
        elseif voteSession ~= endsAt then
            voteSession = endsAt
            votedThisLobby = true
            safeFire(Events:FindFirstChild("ModeVote"), CFG.Mode)
            log("vote", CFG.Mode)
        end
    end

    local circles = Workspace:FindFirstChild("Circles")
    local deploy = circles and circles:FindFirstChild("Deploy")
    local inner = deploy and deploy:FindFirstChild("InnerCylinder")
    if not inner then return end
    if isDeployed(ch) then return end

    if (root.Position - inner.Position).Magnitude > 20 then
        root.CFrame = CFrame.new(inner.Position + Vector3.new(0, 4, 0))
    elseif os.clock() - readySent > 8 then
        readySent = os.clock()
        safeFire(Events:FindFirstChild("Ready"))
        log("ready")
    end
end

--============================== ПОДГОТОВКА ====================================
local boughtThisMatch = false
local equippedName    = nil

local function equipPlayable(name)
    if not name then return false end
    if equippedName == name then return true end
    local res = safeInvoke(ReplicatedStorage:FindFirstChild("EquipPlayable"), name)
    if res then
        equippedName = name
        log("equipped", name)
        return true
    end
    return false
end

local protocolCatalogCache = nil

local function protocolCatalogItem()
    if protocolCatalogCache then return protocolCatalogCache end
    local module = ReplicatedStorage:FindFirstChild("ShopModule")
    if not module then return nil, "ShopModule missing; Protocol requirements unavailable" end
    local ok, catalog = pcall(require, module)
    if not ok or type(catalog) ~= "table" then
        return nil, "ShopModule could not be read; Protocol requirements unavailable"
    end
    local playerItems = catalog.Player
    local item = type(playerItems) == "table" and playerItems["Playable Protocol"] or nil
    if type(item) ~= "table" then return nil, "Playable Protocol catalog entry missing" end
    protocolCatalogCache = item
    return item
end

local function protocolShopStat(name)
    for _, rootName in ipairs({ "leaderstats", "Data", "Stats", "Analysis", "PlayerStats" }) do
        local root = LP:FindFirstChild(rootName)
        local valueObject = root and root:FindFirstChild(name)
        local ok, value = pcall(function() return valueObject and tonumber(valueObject.Value) end)
        if ok and value ~= nil then return value end
        -- Live builds may nest Analysis levels under leaderstats.Analysis.
        local analysis = root and root:FindFirstChild("Analysis")
        valueObject = analysis and analysis:FindFirstChild(name)
        ok, value = pcall(function() return valueObject and tonumber(valueObject.Value) end)
        if ok and value ~= nil then return value end
    end
    return nil
end

local function protocolFundingReady()
    local item, itemError = protocolCatalogItem()
    if not item then return false, itemError end
    local needUp = tonumber(item.UniversePiece)
    local needResources = tonumber(item.Resources)
    if needUp == nil or needResources == nil then
        return false, "Playable Protocol cost data missing in ShopModule"
    end
    local up = leaderVal("UniversePiece")
    local resources = leaderVal("Resources")
    if up == nil or resources == nil then return false, "Protocol currency leaderstats missing" end
    if up < needUp or resources < needResources then
        return false, string.format("Protocol needs Resources %d/%d, UP %d/%d", resources, needResources, up, needUp)
    end
    if type(item.Analysis) == "table" then
        for statName, required in pairs(item.Analysis) do
            required = tonumber(required)
            if required == nil or required < 0 then
                return false, "invalid Protocol Analysis requirement: " .. tostring(statName)
            end
            if required > 0 then
                local current = protocolShopStat(statName)
                if current == nil then return false, "Protocol Analysis stat unavailable: " .. tostring(statName) end
                if current < required then
                    return false, string.format("Protocol needs Analysis %s %d/%d", statName, current, required)
                end
            end
        end
    end
    return true
end

local function buyProtocol()
    if not CFG.BuyProtocol or boughtThisMatch or hasProtocol() then return false end
    if state.protocolPurchaseRecorded() then
        state.note = "Playable Protocol purchase recorded; waiting for Tool in Backpack"
        return false
    end
    local enough, reason = protocolFundingReady()
    if not enough then state.note = reason; return false end
    if not shopActive() then
        state.note = "Protocol requirements met; waiting for ShopActive"
        return false
    end
    local remote = ReplicatedStorage:FindFirstChild("PurchaseItem")
    if not remote then state.note = "PurchaseItem RemoteFunction missing"; return false end
    local ok, res = pcall(function() return remote:InvokeServer("Player", "Playable Protocol") end)
    if not ok then
        state.note = "Playable Protocol invoke error: " .. tostring(res)
        log("Playable Protocol invoke error:", res)
        return false
    end
    if res then
        boughtThisMatch = true
        state.note = hasProtocol() and "Playable Protocol purchased; Tool is ready"
            or "Playable Protocol purchase accepted; waiting for Tool in Backpack"
        log("Playable Protocol purchase accepted")
        return true
    end
    state.note = res == false and "PurchaseItem returned false for Playable Protocol" or "PurchaseItem returned nil for Playable Protocol"
    return false
end

local function topOwned()
    for _, name in ipairs(CFG.Priority) do
        if owned(name) then return name end
    end
    -- Keep the first explicitly requested test playable reachable even from an older saved Priority list.
    if owned("Camcorder Woman") then return "Camcorder Woman" end
    return nil
end

local AUTO_PLAYABLE = "Auto (priority)"
local NO_PLAYABLE = "None (gun farm)"

local function availablePlayables()
    local names = {}
    local pd = LP:FindFirstChild("PlayableData")
    if pd then
        for _, value in ipairs(pd:GetChildren()) do
            if value:IsA("BoolValue") and value.Value == true then
                names[#names + 1] = value.Name
            end
        end
    end
    table.sort(names)
    local choices = { AUTO_PLAYABLE, NO_PLAYABLE }
    for _, name in ipairs(names) do choices[#choices + 1] = name end
    return choices
end

local function selectedPlayableTarget()
    local selection = CFG.PlayableSelection or AUTO_PLAYABLE
    if selection == NO_PLAYABLE then return nil end
    if selection == AUTO_PLAYABLE then return topOwned() end
    if owned(selection) then return selection end
    return nil
end

local function playableUPFundingNeeded(name)
    if not name or currentPlayable() then return false end
    local needUp, _, costError = requirementCosts(name)
    local up = leaderVal("UniversePiece")
    if needUp == nil then
        state.note = costError or "playable UP requirement unavailable; farming remains fail-closed"
        return CFG.BuyProtocol and not hasProtocol() and not state.protocolPurchaseRecorded()
    end
    if up == nil then
        state.note = "leaderstat UniversePiece missing; playable funding cannot be checked"
        return true
    end
    local reserve = (CFG.BuyProtocol and not hasProtocol() and not state.protocolPurchaseRecorded()) and 50 or 0
    return up < needUp + reserve
end

local function prepStep()
    spawnPartner()
    -- Historical v0.14 bought the 50-UP Protocol independently of playable selection.
    if CFG.BuyProtocol and not hasProtocol() then buyProtocol() end
    local target = selectedPlayableTarget()
    if target and CFG.BuyProtocol and not hasProtocol() then
        if state.protocolPurchaseRecorded() then
            state.note = "Playable Protocol purchased; waiting for Tool in Backpack"
        end
        return -- do not equip/transform until the reserved protocol has been bought
    end
    if target and CFG.AutoEquip and equippedName ~= target then
        equipPlayable(target)
    end

    -- Tech качаем только когда персонаж уже экипирован
    if target and CFG.UpgradeTech and equippedName == target then
        ensureTechFor(target)
    end
end

--============================== ТРАНСФОРМ =====================================
local lastTransform = 0
local transformPending = false
local lastWhy = nil

CONNS[#CONNS + 1] = Events.TransformFailed.OnClientEvent:Connect(function(reason)
    local r = tostring(reason)
    if r:lower():find("already") then
        transformPending = true -- катсцена ещё идёт — не ошибка
        state.protocolStatus = "server reports transform already in progress"
        return
    end
    transformPending = false
    state.protocolStatus = "server rejected transform: " .. r
    state.note = state.protocolStatus
    log("transform failed:", r)
end)

local function canTransform(name)
    local needUp, needResources, costError = requirementCosts(name)
    local missingEntry = "PlayableRequirement has no table entry for " .. tostring(name)
    local serverValidateUnknownEntry = needUp == nil and costError == missingEntry
    if needUp == nil and not serverValidateUnknownEntry then return false, costError end
    if not hasProtocol() then
        if state.protocolPurchaseRecorded() then return false, "Protocol purchased; waiting for Tool in Backpack" end
        return false, "no protocol"
    end
    if serverValidateUnknownEntry then
        return true, "local requirements entry missing; attempting normal Protocol activation for server validation"
    end
    local up = leaderVal("UniversePiece")
    local resources = leaderVal("Resources")
    if up == nil then return false, "leaderstat UniversePiece missing" end
    if resources == nil then return false, "leaderstat Resources missing" end
    if up < needUp then return false, string.format("UP %d/%d", up, needUp) end
    if resources < needResources then return false, string.format("Resources %d/%d", resources, needResources) end
    local technologyReady, technologyReason = techCheck(name)
    if not technologyReady then return false, technologyReason end
    return true
end

state.useProtocolTool = function()
    local ch = LP.Character
    local hum = ch and ch:FindFirstChildOfClass("Humanoid")
    if not ch or not hum or hum.Health <= 0 then return false, "character or Humanoid unavailable" end

    local tool = ch:FindFirstChild("Playable Protocol")
    if not tool then
        local backpack = LP:FindFirstChildOfClass("Backpack")
        tool = backpack and backpack:FindFirstChild("Playable Protocol")
    end
    if not tool or not tool:IsA("Tool") then return false, "Playable Protocol Tool missing" end

    if tool.Parent ~= ch then
        local equipped, equipError = pcall(function() hum:EquipTool(tool) end)
        if not equipped then return false, "Humanoid:EquipTool failed: " .. tostring(equipError) end
        local deadline = os.clock() + 1
        while tool.Parent ~= ch and os.clock() < deadline do task.wait(0.05) end
    end
    if tool.Parent ~= ch then return false, "Playable Protocol did not enter Character after equip" end

    -- Tool has RequiresHandle=false in the live snapshot; Activate is the Tool's LMB action.
    local activated, activateError = pcall(function() tool:Activate() end)
    if not activated then return false, "Protocol left-click activation failed: " .. tostring(activateError) end
    task.delay(0.12, function()
        pcall(function() tool:Deactivate() end)
    end)
    return true
end

local function tryTransform(name)
    if not name then
        state.protocolStatus = "no playable target"
        return
    end
    local activePlayable = currentPlayable()
    if activePlayable then
        state.protocolStatus = "active: " .. activePlayable
        if lastTransformName then
            state.note = "Playable active: " .. activePlayable
            log("transformed ->", activePlayable)
            lastTransformName = nil
        end
        transformPending = false
        return
    end
    if transformPending then
        if os.clock() - lastTransform < 30 then
            state.protocolStatus = "waiting for morph: " .. name
            return
        end
        transformPending = false
        state.protocolStatus = "morph timeout; retrying"
        state.note = "Protocol click sent; playable morph not observed, retrying"
        log("transform timed out; morph not observed")
    end
    if os.clock() - lastTransform < 20 then return end
    if not modeOk() then
        local modeName = activeMode()
        local reason = modeName and ("active mode blocked: " .. modeName) or "waiting for active mode"
        state.protocolStatus = reason
        state.note = reason
        if lastWhy ~= reason then
            lastWhy = reason
            log("skip transform:", reason)
        end
        return
    end

    local ok, why = canTransform(name)
    if not ok then
        state.protocolStatus = "waiting: " .. why
        if why ~= lastWhy then
            lastWhy = why
            state.note = "need " .. name .. ": " .. why
            log("need for", name .. ":", why)
        end
        return
    end
    local serverValidationNote = why

    if CFG.AutoEquip and equippedName ~= name then
        if not equipPlayable(name) then
            state.protocolStatus = "failed to equip playable: " .. name
            state.note = "failed to equip playable: " .. name
            return
        end
        task.wait(0.8) -- даём серверу применить Tech этого персонажа
    end

    if releaseGun then releaseGun() end
    lastTransform = os.clock()
    local used, useReason = state.useProtocolTool()
    if not used then
        transformPending = false
        lastTransformName = nil
        state.protocolStatus = "use failed: " .. tostring(useReason)
        state.note = "Protocol use failed: " .. tostring(useReason)
        log("Protocol use failed:", useReason)
        return
    end
    transformPending = true
    lastTransformName = name
    state.protocolStatus = (serverValidationNote and (serverValidationNote .. "; click sent, waiting for ") or "equipped and activated; waiting for ") .. name
    state.note = "Protocol equipped; left-click activation requested for " .. name .. " (morph pending)"
    log("Protocol left-click ->", name, serverValidationNote or "")
end

local function isAffordable(name)
    if not name then return false end
    local needUp, needResources, costError = requirementCosts(name)
    if needUp == nil then state.note = costError; return false end
    local up = leaderVal("UniversePiece")
    local resources = leaderVal("Resources")
    if up == nil then state.note = "leaderstat UniversePiece missing"; return false end
    if resources == nil then state.note = "leaderstat Resources missing"; return false end
    local technologyReady, technologyReason = techCheck(name)
    if not technologyReady then state.note = technologyReason; return false end
    return up >= needUp and resources >= needResources
end

local function cheapestAffordable()
    local up = leaderVal("UniversePiece")
    local resources = leaderVal("Resources")
    if up == nil then state.note = "leaderstat UniversePiece missing"; return nil end
    if resources == nil then state.note = "leaderstat Resources missing"; return nil end
    local best, need = nil, math.huge
    local candidates = {}
    if CFG.PlayableSelection == NO_PLAYABLE then return nil end
    if CFG.PlayableSelection and CFG.PlayableSelection ~= AUTO_PLAYABLE then
        candidates[1] = CFG.PlayableSelection
    else
        candidates = CFG.Priority
    end
    for _, name in ipairs(candidates) do
        if owned(name) then
            local neededUp, neededResources = requirementCosts(name)
            local technologyReady = techOk(name)
            if neededUp and neededResources and technologyReady
                and neededUp <= up and neededUp < need and neededResources <= resources then
                best, need = name, neededUp
            end
        end
    end
    return best
end

--============================== АБИЛКИ ========================================
local abilityCache = { playable = nil, list = nil, at = 0 }
local loggedAbilities = nil
local loggedAbilityIssue = nil

local function abilityStatus(message)
    state.note = message
    if loggedAbilityIssue ~= message then
        loggedAbilityIssue = message
        log(message)
    end
end

-- Uses Roblox's documented VirtualInput API when the executor/runtime grants Input capability.
-- Failure is returned to the caller; no key code or executor-specific signature is fabricated.
state.getVirtualInput = function()
    if state.virtualInput then return state.virtualInput end
    local ok, input = pcall(function()
        return game:GetService("UserInputService"):CreateVirtualInput()
    end)
    if not ok or not input then return nil, "CreateVirtualInput failed: " .. tostring(input) end
    state.virtualInput = input
    return input
end

state.sendAbilityKey = function(rawKey)
    local keyName = tostring(rawKey or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local digits = { ["0"] = "Zero", ["1"] = "One", ["2"] = "Two", ["3"] = "Three", ["4"] = "Four", ["5"] = "Five", ["6"] = "Six", ["7"] = "Seven", ["8"] = "Eight", ["9"] = "Nine" }
    if #keyName == 1 and keyName:match("%a") then keyName = keyName:upper() end
    keyName = digits[keyName] or keyName
    local enumOk, keyCode = pcall(function() return Enum.KeyCode[keyName] end)
    if not enumOk or not keyCode then return false, "unrecognized Skillset PressKey: " .. keyName end
    local inputService = game:GetService("UserInputService")
    local focusOk, focused = pcall(function() return inputService:GetFocusedTextBox() end)
    if focusOk and focused then return false, "TextBox has keyboard focus" end
    local input, reason = state.getVirtualInput()
    if not input then return false, reason end
    local downOk, downError = pcall(function() input:SendKey(true, keyCode, false) end)
    if not downOk then return false, "SendKey press failed: " .. tostring(downError) end
    task.wait(0.05)
    local upOk, upError = pcall(function() input:SendKey(false, keyCode, false) end)
    if not upOk then
        pcall(function() input:SendKey(false, keyCode, false) end)
        return false, "SendKey release failed: " .. tostring(upError)
    end
    return true
end

state.sendQTEClick = function(position)
    local input, reason = state.getVirtualInput()
    if not input then return false, reason end
    local downOk, downError = pcall(function()
        input:SendMouseButton(position, Enum.UserInputType.MouseButton1, true, 0)
    end)
    if not downOk then return false, "QTE mouse press failed: " .. tostring(downError) end
    task.wait(0.03)
    local upOk, upError = pcall(function()
        input:SendMouseButton(position, Enum.UserInputType.MouseButton1, false, 0)
    end)
    if not upOk then
        pcall(function() input:SendMouseButton(position, Enum.UserInputType.MouseButton1, false, 0) end)
        return false, "QTE mouse release failed: " .. tostring(upError)
    end
    return true
end

local function remoteFolder(playableName)
    local cr = ReplicatedStorage:FindFirstChild("CharacterRemotes")
    return cr and cr:FindFirstChild(playableName)
end

-- список абилок: кнопки Skillset (ImageButton + PressKey), чьё имя есть
-- как RemoteEvent в CharacterRemotes[playable]; флаги — Settings.SendMousePosition / Settings.Hold
local function readAbilities(playableName)
    local now = os.clock()
    if abilityCache.playable == playableName and abilityCache.list and now - abilityCache.at < 5 then
        return abilityCache.list
    end

    local remotes = remoteFolder(playableName)
    local sk = LP.PlayerGui:FindFirstChild("Skillset")
    if not remotes then
        abilityStatus("abilities unavailable: CharacterRemotes folder missing for " .. playableName)
        return nil
    end
    if not sk then
        abilityStatus("abilities unavailable: PlayerGui.Skillset missing")
        return nil
    end

    local list = {}
    for _, b in ipairs(sk:GetDescendants()) do
        if b:IsA("ImageButton") and b:FindFirstChild("PressKey") then
            if remotes:FindFirstChild(b.Name) then
                local set = b:FindFirstChild("Settings")
                local mouse = set and set:FindFirstChild("SendMousePosition")
                local hold = set and set:FindFirstChild("Hold")
                local keyLabel = b:FindFirstChild("PressKey")
                local keyName
                if keyLabel and (keyLabel:IsA("TextLabel") or keyLabel:IsA("TextButton")) then
                    keyName = keyLabel.Text
                elseif keyLabel and keyLabel:IsA("StringValue") then
                    keyName = keyLabel.Value
                end
                if type(keyName) == "string" then
                    keyName = keyName:gsub("^%s+", ""):gsub("%s+$", "")
                end
                list[#list + 1] = {
                    name  = b.Name,
                    key   = keyName,
                    mouse = mouse ~= nil and mouse.Value == true,
                    hold  = hold ~= nil and hold.Value == true,
                    last  = 0,
                }
            end
        end
    end
    table.sort(list, function(a, b) return a.name < b.name end)

    abilityCache = { playable = playableName, list = list, at = now }
    if #list == 0 then
        abilityStatus("no Skillset button names match CharacterRemotes for " .. playableName)
    else
        loggedAbilityIssue = nil
    end
    if #list > 0 and loggedAbilities ~= playableName then
        loggedAbilities = playableName
        local names = {}
        for _, a in ipairs(list) do names[#names + 1] = a.name .. "[" .. tostring(a.key or "no-key") .. "]" .. (a.hold and "*" or "") end
        log("abilities:", table.concat(names, ", "))
    end
    return list
end

local function fireAbility(remote, ab, epos, cooldown)
    if not remote or not ab or ab.hold then return false end
    -- A completed SendKey call only proves that input was sent, not that gameplay handled it.
    -- Prefer observed cooldown feedback; if none appears, try the historical direct-remote path.
    if ab.key and state.sendAbilityKey then
        local beforeCooldown
        if cooldown then
            local ok, value = pcall(function() return tonumber(cooldown.Value) end)
            if ok then beforeCooldown = value end
        end
        local sent, reason = state.sendAbilityKey(ab.key)
        if sent then
            local deadline = os.clock() + 0.30
            local function cooldownObserved()
                if not cooldown then return false end
                local ok, value = pcall(function() return tonumber(cooldown.Value) end)
                return ok and value ~= nil and value > 0
                    and (beforeCooldown == nil or value > beforeCooldown)
            end
            while alive() and running() and os.clock() < deadline do
                if cooldownObserved() then return true end
                task.wait(0.05)
            end
            if cooldownObserved() then return true end
            if not alive() or not running() then return false end
            abilityStatus("key sent without cooldown confirmation; trying historical remote fallback (unverified): " .. ab.name)
        elseif state.abilityInputIssue ~= reason then
            state.abilityInputIssue = reason
            abilityStatus("ability key input unavailable for " .. ab.name .. ": " .. tostring(reason) .. "; trying remote fallback")
        end
    end
    -- Hold=true has no verified local-player hold/release semantics in the available dump.
    if ab.mouse then return safeFire(remote, epos) end
    return safeFire(remote)
end

-- боевой поток абилок
CONNS[#CONNS + 1] = task.spawn(function()
    while alive() do
        if not running() then task.wait(0.1); continue end
        task.wait(0.12)
        if not running() then continue end

        if LP.PlayerGui:FindFirstChild("ClickQTEGui") then task.wait(0.1); continue end
        local ch, hum, root = getChar()
        if not ch or not inMatch() then continue end
        local playable = currentPlayable()
        if not playable then
            if hum.MaxHealth < 1000 then
                abilityStatus(string.format("ability detection blocked by current MaxHealth threshold: %.0f < 1000", hum.MaxHealth))
            end
            continue
        end
        if CFG.PlayableSelection == NO_PLAYABLE then continue end
        if CFG.PlayableSelection and CFG.PlayableSelection ~= AUTO_PLAYABLE
            and CFG.PlayableSelection ~= playable then
            continue
        end

        local remotes = remoteFolder(playable)
        local list = readAbilities(playable)
        if not remotes or not list then continue end

        local enemy, dist, epos = nearestEnemy(root.Position)
        if not enemy then
            abilityStatus("abilities waiting: no hostile AI target found")
            continue
        end
        state.enemyDist = dist

        local cd = ch:FindFirstChild("CooldownsFolder")
        if CFG.Abilities then
            local now = os.clock()
            local hpRatio = hum.Health / hum.MaxHealth

            for _, ab in ipairs(list) do
                if ab.name == "Click" or ab.hold
                    or CFG.Ignore[ab.name] or CFG.AbilityOff[ab.name] then continue end
                local gap = CFG.Heavy[ab.name] or CFG.AbilityMinGap
                if dist > CFG.AbilityRange or now - ab.last < gap then continue end

                local cdv = cd and cd:FindFirstChild(ab.name)
                if cdv and cdv.Value > 0 then continue end

                -- Shield держим только при низком HP
                if ab.name == "Shield" and hpRatio > CFG.ShieldHpRatio then continue end

                local remote = remotes:FindFirstChild(ab.name)
                if remote then
                    if fireAbility(remote, ab, epos, cdv) then ab.last = now end
                end
            end
        end

        -- Click включается отдельно; используем только runtime UI-настройки и
        -- не отправляем неподтверждённый числовой combo payload.
        if CFG.Click then
            local now = os.clock()
            if dist <= CFG.ClickRange then
                for _, clickAb in ipairs(list) do
                    if clickAb.name == "Click" then
                        local cdv = cd and cd:FindFirstChild("Click")
                        local click = remotes:FindFirstChild("Click")
                        if click and not clickAb.hold and not CFG.Ignore["Click"]
                            and not CFG.AbilityOff["Click"]
                            and now - clickAb.last >= CFG.ClickInterval
                            and (not cdv or cdv.Value <= 0)
                            and fireAbility(click, clickAb, epos, cdv) then
                            clickAb.last = now
                        end
                        break
                    end
                end
            end
        end
    end
end)

--============================== ДВИЖЕНИЕ (ОРБИТА) =============================
local orbitAngle = 0
local lastMoveAt = 0
local moveTarget = nil
local moveTargetAt = 0
local routeCache = { root = nil, charRoot = nil, points = nil, at = 0, baseY = nil }
local routeIndex = 1
local MAX_CFRAME_STEP = 18 -- studs per movement update; bounds server correction/snap risk
local noclipState = { character = nil, original = {}, removingConn = nil }

restoreOrbitNoclip = function()
    if noclipState.removingConn then
        pcall(function() noclipState.removingConn:Disconnect() end)
        noclipState.removingConn = nil
    end
    for part, originalCanCollide in pairs(noclipState.original) do
        if part and part.Parent then
            pcall(function() part.CanCollide = originalCanCollide end)
        end
    end
    table.clear(noclipState.original)
    noclipState.character = nil
end

local function setOrbitNoclip(character)
    if not CFG.NoclipOrbit or not character then
        restoreOrbitNoclip()
        return
    end
    if noclipState.character ~= character then
        restoreOrbitNoclip()
        noclipState.character = character
        noclipState.removingConn = character.DescendantRemoving:Connect(function(descendant)
            local originalCanCollide = noclipState.original[descendant]
            if originalCanCollide ~= nil then
                pcall(function() descendant.CanCollide = originalCanCollide end)
                noclipState.original[descendant] = nil
            end
        end)
    end
    for _, descendant in ipairs(character:GetDescendants()) do
        if descendant:IsA("BasePart") then
            local ok, canCollide = pcall(function() return descendant.CanCollide end)
            if ok then
                if noclipState.original[descendant] == nil then
                    noclipState.original[descendant] = canCollide
                end
                if canCollide then pcall(function() descendant.CanCollide = false end) end
            end
        end
    end
end

CONNS[#CONNS + 1] = LP.CharacterAdded:Connect(function()
    if restoreOrbitNoclip then restoreOrbitNoclip() end
end)

-- Use the live NPC ally spawn volume as the route envelope. It is intentionally
-- anchored, transparent and non-collidable; giant InvisibleWall parts are excluded.
local function getRoutePoints(characterRoot)
    local now = os.clock()
    local routeRoot = Workspace:FindFirstChild(CFG.RouteRootName)
    if not routeRoot then return nil, "route root missing: Workspace." .. tostring(CFG.RouteRootName) end
    local spawnFolder = routeRoot:FindFirstChild(CFG.RouteSpawnFolderName)
    local zoneFolder = spawnFolder and spawnFolder:FindFirstChild(CFG.RouteZoneName)
    local zonePart = zoneFolder and zoneFolder:FindFirstChildWhichIsA("BasePart")
    if not zonePart then return nil, "ally spawn zone missing under BaseThings.NPCSpawnPosition" end
    if not zonePart.Anchored then return nil, "ally spawn zone is not anchored" end

    local size = zonePart.Size
    if size.X < 100 or size.Z < 100 then
        return nil, "ally spawn zone bounds too small for route"
    end
    local sameRoute = routeCache.root == zonePart and routeCache.charRoot == characterRoot
    local freshRoute = not sameRoute or not routeCache.points
    if sameRoute and routeCache.points and now - routeCache.at < 10 then
        return routeCache.points
    end

    local margin = math.max(10, tonumber(CFG.RouteMargin) or 40)
    local radiusX, radiusZ = size.X * 0.5 - margin, size.Z * 0.5 - margin
    if radiusX < 20 or radiusZ < 20 then return nil, "map route bounds too small after margin" end
    local baseY = sameRoute and routeCache.baseY or (characterRoot and characterRoot.Position.Y)
    if not baseY then return nil, "character root missing for route altitude" end
    local center = zonePart.Position
    local y = baseY + math.max(20, tonumber(CFG.RouteAltitude) or 65)
    local points = {
        Vector3.new(center.X - radiusX, y, center.Z - radiusZ),
        Vector3.new(center.X + radiusX, y, center.Z - radiusZ),
        Vector3.new(center.X + radiusX, y, center.Z + radiusZ),
        Vector3.new(center.X - radiusX, y, center.Z + radiusZ),
    }
    routeCache = { root = zonePart, charRoot = characterRoot, points = points, at = now, baseY = baseY }
    if freshRoute then
        local nearestIndex, nearestDistance = 1, math.huge
        for index, point in ipairs(points) do
            local distance = (point - characterRoot.Position).Magnitude
            if distance < nearestDistance then
                nearestIndex, nearestDistance = index, distance
            end
        end
        routeIndex = nearestIndex
    else
        routeIndex = math.clamp(routeIndex, 1, #points)
    end
    return points
end

-- держим одну цель несколько секунд, иначе каждый тик прыгаем к новому «ближайшему»
local function pickMoveTarget(rootPos, radius)
    local now = os.clock()
    if moveTarget then
        local h = modelHumanoid(moveTarget)
        local p = modelPos(moveTarget)
        if h and h.Health > 0 and p
            and (p - rootPos).Magnitude < radius * 5
            and now - moveTargetAt < CFG.StickyTime then
            return moveTarget, p
        end
    end
    local e, _, ep = nearestEnemy(rootPos)
    if e then
        moveTarget, moveTargetAt = e, now
        state.targetName = e.Name
        return e, ep
    end
    return nil
end

CONNS[#CONNS + 1] = RunService.Heartbeat:Connect(function()
    if not running() then restoreOrbitNoclip(); return end
    if not CFG.Orbit then restoreOrbitNoclip(); state.movement = "disabled"; return end
    if not inMatch() then
        restoreOrbitNoclip()
        state.movement = "waiting for match"
        state.targetName = "-"
        state.enemyDist = 0
        return
    end
    local ch, hum, root = getChar()
    if not ch then
        restoreOrbitNoclip()
        state.movement = "character unavailable"
        state.targetName = "-"
        state.enemyDist = 0
        return
    end
    local playable = currentPlayable()
    local moveGunName = selectedGunName(ch)
    local noPlayableSelected = CFG.PlayableSelection == NO_PLAYABLE
    local selectedTarget = selectedPlayableTarget()
    local gunFarmActive = (playable == nil or noPlayableSelected)
        and (CFG.GunFarm or playableUPFundingNeeded(selectedTarget) or noPlayableSelected or selectedTarget == nil)
    local flameOrbit = gunFarmActive and moveGunName == "Flamethrower"
    local movementMode = CFG.FlightMode
    if flameOrbit and movementMode ~= "Overhead orbit" then movementMode = "Enemy orbit" end
    if movementMode ~= "Enemy orbit" and movementMode ~= "Overhead orbit" then restoreOrbitNoclip() end

    -- ограничиваем частоту обновления CFrame, не меняя его каждый кадр
    local now = os.clock()
    local elapsed = now - lastMoveAt
    if elapsed < 0.06 then return end
    lastMoveAt = now
    elapsed = math.min(elapsed, 0.25)

    if movementMode == "Map route" then
        restoreOrbitNoclip()
        local points, reason = getRoutePoints(root)
        if not points then
            state.movement = reason
            return
        end
        local targetPoint = points[routeIndex]
        local delta = targetPoint - root.Position
        if delta.Magnitude < 12 then
            routeIndex = (routeIndex % #points) + 1
            targetPoint = points[routeIndex]
            delta = targetPoint - root.Position
        end
        if delta.Magnitude > 0.5 then
            local step = math.min(delta.Magnitude, CFG.MoveSpeed * elapsed, MAX_CFRAME_STEP)
            local nextPos = root.Position + delta.Unit * step
            root.CFrame = CFrame.lookAt(nextPos, targetPoint)
            root.AssemblyLinearVelocity = Vector3.zero
        end
        state.movement = string.format("map route %d/%d (smoothed)", routeIndex, #points)
        return
    elseif movementMode ~= "Enemy orbit" and movementMode ~= "Overhead orbit" then
        restoreOrbitNoclip()
        state.movement = "unknown movement mode: " .. tostring(movementMode)
        return
    end

    local prof = profileOf(playable)
    local radius = tonumber(CFG.EnemyOrbitRadius) or prof.dist
    local height = tonumber(CFG.EnemyOrbitHeight) or prof.height
    radius = math.clamp(radius, 10, 500)
    height = math.clamp(height, 0, 300)

    local enemy, epos = pickMoveTarget(root.Position, radius)
    if not enemy then
        restoreOrbitNoclip()
        state.movement = "enemy orbit waiting for target"
        return
    end
    setOrbitNoclip(ch)

    if movementMode == "Overhead orbit" then
        -- Use the cached model/root position, not the rotating world-axis bounding-box center.
        -- The latter shifts as the enemy turns and can feed jitter into the face-down CFrame.
        local enemyCenter = epos
        local halfHeight = math.max(3, (tonumber(modelSize(enemy)) or 10) * 0.5)
        local clearance = math.clamp(tonumber(CFG.OverheadOrbitOffset) or 24, 5, 200)
        local desired = Vector3.new(enemyCenter.X, enemyCenter.Y + halfHeight + clearance, enemyCenter.Z)
        local delta = desired - root.Position
        if delta.Magnitude > 0.5 then
            local step = math.min(delta.Magnitude, CFG.MoveSpeed * elapsed, MAX_CFRAME_STEP)
            local newPos = root.Position + delta.Unit * step
            root.CFrame = CFrame.lookAt(newPos, enemyCenter, Vector3.new(0, 0, -1))
        else
            root.CFrame = CFrame.lookAt(root.Position, enemyCenter, Vector3.new(0, 0, -1))
        end
        root.AssemblyLinearVelocity = Vector3.zero
        state.enemyDist = (root.Position - enemyCenter).Magnitude
        state.movement = "overhead orbit (face-down): " .. tostring(enemy.Name)
        if CFG.LockCamera then
            local cam = Workspace.CurrentCamera
            if cam then cam.CFrame = CFrame.lookAt(cam.CFrame.Position, enemyCenter) end
        end
        return
    end

    -- адаптация под размер цели: мелким — ближе и ниже, крупным — дальше
    if CFG.AdaptiveOrbit then
        local size = modelSize(enemy)
        local k = math.clamp(0.65 + size / 90, 0.6, 1.35)
        radius = math.clamp(radius * k, 10, 650)
        height = math.clamp(height + (size - 12) * 0.35, 8, 120)
    end

    if flameOrbit then
        radius = math.clamp(tonumber(CFG.FlameOrbitRadius) or 95, 10, 500)
        height = math.clamp(tonumber(CFG.FlameOrbitHeight) or 12, 0, 200)
    end

    -- при низком HP отходим дальше
    if hum.Health / hum.MaxHealth < CFG.FallbackHpRatio then
        radius = radius * 1.6
    end

    orbitAngle += CFG.OrbitSpeed * elapsed

    local cur = root.Position
    local flat = Vector3.new(cur.X - epos.X, 0, cur.Z - epos.Z)
    local curDist = flat.Magnitude

    -- желаемая точка орбиты: угол берём от текущего положения, чтобы не рвать круг
    local ang = orbitAngle
    if curDist > 1 then
        ang = math.atan2(flat.Z, flat.X) + CFG.OrbitSpeed * elapsed
    end
    orbitAngle = ang

    -- радиус подтягиваем плавно, без рывков
    local wantDist = radius
    if curDist > 1 then
        wantDist = curDist + (radius - curDist) * math.min(1, elapsed * 2.0)
    end

    local desired = Vector3.new(
        epos.X + math.cos(ang) * wantDist,
        epos.Y + height,
        epos.Z + math.sin(ang) * wantDist
    )

    local delta = desired - cur
    local dLen = delta.Magnitude
    if dLen < 0.5 then return end

    -- ограничиваем шаг: никаких телепортов на 1000 студий за тик
    local step = math.min(dLen, CFG.MoveSpeed * elapsed, MAX_CFRAME_STEP)
    local newPos = cur + delta.Unit * step

    -- отталкиваемся от врагов, которые подошли вплотную (иначе они «прилипают»)
    refreshEnemies(now)
    local push = Vector3.zero
    local limit = radius * 0.6
    for _, e in ipairs(enemyCache.list) do
        if e.m ~= enemy and e.h.Health > 0 then
            local d = (newPos - e.p).Magnitude
            if d < limit and d > 0.5 then
                push = push + (newPos - e.p).Unit * ((limit - d) / limit)
            end
        end
    end
    if push.Magnitude > 0.01 then
        newPos = newPos + push.Unit * math.min(push.Magnitude * 120, 140)
    end
    local finalDelta = newPos - cur
    if finalDelta.Magnitude > MAX_CFRAME_STEP then
        newPos = cur + finalDelta.Unit * MAX_CFRAME_STEP
    end

    local lookAt = Vector3.new(epos.X, newPos.Y + height * 0.25, epos.Z)
    root.CFrame = CFrame.lookAt(newPos, lookAt)
    root.AssemblyLinearVelocity = Vector3.zero
    state.movement = "enemy orbit" .. (flameOrbit and " (Flamethrower)" or "") .. ": " .. tostring(enemy.Name)

    if CFG.LockCamera then
        local cam = Workspace.CurrentCamera
        if cam then
            cam.CFrame = CFrame.lookAt(cam.CFrame.Position, epos)
        end
    end
end)

--============================== ФАРМ UP (ОРУЖИЕ) ==============================
local gunLast = 0
local gunLoggedTool = nil
releaseGun = function()
    local held = gunHeldTool
    gunHeldTool = nil
    if held then pcall(function() held:Deactivate() end) end
end

local function gunFarm()
    local target = selectedPlayableTarget()
    local forcedFunding = target ~= nil and playableUPFundingNeeded(target)
    if not CFG.GunFarm and not forcedFunding and CFG.PlayableSelection ~= NO_PLAYABLE
        and target ~= nil then
        releaseGun()
        return
    end
    local ch, hum, root = getChar()
    if not ch then releaseGun() return end

    local enemy, dist, epos = nearestEnemy(root.Position)
    if not enemy then
        releaseGun()
        state.note = "waiting for enemy"
        return
    end

    -- Не отправляем запрос за пределами настроенной дальности: такой выстрел
    -- уже оказался непоказательным (один тест на 612 studs при лимите 550).
    if type(CFG.GunRange) ~= "number" or CFG.GunRange <= 0 then
        releaseGun()
        state.note = "invalid GunRange; firing skipped"
        return
    end
    if dist > CFG.GunRange then
        releaseGun()
        state.note = string.format("target out of gun range (%.0f > %.0f); shot skipped", dist, CFG.GunRange)
        return
    end

    local tool, equipped = findGun(ch)
    if not tool then
        releaseGun()
        state.note = "no supported weapon; firing is unavailable"
        return
    end

    if gunLoggedTool ~= tool.Name then
        gunLoggedTool = tool.Name
        log("gun tool:", tool.Name, "| equipped:", equipped)
    end

    if not equipped then
        releaseGun()
        pcall(function() hum:EquipTool(tool) end)
        task.wait(0.1)
        if tool.Parent ~= ch then
            state.note = "equip pending: " .. tool.Name
            return
        end
    end
    if gunHeldTool and gunHeldTool ~= tool then releaseGun() end

    -- Overhead orbit owns the root orientation; do not let gunFarm overwrite it.
    -- In that mode the existing face-down angle is also the gun's line toward the target.
    if CFG.FlightMode ~= "Overhead orbit" then
        pcall(function()
            root.CFrame = CFrame.lookAt(root.Position, Vector3.new(epos.X, root.Position.Y, epos.Z))
        end)
    end

    if CONTINUOUS_GUNS[tool.Name] then
        if gunHeldTool ~= tool then
            local ok = pcall(function() tool:Activate() end)
            if ok then gunHeldTool = tool end
            state.note = ok and ("hold requested: " .. tool.Name .. " (hit unverified)")
                or ("hold failed: " .. tool.Name)
        else
            state.note = "holding: " .. tool.Name .. " (hit unverified)"
        end
        return
    end

    releaseGun()
    if os.clock() - gunLast < CFG.GunInterval then return end
    gunLast = os.clock()

    local fireRemote = tool:FindFirstChild(CFG.GunRemoteName, true)
    local shootRemote = tool:FindFirstChild("Shoot", true)
    local ok, action
    if POSITION_FIRE_GUNS[tool.Name] and fireRemote and fireRemote:IsA("RemoteEvent") then
        -- Live Glock hit was reported by the user; legacy script uses the same position payload.
        ok = pcall(function() fireRemote:FireServer(epos) end)
        action = CFG.GunRemoteName .. " request"
    elseif shootRemote and shootRemote:IsA("RemoteEvent") then
        -- Historical TCU v0.14 call shape; actual acceptance remains build-dependent.
        ok = pcall(function()
            shootRemote:FireServer("Begin", epos)
            shootRemote:FireServer("Update", epos)
            shootRemote:FireServer("End")
        end)
        action = "Shoot burst"
    else
        ok = pcall(function() tool:Activate() end)
        action = "Tool activation"
    end
    state.note = ok and (action .. " requested: " .. tool.Name .. " (hit unverified)")
        or (action .. " failed: " .. tool.Name)
end

-- Optional progression actions are disabled by default and rate-limited.
local analysisCheckAt = 0
local function autoAnalysisStep()
    if not CFG.AutoAnalysis then return end
    local now = os.clock()
    if now < analysisCheckAt then return end
    local analysisRemote = ReplicatedStorage:FindFirstChild("QuestRemote2")
    local stats = LP:FindFirstChild("leaderstats")
    local analysis = stats and stats:FindFirstChild("Analysis")
    if not analysisRemote or not analysisRemote:IsA("RemoteFunction") then
        analysisCheckAt = now + 3
        state.note = "Analysis automation waiting for QuestRemote2 RemoteFunction"
        return
    end
    if not analysis then
        analysisCheckAt = now + 3
        state.note = "Analysis automation waiting for leaderstats.Analysis"
        return
    end
    analysisCheckAt = now + 20

    local selectedCategory = CFG.AnalysisCategory or "All"
    local targetLevel = math.max(0, math.floor(tonumber(CFG.AnalysisTargetLevel) or 5))
    local eligibleCategory = false
    local selectedCategoryFound = selectedCategory == "All"
    for _, category in ipairs(analysis:GetChildren()) do
        if category:IsA("NumberValue") and category.Name == selectedCategory then
            selectedCategoryFound = true
        end
        if category:IsA("NumberValue")
            and (selectedCategory == "All" or selectedCategory == category.Name)
            and (tonumber(category.Value) or 0) < targetLevel then
            eligibleCategory = true
            local questSet = safeInvoke(analysisRemote, "GetQuest", category.Name)
            if type(questSet) == "table" and type(questSet.Quests) == "table" then
                for _, quest in ipairs(questSet.Quests) do
                    local remaining = tonumber(quest.Remaining)
                    local current = tonumber(quest.Current)
                    local amount = tonumber(quest.Amount)
                    local ready = (remaining ~= nil and remaining <= 0)
                        or (current ~= nil and amount ~= nil and current >= amount)
                    if quest.Completed ~= true and quest.Id ~= nil and ready then
                        local result = safeInvoke(analysisRemote, "CompleteQuest", category.Name, quest.Id)
                        if type(result) == "table" and result.Success == true then
                            state.note = "Analysis quest claimed: " .. tostring(category.Name)
                        else
                            state.note = "Analysis claim was not accepted: " .. tostring(category.Name)
                        end
                        return -- one validated claim per interval
                    end
                end
            end
        end
    end
    if not selectedCategoryFound then
        state.note = "Analysis category unavailable: " .. tostring(selectedCategory)
    elseif not eligibleCategory then
        state.note = "Analysis target reached for " .. tostring(selectedCategory)
    else
        state.note = "Analysis target " .. tostring(targetLevel) .. "; unfinished quest objectives still need gameplay progress"
    end
end

local UNIVERSE_LEVEL_COSTS = { [0] = 75000, [1] = 150000, [2] = 225000 }
local universeLevelAttemptAt = 0
local universeLevelAttemptedFrom = nil
local function autoUniverseLevelStep()
    if not CFG.AutoUniverseLevel then
        universeLevelAttemptedFrom = nil -- explicit disable/re-enable permits a retry
        universeLevelAttemptAt = 0
        return
    end
    if inMatch() or shopActive() then return end
    local level = leaderVal("Universe Level")
    local resources = leaderVal("Resources")
    if level == nil or resources == nil then
        state.note = "Universe Level automation blocked: required leaderstats missing"
        return
    end
    level = math.floor(level)
    if universeLevelAttemptedFrom ~= nil then
        if level == universeLevelAttemptedFrom then
            state.note = "Universe Level request pending; disable and re-enable to retry explicitly"
            return
        end
        universeLevelAttemptedFrom = nil -- observed level change confirms the previous step
    end
    local target = math.clamp(math.floor(tonumber(CFG.UniverseLevelTarget) or 3), 0, 3)
    if level >= target or level >= 3 then return end
    local cost = UNIVERSE_LEVEL_COSTS[level]
    if not cost then state.note = "Universe Level cost is unknown for current level"; return end
    if resources < cost then
        state.note = string.format("Universe Level %d -> %d needs Resources %d/%d", level, level + 1, resources, cost)
        return
    end
    if os.clock() - universeLevelAttemptAt < 30 then return end
    local remote = Events:FindFirstChild("UniverseLevel")
    if not remote then state.note = "UniverseLevel event missing; no request sent"; return end
    universeLevelAttemptedFrom = level
    universeLevelAttemptAt = os.clock()
    if safeFire(remote) then
        state.note = "Universe Level request sent; server result pending"
    else
        state.note = "Universe Level request failed locally"
    end
end

local shopModuleCache = nil
local shopChoiceCache = nil
local shopChoiceMap = nil
local autoShopAttempted = {}
local autoShopWasActive = false

local function shopChoices()
    if shopChoiceCache and shopChoiceMap then return table.clone(shopChoiceCache), shopChoiceMap end
    local moduleScript = ReplicatedStorage:FindFirstChild("ShopModule")
    if not moduleScript then return { "None" }, {} end
    if not shopModuleCache then
        local ok, data = pcall(require, moduleScript)
        if not ok or type(data) ~= "table" then return { "None" }, {} end
        shopModuleCache = data
    end
    local choices, map = { "None" }, {}
    for categoryName, categoryData in pairs(shopModuleCache) do
        if type(categoryData) == "table" then
            local function addItem(itemName, itemData)
                if type(itemData) ~= "table" then return end
                if categoryName == "Player" and itemName == "Playable Protocol" then return end
                if itemData.Resources == nil and itemData.UniversePiece == nil and itemData.Analysis == nil then return end
                local label = tostring(categoryName) .. " / " .. tostring(itemName)
                choices[#choices + 1] = label
                map[label] = { category = categoryName, name = itemName, data = itemData, categoryData = categoryData }
            end
            -- ShopModule.Upgrades is the in-match upgrade catalog. Lobby character,
            -- equipment and material stores use different modules/remotes.
            if type(categoryData.Upgrades) == "table" then
                for itemName, itemData in pairs(categoryData.Upgrades) do addItem(itemName, itemData) end
            end
        end
    end
    table.sort(choices, function(a, b) if a == "None" then return true elseif b == "None" then return false else return a < b end end)
    shopChoiceCache, shopChoiceMap = choices, map
    return table.clone(choices), map
end

local function shopStat(name)
    for _, rootName in ipairs({ "leaderstats", "Data", "Stats", "Analysis", "PlayerStats" }) do
        local root = LP:FindFirstChild(rootName)
        local valueObject = root and root:FindFirstChild(name)
        local value = numericValue(valueObject)
        if value ~= nil then return value end
    end
    return nil
end

local function shopPurchaseReady(entry)
    local data = entry.data
    local resources = leaderVal("Resources")
    local up = leaderVal("UniversePiece")
    local needResources = tonumber(data.Resources)
    local needUp = tonumber(data.UniversePiece)
    if resources == nil or up == nil or needResources == nil or needUp == nil then
        return false, "selected shop item has missing cost/stat data"
    end
    if resources < needResources or up < needUp then
        return false, string.format("shop item needs Resources %d/%d, UP %d/%d", resources, needResources, up, needUp)
    end
    if type(data.Analysis) == "table" then
        for statName, required in pairs(data.Analysis) do
            required = tonumber(required)
            if required == nil or required < 0 then return false, "invalid shop Analysis requirement: " .. tostring(statName) end
            if required > 0 then
                local current = shopStat(statName)
                if current == nil then return false, "shop Analysis requirement unavailable: " .. tostring(statName) end
                if current < required then return false, string.format("shop item needs Analysis %s %d/%d", statName, current, required) end
            end
        end
    end
    local quests = data.RequiredQuest or entry.categoryData.RequiredQuest
    if type(quests) == "table" then
        local questFolder = LP:FindFirstChild("Quests")
        for _, questName in ipairs(quests) do
            local questValue = questFolder and questFolder:FindFirstChild(questName)
            if not questValue or questValue:GetAttribute("Completed") ~= true then
                return false, "shop item quest requirement not completed: " .. tostring(questName)
            end
        end
    end
    return true
end

local function autoShopStep()
    if not CFG.AutoShopPurchase then
        autoShopWasActive = false
        table.clear(autoShopAttempted)
        return
    end
    if not shopActive() then
        autoShopWasActive = false
        table.clear(autoShopAttempted)
        return
    end
    if not autoShopWasActive then
        autoShopWasActive = true
        table.clear(autoShopAttempted)
    end
    local choice = CFG.ShopItem
    if type(choice) ~= "string" or choice == "None" then return end
    if autoShopAttempted[choice] then return end
    local _, items = shopChoices()
    local entry = items[choice]
    if not entry then state.note = "selected shop item unavailable in local ShopModule"; return end
    local ready, reason = shopPurchaseReady(entry)
    if not ready then state.note = reason; return end
    autoShopAttempted[choice] = true
    local result = safeInvoke(ReplicatedStorage:FindFirstChild("PurchaseItem"), entry.category, entry.name)
    if result then
        state.note = "shop purchase accepted: " .. choice
    else
        state.note = "shop purchase not accepted; one attempt made this shop visit: " .. choice
    end
end

local lobbyShopModuleCache = {}
local lobbyShopAttempted, lobbyShopPending = {}, {}
local lobbyShopNextCheck = 0
local lobbyBadgeState = {}

local function resetLobbyShopPurchaseState()
    table.clear(lobbyShopAttempted)
    table.clear(lobbyShopPending)
    lobbyShopNextCheck = 0
end

local function getLobbyShopModule(moduleName, folderName)
    local cacheKey = (folderName or "ReplicatedStorage") .. "/" .. moduleName
    local cached = lobbyShopModuleCache[cacheKey]
    if cached ~= nil then return cached ~= false and cached or nil end
    local container = folderName and ReplicatedStorage:FindFirstChild(folderName) or ReplicatedStorage
    local moduleScript = container and container:FindFirstChild(moduleName)
    if not moduleScript then return nil end
    local ok, data = pcall(require, moduleScript)
    if not ok or type(data) ~= "table" then
        lobbyShopModuleCache[cacheKey] = false
        return nil
    end
    lobbyShopModuleCache[cacheKey] = data
    return data
end

local function hasDevProduct(data)
    return type(data) == "table" and (data.DevProductId ~= nil or data.DeveloperProductId ~= nil)
end

local function lobbyShopEntriesFor(shopType, category)
    local choices, map = { "None" }, {}
    if type(shopType) ~= "string" or type(category) ~= "string" or category == "None" then return choices, map end
    local source
    if shopType == "Character" then
        local catalog = getLobbyShopModule("CharacterBuyModule", "Shops")
        source = catalog and catalog.Characters
    elseif shopType == "Equipment" then
        local catalog = getLobbyShopModule("EquipmentBuyModule", "Shops")
        source = catalog and catalog.ShopLists and catalog.ShopLists[category]
    elseif shopType == "Material" and category == "Materials" then
        source = getLobbyShopModule("CraftingConfig")
    end
    if type(source) ~= "table" then return choices, map end
    for name, data in pairs(source) do
        local categoryMatches = shopType ~= "Character" or (type(data) == "table" and data.Category == category)
        if type(name) == "string" and type(data) == "table" and categoryMatches and not hasDevProduct(data) then
            choices[#choices + 1] = name
            map[name] = { shopType = shopType, category = category, name = name, data = data }
        end
    end
    table.sort(choices, function(a, b)
        if a == "None" then return true end
        if b == "None" then return false end
        return a < b
    end)
    return choices, map
end

local function lobbyShopCategories(shopType)
    local categories, seen = { "None" }, {}
    local function addCategory(name, entries, isCharacter)
        if type(name) ~= "string" or name == "" or seen[name] or type(entries) ~= "table" then return end
        for _, data in pairs(entries) do
            local matches = not isCharacter or (type(data) == "table" and data.Category == name)
            if type(data) == "table" and matches and not hasDevProduct(data) then
                seen[name] = true
                categories[#categories + 1] = name
                return
            end
        end
    end
    if shopType == "Character" then
        local catalog = getLobbyShopModule("CharacterBuyModule", "Shops")
        for _, data in pairs(catalog and catalog.Characters or {}) do
            if type(data) == "table" then addCategory(data.Category, catalog.Characters, true) end
        end
    elseif shopType == "Equipment" then
        local catalog = getLobbyShopModule("EquipmentBuyModule", "Shops")
        for category, entries in pairs(catalog and catalog.ShopLists or {}) do addCategory(category, entries, false) end
    elseif shopType == "Material" then
        local catalog = getLobbyShopModule("CraftingConfig")
        addCategory("Materials", catalog, false)
    end
    table.sort(categories, function(a, b)
        if a == "None" then return true end
        if b == "None" then return false end
        return a < b
    end)
    return categories
end

local function availableLobbyPartnerChoices()
    local choices, map = { "None" }, {}
    local characters = LP:FindFirstChild("Characters")
    if characters then
        for _, value in ipairs(characters:GetDescendants()) do
            if value:IsA("BoolValue") and value.Value == true then
                local category = value.Parent and value.Parent.Name or "Characters"
                local label = category .. " / " .. value.Name
                if map[label] == nil then
                    choices[#choices + 1] = label
                    map[label] = value
                end
            end
        end
    end
    table.sort(choices, function(a, b)
        if a == "None" then return true end
        if b == "None" then return false end
        return a < b
    end)
    return choices, map
end

local function lobbyShopItemCount(itemName)
    local inventory = LP:FindFirstChild("Inventory")
    local items = inventory and inventory:FindFirstChild("Items")
    local value = items and items:FindFirstChild(itemName)
    return numericValue(value)
end

local function lobbyCharacterOwned(name, playable)
    if playable then
        local data = LP:FindFirstChild("PlayableData")
        local ownedValue = data and data:FindFirstChild(name)
        return ownedValue ~= nil and ownedValue:IsA("BoolValue") and ownedValue.Value == true
    end
    local characters = LP:FindFirstChild("Characters")
    if not characters then return false end
    for _, categoryFolder in ipairs(characters:GetChildren()) do
        local ownedValue = categoryFolder:FindFirstChild(name)
        if ownedValue and ownedValue:IsA("BoolValue") and ownedValue.Value == true then return true end
    end
    return false
end

local function lobbyEntryOwned(entry)
    if entry.shopType == "Character" then
        return lobbyCharacterOwned(entry.name, entry.data.IsPlayable == true)
    elseif entry.shopType == "Equipment" then
        local inventory = LP:FindFirstChild("Inventory")
        local folderName = entry.category == "Jetpacks" and "Jetpack" or entry.category
        local folder = inventory and inventory:FindFirstChild(folderName)
        local value = folder and folder:FindFirstChild(entry.name)
        return value ~= nil and value:IsA("BoolValue") and value.Value == true
    end
    return false
end

local function normalizeLobbyList(value)
    if type(value) == "string" then return { value } end
    if type(value) ~= "table" then return {} end
    local result = {}
    for _, item in ipairs(value) do
        if type(item) == "string" then result[#result + 1] = item end
    end
    return result
end

local function lobbyQuestComplete(questName)
    local quests = LP:FindFirstChild("Quests")
    local quest = quests and quests:FindFirstChild(questName)
    return quest ~= nil and quest:GetAttribute("Completed") == true
end

local function lobbyBadgeOwned(badgeId)
    if type(badgeId) ~= "number" or badgeId <= 0 or badgeId ~= math.floor(badgeId) then
        return false, "invalid badge requirement in local catalog"
    end
    local cached = lobbyBadgeState[badgeId]
    if cached == true then return true end
    if cached == false then return false, "required badge missing or could not be verified" end
    if cached == "pending" then return false, "checking required badge; no purchase sent" end
    lobbyBadgeState[badgeId] = "pending"
    task.spawn(function()
        local ok, ownsBadge = pcall(function()
            return game:GetService("BadgeService"):UserHasBadgeAsync(LP.UserId, badgeId)
        end)
        lobbyBadgeState[badgeId] = ok and ownsBadge == true or false
    end)
    return false, "checking required badge; no purchase sent"
end

local function lobbyPurchaseReady(entry)
    local data = entry.data
    if hasDevProduct(data) then return false, "Robux item is excluded; no purchase sent" end
    if lobbyEntryOwned(entry) then return false, "selected lobby item is already owned" end
    local resourcesRequired = tonumber(data.Resources) or 0
    if resourcesRequired > 0 then
        local resources = leaderVal("Resources")
        if resources == nil then return false, "lobby shop blocked: Resources stat unavailable" end
        if resources < resourcesRequired then
            return false, string.format("lobby item needs Resources %d/%d", resources, resourcesRequired)
        end
    end
    local levelRequired = tonumber(data.UniverseLevel or data["Universe Level"]) or 0
    if levelRequired > 0 then
        local level = leaderVal("Universe Level")
        if level == nil then return false, "lobby shop blocked: Universe Level stat unavailable" end
        if level < levelRequired then return false, string.format("lobby item needs Universe Level %d/%d", level, levelRequired) end
    end
    local itemCosts = data.Items or data.ItemRequired
    if type(itemCosts) == "table" then
        for itemName, amount in pairs(itemCosts) do
            amount = tonumber(amount)
            if type(itemName) ~= "string" or not amount or amount < 0 then return false, "invalid item requirement in local catalog" end
            if amount > 0 then
                local count = lobbyShopItemCount(itemName)
                if count == nil then return false, "required inventory item unavailable: " .. itemName end
                if count < amount then return false, string.format("lobby item needs %s %d/%d", itemName, count, amount) end
            end
        end
    end
    if type(data.Analysis) == "table" then
        for statName, required in pairs(data.Analysis) do
            required = tonumber(required)
            if type(statName) ~= "string" or not required or required < 0 then return false, "invalid Analysis requirement in local catalog" end
            if required > 0 then
                local current = shopStat(statName)
                if current == nil then return false, "Analysis stat unavailable: " .. statName end
                if current < required then return false, string.format("lobby item needs Analysis %s %d/%d", statName, current, required) end
            end
        end
    end
    for _, questName in ipairs(normalizeLobbyList(data.Quest or data.BeatQuest)) do
        if not lobbyQuestComplete(questName) then return false, "lobby item quest not completed: " .. questName end
    end
    for _, name in ipairs(normalizeLobbyList(data.RequiredCharacter)) do
        if not lobbyCharacterOwned(name, false) then return false, "required character not owned: " .. name end
    end
    for _, name in ipairs(normalizeLobbyList(data.RequiredPlayable)) do
        if not lobbyCharacterOwned(name, true) then return false, "required playable not owned: " .. name end
    end
    if data.RequiredBadgeId ~= nil then
        local ownedBadge, reason = lobbyBadgeOwned(data.RequiredBadgeId)
        if not ownedBadge then return false, reason end
    end
    if type(data.BadgeRequired) == "table" then
        for _, badgeId in pairs(data.BadgeRequired) do
            local ownedBadge, reason = lobbyBadgeOwned(badgeId)
            if not ownedBadge then return false, reason end
        end
    end
    return true
end

local function lobbyPurchaseStateKey(entry)
    return table.concat({ entry.shopType, entry.category, entry.name }, "\0")
end

local function autoLobbyShopStep()
    if not CFG.AutoLobbyPurchase then
        resetLobbyShopPurchaseState()
        return
    end
    if inMatch() or shopActive() then return end
    if os.clock() < lobbyShopNextCheck then return end
    lobbyShopNextCheck = os.clock() + 1.5
    local shopType, category, itemName = CFG.LobbyPurchaseType, CFG.LobbyPurchaseCategory, CFG.LobbyPurchaseItem
    if shopType == "None" or category == "None" or itemName == "None" then return end
    local _, entries = lobbyShopEntriesFor(shopType, category)
    local entry = entries[itemName]
    if not entry then state.note = "selected lobby item is unavailable in the local shop catalog"; return end
    local key = lobbyPurchaseStateKey(entry)
    local pending = lobbyShopPending[key]
    if pending then
        local confirmed = lobbyEntryOwned(entry)
        if entry.shopType == "Material" then
            local current = lobbyShopItemCount(entry.name)
            confirmed = current ~= nil and current > pending.baseline
        end
        if confirmed then
            pending.confirmed = true
            state.note = "lobby purchase confirmed by local ownership/inventory"
        elseif os.clock() - pending.sentAt < 20 then
            state.note = pending.accepted and "lobby purchase accepted; waiting for local ownership update" or "material request sent; waiting for inventory confirmation"
        else
            state.note = pending.accepted and "server accepted purchase, but ownership update was not observed" or "material request sent; no inventory confirmation observed"
        end
        return
    end
    if lobbyShopAttempted[key] then return end
    local ready, reason = lobbyPurchaseReady(entry)
    if not ready then state.note = reason; return end
    local remote, callOk, accepted, message
    if shopType == "Character" then
        remote = ReplicatedStorage:FindFirstChild("CharacterShopPurchase")
        if not remote or not remote:IsA("RemoteFunction") then state.note = "CharacterShopPurchase RemoteFunction unavailable; no request sent"; return end
        lobbyShopAttempted[key] = true
        callOk, accepted, message = pcall(function() return remote:InvokeServer(entry.category, entry.name) end)
    elseif shopType == "Equipment" then
        remote = ReplicatedStorage:FindFirstChild("EquipmentShopPurchase")
        if not remote or not remote:IsA("RemoteFunction") then state.note = "EquipmentShopPurchase RemoteFunction unavailable; no request sent"; return end
        lobbyShopAttempted[key] = true
        callOk, accepted, message = pcall(function() return remote:InvokeServer(entry.category, entry.name, false) end)
    elseif shopType == "Material" then
        local events = ReplicatedStorage:FindFirstChild("Events")
        remote = events and events:FindFirstChild("BuyCraftingItem")
        if not remote or not remote:IsA("RemoteEvent") then state.note = "BuyCraftingItem RemoteEvent unavailable; no request sent"; return end
        local baseline = lobbyShopItemCount(entry.name) or 0
        lobbyShopAttempted[key] = true
        callOk = pcall(function() remote:FireServer(entry.name) end)
        if callOk then
            lobbyShopPending[key] = { entry = entry, baseline = baseline, sentAt = os.clock(), accepted = false }
            state.note = "material request sent once; waiting for inventory confirmation"
        else
            state.note = "material request failed locally; one attempt made"
        end
        return
    else
        return
    end
    if not callOk then
        state.note = "lobby purchase call failed locally; one attempt made"
    elseif accepted == true then
        lobbyShopPending[key] = { entry = entry, sentAt = os.clock(), accepted = true }
        state.note = "lobby purchase accepted; waiting for local ownership update"
    else
        state.note = "lobby purchase rejected: " .. tostring(message or "server returned no success message")
    end
end

local lobbyPartnerEquipAttempted, lobbyPartnerEquipPending = {}, {}
local lobbyPartnerEquipNextCheck = 0
local function resetLobbyPartnerEquipState()
    table.clear(lobbyPartnerEquipAttempted)
    table.clear(lobbyPartnerEquipPending)
    lobbyPartnerEquipNextCheck = 0
end

local function autoLobbyPartnerEquipStep()
    if not CFG.AutoLobbyPartnerEquip then
        resetLobbyPartnerEquipState()
        return
    end
    if inMatch() or shopActive() then return end
    if os.clock() < lobbyPartnerEquipNextCheck then return end
    lobbyPartnerEquipNextCheck = os.clock() + 1.5
    local selection = CFG.LobbyPartnerSelection
    if type(selection) ~= "string" or selection == "None" then return end
    local _, map = availableLobbyPartnerChoices()
    local characterValue = map[selection]
    if not characterValue or not characterValue:IsA("BoolValue") or characterValue.Value ~= true then
        state.note = "selected lobby partner is not currently owned; no request sent"
        return
    end
    local pending = lobbyPartnerEquipPending[selection]
    if characterValue:GetAttribute("Selected") == true then
        if pending then pending.confirmed = true end
        state.note = pending and "lobby partner equip confirmed by Selected attribute" or "lobby partner is already selected"
        return
    end
    if pending then
        state.note = os.clock() - pending.sentAt < 20
            and "lobby partner selection request sent; waiting for Selected attribute"
            or "lobby partner request sent; Selected attribute did not update"
        return
    end
    if lobbyPartnerEquipAttempted[selection] then return end
    local remote = Events:FindFirstChild("InventorySelect")
    if not remote or not remote:IsA("RemoteEvent") then
        state.note = "InventorySelect RemoteEvent unavailable; no equip request sent"
        return
    end
    lobbyPartnerEquipAttempted[selection] = true
    if safeFire(remote, "CharacterSelect", characterValue) then
        lobbyPartnerEquipPending[selection] = { sentAt = os.clock() }
        state.note = "lobby partner request sent once; waiting for Selected attribute"
    else
        state.note = "lobby partner equip request failed locally; one attempt made"
    end
end

--============================== ГЛАВНЫЙ ЦИКЛ ==================================
local lastPhase = nil
local lobbyStuckSince = nil
local lastUpLog = 0
local lastPartnerCheck = 0

local function phase()
    if not inMatch() then return "lobby" end
    if shopActive() then return "prep" end
    return "combat"
end

local function resetMatchFlags()
    if releaseGun then releaseGun() end
    equippedName = nil
    boughtThisMatch = false
    partnerAlive = false
    partnerCooldownTill = 0
    partnerSpawnedAt = 0
    partnerRequestAt = 0
    lastPartnerCheck = 0
    transformPending = false
    abilityCache = { playable = nil, list = nil, at = 0 }
end

CONNS[#CONNS + 1] = task.spawn(function()
    while alive() do
        if not running() then task.wait(0.1); continue end
        local ok, err = pcall(function()
            autoAnalysisStep()
            autoUniverseLevelStep()
            autoShopStep()
            autoLobbyShopStep()
            autoLobbyPartnerEquipStep()
            local ph = phase()
            state.phase = ph

            if ph ~= lastPhase then
                local previousPhase = lastPhase
                lastPhase = ph
                if previousPhase == "prep" and ph == "combat" and not transformPending then
                    lastTransform = 0 -- retry immediately after a rejected prep-phase attempt
                end
                log("phase ->", ph)
                if ph == "prep" or ph == "lobby" then
                    resetMatchFlags()
                end
                if ph == "lobby" then
                    votedThisLobby = false
                    readySent = 0
                end
            end

            if ph == "lobby" then
                local ch = LP.Character
                local hum = ch and ch:FindFirstChildOfClass("Humanoid")
                if not ch or not hum or hum.Health <= 0 then
                    lobbyStuckSince = lobbyStuckSince or os.clock()
                    if os.clock() - lobbyStuckSince > 90 then
                        log("stuck in lobby -> rejoin")
                        pcall(function() TeleportService:Teleport(game.PlaceId) end)
                        lobbyStuckSince = nil
                    end
                else
                    lobbyStuckSince = nil
                end
                lobbyStep()

            elseif ph == "prep" then
                prepStep()
                local target = selectedPlayableTarget()
                if target and hasProtocol() then
                    tryTransform(target) -- use the purchased Tool as soon as it is present
                end

            else -- combat
                local playable = currentPlayable()
                state.playable = playable or "-"
                local noPlayableSelected = CFG.PlayableSelection == NO_PLAYABLE
                local target = selectedPlayableTarget()
                if playable and not noPlayableSelected then
                    if releaseGun then releaseGun() end
                    transformPending = false
                    if target and target ~= playable then
                        state.note = "active playable differs; switching is not verified"
                    end
                    if os.clock() - lastPartnerCheck > 5 then
                        lastPartnerCheck = os.clock()
                        spawnPartner()
                    end
                else
                    spawnPartner()
                    if target then buyProtocol() end
                    local targetAffordable = target and isAffordable(target) or false
                    if target then
                        -- Always enter the guarded handler in combat so it can transform when ready and report the exact blocker otherwise.
                        tryTransform(target)
                    end
                    if target and not targetAffordable and CFG.WaitForTop then
                        local ch, hum = getChar()
                        local cheap = cheapestAffordable()
                        local hpR = (ch and hum) and (hum.Health / hum.MaxHealth) or 1
                        local hot = hpR < CFG.FallbackHpRatio
                            or (waveNum() >= CFG.FallbackAfterWave and hpR < 0.5)
                        if cheap and hot and modeOk() then
                            log("fallback ->", cheap, "(wave", waveNum(), "hp", math.floor(hpR * 100) .. "%)")
                            tryTransform(cheap)
                        elseif os.clock() - lastUpLog > 12 then
                            lastUpLog = os.clock()
                            local need, _, costError = requirementCosts(target)
                            local currentUp = leaderVal("UniversePiece")
                            if need ~= nil and currentUp ~= nil then
                                log(string.format("farming UP %d/%d (wave %d, hp %d%%, mode %s)",
                                    currentUp, need, waveNum(), math.floor(hpR * 100), tostring(activeMode())))
                            else
                                log("cannot evaluate playable requirements:", costError or "leaderstat UniversePiece missing")
                            end
                        end
                    elseif target and not targetAffordable then
                        local cheap = cheapestAffordable()
                        if cheap and cheap ~= target and modeOk() then tryTransform(cheap) end
                    elseif not target then
                        state.note = noPlayableSelected and "gun farm only" or "no owned playable; gun farm"
                    end

                    if transformPending then
                        releaseGun()
                    else
                        gunFarm()
                    end
                end
            end
        end)

        if not ok then log("loop error:", err) end
        task.wait(0.3)
    end
end)

local AstraUI = (function()
--[=[
    AstraUI — компактная UI-библиотека для Roblox Luau.
    UI-only: не читает и не меняет игровые данные.
    Использование: local UI = require(path.to.AstraUI) либо запуск исходника через loadstring(... )().
]=]

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")

local AstraUI = {}
AstraUI.__index = AstraUI

local THEME = {
    Background = Color3.fromRGB(8, 9, 10),
    Surface = Color3.fromRGB(14, 15, 17),
    Raised = Color3.fromRGB(23, 24, 26),
    Hover = Color3.fromRGB(34, 34, 35),
    Stroke = Color3.fromRGB(46, 45, 43),
    Text = Color3.fromRGB(238, 237, 234),
    Muted = Color3.fromRGB(137, 136, 133),
    Accent = Color3.fromRGB(255, 126, 58),
    AccentDark = Color3.fromRGB(214, 91, 35),
    Success = Color3.fromRGB(91, 190, 125),
}

local function make(className, props, parent)
    local obj = Instance.new(className)
    for key, value in pairs(props or {}) do
        obj[key] = value
    end
    if parent then obj.Parent = parent end
    return obj
end

local function corner(parent, radius)
    return make("UICorner", { CornerRadius = UDim.new(0, radius or 8) }, parent)
end

local function stroke(parent, color, transparency)
    return make("UIStroke", {
        Color = color or THEME.Stroke,
        Transparency = transparency or 0,
        Thickness = 1,
    }, parent)
end

local function tween(object, duration, properties)
    local animation = TweenService:Create(object, TweenInfo.new(duration, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), properties)
    animation:Play()
    return animation
end

local function safeCallback(callback, ...)
    if type(callback) ~= "function" then return end
    local ok, err = pcall(callback, ...)
    if not ok then warn("[AstraUI] Callback error: " .. tostring(err)) end
end

function AstraUI.new(options)
    options = options or {}
    local self = setmetatable({}, AstraUI)
    self._connections = {}
    self._destroyed = false
    self._settingControls = {}
    self._settingPopup = nil
    self._settingPopupPanel = nil
    self._settingPopupConnections = {}
    self._settingPopupCleanup = nil
    self._onClose = options.OnClose
    self._tabs = {}
    self._activeTab = nil
    self._theme = setmetatable(options.Theme or {}, { __index = THEME })
    self._title = options.Title or "Astra"
    self._subtitle = options.Subtitle or "UI Library"
    self._layout = options.Layout or "sidebar"
    self._columns = math.clamp(math.floor(tonumber(options.Columns) or 1), 1, 2)
    self._toggleStyle = options.ToggleStyle or "switch"

    local parent = options.Parent
    if not parent then
        -- Some executors expose gethui(); no executor-specific function is required.
        local gethuiFn = gethui
        if type(gethuiFn) == "function" then
            local ok, result = pcall(gethuiFn)
            if ok then parent = result end
        end
    end
    if not parent then
        local player = Players.LocalPlayer or Players.PlayerAdded:Wait()
        parent = player:WaitForChild("PlayerGui")
    end

    local gui = make("ScreenGui", {
        Name = options.Name or "AstraUI",
        ResetOnSpawn = false,
        IgnoreGuiInset = true,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
        DisplayOrder = options.DisplayOrder or 50,
    }, parent)
    self._gui = gui

    local main = make("Frame", {
        Name = "Window",
        AnchorPoint = options.AnchorPoint or Vector2.new(0.5, 0.5),
        Position = options.Position or UDim2.fromScale(0.5, 0.5),
        Size = options.Size or UDim2.new(0.84, 0, 0.78, 0),
        BackgroundColor3 = self._theme.Background,
        BorderSizePixel = 0,
        ClipsDescendants = true,
    }, gui)
    self._main = main
    corner(main, 14)
    stroke(main, self._theme.Stroke, 0.12)
    make("UISizeConstraint", {
        MinSize = Vector2.new(options.MinWidth or 340, options.MinHeight or 300),
        MaxSize = Vector2.new(options.MaxWidth or 820, options.MaxHeight or 580),
    }, main)

    local top = make("Frame", {
        Name = "Topbar",
        Size = UDim2.new(1, 0, 0, 58),
        BackgroundColor3 = self._theme.Surface,
        BorderSizePixel = 0,
    }, main)
    make("Frame", {
        Name = "AccentLine",
        AnchorPoint = Vector2.new(0, 1),
        Position = UDim2.new(0, 0, 1, 0),
        Size = UDim2.new(1, 0, 0, 2),
        BackgroundColor3 = self._theme.Accent,
        BorderSizePixel = 0,
    }, top)

    local title = make("TextLabel", {
        Name = "Title",
        Position = UDim2.new(0, 20, 0, 9),
        Size = UDim2.new(1, -100, 0, 22),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamBold,
        Text = self._title,
        TextColor3 = self._theme.Text,
        TextSize = 16,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, top)
    local subtitle = make("TextLabel", {
        Name = "Subtitle",
        Position = UDim2.new(0, 20, 0, 31),
        Size = UDim2.new(1, -100, 0, 16),
        BackgroundTransparency = 1,
        Font = Enum.Font.Gotham,
        Text = self._subtitle,
        TextColor3 = self._theme.Muted,
        TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, top)
    title.TextTruncate = Enum.TextTruncate.AtEnd
    subtitle.TextTruncate = Enum.TextTruncate.AtEnd

    local close = make("TextButton", {
        Name = "Close",
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -14, 0.5, 0),
        Size = UDim2.fromOffset(30, 30),
        BackgroundColor3 = self._theme.Raised,
        BorderSizePixel = 0,
        AutoButtonColor = false,
        Font = Enum.Font.GothamBold,
        Text = "×",
        TextColor3 = self._theme.Muted,
        TextSize = 20,
    }, top)
    corner(close, 9)
    self:_connect(close.MouseEnter, function() tween(close, 0.14, { BackgroundColor3 = Color3.fromRGB(130, 58, 72), TextColor3 = self._theme.Text }) end)
    self:_connect(close.MouseLeave, function() tween(close, 0.14, { BackgroundColor3 = self._theme.Raised, TextColor3 = self._theme.Muted }) end)
    self:_connect(close.Activated, function()
        if type(self._onClose) == "function" then
            safeCallback(self._onClose, self)
        else
            self:Destroy()
        end
    end)

    local body = make("Frame", {
        Name = "Body",
        Position = UDim2.new(0, 0, 0, 60),
        Size = UDim2.new(1, 0, 1, -60),
        BackgroundTransparency = 1,
    }, main)

    local topTabs = self._layout == "top"
    local nav = make("Frame", {
        Name = "Navigation",
        Position = topTabs and UDim2.new(0, 10, 0, 4) or UDim2.new(0, 0, 0, 0),
        Size = topTabs and UDim2.new(1, -20, 0, 36) or UDim2.new(0, 154, 1, 0),
        BackgroundColor3 = self._theme.Surface,
        BackgroundTransparency = topTabs and 1 or 0,
        BorderSizePixel = 0,
    }, body)
    if topTabs then
        make("UIPadding", {
            PaddingLeft = UDim.new(0, 2), PaddingRight = UDim.new(0, 2),
        }, nav)
    else
        make("UIPadding", {
            PaddingTop = UDim.new(0, 14), PaddingBottom = UDim.new(0, 12),
            PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10),
        }, nav)
    end
    local navList = make("UIListLayout", {
        Padding = UDim.new(0, topTabs and 6 or 6),
        SortOrder = Enum.SortOrder.LayoutOrder,
        FillDirection = topTabs and Enum.FillDirection.Horizontal or Enum.FillDirection.Vertical,
        HorizontalAlignment = Enum.HorizontalAlignment.Left,
        VerticalAlignment = Enum.VerticalAlignment.Center,
    }, nav)
    local pages = make("Frame", {
        Name = "Pages",
        Position = topTabs and UDim2.new(0, 10, 0, 46) or UDim2.new(0, 154, 0, 0),
        Size = topTabs and UDim2.new(1, -20, 1, -50) or UDim2.new(1, -154, 1, 0),
        BackgroundTransparency = 1,
        ClipsDescendants = true,
    }, body)
    self._nav = nav
    self._pages = pages
    self._navList = navList

    -- Drag window by the top bar; pointer movement connections are cleaned up on Destroy.
    local dragging, dragStart, startPosition = false, nil, nil
    self:_connect(top.InputBegan, function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = input.Position
            startPosition = main.Position
        end
    end)
    self:_connect(UserInputService.InputChanged, function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            local delta = input.Position - dragStart
            main.Position = UDim2.new(startPosition.X.Scale, startPosition.X.Offset + delta.X, startPosition.Y.Scale, startPosition.Y.Offset + delta.Y)
        end
    end)
    self:_connect(UserInputService.InputEnded, function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then dragging = false end
    end)

    local toggleKey = options.ToggleKey
    if toggleKey == nil then toggleKey = Enum.KeyCode.RightControl end
    if toggleKey then
        self:_connect(UserInputService.InputBegan, function(input, processed)
            if not processed and input.KeyCode == toggleKey and not self._destroyed then
                if self._settingPopup then self:_closeSettingPopup() end
                main.Visible = not main.Visible
            end
        end)
    end

    local function pointInside(object, point)
        if not object or not object.Parent then return false end
        local position, size = object.AbsolutePosition, object.AbsoluteSize
        return point.X >= position.X and point.Y >= position.Y
            and point.X <= position.X + size.X and point.Y <= position.Y + size.Y
    end
    local function visibleToRoot(object)
        local current = object
        while current and current ~= gui do
            if current:IsA("GuiObject") and not current.Visible then return false end
            current = current.Parent
        end
        return current == gui and gui.Enabled
    end
    self:_connect(UserInputService.InputBegan, function(input)
        if self._destroyed then return end
        local point = Vector2.new(input.Position.X, input.Position.Y)
        if self._settingPopup then
            if input.UserInputType == Enum.UserInputType.MouseButton1
                and not pointInside(self._settingPopupPanel, point) then
                self:_closeSettingPopup()
            elseif input.UserInputType == Enum.UserInputType.Keyboard and input.KeyCode == Enum.KeyCode.Escape then
                self:_closeSettingPopup()
            end
            return
        end
        if input.UserInputType ~= Enum.UserInputType.MouseButton2 or not main.Visible then return end
        if UserInputService:GetFocusedTextBox() then return end
        for _, entry in ipairs(self._settingControls) do
            local list = entry.Spec and entry.Spec.List
            if list and list.Parent and list.Visible and visibleToRoot(list) and pointInside(list, point) then return end
        end
        for index = #self._settingControls, 1, -1 do
            local entry = self._settingControls[index]
            local control = entry and entry.Control
            if control and control.Parent and visibleToRoot(control) and pointInside(control, point) then
                self:_openSettingPopup(entry.Spec)
                return
            end
        end
    end)

    return self
end

function AstraUI:_connect(signal, callback)
    local connection = signal:Connect(callback)
    table.insert(self._connections, connection)
    return connection
end

function AstraUI:_newControl(parent, height)
    return make("Frame", {
        Size = UDim2.new(1, 0, 0, height),
        BackgroundColor3 = self._theme.Raised,
        BorderSizePixel = 0,
    }, parent)
end

function AstraUI:_registerSetting(control, spec)
    if control and spec then
        table.insert(self._settingControls, { Control = control, Spec = spec })
    end
end

function AstraUI:_closeSettingPopup()
    if type(self._settingPopupCleanup) == "function" then
        pcall(self._settingPopupCleanup)
        self._settingPopupCleanup = nil
    end
    for _, connection in ipairs(self._settingPopupConnections) do
        if connection.Connected then connection:Disconnect() end
    end
    table.clear(self._settingPopupConnections)
    local popup = self._settingPopup
    self._settingPopup = nil
    self._settingPopupPanel = nil
    self._settingPopupSpec = nil
    self._settingPopupControl = nil
    self._settingPopupRenderer = nil
    if popup and popup.Parent then popup:Destroy() end
end

function AstraUI:_openSettingPopup(spec)
    if self._destroyed or not spec or not self._gui then return end
    self:_closeSettingPopup()
    self._settingPopupSpec = spec

    local popupConnections = self._settingPopupConnections
    local function connect(signal, callback)
        local connection = signal:Connect(callback)
        table.insert(popupConnections, connection)
        return connection
    end
    local function readValue()
        if type(spec.Get) ~= "function" then return "—" end
        local ok, value = pcall(spec.Get)
        if ok then return value end
        return "—"
    end
    local function currentItemAvailable(value)
        local ok, items = pcall(spec.GetItems or function() return {} end)
        if not ok or type(items) ~= "table" then return false end
        for _, item in ipairs(items) do
            if item == value then return true end
        end
        return false
    end
    local height = spec.Type == "dropdown" and 420 or (spec.Type == "slider" and 280 or 220)
    local overlay = make("Frame", {
        Name = "SettingAdvancedOverlay", Size = UDim2.fromScale(1, 1),
        BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.42,
        BorderSizePixel = 0, Active = true, ZIndex = 80,
    }, self._gui)
    self._settingPopup = overlay

    local panel = make("Frame", {
        Name = "SettingAdvancedPanel", AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.new(0.42, 0, 0, height),
        BackgroundColor3 = self._theme.Surface, BorderSizePixel = 0, ZIndex = 81,
    }, overlay)
    self._settingPopupPanel = panel
    make("UISizeConstraint", { MinSize = Vector2.new(280, 200), MaxSize = Vector2.new(420, 420) }, panel)
    corner(panel, 11); stroke(panel, self._theme.Stroke, 0.08)
    make("TextLabel", {
        Position = UDim2.new(0, 15, 0, 8), Size = UDim2.new(1, -58, 0, 22),
        BackgroundTransparency = 1, Font = Enum.Font.GothamBold, Text = "ADVANCED SETTING",
        TextColor3 = self._theme.Accent, TextSize = 11, TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 82,
    }, panel)
    local closeButton = make("TextButton", {
        AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -9, 0, 7),
        Size = UDim2.fromOffset(28, 25), BackgroundColor3 = self._theme.Raised,
        BorderSizePixel = 0, AutoButtonColor = false, Font = Enum.Font.GothamBold,
        Text = "×", TextColor3 = self._theme.Muted, TextSize = 17, ZIndex = 83,
    }, panel)
    corner(closeButton, 6)
    make("TextLabel", {
        Position = UDim2.new(0, 15, 0, 35), Size = UDim2.new(1, -30, 0, 24),
        BackgroundTransparency = 1, Font = Enum.Font.GothamMedium,
        Text = tostring(spec.Label or "Setting"), TextColor3 = self._theme.Text,
        TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 82,
    }, panel)
    local currentLabel = make("TextLabel", {
        Position = UDim2.new(0, 15, 0, 61), Size = UDim2.new(1, -30, 0, 24),
        BackgroundTransparency = 1, Font = Enum.Font.Gotham,
        Text = "Current: " .. tostring(readValue()),
        TextColor3 = self._theme.Muted, TextSize = 10, TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 82,
    }, panel)
    local function refreshCurrent()
        currentLabel.Text = "Current: " .. tostring(readValue())
    end
    local function makePopupButton(name, text, position, size)
        local button = make("TextButton", {
            Name = name, Position = position, Size = size,
            BackgroundColor3 = self._theme.Raised, BorderSizePixel = 0,
            AutoButtonColor = false, Font = Enum.Font.GothamMedium,
            Text = text, TextColor3 = self._theme.Text, TextSize = 10,
            ZIndex = 84,
        }, panel)
        corner(button, 6)
        stroke(button, self._theme.Stroke, 0.28)
        return button
    end
    local resetButton = makePopupButton("ResetDefault", "Reset to default", UDim2.new(0, 12, 1, -39), UDim2.new(1, -24, 0, 27))
    local refreshEditor
    connect(closeButton.Activated, function() self:_closeSettingPopup() end)
    connect(resetButton.Activated, function()
        local resetValue = spec.Default
        if spec.Type == "dropdown" and not currentItemAvailable(resetValue) then
            local ok, items = pcall(spec.GetItems or function() return {} end)
            resetValue = ok and type(items) == "table" and items[1] or nil
        end
        if resetValue ~= nil and type(spec.Set) == "function" then spec.Set(resetValue, true) end
        refreshCurrent()
        if refreshEditor then refreshEditor() end
    end)

    if spec.Type == "toggle" then
        local stateButton = makePopupButton("ToggleValue", "", UDim2.new(0, 12, 0, 101), UDim2.new(1, -24, 0, 40))
        local function refreshToggle()
            local enabled = readValue() == true
            stateButton.Text = enabled and "Enabled  ·  click to disable" or "Disabled  ·  click to enable"
            stateButton.BackgroundColor3 = enabled and self._theme.AccentDark or self._theme.Raised
            refreshCurrent()
        end
        connect(stateButton.Activated, function()
            if type(spec.Set) == "function" then spec.Set(readValue() ~= true, true) end
            refreshToggle()
        end)
        refreshToggle()
    elseif spec.Type == "slider" then
        local inputBox = make("TextBox", {
            Position = UDim2.new(0, 12, 0, 103), Size = UDim2.new(1, -112, 0, 31),
            BackgroundColor3 = self._theme.Raised, BorderSizePixel = 0,
            ClearTextOnFocus = false, Font = Enum.Font.Gotham, Text = tostring(readValue()),
            TextColor3 = self._theme.Text, PlaceholderText = "Enter a value",
            PlaceholderColor3 = self._theme.Muted, TextSize = 11, ZIndex = 84,
        }, panel)
        corner(inputBox, 6); make("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 6) }, inputBox)
        refreshEditor = function() inputBox.Text = tostring(readValue()) end
        local applyButton = makePopupButton("ApplyValue", "Apply", UDim2.new(1, -88, 0, 103), UDim2.new(0, 76, 0, 31))
        local step = tonumber(spec.Step) or 0
        local minimum, maximum = tonumber(spec.Minimum) or 0, tonumber(spec.Maximum) or 100
        local increment = step > 0 and step or math.max((maximum - minimum) / 100, 0.000001)
        local minusButton = makePopupButton("StepDown", "−  Step", UDim2.new(0, 12, 0, 148), UDim2.new(0.5, -18, 0, 31))
        local plusButton = makePopupButton("StepUp", "+  Step", UDim2.new(0.5, 6, 0, 148), UDim2.new(0.5, -18, 0, 31))
        local details = make("TextLabel", {
            Position = UDim2.new(0, 14, 0, 186), Size = UDim2.new(1, -28, 0, 32),
            BackgroundTransparency = 1, Font = Enum.Font.Gotham,
            Text = string.format("Range: %s – %s    Step: %s", tostring(minimum), tostring(maximum), tostring(step)),
            TextColor3 = self._theme.Muted, TextSize = 9, TextXAlignment = Enum.TextXAlignment.Left,
            TextWrapped = true, ZIndex = 82,
        }, panel)
        local function applySlider(value)
            if type(spec.Set) == "function" then spec.Set(value, true) end
            inputBox.Text = tostring(readValue())
            refreshCurrent()
        end
        connect(applyButton.Activated, function()
            local value = tonumber(inputBox.Text)
            if value == nil then
                details.Text = "Enter a valid number within the range."
                return
            end
            details.Text = string.format("Range: %s – %s    Step: %s", tostring(minimum), tostring(maximum), tostring(step))
            applySlider(value)
        end)
        connect(inputBox.FocusLost, function(enterPressed)
            if enterPressed then
                local value = tonumber(inputBox.Text)
                if value ~= nil then applySlider(value) end
            end
        end)
        connect(minusButton.Activated, function() applySlider((tonumber(readValue()) or minimum) - increment) end)
        connect(plusButton.Activated, function() applySlider((tonumber(readValue()) or minimum) + increment) end)
    elseif spec.Type == "dropdown" then
        local filterBox = make("TextBox", {
            Position = UDim2.new(0, 12, 0, 96), Size = UDim2.new(1, -24, 0, 29),
            BackgroundColor3 = self._theme.Raised, BorderSizePixel = 0,
            ClearTextOnFocus = false, Font = Enum.Font.Gotham,
            PlaceholderText = "Filter options…", PlaceholderColor3 = self._theme.Muted,
            Text = "", TextColor3 = self._theme.Text, TextSize = 10, ZIndex = 84,
        }, panel)
        corner(filterBox, 6); make("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 6) }, filterBox)
        local list = make("ScrollingFrame", {
            Name = "Options", Position = UDim2.new(0, 12, 0, 132), Size = UDim2.new(1, -24, 1, -180),
            BackgroundColor3 = self._theme.Background, BorderSizePixel = 0,
            ScrollBarThickness = 3, ScrollBarImageColor3 = self._theme.Accent,
            CanvasSize = UDim2.new(0, 0, 0, 0), AutomaticCanvasSize = Enum.AutomaticSize.Y,
            ZIndex = 83,
        }, panel)
        corner(list, 6); stroke(list, self._theme.Stroke, 0.2)
        make("UIPadding", { PaddingTop = UDim.new(0, 4), PaddingBottom = UDim.new(0, 4), PaddingLeft = UDim.new(0, 4), PaddingRight = UDim.new(0, 4) }, list)
        make("UIListLayout", { Padding = UDim.new(0, 3), SortOrder = Enum.SortOrder.LayoutOrder }, list)
        local optionConnections = {}
        self._settingPopupCleanup = function()
            for _, connection in ipairs(optionConnections) do
                if connection.Connected then connection:Disconnect() end
            end
            table.clear(optionConnections)
        end
        local function renderOptions()
            self._settingPopupCleanup()
            for _, child in ipairs(list:GetChildren()) do
                if child:IsA("TextButton") then child:Destroy() end
            end
            local ok, values = pcall(spec.GetItems or function() return {} end)
            if not ok or type(values) ~= "table" then values = {} end
            local query = string.lower(filterBox.Text or "")
            local order = 0
            for _, item in ipairs(values) do
                local label = tostring(item)
                if query == "" or string.find(string.lower(label), query, 1, true) then
                    order = order + 1
                    local option = make("TextButton", {
                        LayoutOrder = order, Size = UDim2.new(1, -2, 0, 27),
                        BackgroundColor3 = self._theme.Raised, BorderSizePixel = 0,
                        AutoButtonColor = false, Font = Enum.Font.Gotham,
                        Text = label, TextColor3 = self._theme.Text, TextSize = 10,
                        TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 84,
                    }, list)
                    corner(option, 5)
                    table.insert(optionConnections, option.Activated:Connect(function()
                        if not currentItemAvailable(item) then
                            if type(self._settingPopupRenderer) == "function" then self._settingPopupRenderer() end
                            return
                        end
                        if type(spec.Set) == "function" then spec.Set(item, true) end
                        refreshCurrent()
                        self:_closeSettingPopup()
                    end))
                end
            end
            list.CanvasPosition = Vector2.zero
        end
        connect(filterBox:GetPropertyChangedSignal("Text"), renderOptions)
        self._settingPopupControl = spec.Control
        self._settingPopupRenderer = renderOptions
        renderOptions()
    end

    self._settingPopupConnections = popupConnections
end

function AstraUI:CreateTab(name, icon)
    assert(not self._destroyed, "AstraUI has been destroyed")
    name = tostring(name or "Tab")
    local index = #self._tabs + 1

    local topTabs = self._layout == "top"
    local button = make("TextButton", {
        Name = "Tab_" .. index,
        Size = topTabs and UDim2.new(0, 122, 0, 34) or UDim2.new(1, 0, 0, 38),
        BackgroundColor3 = self._theme.Surface,
        BorderSizePixel = 0,
        AutoButtonColor = false,
        Font = Enum.Font.GothamMedium,
        Text = (icon and (tostring(icon) .. "   ") or "") .. name,
        TextColor3 = self._theme.Muted,
        TextSize = 12,
        TextXAlignment = topTabs and Enum.TextXAlignment.Center or Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, self._nav)
    corner(button, 7)
    if not topTabs then
        make("UIPadding", { PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 8) }, button)
    end
    local indicator = make("Frame", {
        Name = "Indicator",
        Position = topTabs and UDim2.new(0.18, 0, 1, -2) or UDim2.new(0, 0, 0.22, 0),
        Size = topTabs and UDim2.new(0.64, 0, 0, 2) or UDim2.new(0, 3, 0.56, 0),
        BackgroundColor3 = self._theme.Accent,
        BorderSizePixel = 0,
        BackgroundTransparency = 1,
    }, button)
    corner(indicator, 3)

    local page = make("ScrollingFrame", {
        Name = "Page_" .. index,
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ScrollBarThickness = 3,
        ScrollBarImageColor3 = self._theme.Accent,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollingDirection = Enum.ScrollingDirection.Y,
        Visible = false,
    }, self._pages)
    make("UIPadding", {
        PaddingTop = UDim.new(0, self._layout == "top" and 8 or 14),
        PaddingBottom = UDim.new(0, self._layout == "top" and 10 or 14),
        PaddingLeft = UDim.new(0, self._layout == "top" and 4 or 16),
        PaddingRight = UDim.new(0, self._layout == "top" and 8 or 16),
    }, page)
    local pageList = make("UIListLayout", {
        Padding = UDim.new(0, 12),
        SortOrder = Enum.SortOrder.LayoutOrder,
    }, page)
    local columns
    if self._layout == "top" then
        columns = {}
        local columnHost = make("Frame", {
            Name = "Columns", Size = UDim2.new(1, 0, 0, 0),
            AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1,
        }, page)
        make("UIListLayout", {
            FillDirection = Enum.FillDirection.Horizontal,
            HorizontalAlignment = Enum.HorizontalAlignment.Left,
            VerticalAlignment = Enum.VerticalAlignment.Top,
            Padding = UDim.new(0, 12), SortOrder = Enum.SortOrder.LayoutOrder,
        }, columnHost)
        for columnIndex = 1, self._columns do
            local width = self._columns == 1 and UDim2.new(1, 0, 0, 0) or UDim2.new(0.5, -6, 0, 0)
            local columnFrame = make("Frame", {
                Name = "Column_" .. columnIndex,
                Size = width, AutomaticSize = Enum.AutomaticSize.Y,
                BackgroundTransparency = 1,
            }, columnHost)
            make("UIListLayout", {
                FillDirection = Enum.FillDirection.Vertical,
                HorizontalAlignment = Enum.HorizontalAlignment.Left,
                VerticalAlignment = Enum.VerticalAlignment.Top,
                Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder,
            }, columnFrame)
            columns[columnIndex] = columnFrame
        end
    end

    local tab = { Name = name, Button = button, Page = page, Indicator = indicator, _columns = columns, _sectionCount = 0 }
    table.insert(self._tabs, tab)
    self:_connect(button.Activated, function() self:SelectTab(name) end)
    self:_connect(button.MouseEnter, function()
        if self._activeTab ~= tab then tween(button, 0.12, { BackgroundColor3 = self._theme.Hover }) end
    end)
    self:_connect(button.MouseLeave, function()
        if self._activeTab ~= tab then tween(button, 0.12, { BackgroundColor3 = self._theme.Surface }) end
    end)

    function tab:CreateSection(sectionName, columnIndex)
        local sectionParent = page
        if self._columns then
            self._sectionCount = self._sectionCount + 1
            local requested = tonumber(columnIndex) or (((self._sectionCount - 1) % #self._columns) + 1)
            requested = math.clamp(math.floor(requested), 1, #self._columns)
            sectionParent = self._columns[requested]
        end
        local sectionFrame = make("Frame", {
            Name = "Section_" .. tostring(sectionName or "Section"),
            Size = UDim2.new(1, 0, 0, 44),
            AutomaticSize = Enum.AutomaticSize.Y,
            BackgroundColor3 = self._theme and self._theme.Surface or THEME.Surface,
            BorderSizePixel = 0,
        }, sectionParent)
        corner(sectionFrame, 10)
        stroke(sectionFrame, self._theme and self._theme.Stroke or THEME.Stroke, 0.22)
        make("UIPadding", {
            PaddingTop = UDim.new(0, 10), PaddingBottom = UDim.new(0, 10),
            PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10),
        }, sectionFrame)
        local sectionList = make("UIListLayout", { Padding = UDim.new(0, 7), SortOrder = Enum.SortOrder.LayoutOrder }, sectionFrame)
        local header = make("TextLabel", {
            Size = UDim2.new(1, 0, 0, 20),
            BackgroundTransparency = 1,
            Font = Enum.Font.GothamBold,
            Text = tostring(sectionName or "Section"),
            TextColor3 = self._theme and self._theme.Text or THEME.Text,
            TextSize = 12,
            TextXAlignment = Enum.TextXAlignment.Left,
        }, sectionFrame)
        local library = self._library
        local section = { Frame = sectionFrame }

        -- `tab` methods close over the UI instance through these explicit references.
        local ui = self._ui
        local theme = ui._theme

        function section:AddLabel(text)
            local label = make("TextLabel", {
                Size = UDim2.new(1, 0, 0, 24), BackgroundTransparency = 1,
                Font = Enum.Font.Gotham, Text = tostring(text or ""), TextColor3 = theme.Muted,
                TextSize = 11, TextXAlignment = Enum.TextXAlignment.Left,
                TextWrapped = true, AutomaticSize = Enum.AutomaticSize.Y,
            }, sectionFrame)
            return label
        end

        function section:AddButton(text, callback)
            local control = ui:_newControl(sectionFrame, 36); corner(control, 7)
            local buttonControl = make("TextButton", {
                Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, AutoButtonColor = false,
                Font = Enum.Font.GothamMedium, Text = tostring(text or "Button"), TextColor3 = theme.Text,
                TextSize = 11,
            }, control)
            ui:_connect(buttonControl.MouseEnter, function() tween(control, 0.12, { BackgroundColor3 = theme.Hover }) end)
            ui:_connect(buttonControl.MouseLeave, function() tween(control, 0.12, { BackgroundColor3 = theme.Raised }) end)
            ui:_connect(buttonControl.Activated, function() safeCallback(callback) end)
            return { Frame = control, Button = buttonControl }
        end

        function section:AddToggle(text, default, callback)
            local state = default == true
            local checkbox = ui._toggleStyle == "checkbox"
            local control = ui:_newControl(sectionFrame, 38); corner(control, 6)
            make("TextLabel", {
                Position = UDim2.new(0, 10, 0, 0), Size = UDim2.new(1, -52, 1, 0),
                BackgroundTransparency = 1, Font = Enum.Font.GothamMedium, Text = tostring(text or "Toggle"),
                TextColor3 = theme.Text, TextSize = 11, TextXAlignment = Enum.TextXAlignment.Left,
                TextTruncate = Enum.TextTruncate.AtEnd,
            }, control)
            local track = make("TextButton", {
                AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -9, 0.5, 0),
                Size = checkbox and UDim2.fromOffset(19, 19) or UDim2.fromOffset(34, 18),
                BackgroundColor3 = state and theme.Accent or theme.Surface,
                BorderSizePixel = 0, AutoButtonColor = false,
                Font = Enum.Font.GothamBold, Text = checkbox and (state and "✓" or "") or "",
                TextColor3 = Color3.new(1, 1, 1), TextSize = 12,
            }, control)
            corner(track, checkbox and 5 or 9)
            if checkbox then
                stroke(track, theme.Stroke, 0.08)
            end
            local knob
            if not checkbox then
                knob = make("Frame", {
                    Position = state and UDim2.new(1, -15, 0.5, -6) or UDim2.new(0, 3, 0.5, -6),
                    Size = UDim2.fromOffset(12, 12), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0,
                }, track)
                corner(knob, 6)
            end
            local function set(value, fire)
                state = value == true
                tween(track, 0.14, { BackgroundColor3 = state and theme.Accent or theme.Surface })
                if checkbox then
                    track.Text = state and "✓" or ""
                else
                    tween(knob, 0.14, { Position = state and UDim2.new(1, -15, 0.5, -6) or UDim2.new(0, 3, 0.5, -6) })
                end
                if fire then safeCallback(callback, state) end
            end
            ui:_connect(track.Activated, function() set(not state, true) end)
            ui:_registerSetting(control, {
                Type = "toggle", Label = tostring(text or "Toggle"), Default = state,
                Get = function() return state end, Set = set,
            })
            return { Frame = control, Get = function() return state end, Set = set }
        end

        function section:AddSlider(text, minimum, maximum, default, callback, step)
            minimum, maximum = tonumber(minimum) or 0, tonumber(maximum) or 100
            assert(maximum > minimum, "Slider maximum must be greater than minimum")
            step = tonumber(step) or 0
            local value = math.clamp(tonumber(default) or minimum, minimum, maximum)
            local defaultValue = value
            local control = ui:_newControl(sectionFrame, 54); corner(control, 7)
            make("TextLabel", {
                Position = UDim2.new(0, 10, 0, 5), Size = UDim2.new(1, -66, 0, 18),
                BackgroundTransparency = 1, Font = Enum.Font.GothamMedium, Text = tostring(text or "Slider"),
                TextColor3 = theme.Text, TextSize = 11, TextXAlignment = Enum.TextXAlignment.Left,
                TextTruncate = Enum.TextTruncate.AtEnd,
            }, control)
            local valueLabel = make("TextLabel", {
                AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 5), Size = UDim2.fromOffset(54, 18),
                BackgroundTransparency = 1, Font = Enum.Font.Gotham, Text = tostring(value),
                TextColor3 = theme.Muted, TextSize = 10, TextXAlignment = Enum.TextXAlignment.Right,
            }, control)
            local bar = make("Frame", {
                Position = UDim2.new(0, 10, 0, 34), Size = UDim2.new(1, -20, 0, 5),
                BackgroundColor3 = theme.Stroke, BorderSizePixel = 0,
            }, control)
            corner(bar, 3)
            local fill = make("Frame", {
                Size = UDim2.new((value - minimum) / (maximum - minimum), 0, 1, 0),
                BackgroundColor3 = theme.Accent, BorderSizePixel = 0,
            }, bar)
            corner(fill, 3)
            local hit = make("TextButton", { Position = UDim2.new(0, -2, 0, -9), Size = UDim2.new(1, 4, 0, 23), BackgroundTransparency = 1, Text = "", AutoButtonColor = false }, bar)
            local draggingSlider = false
            local function set(nextValue, fire)
                nextValue = math.clamp(tonumber(nextValue) or minimum, minimum, maximum)
                if step > 0 then nextValue = minimum + math.floor((nextValue - minimum) / step + 0.5) * step end
                value = math.clamp(nextValue, minimum, maximum)
                local ratio = (value - minimum) / (maximum - minimum)
                fill.Size = UDim2.new(ratio, 0, 1, 0)
                valueLabel.Text = tostring(value)
                if fire then safeCallback(callback, value) end
            end
            local function update(input)
                local width = bar.AbsoluteSize.X
                if width <= 0 then return end
                local ratio = math.clamp((input.Position.X - bar.AbsolutePosition.X) / width, 0, 1)
                set(minimum + (maximum - minimum) * ratio, true)
            end
            ui:_connect(hit.InputBegan, function(input)
                if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                    draggingSlider = true; update(input)
                end
            end)
            ui:_connect(UserInputService.InputChanged, function(input)
                if draggingSlider and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then update(input) end
            end)
            ui:_connect(UserInputService.InputEnded, function(input)
                if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then draggingSlider = false end
            end)
            ui:_registerSetting(control, {
                Type = "slider", Label = tostring(text or "Slider"), Default = defaultValue,
                Minimum = minimum, Maximum = maximum, Step = step,
                Get = function() return value end, Set = set,
            })
            return { Frame = control, Get = function() return value end, Set = set }
        end

        function section:AddDropdown(text, items, default, callback)
            items = items or {}
            local selected = default
            local expanded = false
            local control = ui:_newControl(sectionFrame, 38); corner(control, 7)
            local titleLabel = make("TextLabel", {
                Position = UDim2.new(0, 10, 0, 0), Size = UDim2.new(0.48, -10, 1, 0),
                BackgroundTransparency = 1, Font = Enum.Font.GothamMedium, Text = tostring(text or "Dropdown"),
                TextColor3 = theme.Text, TextSize = 11, TextXAlignment = Enum.TextXAlignment.Left,
                TextTruncate = Enum.TextTruncate.AtEnd,
            }, control)
            local selectButton = make("TextButton", {
                AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -8, 0.5, 0),
                Size = UDim2.new(0.52, -4, 0, 26), BackgroundColor3 = theme.Surface,
                BorderSizePixel = 0, AutoButtonColor = false, Font = Enum.Font.Gotham,
                Text = tostring(selected or "Select") .. "  ▾", TextColor3 = theme.Muted, TextSize = 10,
                TextTruncate = Enum.TextTruncate.AtEnd,
            }, control)
            corner(selectButton, 6)
            local listFrame = make("ScrollingFrame", {
                Position = UDim2.new(0, 0, 1, 4), Size = UDim2.new(1, 0, 0, 0),
                BackgroundColor3 = theme.Surface, BorderSizePixel = 0, ScrollBarThickness = 3,
                ScrollBarImageColor3 = theme.Accent, CanvasSize = UDim2.new(0, 0, 0, 0),
                AutomaticCanvasSize = Enum.AutomaticSize.Y, Visible = false, ZIndex = 20,
            }, control)
            corner(listFrame, 7); stroke(listFrame, theme.Stroke, 0.1)
            make("UIPadding", { PaddingTop = UDim.new(0, 4), PaddingBottom = UDim.new(0, 4), PaddingLeft = UDim.new(0, 4), PaddingRight = UDim.new(0, 4) }, listFrame)
            make("UIListLayout", { Padding = UDim.new(0, 3), SortOrder = Enum.SortOrder.LayoutOrder }, listFrame)
            local function setSelected(item, fire)
                selected = item
                selectButton.Text = tostring(item) .. "  ▾"
                if fire then safeCallback(callback, item) end
            end
            local function selectItem(item)
                expanded = false; listFrame.Visible = false; control.ZIndex = 1
                setSelected(item, true)
            end
            local function populate()
                for _, child in ipairs(listFrame:GetChildren()) do
                    if child:IsA("TextButton") then child:Destroy() end
                end
                for i, item in ipairs(items) do
                    local option = make("TextButton", {
                        LayoutOrder = i, Size = UDim2.new(1, -2, 0, 26), BackgroundColor3 = theme.Raised,
                        BorderSizePixel = 0, AutoButtonColor = false, Font = Enum.Font.Gotham,
                        Text = tostring(item), TextColor3 = theme.Text, TextSize = 10, ZIndex = 21,
                    }, listFrame)
                    corner(option, 5)
                    ui:_connect(option.Activated, function() selectItem(item) end)
                    ui:_connect(option.MouseEnter, function() tween(option, 0.1, { BackgroundColor3 = theme.Hover }) end)
                    ui:_connect(option.MouseLeave, function() tween(option, 0.1, { BackgroundColor3 = theme.Raised }) end)
                end
            end
            populate()
            ui:_connect(selectButton.Activated, function()
                expanded = not expanded
                listFrame.Visible = expanded
                control.ZIndex = expanded and 10 or 1
                listFrame.Size = UDim2.new(1, 0, 0, expanded and math.min(#items * 29 + 8, 145) or 0)
            end)
            local controlApi = {
                Frame = control,
                Get = function() return selected end,
                Set = setSelected,
                SetItems = function(newItems)
                    items = newItems or {}
                    populate()
                    if ui._settingPopupControl == control and type(ui._settingPopupRenderer) == "function" then
                        ui._settingPopupRenderer()
                    end
                end,
            }
            ui:_registerSetting(control, {
                Type = "dropdown", Label = tostring(text or "Dropdown"), Default = default, Control = control, List = listFrame,
                Get = function() return selected end, Set = setSelected,
                GetItems = function() return items end,
            })
            return controlApi
        end

        function section:AddTextbox(text, placeholder, callback)
            local control = ui:_newControl(sectionFrame, 56); corner(control, 7)
            make("TextLabel", {
                Position = UDim2.new(0, 10, 0, 4), Size = UDim2.new(1, -20, 0, 17),
                BackgroundTransparency = 1, Font = Enum.Font.GothamMedium, Text = tostring(text or "Input"),
                TextColor3 = theme.Text, TextSize = 11, TextXAlignment = Enum.TextXAlignment.Left,
            }, control)
            local box = make("TextBox", {
                Position = UDim2.new(0, 8, 0, 26), Size = UDim2.new(1, -16, 0, 23),
                BackgroundColor3 = theme.Surface, BorderSizePixel = 0, ClearTextOnFocus = false,
                Font = Enum.Font.Gotham, PlaceholderText = tostring(placeholder or "Type here…"),
                PlaceholderColor3 = theme.Muted, Text = "", TextColor3 = theme.Text, TextSize = 10,
                TextXAlignment = Enum.TextXAlignment.Left,
            }, control)
            corner(box, 5)
            make("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 6) }, box)
            ui:_connect(box.FocusLost, function(enterPressed) if enterPressed then safeCallback(callback, box.Text) end end)
            return { Frame = control, Box = box, Get = function() return box.Text end, Set = function(value) box.Text = tostring(value or "") end }
        end

        function section:AddKeybind(text, default, callback)
            local key = default or Enum.KeyCode.Unknown
            local listening = false
            local control = ui:_newControl(sectionFrame, 38); corner(control, 7)
            make("TextLabel", {
                Position = UDim2.new(0, 10, 0, 0), Size = UDim2.new(1, -100, 1, 0),
                BackgroundTransparency = 1, Font = Enum.Font.GothamMedium, Text = tostring(text or "Keybind"),
                TextColor3 = theme.Text, TextSize = 11, TextXAlignment = Enum.TextXAlignment.Left,
                TextTruncate = Enum.TextTruncate.AtEnd,
            }, control)
            local keyButton = make("TextButton", {
                AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -8, 0.5, 0),
                Size = UDim2.fromOffset(76, 25), BackgroundColor3 = theme.Surface, BorderSizePixel = 0,
                AutoButtonColor = false, Font = Enum.Font.Gotham, Text = key.Name,
                TextColor3 = theme.Muted, TextSize = 10,
            }, control)
            corner(keyButton, 6)
            ui:_connect(keyButton.Activated, function() listening = true; keyButton.Text = "…" end)
            ui:_connect(UserInputService.InputBegan, function(input, processed)
                if listening then
                    if input.UserInputType == Enum.UserInputType.Keyboard then
                        key = input.KeyCode; listening = false; keyButton.Text = key.Name
                    end
                    return
                end
                if not processed and input.UserInputType == Enum.UserInputType.Keyboard and input.KeyCode == key and key ~= Enum.KeyCode.Unknown then
                    safeCallback(callback, key)
                end
            end)
            return { Frame = control, Get = function() return key end, Set = function(newKey) key = newKey; keyButton.Text = key.Name end }
        end

        return section
    end

    -- Keep references explicit: sections can be created after this function returns.
    tab._ui = self
    tab._theme = self._theme
    tab._library = self
    if not self._activeTab then self:SelectTab(name) end
    return tab
end

function AstraUI:SelectTab(name)
    for _, tab in ipairs(self._tabs) do
        local active = tab.Name == name
        tab.Page.Visible = active
        tab.Button.BackgroundColor3 = active and self._theme.Raised or self._theme.Surface
        tab.Button.TextColor3 = active and self._theme.Text or self._theme.Muted
        tab.Indicator.BackgroundTransparency = active and 0 or 1
        if active then self._activeTab = tab end
    end
end

function AstraUI:SetVisible(visible)
    if not self._destroyed then
        local nextVisible = visible == true
        if not nextVisible then self:_closeSettingPopup() end
        self._main.Visible = nextVisible
    end
end

function AstraUI:Notify(title, message, duration)
    if self._destroyed then return end
    local gui = self._gui
    local holder = gui:FindFirstChild("Notifications")
    if not holder then
        holder = make("Frame", {
            Name = "Notifications", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -18, 0, 18),
            Size = UDim2.fromOffset(280, 300), BackgroundTransparency = 1,
        }, gui)
        make("UIListLayout", { Padding = UDim.new(0, 8), HorizontalAlignment = Enum.HorizontalAlignment.Right, SortOrder = Enum.SortOrder.LayoutOrder }, holder)
    end
    local toast = make("Frame", {
        Size = UDim2.new(1, 0, 0, 68), BackgroundColor3 = self._theme.Surface,
        BorderSizePixel = 0, BackgroundTransparency = 0.05,
    }, holder)
    corner(toast, 9); stroke(toast, self._theme.Stroke, 0.1)
    make("Frame", { Size = UDim2.new(0, 3, 1, -18), Position = UDim2.new(0, 0, 0, 9), BackgroundColor3 = self._theme.Accent, BorderSizePixel = 0 }, toast)
    make("TextLabel", {
        Position = UDim2.new(0, 14, 0, 9), Size = UDim2.new(1, -24, 0, 18), BackgroundTransparency = 1,
        Font = Enum.Font.GothamBold, Text = tostring(title or "Notice"), TextColor3 = self._theme.Text,
        TextSize = 11, TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
    }, toast)
    make("TextLabel", {
        Position = UDim2.new(0, 14, 0, 29), Size = UDim2.new(1, -24, 0, 29), BackgroundTransparency = 1,
        Font = Enum.Font.Gotham, Text = tostring(message or ""), TextColor3 = self._theme.Muted,
        TextSize = 10, TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
    }, toast)
    toast.Position = UDim2.new(0, 16, 0, 0)
    tween(toast, 0.22, { Position = UDim2.new(0, 0, 0, 0) })
    task.delay(tonumber(duration) or 3, function()
        if toast.Parent then
            tween(toast, 0.18, { BackgroundTransparency = 1, Position = UDim2.new(0, 18, 0, 0) })
            task.wait(0.2)
            if toast.Parent then toast:Destroy() end
        end
    end)
    return toast
end

function AstraUI:Destroy()
    if self._destroyed then return end
    self._destroyed = true
    self:_closeSettingPopup()
    for _, connection in ipairs(self._connections) do
        if connection.Connected then connection:Disconnect() end
    end
    table.clear(self._connections)
    table.clear(self._settingControls)
    if self._gui then self._gui:Destroy() end
end

return AstraUI

end)()

--============================== ASTRA UI ======================================
ui = AstraUI.new({
    Name = "TCU_AutoGui",
    Title = "TCU AUTO",
    Subtitle = "SHATTERED BONDS  ·  AUTO HUB",
    DisplayOrder = 60,
    Layout = "top",
    Columns = 2,
    ToggleStyle = "checkbox",
    AnchorPoint = Vector2.new(0, 0.5),
    Position = UDim2.new(0, 12, 0.5, 0),
    Size = UDim2.new(0.46, 0, 0.90, 0),
    MinWidth = 480,
    MinHeight = 430,
    MaxWidth = 760,
    MaxHeight = 700,
    ToggleKey = Enum.KeyCode.K,
    Theme = {
        Accent = Color3.fromRGB(255, 126, 58),
        AccentDark = Color3.fromRGB(214, 91, 35),
    },
    OnClose = function(window) window:SetVisible(false) end,
})
_G.TCU_AUTO_UI = ui

local toggleControls, sliderControls = {}, {}
local dropdownControls, dropdownLists = {}, {}
local selectedConfigName = "None"
local function bindToggle(section, label, cfgKey)
    toggleControls[cfgKey] = section:AddToggle(label, CFG[cfgKey] == true, function(enabled)
        CFG[cfgKey] = enabled
        if cfgKey == "AutoLobbyPurchase" and not enabled then resetLobbyShopPurchaseState() end
        if cfgKey == "AutoLobbyPartnerEquip" and not enabled then resetLobbyPartnerEquipState() end
        if cfgKey == "AutoEventQTE" and enabled and state.solveClickQTE then
            state.solveClickQTE(LP.PlayerGui:FindFirstChild("ClickQTEGui"))
        end
        log("toggle", label, enabled)
    end)
end
local function bindSlider(section, label, cfgKey, minimum, maximum, step)
    sliderControls[cfgKey] = section:AddSlider(label, minimum, maximum, CFG[cfgKey], function(value)
        CFG[cfgKey] = value
    end, step)
end
local function sameItems(a, b)
    if not a or #a ~= #b then return false end
    for index, value in ipairs(a) do
        if value ~= b[index] then return false end
    end
    return true
end
local function bindDropdown(section, key, label, items, default, callback)
    dropdownLists[key] = table.clone(items)
    dropdownControls[key] = section:AddDropdown(label, items, default, callback)
end
local function refreshDropdown(key, items)
    local control = dropdownControls[key]
    if not control then return end
    if not sameItems(dropdownLists[key], items) then
        control.SetItems(items)
        dropdownLists[key] = table.clone(items)
    end
    local selected = key == "mode" and CFG.Mode
        or (key == "playable" and CFG.PlayableSelection)
        or (key == "partner" and (CFG.PartnerName or "Selected"))
        or (key == "gun" and CFG.GunSelection)
        or (key == "flight" and CFG.FlightMode)
        or (key == "analysisCategory" and CFG.AnalysisCategory)
        or (key == "shopItem" and CFG.ShopItem)
        or (key == "lobbyShopType" and CFG.LobbyPurchaseType)
        or (key == "lobbyShopCategory" and CFG.LobbyPurchaseCategory)
        or (key == "lobbyShopItem" and CFG.LobbyPurchaseItem)
        or (key == "lobbyPartner" and CFG.LobbyPartnerSelection)
        or (key == "profile" and selectedConfigName)
    local found = false
    for _, item in ipairs(items) do
        if item == selected then found = true break end
    end
    if not found then
        local fallback = items[1]
        if key == "mode" then
            CFG.Mode = fallback
            voteSession = nil
        elseif key == "playable" then
            CFG.PlayableSelection = AUTO_PLAYABLE
            equippedName = nil
            fallback = AUTO_PLAYABLE
        elseif key == "partner" then
            CFG.PartnerName = "Selected"
            fallback = "Selected"
        elseif key == "gun" then
            fallback = selected or AUTO_GUN
            state.note = "selected weapon unavailable; selection kept and gun farm will wait"
        elseif key == "flight" then
            CFG.FlightMode = fallback
            state.movement = "unsupported mode; reset to " .. tostring(fallback)
        elseif key == "analysisCategory" then
            CFG.AnalysisCategory = "All"
            fallback = "All"
        elseif key == "shopItem" then
            CFG.ShopItem = "None"
            fallback = "None"
        elseif key == "lobbyShopType" then
            CFG.LobbyPurchaseType = "None"
            fallback = "None"
            resetLobbyShopPurchaseState()
        elseif key == "lobbyShopCategory" then
            CFG.LobbyPurchaseCategory = "None"
            fallback = "None"
            resetLobbyShopPurchaseState()
        elseif key == "lobbyShopItem" then
            CFG.LobbyPurchaseItem = "None"
            fallback = "None"
            resetLobbyShopPurchaseState()
        elseif key == "lobbyPartner" then
            CFG.LobbyPartnerSelection = "None"
            fallback = "None"
            resetLobbyPartnerEquipState()
        elseif key == "profile" then
            selectedConfigName = "None"
            fallback = "None"
        end
        selected = fallback
    end
    control.Set(selected, false)
end

state.config = {}
state.config.CONFIG_DIR = "TCU_Auto/configs"
state.config.CONFIG_KEYS = {
    "Mode", "ForbiddenModes", "Priority", "PlayableSelection", "WaitForTop", "FallbackAfterWave", "FallbackHpRatio",
    "SpawnPartner", "PartnerName", "BuyProtocol", "UpgradeTech", "AutoEquip", "GunFarm", "Abilities", "Click", "AutoEventQTE", "Orbit",
    "AdaptiveOrbit", "EnemyOrbitRadius", "EnemyOrbitHeight", "OverheadOrbitOffset", "FlameOrbitRadius", "FlameOrbitHeight", "NoclipOrbit", "LockCamera", "AFK",
    "AutoAnalysis", "AnalysisCategory", "AnalysisTargetLevel", "AutoUniverseLevel", "UniverseLevelTarget", "AutoShopPurchase", "ShopItem",
    "AutoLobbyPurchase", "LobbyPurchaseType", "LobbyPurchaseCategory", "LobbyPurchaseItem", "OrbitSpeed", "MoveSpeed", "StickyTime",
    "AutoLobbyPartnerEquip", "LobbyPartnerSelection",
    "AbilityRange", "ClickRange", "ClickInterval", "AbilityMinGap", "ShieldHpRatio", "FlightMode", "RouteRootName", "RouteSpawnFolderName",
    "RouteZoneName", "RouteAltitude", "RouteMargin", "AbilityOff", "Ignore", "Heavy", "GunRange", "GunInterval", "GunSelection", "GunRemoteName", "Debug",
}
state.config.CONFIG_ALLOWED = (function()
    local allowed = {}
    for _, key in ipairs(state.config.CONFIG_KEYS) do
        allowed[key] = true
    end
    return allowed
end)()
state.config.CONFIG_RANGES = {
    FallbackAfterWave = { 1, 20 }, FallbackHpRatio = { 0.05, 0.95 }, EnemyOrbitRadius = { 15, 350 }, EnemyOrbitHeight = { 0, 80 }, OverheadOrbitOffset = { 5, 200 },
    AnalysisTargetLevel = { 0, 100 },
    FlameOrbitRadius = { 15, 300 }, FlameOrbitHeight = { 0, 40 }, UniverseLevelTarget = { 0, 3 }, OrbitSpeed = { 0.10, 2.00 },
    MoveSpeed = { 100, 1800 }, StickyTime = { 1, 15 }, AbilityRange = { 50, 800 }, ClickRange = { 25, 300 },
    ClickInterval = { 0.10, 2.00 }, AbilityMinGap = { 0.10, 5.00 }, ShieldHpRatio = { 0.10, 0.95 }, RouteAltitude = { 20, 250 },
    RouteMargin = { 10, 200 }, GunRange = { 100, 1000 }, GunInterval = { 0.10, 2.00 },
}
state.config.configListCache, state.config.configListAt = { "None" }, 0
state.config.configNameBox, state.config.configStatusLabel = nil, nil

state.config.sanitizeConfigName = function(raw)
    if type(raw) ~= "string" then return nil end
    local name = raw:gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", "_")
    if name == "" or name == "None" or #name > 32 or not name:match("^[%w_-]+$") then return nil end
    return name
end

state.config.configPath = function(name)
    return state.config.CONFIG_DIR .. "/" .. name .. ".json"
end

state.config.ensureConfigDirectory = function()
    if type(isfolder) == "function" then
        local ok, exists = pcall(isfolder, state.config.CONFIG_DIR)
        if ok and exists then return true end
    end
    if type(makefolder) == "function" then
        for _, folder in ipairs({ "TCU_Auto", state.config.CONFIG_DIR }) do
            local ok = pcall(makefolder, folder)
            if not ok and type(isfolder) == "function" then
                local checked, exists = pcall(isfolder, folder)
                if not checked or not exists then return false, "cannot create config directory: " .. folder end
            end
        end
        return true
    end
    if type(isfolder) == "function" then return false, "makefolder unavailable and config directory does not exist" end
    return true -- try writefile; it will return the concrete filesystem error if the path is unavailable
end

state.config.refreshConfigNames = function(force)
    if not force and os.clock() - state.config.configListAt < 2 then return table.clone(state.config.configListCache) end
    state.config.configListAt = os.clock()
    if type(listfiles) ~= "function" then
        state.config.configListCache = { "None" }
        return table.clone(state.config.configListCache), "listfiles unavailable"
    end
    local ok, files = pcall(listfiles, state.config.CONFIG_DIR)
    if not ok or type(files) ~= "table" then
        state.config.configListCache = { "None" }
        return table.clone(state.config.configListCache), "config folder unavailable"
    end
    local names, seen = { "None" }, {}
    for _, path in ipairs(files) do
        local normalized = tostring(path):gsub("\\", "/")
        local base = normalized:match("([^/]+)$")
        local candidate = base and base:match("^(.-)%.json$")
        local safe = candidate and state.config.sanitizeConfigName(candidate)
        if safe and not seen[safe] then
            seen[safe] = true
            names[#names + 1] = safe
        end
    end
    table.sort(names, function(a, b)
        if a == b then return false end
        if a == "None" then return true end
        if b == "None" then return false end
        return a < b
    end)
    state.config.configListCache = names
    return table.clone(names)
end

state.config.snapshotConfig = function()
    local snapshot = {}
    for _, key in ipairs(state.config.CONFIG_KEYS) do snapshot[key] = cloneConfigValue(CFG[key]) end
    return snapshot
end

state.config.validateConfigData = function(data)
    local function validateNumber(key, value)
        local range = state.config.CONFIG_RANGES[key]
        if type(value) ~= "number" or value ~= value or math.abs(value) == math.huge or not range or value < range[1] or value > range[2] then
            return false, "invalid numeric field: " .. key
        end
        if (key == "FallbackAfterWave" or key == "UniverseLevelTarget" or key == "AnalysisTargetLevel") and value ~= math.floor(value) then
            return false, "numeric field must be an integer: " .. key
        end
        return true
    end

    local function validateString(key, value)
        if type(value) ~= "string" or #value > 160 then return false, "invalid string field: " .. key end
        if key == "FlightMode" and value ~= "Map route" and value ~= "Enemy orbit" and value ~= "Overhead orbit" then return false, "unsupported FlightMode" end
        if key == "LobbyPurchaseType" and value ~= "None" and value ~= "Character" and value ~= "Equipment" and value ~= "Material" then return false, "unsupported LobbyPurchaseType" end
        if key == "ShopItem" and value ~= "None" then
            local _, map = shopChoices()
            if map[value] == nil then return false, "shop item is absent from the local ShopModule" end
        end
        if key == "GunRemoteName" and value ~= "FireGun" then return false, "unsupported GunRemoteName" end
        if key == "GunSelection" and not validGunSelection(value) then return false, "unsupported GunSelection" end
        return true
    end

    local function validatePriority(value)
        if #value > 50 then return nil, "Priority list is too long" end
        local copy, count = {}, 0
        for index, item in pairs(value) do
            if type(index) ~= "number" or index < 1 or index ~= math.floor(index) or type(item) ~= "string" or #item > 100 then
                return nil, "invalid Priority list entry"
            end
            copy[index] = item
            count = count + 1
        end
        if count ~= #value then return nil, "Priority list has gaps" end
        return copy
    end

    local function validateHeavy(value)
        local copy, count = {}, 0
        for mapKey, interval in pairs(value) do
            if type(mapKey) ~= "string" or #mapKey > 100 or type(interval) ~= "number"
                or interval ~= interval or math.abs(interval) == math.huge or interval < 0 or interval > 120 then
                return nil, "invalid ability cooldown map"
            end
            count = count + 1
            if count > 100 then return nil, "ability cooldown map is too large" end
            copy[mapKey] = interval
        end
        return copy
    end

    local function validateBooleanMap(key, value)
        local copy, count = {}, 0
        for mapKey, enabled in pairs(value) do
            if type(mapKey) ~= "string" or #mapKey > 100 or type(enabled) ~= "boolean" then
                return nil, "invalid boolean map: " .. key
            end
            count = count + 1
            if count > 100 then return nil, "boolean map is too large: " .. key end
            copy[mapKey] = enabled
        end
        return copy
    end

    local function validateTable(key, value)
        if type(value) ~= "table" then return nil, "invalid table field: " .. key end
        if key == "Priority" then return validatePriority(value) end
        if key == "Heavy" then return validateHeavy(value) end
        return validateBooleanMap(key, value)
    end

    local function validateValue(key, value, result)
        local default = CFG_DEFAULTS[key]
        local valueType = type(default)
        if valueType == "boolean" then
            if type(value) ~= "boolean" then return false, "invalid boolean field: " .. key end
            result[key] = value
            return true
        elseif valueType == "number" then
            local valid, reason = validateNumber(key, value)
            if not valid then return false, reason end
            result[key] = value
            return true
        elseif valueType == "string" then
            local valid, reason = validateString(key, value)
            if not valid then return false, reason end
            result[key] = value
            return true
        elseif valueType == "table" then
            local copy, reason = validateTable(key, value)
            if not copy then return false, reason end
            result[key] = copy
            return true
        end
        return false, "unsupported config field type: " .. key
    end

    local function validateSelections(result)
        local categoryChoices = lobbyShopCategories(result.LobbyPurchaseType)
        local categoryValid = false
        for _, value in ipairs(categoryChoices) do
            if value == result.LobbyPurchaseCategory then categoryValid = true break end
        end
        if not categoryValid then return false, "LobbyPurchaseCategory is absent from the local shop catalog" end
        local _, lobbyItemMap = lobbyShopEntriesFor(result.LobbyPurchaseType, result.LobbyPurchaseCategory)
        if result.LobbyPurchaseItem ~= "None" and lobbyItemMap[result.LobbyPurchaseItem] == nil then
            return false, "LobbyPurchaseItem is absent from the local non-Robux shop catalog"
        end
        local partnerChoices = availableLobbyPartnerChoices()
        local partnerValid = false
        for _, value in ipairs(partnerChoices) do
            if value == result.LobbyPartnerSelection then partnerValid = true break end
        end
        if not partnerValid then return false, "LobbyPartnerSelection is not currently owned/available" end
        return true
    end

    if type(data) ~= "table" then return nil, "config payload is not an object" end
    for key in pairs(data) do
        if type(key) ~= "string" or not state.config.CONFIG_ALLOWED[key] then return nil, "unknown config field: " .. tostring(key) end
    end
    local result = cloneConfigValue(CFG_DEFAULTS)
    for key, value in pairs(data) do
        local valid, reason = validateValue(key, value, result)
        if not valid then return nil, reason end
    end
    local valid, reason = validateSelections(result)
    if not valid then return nil, reason end
    return result
end

state.config.saveConfig = function(rawName)
    if type(writefile) ~= "function" then return false, "executor writefile API unavailable" end
    local name = state.config.sanitizeConfigName(rawName)
    if not name then return false, "name must use letters, numbers, _ or - (max 32 chars); None is reserved" end
    local ready, reason = state.config.ensureConfigDirectory()
    if not ready then return false, reason end
    local ok, encoded = pcall(function()
        return HttpService:JSONEncode({ schema = 1, config = state.config.snapshotConfig() })
    end)
    if not ok then return false, "JSON encode failed: " .. tostring(encoded) end
    local wrote, writeError = pcall(writefile, state.config.configPath(name), encoded)
    if not wrote then return false, "writefile failed: " .. tostring(writeError) end
    return true, name
end

state.config.loadConfig = function(rawName)
    if type(readfile) ~= "function" then return false, "executor readfile API unavailable" end
    local name = state.config.sanitizeConfigName(rawName)
    if not name then return false, "select a valid saved config first" end
    local ok, text = pcall(readfile, state.config.configPath(name))
    if not ok or type(text) ~= "string" then return false, "config file could not be read" end
    local decodedOk, payload = pcall(function() return HttpService:JSONDecode(text) end)
    if not decodedOk or type(payload) ~= "table" or payload.schema ~= 1 then return false, "invalid JSON or unsupported config schema" end
    local values, reason = state.config.validateConfigData(payload.config)
    if not values then return false, reason end
    for _, key in ipairs(state.config.CONFIG_KEYS) do CFG[key] = cloneConfigValue(values[key]) end
    _G.TCU_AUTO_CFG = CFG
    persistGunSelection(CFG.GunSelection)
    voteSession = nil
    equippedName = nil
    routeCache = { root = nil, charRoot = nil, points = nil, at = 0, baseY = nil }
    moveTarget = nil
    table.clear(autoShopAttempted)
    resetLobbyShopPurchaseState()
    if not CFG.NoclipOrbit then restoreOrbitNoclip() end
    state.note = "config loaded: " .. name
    return true, name
end

state.config.deleteConfig = function(rawName)
    if type(delfile) ~= "function" then return false, "executor delfile API unavailable" end
    local name = state.config.sanitizeConfigName(rawName)
    if not name then return false, "select a valid saved config first" end
    local ok, err = pcall(delfile, state.config.configPath(name))
    if not ok then return false, "delfile failed: " .. tostring(err) end
    return true, name
end

state.config.applyDefaults = function()
    for _, key in ipairs(state.config.CONFIG_KEYS) do CFG[key] = cloneConfigValue(CFG_DEFAULTS[key]) end
    _G.TCU_AUTO_CFG = CFG
    persistGunSelection(CFG.GunSelection)
    voteSession = nil
    equippedName = nil
    routeCache = { root = nil, charRoot = nil, points = nil, at = 0, baseY = nil }
    moveTarget = nil
    table.clear(autoShopAttempted)
    resetLobbyShopPurchaseState()
    resetLobbyPartnerEquipState()
    if not CFG.NoclipOrbit then restoreOrbitNoclip() end
    state.note = "configuration defaults restored"
end

AstraUI.refreshProfileDropdown = function(force)
    local names, err = state.config.refreshConfigNames(force)
    refreshDropdown("profile", names)
    if err and state.config.configStatusLabel then state.config.configStatusLabel.Text = "Config file list unavailable: " .. err end
end

-- Keep the UI's construction locals inside a separate function; the main chunk
-- otherwise reaches Luau's 200-register limit before creating the first tab.
AstraUI.Build = function()
local overview = ui:CreateTab("Overview", "◈")
local sessionSection = overview:CreateSection("Current run", 1)
local statusLabel = sessionSection:AddLabel("Starting…")
local progressSection = overview:CreateSection("Progress", 2)
local progressLabel = progressSection:AddLabel("Loading stats…")
local actions = overview:CreateSection("Controls", 2)
local pauseButton
pauseButton = actions:AddButton(state.paused and "Resume automation" or "Pause automation", function()
    state.paused = not state.paused
    if state.paused then
        if releaseGun then releaseGun() end
        restoreOrbitNoclip()
        state.targetName = "-"
        state.enemyDist = 0
        state.movement = "paused"
    else
        lastMoveAt = 0
        lastPartnerCheck = 0
        gunLast = 0
        moveTarget = nil
        routeCache = { root = nil, charRoot = nil, points = nil, at = 0, baseY = nil }
        state.note = "resumed; reacquiring character, target and partner state"
        if state.solveClickQTE then state.solveClickQTE(LP.PlayerGui:FindFirstChild("ClickQTEGui")) end
    end
    pauseButton.Button.Text = state.paused and "Resume automation" or "Pause automation"
    ui:Notify("TCU Auto", state.paused and "Automation paused." or "Automation resumed.", 2)
    log(state.paused and "paused" or "resumed")
end)
actions:AddButton("Stop hub", function()
    cleanupHub("stopped")
    log("stopped by GUI")
end)

local autoFarm = ui:CreateTab("Auto-Farm", "⚒")
local setupSection = autoFarm:CreateSection("Mode & playable", 1)
bindDropdown(setupSection, "mode", "Game mode", availableModes(), CFG.Mode, function(value)
    CFG.Mode = value
    voteSession = nil
    state.note = "mode selected: " .. tostring(value)
end)
bindDropdown(setupSection, "playable", "Playable target", availablePlayables(), CFG.PlayableSelection, function(value)
    CFG.PlayableSelection = value
    equippedName = nil
    state.note = "playable selection: " .. tostring(value)
end)
bindToggle(setupSection, "Wait for top playable", "WaitForTop")
bindSlider(setupSection, "Fallback after wave", "FallbackAfterWave", 1, 20, 1)
bindSlider(setupSection, "Fallback HP ratio", "FallbackHpRatio", 0.05, 0.95, 0.05)

local partnerSection = autoFarm:CreateSection("Partner & progression", 1)
bindDropdown(partnerSection, "partner", "Partner spawn (match)", availablePartners(), "Selected", function(value)
    CFG.PartnerName = value
    state.note = "in-match partner spawn selected: " .. tostring(value)
end)
bindToggle(partnerSection, "Spawn selected partner in match", "SpawnPartner")
bindToggle(partnerSection, "Buy Playable Protocol (50 UP reserve)", "BuyProtocol")
bindToggle(partnerSection, "Upgrade technology", "UpgradeTech")
bindToggle(partnerSection, "Auto-equip playable", "AutoEquip")
partnerSection:AddLabel("This partner dropdown controls in-match spawning only; lobby equipment is configured separately in Lobby store.")
partnerSection:AddLabel("Buy Protocol = Playable Protocol (50 UniversePiece); no Playable Transmitter entry was found in the local shop catalog.")

local gunSection = autoFarm:CreateSection("Gun farm", 1)
bindToggle(gunSection, "Gun farm (forced until UP reserve is met)", "GunFarm")
bindDropdown(gunSection, "gun", "Auto weapon", availableGuns(), CFG.GunSelection, function(value)
    CFG.GunSelection = value
    persistGunSelection(value)
    if releaseGun then releaseGun() end
    gunLast = 0
    state.note = "weapon selected: " .. tostring(value)
end)
bindSlider(gunSection, "Gun range", "GunRange", 100, 1000, 10)
bindSlider(gunSection, "Gun interval", "GunInterval", 0.10, 2.00, 0.05)

local analysisSection = autoFarm:CreateSection("Analysis progression (off by default)", 2)
bindToggle(analysisSection, "Auto-claim completed quests", "AutoAnalysis")
bindDropdown(analysisSection, "analysisCategory", "Analysis category", availableAnalysisCategories(), CFG.AnalysisCategory, function(value)
    CFG.AnalysisCategory = value
    analysisCheckAt = 0
    state.note = "Analysis category: " .. tostring(value)
end)
bindSlider(analysisSection, "Analysis target level", "AnalysisTargetLevel", 0, 100, 1)
analysisSection:AddLabel("Only completed quests are claimed; unfinished objectives still require normal gameplay. Target applies per selected category, or to every category when All is selected.")

local matchShopSection = autoFarm:CreateSection("Match upgrades (ShopActive only)", 2)
bindToggle(matchShopSection, "Auto-buy selected match upgrade", "AutoShopPurchase")
bindDropdown(matchShopSection, "shopItem", "Match upgrade", shopChoices(), CFG.ShopItem, function(value)
    CFG.ShopItem = value
    table.clear(autoShopAttempted)
    state.note = "match upgrade selected: " .. tostring(value)
end)
matchShopSection:AddLabel("Uses the in-match ShopModule upgrade catalog and PurchaseItem only while Workspace.ShopActive is true.")
local lobbyShopSection = autoFarm:CreateSection("Lobby store (separate)", 2)
bindToggle(lobbyShopSection, "Auto-buy selected lobby item (off by default)", "AutoLobbyPurchase")
bindDropdown(lobbyShopSection, "lobbyShopType", "Lobby item type", { "None", "Character", "Equipment", "Material" }, CFG.LobbyPurchaseType, function(value)
    CFG.LobbyPurchaseType = value
    CFG.LobbyPurchaseCategory = "None"
    CFG.LobbyPurchaseItem = "None"
    resetLobbyShopPurchaseState()
    refreshDropdown("lobbyShopCategory", lobbyShopCategories(value))
    local choices = lobbyShopEntriesFor(value, "None")
    refreshDropdown("lobbyShopItem", choices)
    state.note = "lobby store type: " .. tostring(value)
end)
bindDropdown(lobbyShopSection, "lobbyShopCategory", "Lobby category", lobbyShopCategories(CFG.LobbyPurchaseType), CFG.LobbyPurchaseCategory, function(value)
    CFG.LobbyPurchaseCategory = value
    CFG.LobbyPurchaseItem = "None"
    resetLobbyShopPurchaseState()
    local choices = lobbyShopEntriesFor(CFG.LobbyPurchaseType, value)
    refreshDropdown("lobbyShopItem", choices)
end)
bindDropdown(lobbyShopSection, "lobbyShopItem", "Lobby item", lobbyShopEntriesFor(CFG.LobbyPurchaseType, CFG.LobbyPurchaseCategory), CFG.LobbyPurchaseItem, function(value)
    CFG.LobbyPurchaseItem = value
    resetLobbyShopPurchaseState()
    state.note = "lobby item selected: " .. tostring(value)
end)
lobbyShopSection:AddLabel("Only catalogued non-Robux items are selectable. Enabling sends one request for the exact selection; materials require a visible inventory increase to confirm.")
bindToggle(lobbyShopSection, "Auto-equip selected lobby partner (off by default)", "AutoLobbyPartnerEquip")
bindDropdown(lobbyShopSection, "lobbyPartner", "Owned lobby partner", availableLobbyPartnerChoices(), CFG.LobbyPartnerSelection, function(value)
    CFG.LobbyPartnerSelection = value
    resetLobbyPartnerEquipState()
    state.note = "lobby partner selection: " .. tostring(value)
end)
lobbyShopSection:AddLabel("Uses the locally observed InventorySelect CharacterSelect event only for an owned BoolValue; confirmation waits for its Selected attribute.")

local optionalSection = autoFarm:CreateSection("Universe progression (off by default)", 2)
local universeTitle = optionalSection:AddLabel("UNIVERSE LEVEL — PRESTIGE / RESET-LIKE; OFF BY DEFAULT")
universeTitle.TextColor3 = Color3.fromRGB(255, 72, 82)
bindToggle(optionalSection, "Auto Universe Level", "AutoUniverseLevel")
bindSlider(optionalSection, "Universe Level target (max 3)", "UniverseLevelTarget", 0, 3, 1)
local universeTargetLabel = sliderControls.UniverseLevelTarget.Frame:FindFirstChildWhichIsA("TextLabel")
if universeTargetLabel then universeTargetLabel.TextColor3 = Color3.fromRGB(255, 72, 82) end
optionalSection:AddLabel("Costs confirmed in the local UI: 75k / 150k / 225k Resources for levels 0→1 / 1→2 / 2→3.")
optionalSection:AddLabel("After a request, waits for a visible level change; disable/re-enable to explicitly retry if no change appears.")

local combatSection = autoFarm:CreateSection("Orbit & abilities", 2)
bindToggle(combatSection, "Movement automation", "Orbit")
bindDropdown(combatSection, "flight", "Movement mode", { "Map route", "Enemy orbit", "Overhead orbit" }, CFG.FlightMode, function(value)
    CFG.FlightMode = value
    routeCache = { root = nil, charRoot = nil, points = nil, at = 0, baseY = nil }
    if value ~= "Enemy orbit" and value ~= "Overhead orbit" then restoreOrbitNoclip() end
    state.movement = "mode selected: " .. tostring(value)
end)
bindSlider(combatSection, "Enemy orbit radius", "EnemyOrbitRadius", 15, 350, 5)
bindSlider(combatSection, "Enemy orbit height", "EnemyOrbitHeight", 0, 80, 2)
bindSlider(combatSection, "Overhead clearance", "OverheadOrbitOffset", 5, 200, 1)
bindSlider(combatSection, "Flamethrower radius", "FlameOrbitRadius", 15, 300, 5)
bindSlider(combatSection, "Flamethrower height", "FlameOrbitHeight", 0, 40, 1)
bindToggle(combatSection, "Noclip during enemy/overhead orbit", "NoclipOrbit")
bindToggle(combatSection, "Adaptive orbit by target size", "AdaptiveOrbit")
bindToggle(combatSection, "Use abilities (Skillset keys)", "Abilities")
bindToggle(combatSection, "Click combo", "Click")
bindToggle(combatSection, "Auto-solve Click QTE", "AutoEventQTE")
bindToggle(combatSection, "Lock camera", "LockCamera")
bindToggle(combatSection, "AFK check", "AFK")
bindSlider(combatSection, "Orbit speed", "OrbitSpeed", 0.10, 2.00, 0.05)
bindSlider(combatSection, "Move speed", "MoveSpeed", 100, 1800, 50)
bindSlider(combatSection, "Target stick time", "StickyTime", 1, 15, 1)
bindSlider(combatSection, "Ability range", "AbilityRange", 50, 800, 10)
bindSlider(combatSection, "Click range", "ClickRange", 25, 300, 5)
bindSlider(combatSection, "Click interval", "ClickInterval", 0.10, 2.00, 0.05)
bindSlider(combatSection, "Ability minimum gap", "AbilityMinGap", 0.10, 5.00, 0.10)
bindSlider(combatSection, "Shield HP ratio", "ShieldHpRatio", 0.10, 0.95, 0.05)
bindSlider(combatSection, "Route altitude", "RouteAltitude", 20, 250, 5)
bindSlider(combatSection, "Route margin", "RouteMargin", 10, 200, 5)
bindToggle(combatSection, "Debug logging", "Debug")

local configsTab = ui:CreateTab("Configs", "⚙")
local configSection = configsTab:CreateSection("Profiles", 1)
state.config.configNameBox = configSection:AddTextbox("Config name", "letters, numbers, _ or -", function(value)
    local safeName = state.config.sanitizeConfigName(value)
    if safeName then selectedConfigName = safeName end
end)
local initialConfigNames, initialConfigError = state.config.refreshConfigNames(true)
bindDropdown(configSection, "profile", "Saved config", initialConfigNames, selectedConfigName, function(value)
    selectedConfigName = value
    if value ~= "None" then state.config.configNameBox.Set(value) end
end)
state.config.configStatusLabel = configSection:AddLabel(initialConfigError and ("Config files unavailable: " .. initialConfigError) or "Ready.")
local function syncConfigControls()
    for key, control in pairs(toggleControls) do
        local desired = CFG[key] == true
        if control.Get() ~= desired then control.Set(desired, false) end
    end
    for key, control in pairs(sliderControls) do
        local desired = tonumber(CFG[key])
        if desired and math.abs(control.Get() - desired) > 0.0001 then control.Set(desired, false) end
    end
    refreshDropdown("mode", availableModes())
    refreshDropdown("playable", availablePlayables())
    refreshDropdown("partner", availablePartners())
    refreshDropdown("gun", availableGuns())
    refreshDropdown("flight", { "Map route", "Enemy orbit", "Overhead orbit" })
    refreshDropdown("analysisCategory", availableAnalysisCategories())
    refreshDropdown("shopItem", shopChoices())
    refreshDropdown("lobbyShopType", { "None", "Character", "Equipment", "Material" })
    refreshDropdown("lobbyShopCategory", lobbyShopCategories(CFG.LobbyPurchaseType))
    refreshDropdown("lobbyShopItem", lobbyShopEntriesFor(CFG.LobbyPurchaseType, CFG.LobbyPurchaseCategory))
    refreshDropdown("lobbyPartner", availableLobbyPartnerChoices())
    refreshDropdown("profile", state.config.refreshConfigNames(true))
end
configSection:AddButton("Save current config", function()
    local ok, result = state.config.saveConfig(state.config.configNameBox.Get())
    if ok then
        selectedConfigName = result
        state.config.configNameBox.Set(result)
        AstraUI.refreshProfileDropdown(true)
        state.config.configStatusLabel.Text = "Saved: " .. result
    else
        state.config.configStatusLabel.Text = "Save failed: " .. tostring(result)
    end
end)
configSection:AddButton("Load selected config", function()
    local ok, result = state.config.loadConfig(state.config.configNameBox.Get() ~= "" and state.config.configNameBox.Get() or selectedConfigName)
    if ok then
        selectedConfigName = result
        state.config.configNameBox.Set(result)
        syncConfigControls()
        state.config.configStatusLabel.Text = "Loaded: " .. result
    else
        state.config.configStatusLabel.Text = "Load failed: " .. tostring(result)
    end
end)
configSection:AddButton("Delete selected config", function()
    local ok, result = state.config.deleteConfig(state.config.configNameBox.Get() ~= "" and state.config.configNameBox.Get() or selectedConfigName)
    if ok then
        selectedConfigName = "None"
        state.config.configNameBox.Set("")
        AstraUI.refreshProfileDropdown(true)
        state.config.configStatusLabel.Text = "Deleted: " .. result
    else
        state.config.configStatusLabel.Text = "Delete failed: " .. tostring(result)
    end
end)
local configActions = configsTab:CreateSection("Defaults & storage", 2)
configActions:AddButton("Restore defaults", function()
    state.config.applyDefaults()
    selectedConfigName = "None"
    state.config.configNameBox.Set("")
    syncConfigControls()
    state.config.configStatusLabel.Text = "All configurable fields restored."
end)
configActions:AddButton("Refresh config list", function() AstraUI.refreshProfileDropdown(true) end)
configActions:AddLabel("Profiles use JSON schema 1 and an explicit field allowlist. Save/load needs executor file APIs; missing APIs report an error. Names are sanitized; unknown fields and invalid types/ranges are rejected.")
configActions:AddLabel("Close hides the panel. K toggles it. Stop ends this hub run.")

CONNS[#CONNS + 1] = task.spawn(function()
    while alive() do
        task.wait(0.3)
        if not alive() then break end
        local ok, err = pcall(function()
            local ch, hum = getChar()
            local hp = (ch and hum and hum.MaxHealth > 0) and math.floor(hum.Health / hum.MaxHealth * 100) or 0
            refreshDropdown("mode", availableModes())
            refreshDropdown("playable", availablePlayables())
            refreshDropdown("partner", availablePartners())
            refreshDropdown("gun", availableGuns())
            refreshDropdown("flight", { "Map route", "Enemy orbit", "Overhead orbit" })
            refreshDropdown("analysisCategory", availableAnalysisCategories())
            refreshDropdown("shopItem", shopChoices())
            refreshDropdown("lobbyShopType", { "None", "Character", "Equipment", "Material" })
            refreshDropdown("lobbyShopCategory", lobbyShopCategories(CFG.LobbyPurchaseType))
            refreshDropdown("lobbyShopItem", lobbyShopEntriesFor(CFG.LobbyPurchaseType, CFG.LobbyPurchaseCategory))
            refreshDropdown("lobbyPartner", availableLobbyPartnerChoices())
            AstraUI.refreshProfileDropdown(false)
            statusLabel.Text = string.format(
                "PHASE  %s%s\nPLAYABLE  %s\nPROTOCOL  %s\nWEAPON  %s\nTARGET  %s  ·  %d studs\nMOVE  %s\nSTATUS  %s",
                tostring(state.phase), state.paused and "  [PAUSED]" or "",
                tostring(currentPlayable() or "-"), tostring(state.protocolStatus),
                tostring(CFG.GunSelection or AUTO_GUN),
                tostring(state.targetName), math.floor(tonumber(state.enemyDist) or 0),
                tostring(state.movement),
                tostring(state.note ~= "" and state.note or "ready"))
            progressLabel.Text = string.format(
                "UNIVERSE PIECE  %s\nRESOURCES  %s\nWAVE  %d     HP  %d%%",
                leaderDisplay("UniversePiece"), leaderDisplay("Resources"), waveNum(), hp)
            for key, control in pairs(toggleControls) do
                local desired = CFG[key] == true
                if control.Get() ~= desired then control.Set(desired, false) end
            end
            for key, control in pairs(sliderControls) do
                local desired = tonumber(CFG[key])
                if desired and math.abs(control.Get() - desired) > 0.0001 then control.Set(desired, false) end
            end
            pauseButton.Button.Text = state.paused and "Resume automation" or "Pause automation"
        end)
        if not ok then log("UI refresh error:", err) end
    end
end)
end
AstraUI.Build()

-- The dump shows this exact ScreenGui and 120x120 circle buttons for the generic click QTE.
-- This only automates that visible UI; it does not invoke/replace QTEFunction or any remote.
state.solveClickQTE = function(gui)
    if not gui or gui.Name ~= "ClickQTEGui" or not running() or not CFG.AutoEventQTE then return false end
    if state.activeQTE == gui then return true end
    state.activeQTE = gui
    task.spawn(function()
        local wasVisible = ui and ui._main and ui._main.Visible == true
        if wasVisible then pcall(function() ui:SetVisible(false) end) end
        local seen = {}
        local clickedCount = 0
        local failure = nil
        local started = os.clock()
        local ok, err = pcall(function()
            while running() and CFG.AutoEventQTE and gui.Parent and os.clock() - started < 45 do
                local panel = gui:FindFirstChildWhichIsA("TextButton")
                if panel then
                    for _, circle in ipairs(panel:GetChildren()) do
                        if circle:IsA("TextButton") then
                            local size = circle.Size
                            local anchor = circle.AnchorPoint
                            if size.X.Scale == 0 and size.X.Offset == 120
                                and size.Y.Scale == 0 and size.Y.Offset == 120
                                and anchor.X == 0.5 and anchor.Y == 0.5
                                and circle:FindFirstChildOfClass("UIStroke") and not seen[circle] then
                                task.wait(0.03) -- let the game's MouseButton1Down handler attach
                                if circle.Parent == panel and circle.Visible and gui.Parent and running() then
                                    local position = circle.AbsolutePosition + circle.AbsoluteSize * 0.5
                                    local sent, reason = state.sendQTEClick(position)
                                    if sent then
                                        seen[circle] = true
                                        clickedCount += 1
                                    else
                                        failure = reason
                                        break
                                    end
                                end
                            end
                        end
                    end
                end
                if failure then break end
                task.wait(0.05)
            end
        end)
        if wasVisible and ui and not cleanupDone then pcall(function() ui:SetVisible(true) end) end
        if state.activeQTE == gui then state.activeQTE = nil end
        if not ok then
            state.note = "Click QTE helper error: " .. tostring(err)
            log("Click QTE helper error:", err)
        elseif failure then
            state.note = "Click QTE input unavailable: " .. tostring(failure)
            log("Click QTE input unavailable:", failure)
        elseif clickedCount > 0 then
            state.note = "Click QTE circles clicked: " .. tostring(clickedCount)
            log("Click QTE circles clicked:", clickedCount)
        end
    end)
    return true
end

CONNS[#CONNS + 1] = LP.PlayerGui.ChildAdded:Connect(function(child)
    if child.Name == "ClickQTEGui" then state.solveClickQTE(child) end
end)
state.solveClickQTE(LP.PlayerGui:FindFirstChild("ClickQTEGui"))

task.spawn(function()
    while alive() do task.wait(1) end
    cleanupHub("stopped")
    log("stopped (replaced by newer run or GUI stop)")
end)

log("loaded | mode:", CFG.Mode, "| priority:", table.concat(CFG.Priority, " > "))
state.note = state.paused and "Automation paused by default; click Resume automation to start" or "running"
