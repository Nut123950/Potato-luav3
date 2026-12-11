--[[
    POTATO  v1.1
    Developer : Noth hub
    Game      : Blox Fruits (Roblox)
    Executor  : Delta
    Language  : Roblox Luau

    WHAT IT DOES
    - Client-side visual optimization only (lighting, effects, materials, quality level).
    - Never touches gameplay, never fires RemoteEvents, no automation.
    - Every property is recorded BEFORE it is changed, so Restore All puts back
      exactly what this script changed and nothing else.

    MODES
    - LOW / POTATO / ULTRA POTATO : progressively flatter visuals and fewer effects.
    - ULTRA ULTRA POTATO          : ULTRA POTATO + wipes skill effects of every fruit
      and skill as they spawn (particles, beams, trails, glow parts, lights,
      screen flashes). Generic by class, so it covers new fruits automatically.
    - REAL POTATO                 : hides the whole world and every other character so
      only you are drawn (nothing is deleted, it is all restorable), keeps tiny
      particles, flat tan lighting and short fog. Terrain and sea stay visible.

    EXECUTOR APIS USED (if a required one is missing the GUI says so and
    optimization stays disabled - it never pretends something worked)
    - writefile / readfile / isfile      (required: save + load settings)
    - makefolder / isfolder / delfile    (optional)
    - gethui                             (optional: hidden GUI parent)
    - gethiddenproperty / sethiddenproperty (optional: a few hidden properties)
]]

if not game:IsLoaded() then
    game.Loaded:Wait()
end

------------------------------------------------------------------------
-- SERVICES
------------------------------------------------------------------------
local Players          = game:GetService("Players")
local RunService       = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TweenService     = game:GetService("TweenService")
local HttpService      = game:GetService("HttpService")
local Lighting         = game:GetService("Lighting")
local Workspace        = game:GetService("Workspace")

local LocalPlayer = Players.LocalPlayer
while not LocalPlayer do
    task.wait()
    LocalPlayer = Players.LocalPlayer
end

-- Executor functions (nil when the executor does not provide them)
local fsWrite, fsRead, fsIsFile = writefile, readfile, isfile
local fsMakeDir, fsIsDir, fsDelete = makefolder, isfolder, delfile
local getHidden, setHidden = gethiddenproperty, sethiddenproperty
local getUi, getEnv = gethui, getgenv

------------------------------------------------------------------------
-- SINGLE INSTANCE GUARD (re-executing the script cleans up the old copy)
------------------------------------------------------------------------
local ENV = (type(getEnv) == "function" and getEnv()) or _G
if type(ENV.PotatoFPSPro) == "table" and type(ENV.PotatoFPSPro.Destroy) == "function" then
    pcall(ENV.PotatoFPSPro.Destroy)
end
ENV.PotatoFPSPro = nil

------------------------------------------------------------------------
-- CONSTANTS
------------------------------------------------------------------------
local PROJECT_NAME  = "POTATO"   -- shown in the GUI; change this one line to rename
local VERSION       = "v1.1"
local DEV_NAME      = "Noth hub"
local FOLDER        = "NothHub"
local FILE_NAME     = "PotatoFPSPro_v1.json"
local DEFAULT_THEME = "Neon Purple"

local HEADER_H  = 48
local SIDEBAR_W = 125
local RADIUS    = 12

local IS_MOBILE = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
local ERR_COLOR = Color3.fromRGB(255, 99, 99)

local THEME_ORDER = { "Neon Purple", "Dark Blue", "Crimson Red" }
local THEMES = {
    ["Neon Purple"] = {
        bg = Color3.fromRGB(9, 7, 14),
        panel = Color3.fromRGB(15, 11, 24),
        card = Color3.fromRGB(22, 16, 36),
        accent = Color3.fromRGB(176, 92, 255),
        accentDark = Color3.fromRGB(104, 40, 190),
        text = Color3.fromRGB(246, 242, 255),
        sub = Color3.fromRGB(155, 145, 182),
    },
    ["Dark Blue"] = {
        bg = Color3.fromRGB(6, 9, 18),
        panel = Color3.fromRGB(10, 15, 28),
        card = Color3.fromRGB(15, 23, 42),
        accent = Color3.fromRGB(64, 142, 255),
        accentDark = Color3.fromRGB(30, 80, 190),
        text = Color3.fromRGB(240, 246, 255),
        sub = Color3.fromRGB(140, 156, 186),
    },
    ["Crimson Red"] = {
        bg = Color3.fromRGB(14, 6, 8),
        panel = Color3.fromRGB(23, 10, 13),
        card = Color3.fromRGB(36, 15, 20),
        accent = Color3.fromRGB(240, 60, 82),
        accentDark = Color3.fromRGB(160, 24, 44),
        text = Color3.fromRGB(255, 242, 244),
        sub = Color3.fromRGB(186, 146, 152),
    },
}

local MODES = {
    {
        id = "LOW", title = "LOW", level = 1, quality = Enum.QualityLevel.Level08,
        desc = "Light trim. Turns off shadows and heavy post effects and calms water waves. The world still looks normal.",
    },
    {
        id = "POTATO", title = "POTATO", level = 2, quality = Enum.QualityLevel.Level03,
        desc = "Balanced boost. Adds flat materials, lighter particles and a thinner atmosphere on top of LOW.",
    },
    {
        id = "ULTRA", title = "ULTRA POTATO", level = 3, quality = Enum.QualityLevel.Level01,
        desc = "Maximum FPS. Flat visuals, effects almost off, decals hidden. Characters and game UI are left alone.",
    },
    {
        id = "ULTRA2", title = "ULTRA ULTRA POTATO", level = 4, quality = Enum.QualityLevel.Level01,
        desc = "Skill-effect killer. Everything in ULTRA POTATO, plus the visuals of every fruit and skill (particles, beams, trails, glow parts, lights, screen flashes) are wiped as they spawn.",
    },
    {
        id = "REAL", title = "REAL POTATO", level = 3, potato = true, quality = Enum.QualityLevel.Level01,
        desc = "True potato view. Hides the whole world and every other character so only YOU are drawn, keeps just a tiny bit of particle effect and paints the rest in flat potato tan. Terrain and sea stay so you can still move around.",
    },
}
local MODE_BY_ID = {}
for _, m in ipairs(MODES) do
    MODE_BY_ID[m.id] = m
end

local State = { mode = "NONE", theme = DEFAULT_THEME }

------------------------------------------------------------------------
-- SAVE / LOAD  (executor file system)
------------------------------------------------------------------------
local CONFIG_PATH = FOLDER .. "/" .. FILE_NAME
local fileOk, fileErr = false, nil

local function probeFileApi()
    if type(fsWrite) ~= "function" or type(fsRead) ~= "function" or type(fsIsFile) ~= "function" then
        return false, "This executor does not provide writefile / readfile / isfile."
    end

    local useFolder = type(fsMakeDir) == "function" and type(fsIsDir) == "function"
    if useFolder then
        local okDir, exists = pcall(fsIsDir, FOLDER)
        if okDir and not exists then
            local okMake, errMake = pcall(fsMakeDir, FOLDER)
            if not okMake then
                return false, "Cannot create folder '" .. FOLDER .. "': " .. tostring(errMake)
            end
        end
    else
        CONFIG_PATH = FILE_NAME
    end

    local probePath = useFolder and (FOLDER .. "/probe.tmp") or "PotatoFPSPro_probe.tmp"
    local okW, errW = pcall(fsWrite, probePath, "ok")
    if not okW then
        return false, "Cannot write files: " .. tostring(errW)
    end
    local okR, data = pcall(fsRead, probePath)
    if not okR or data ~= "ok" then
        return false, "Cannot read back a test file."
    end
    if type(fsDelete) == "function" then
        pcall(fsDelete, probePath)
    end
    return true
end

local function saveConfig(modeId, themeName)
    if not fileOk then
        return false, fileErr or "File API unavailable."
    end
    local okEnc, payload = pcall(function()
        return HttpService:JSONEncode({ version = VERSION, mode = modeId, theme = themeName })
    end)
    if not okEnc then
        return false, "Encode error: " .. tostring(payload)
    end
    local okW, errW = pcall(fsWrite, CONFIG_PATH, payload)
    if not okW then
        return false, tostring(errW)
    end
    local okR, back = pcall(fsRead, CONFIG_PATH)
    if not okR or back ~= payload then
        return false, "Verification failed after writing the file."
    end
    return true
end

local function loadConfig()
    if not fileOk then
        return nil, fileErr
    end
    local okE, exists = pcall(fsIsFile, CONFIG_PATH)
    if not okE or not exists then
        return nil
    end
    local okR, raw = pcall(fsRead, CONFIG_PATH)
    if not okR then
        return nil, "Could not read saved settings: " .. tostring(raw)
    end
    local okJ, data = pcall(function()
        return HttpService:JSONDecode(raw)
    end)
    if not okJ or type(data) ~= "table" then
        return nil, "Saved settings are unreadable and were ignored."
    end
    return data
end

local function clearConfig()
    if not fileOk then
        return false, fileErr or "File API unavailable."
    end
    local okE, exists = pcall(fsIsFile, CONFIG_PATH)
    if okE and not exists then
        return true
    end
    if type(fsDelete) == "function" then
        local okD, errD = pcall(fsDelete, CONFIG_PATH)
        if not okD then
            return false, tostring(errD)
        end
        local okC, still = pcall(fsIsFile, CONFIG_PATH)
        if okC and still then
            return false, "The file still exists after delete."
        end
        return true
    end
    -- No delfile: overwrite with neutral defaults so nothing auto-applies later.
    return saveConfig("NONE", DEFAULT_THEME)
end

------------------------------------------------------------------------
-- OPTIMIZER  (records originals first, restores exactly those)
------------------------------------------------------------------------
local Optimizer = { current = nil, objects = 0, skipped = 0, onStatus = nil }

local originals = setmetatable({}, { __mode = "k" }) -- [instance] = { [prop] = { v = original } }
local processed = setmetatable({}, { __mode = "k" })
local pending, pHead, pTail = {}, 1, 0
local scanList, scanIdx, scanTotal, nextReport = nil, 0, 0, 10
local stepConn = nil
local addConns = {}
local token = 0
local pendingApply = false
local rI, rP, rV, rCount, rPos, rWorker = {}, {}, {}, 0, 1, false

local BUDGET         = IS_MOBILE and 0.002 or 0.004 -- seconds of work per frame
local RESTORE_BUDGET = IS_MOBILE and 0.003 or 0.006
local MAX_PENDING    = 6000

local function status(text)
    if Optimizer.onStatus then
        Optimizer.onStatus(text)
    end
end

local function readProp(inst, prop)
    local ok, value = pcall(function()
        return inst[prop]
    end)
    if ok then
        return true, value
    end
    if type(getHidden) == "function" then
        local ok2, v2 = pcall(getHidden, inst, prop)
        if ok2 and v2 ~= nil then
            return true, v2
        end
    end
    return false
end

local function writeProp(inst, prop, value)
    local ok = pcall(function()
        inst[prop] = value
    end)
    if ok then
        return true
    end
    if type(setHidden) == "function" then
        local ok2 = pcall(setHidden, inst, prop, value)
        if ok2 then
            return true
        end
    end
    return false
end

-- Records the original value once, then writes the new one.
local function setProp(inst, prop, value)
    local okR, cur = readProp(inst, prop)
    if not okR then
        return false
    end
    if cur == value then
        return true
    end
    local rec = originals[inst]
    local isNewRec = false
    if not rec then
        rec = {}
        originals[inst] = rec
        isNewRec = true
    end
    local isNewProp = rec[prop] == nil
    if isNewProp then
        rec[prop] = { v = cur }
    end
    if writeProp(inst, prop, value) then
        if isNewRec then
            Optimizer.objects = Optimizer.objects + 1
        end
        return true
    end
    if isNewProp then
        rec[prop] = nil
    end
    if isNewRec then
        originals[inst] = nil
    end
    return false
end

local POST_BASE   = { BloomEffect = true, SunRaysEffect = true, DepthOfFieldEffect = true }
local FX_CLASS    = { Trail = true, Beam = true, Fire = true, Smoke = true, Sparkles = true }
local LIGHT_CLASS = { PointLight = true, SpotLight = true, SurfaceLight = true }
local ADORN_CLASS = {
    BoxHandleAdornment = true, SphereHandleAdornment = true, CylinderHandleAdornment = true,
    ConeHandleAdornment = true, ImageHandleAdornment = true, LineHandleAdornment = true,
    WireframeHandleAdornment = true,
}

-- true when the instance lives inside a character / NPC (a Model with a Humanoid)
local function insideModel(inst)
    local p = inst.Parent
    while p and p ~= Workspace do
        if p:IsA("Model") and p:FindFirstChildOfClass("Humanoid") then
            return true
        end
        p = p.Parent
    end
    return false
end

-- true when the instance belongs to YOUR character (body, accessories, held tool)
local function isOwn(inst)
    local char = LocalPlayer.Character
    if char and inst:IsDescendantOf(char) then
        return true
    end
    -- fallback while the character is respawning (model is named after the player)
    local m = inst:FindFirstAncestor(LocalPlayer.Name)
    return m ~= nil and m:IsA("Model")
end

-- isNew = true when the instance appeared AFTER the mode was activated.
-- That is how skill effects arrive: the game clones them into the world when a
-- fruit / skill is used, so level 4 wipes them on arrival without touching the
-- static map.
local function optimizeInstance(inst, level, isNew, potato)
    local cn = inst.ClassName
    if cn == "ParticleEmitter" then
        if level == 2 then
            setProp(inst, "Rate", inst.Rate * 0.4)
            local lt = inst.Lifetime
            setProp(inst, "Lifetime", NumberRange.new(lt.Min * 0.5, lt.Max * 0.5))
        elseif level >= 3 then
            setProp(inst, "Enabled", false)
            if level >= 4 then
                -- Emit() ignores Enabled, so also kill rate, lifetime and visibility
                setProp(inst, "Rate", 0)
                setProp(inst, "Lifetime", NumberRange.new(0.01, 0.01))
                setProp(inst, "Transparency", NumberSequence.new(1))
            else
                local lt = inst.Lifetime
                setProp(inst, "Lifetime", NumberRange.new(lt.Min * 0.15, lt.Max * 0.15))
            end
        end
    elseif POST_BASE[cn] then
        setProp(inst, "Enabled", false)
    elseif cn == "BlurEffect" then
        if level >= 2 then
            setProp(inst, "Enabled", false)
        end
    elseif cn == "ColorCorrectionEffect" then
        -- only the ones spawned at runtime (screen flashes); the map's own grading stays
        if level >= 4 and isNew then
            setProp(inst, "Enabled", false)
        end
    elseif cn == "Atmosphere" then
        if level >= 2 then
            setProp(inst, "Density", 0)
            setProp(inst, "Haze", 0)
            setProp(inst, "Glare", 0)
        end
    elseif cn == "Clouds" then
        if potato then
            setProp(inst, "Enabled", false)
        end
    elseif cn == "Sky" then
        if potato then
            setProp(inst, "CelestialBodiesShown", false)
            setProp(inst, "StarCount", 0)
        end
    elseif FX_CLASS[cn] then
        if level >= 3 then
            setProp(inst, "Enabled", false)
            if level >= 4 then
                -- games often re-enable these, so make them invisible as well
                if cn == "Beam" or cn == "Trail" then
                    setProp(inst, "Transparency", NumberSequence.new(1))
                elseif cn == "Smoke" then
                    setProp(inst, "Opacity", 0)
                end
            end
        end
    elseif LIGHT_CLASS[cn] then
        if level >= 2 then
            setProp(inst, "Shadows", false)
        end
        if (level >= 4 and isNew) or potato then
            -- level 4: spawned skill lights only (map lamps stay). REAL POTATO: all lights.
            setProp(inst, "Enabled", false)
        end
    elseif cn == "Explosion" or cn == "ForceField" then
        if level >= 4 then
            setProp(inst, "Visible", false) -- visual only, physics untouched
        end
    elseif cn == "Highlight" or ADORN_CLASS[cn] then
        if level >= 4 and isNew then
            setProp(inst, (cn == "Highlight") and "Enabled" or "Visible", false)
        end
    elseif cn == "Decal" or cn == "Texture" then
        if potato then
            if not isOwn(inst) then
                setProp(inst, "Transparency", 1) -- decals stay visible on invisible parts otherwise
            end
        elseif level >= 3 then
            local parent = inst.Parent
            if parent and parent:IsA("BasePart") and not insideModel(inst) then
                setProp(inst, "Transparency", 1)
            end
        end
    elseif potato and cn ~= "Terrain" and inst:IsA("BasePart") then
        -- REAL POTATO: everything that is not you becomes invisible (nothing is deleted)
        if not isOwn(inst) and inst.Transparency < 1 then
            -- LocalTransparencyModifier leaves the part's real Transparency untouched
            if not setProp(inst, "LocalTransparencyModifier", 1) then
                setProp(inst, "Transparency", 1)
            end
            setProp(inst, "CastShadow", false)
        end
    elseif level >= 2 and cn ~= "Terrain" and inst:IsA("BasePart") then
        local mat = inst.Material
        if mat == Enum.Material.Neon or mat == Enum.Material.ForceField then
            -- glow parts: skill effects are made of these. Level 4 hides the ones that
            -- spawn at runtime, do not collide and are not part of a character.
            if level >= 4 and isNew and not inst.CanCollide and inst.Transparency < 1
                and not insideModel(inst) then
                -- LocalTransparencyModifier survives the game tweening Transparency
                if not setProp(inst, "LocalTransparencyModifier", 1) then
                    setProp(inst, "Transparency", 1)
                end
            end
        elseif inst.Transparency < 1 and not insideModel(inst) then
            setProp(inst, "Material", Enum.Material.SmoothPlastic)
            setProp(inst, "Reflectance", 0)
            setProp(inst, "CastShadow", false)
            if cn == "MeshPart" then
                setProp(inst, "RenderFidelity", Enum.RenderFidelity.Performance)
            end
        end
    end
end

local function processInstance(inst, level, isNew, potato)
    if processed[inst] then
        return
    end
    processed[inst] = true
    pcall(optimizeInstance, inst, level, isNew, potato)
end

local function finishScan()
    scanList = nil
    local mode = Optimizer.current
    if mode then
        local note = ""
        if Optimizer.skipped > 0 then
            note = " | " .. Optimizer.skipped .. " unsupported"
        end
        status("Active: " .. mode.title .. " (" .. Optimizer.objects .. " objects)" .. note)
    end
end

local function step()
    local mode = Optimizer.current
    if not mode then
        if stepConn then
            stepConn:Disconnect()
            stepConn = nil
        end
        return
    end
    local level = mode.level
    local potato = mode.potato
    local t0 = os.clock()
    local n = 0

    -- 1) newly added instances first
    while pHead <= pTail do
        local inst = pending[pHead]
        pending[pHead] = nil
        pHead = pHead + 1
        if inst then
            processInstance(inst, level, true, potato)
        end
        n = n + 1
        if n % 16 == 0 and os.clock() - t0 > BUDGET then
            break
        end
    end
    if pHead > pTail then
        pHead, pTail = 1, 0
    end

    -- 2) the initial scan, spread over many frames
    if scanList and os.clock() - t0 <= BUDGET then
        while scanIdx < scanTotal do
            scanIdx = scanIdx + 1
            local inst = scanList[scanIdx]
            scanList[scanIdx] = false
            if inst then
                processInstance(inst, level, false, potato)
            end
            n = n + 1
            if n % 16 == 0 and os.clock() - t0 > BUDGET then
                break
            end
        end
        if scanIdx >= scanTotal then
            finishScan()
        else
            local pct = math.floor(scanIdx / scanTotal * 100)
            if pct >= nextReport then
                nextReport = pct - (pct % 10) + 10
                status("Applying " .. mode.title .. "... " .. pct .. "%")
            end
        end
    end

    if pHead > pTail and not scanList and stepConn then
        stepConn:Disconnect()
        stepConn = nil
    end
end

local function enqueue(inst)
    if not Optimizer.current then
        return
    end
    if pTail - pHead < MAX_PENDING then
        pTail = pTail + 1
        pending[pTail] = inst
        if not stepConn then
            stepConn = RunService.Heartbeat:Connect(step)
        end
    end
end

-- Restoring is time-sliced too, so Restore All never freezes the game.
local function restoreSome(budget)
    local t0 = os.clock()
    while rPos <= rCount do
        writeProp(rI[rPos], rP[rPos], rV[rPos])
        rI[rPos], rP[rPos], rV[rPos] = nil, nil, nil
        rPos = rPos + 1
        if budget and rPos % 32 == 0 and os.clock() - t0 > budget then
            return false
        end
    end
    rI, rP, rV = {}, {}, {}
    rCount, rPos = 0, 1
    return true
end

local function startRestoreWorker()
    if rWorker then
        return
    end
    rWorker = true
    task.spawn(function()
        while not restoreSome(RESTORE_BUDGET) do
            RunService.Heartbeat:Wait()
        end
        rWorker = false
        if not Optimizer.current and not pendingApply then
            status("Idle")
        end
    end)
end

function Optimizer.isRestoring()
    return rWorker or rPos <= rCount
end

-- Stops everything and puts every recorded property back.
-- sync = true restores immediately (used when the script unloads).
function Optimizer.revert(sync)
    token = token + 1
    pendingApply = false
    for _, c in ipairs(addConns) do
        c:Disconnect()
    end
    table.clear(addConns)
    if stepConn then
        stepConn:Disconnect()
        stepConn = nil
    end
    table.clear(pending)
    pHead, pTail = 1, 0
    scanList, scanIdx, scanTotal = nil, 0, 0
    Optimizer.current = nil

    for inst, props in pairs(originals) do
        for prop, box in pairs(props) do
            rCount = rCount + 1
            rI[rCount], rP[rCount], rV[rCount] = inst, prop, box.v
        end
    end
    table.clear(originals)
    table.clear(processed)
    Optimizer.objects = 0
    Optimizer.skipped = 0

    if sync then
        restoreSome(nil)
    elseif rPos <= rCount then
        startRestoreWorker()
    end
end

local function startApply(mode)
    Optimizer.current = mode
    Optimizer.skipped = 0
    local level = mode.level

    local function g(inst, prop, value)
        if not setProp(inst, prop, value) then
            Optimizer.skipped = Optimizer.skipped + 1
        end
    end

    -- global render settings
    g(Lighting, "GlobalShadows", false)
    local terrain = Workspace:FindFirstChildOfClass("Terrain")
    if terrain then
        g(terrain, "WaterWaveSize", 0)
        g(terrain, "WaterWaveSpeed", 0)
        g(terrain, "WaterReflectance", 0)
        if level >= 2 then
            g(terrain, "Decoration", false)
        end
    end
    local okR, rendering = pcall(function()
        return settings().Rendering
    end)
    if okR and rendering then
        g(rendering, "QualityLevel", mode.quality)
    else
        Optimizer.skipped = Optimizer.skipped + 1
    end

    if mode.potato then
        -- flat potato-tan look + short view distance
        g(Lighting, "FogColor", Color3.fromRGB(205, 165, 115))
        g(Lighting, "FogStart", 0)
        g(Lighting, "FogEnd", 350)
        g(Lighting, "Ambient", Color3.fromRGB(170, 130, 85))
        g(Lighting, "OutdoorAmbient", Color3.fromRGB(200, 160, 110))
        g(Lighting, "ColorShift_Top", Color3.fromRGB(255, 225, 170))
    end

    -- per-instance pass (time-sliced) + watcher for instances added later
    table.clear(pending)
    pHead, pTail = 1, 0
    local list = Workspace:GetDescendants()
    local lightList = Lighting:GetDescendants()
    table.move(lightList, 1, #lightList, #list + 1, list)
    scanList, scanIdx, scanTotal, nextReport = list, 0, #list, 10

    addConns[#addConns + 1] = Workspace.DescendantAdded:Connect(enqueue)
    addConns[#addConns + 1] = Lighting.DescendantAdded:Connect(enqueue)
    if not stepConn then
        stepConn = RunService.Heartbeat:Connect(step)
    end
    status("Applying " .. mode.title .. "... 0%")
end

function Optimizer.apply(mode)
    Optimizer.revert(false) -- always start from the untouched baseline
    local myToken = token
    pendingApply = true
    if Optimizer.isRestoring() then
        status("Restoring original graphics...")
    end
    task.spawn(function()
        while Optimizer.isRestoring() do
            RunService.Heartbeat:Wait()
        end
        if token ~= myToken then
            return -- superseded by another apply / restore
        end
        pendingApply = false
        startApply(mode)
    end)
end

------------------------------------------------------------------------
-- UI HELPERS
------------------------------------------------------------------------
local Theme = THEMES[DEFAULT_THEME]
local themed, gradients, connections = {}, {}, {}

local TI_FAST = TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local TI_POP  = TweenInfo.new(0.24, Enum.EasingStyle.Back, Enum.EasingDirection.Out)

local function track(conn)
    connections[#connections + 1] = conn
    return conn
end

local function new(class, props)
    local inst = Instance.new(class)
    local parent = nil
    for k, v in pairs(props) do
        if k == "Parent" then
            parent = v
        else
            inst[k] = v
        end
    end
    if parent then
        inst.Parent = parent
    end
    return inst
end

local function tween(obj, info, goal)
    local t = TweenService:Create(obj, info, goal)
    t:Play()
    return t
end

local function bind(inst, prop, key)
    themed[#themed + 1] = { inst = inst, prop = prop, key = key }
    inst[prop] = Theme[key]
    return inst
end

local function corner(inst, radius)
    return new("UICorner", { CornerRadius = UDim.new(0, radius), Parent = inst })
end

local function padding(inst, top, right, bottom, left)
    return new("UIPadding", {
        PaddingTop = UDim.new(0, top), PaddingRight = UDim.new(0, right),
        PaddingBottom = UDim.new(0, bottom), PaddingLeft = UDim.new(0, left),
        Parent = inst,
    })
end

local function stroke(inst, key, thickness, transparency)
    local s = new("UIStroke", {
        Thickness = thickness or 1,
        Transparency = transparency or 0,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
        LineJoinMode = Enum.LineJoinMode.Round,
        Parent = inst,
    })
    bind(s, "Color", key)
    return s
end

local function addGradient(inst, rotation)
    local g = new("UIGradient", {
        Rotation = rotation or 45,
        Color = ColorSequence.new(Theme.accent, Theme.accentDark),
        Parent = inst,
    })
    gradients[#gradients + 1] = g
    return g
end

local function getViewport()
    local cam = Workspace.CurrentCamera
    local v = cam and cam.ViewportSize or Vector2.new(1280, 720)
    if v.X < 100 or v.Y < 100 then
        v = Vector2.new(1280, 720)
    end
    return v
end

local function pickGuiParent()
    if type(getUi) == "function" then
        local ok, ui = pcall(getUi)
        if ok and typeof(ui) == "Instance" then
            return ui
        end
    end
    local okCore, core = pcall(function()
        return game:GetService("CoreGui")
    end)
    if okCore and core then
        local test = Instance.new("Folder")
        local okP = pcall(function()
            test.Parent = core
        end)
        test:Destroy()
        if okP then
            return core
        end
    end
    return LocalPlayer:WaitForChild("PlayerGui")
end

-- forward declarations (filled in below)
local refreshNav, refreshModes, refreshThemes, refreshHome, refreshAll
local applyTheme, toast, setOptStatus
local homeRows = nil
local modeUI, themeUI, navButtons, pages = {}, {}, {}, {}
local optStatusText = "Idle"
local sysError = nil

------------------------------------------------------------------------
-- GUI ROOT + DASHBOARD
------------------------------------------------------------------------
local guiParent = pickGuiParent()
do
    local old = guiParent:FindFirstChild("PotatoFPSPro")
    if old then
        old:Destroy()
    end
end

local gui = new("ScreenGui", {
    Name = "PotatoFPSPro",
    ResetOnSpawn = false,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
    IgnoreGuiInset = true,
    DisplayOrder = 999,
    Parent = guiParent,
})

local dash = new("Frame", {
    Name = "Dashboard",
    AnchorPoint = Vector2.new(0.5, 0.5),
    Size = UDim2.fromOffset(650, 420),
    Position = UDim2.fromOffset(640, 360),
    BorderSizePixel = 0,
    ClipsDescendants = true,
    Visible = false,
    Parent = gui,
})
bind(dash, "BackgroundColor3", "bg")
corner(dash, RADIUS)
stroke(dash, "accent", 1.5, 0.05)
local dashScale = new("UIScale", { Scale = 1, Parent = dash })

-- Header ---------------------------------------------------------------
local header = new("Frame", {
    Name = "Header",
    Size = UDim2.new(1, 0, 0, HEADER_H),
    BorderSizePixel = 0,
    Parent = dash,
})
bind(header, "BackgroundColor3", "panel")

local logo = new("Frame", {
    Size = UDim2.fromOffset(30, 30),
    Position = UDim2.fromOffset(12, 9),
    BackgroundColor3 = Color3.new(1, 1, 1),
    BorderSizePixel = 0,
    Parent = header,
})
corner(logo, 9)
addGradient(logo, 45)
new("TextLabel", {
    BackgroundTransparency = 1,
    Size = UDim2.fromScale(1, 1),
    Text = "P",
    Font = Enum.Font.GothamBlack,
    TextSize = 18,
    TextColor3 = Color3.new(1, 1, 1),
    Parent = logo,
})

local title = new("TextLabel", {
    BackgroundTransparency = 1,
    Position = UDim2.fromOffset(50, 7),
    Size = UDim2.new(1, -200, 0, 18),
    Text = PROJECT_NAME,
    Font = Enum.Font.GothamBlack,
    TextSize = 13,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextTruncate = Enum.TextTruncate.AtEnd,
    Parent = header,
})
bind(title, "TextColor3", "text")

local subtitle = new("TextLabel", {
    BackgroundTransparency = 1,
    Position = UDim2.fromOffset(50, 25),
    Size = UDim2.new(1, -200, 0, 14),
    Text = VERSION .. "  |  " .. DEV_NAME,
    Font = Enum.Font.Gotham,
    TextSize = 10,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextTruncate = Enum.TextTruncate.AtEnd,
    Parent = header,
})
bind(subtitle, "TextColor3", "sub")

local rightBar = new("Frame", {
    BackgroundTransparency = 1,
    AnchorPoint = Vector2.new(1, 0.5),
    Position = UDim2.new(1, -10, 0.5, 0),
    Size = UDim2.new(0, 0, 0, 28),
    AutomaticSize = Enum.AutomaticSize.X,
    Parent = header,
})
new("UIListLayout", {
    FillDirection = Enum.FillDirection.Horizontal,
    VerticalAlignment = Enum.VerticalAlignment.Center,
    Padding = UDim.new(0, 6),
    SortOrder = Enum.SortOrder.LayoutOrder,
    Parent = rightBar,
})

-- FPS monitor (top-right of the dashboard, FPS only)
local fpsLabel = new("TextLabel", {
    LayoutOrder = 1,
    Size = UDim2.fromOffset(68, 26),
    Text = "-- FPS",
    Font = Enum.Font.GothamBold,
    TextSize = 12,
    Parent = rightBar,
})
bind(fpsLabel, "BackgroundColor3", "card")
bind(fpsLabel, "TextColor3", "accent")
corner(fpsLabel, 8)

local function headerButton(text, order)
    local b = new("TextButton", {
        LayoutOrder = order,
        Size = UDim2.fromOffset(26, 26),
        AutoButtonColor = false,
        Text = text,
        Font = Enum.Font.GothamBold,
        TextSize = 16,
        Parent = rightBar,
    })
    bind(b, "BackgroundColor3", "card")
    bind(b, "TextColor3", "sub")
    corner(b, 8)
    return b
end
local MIN_TEXT = utf8.char(8211)
local minBtn = headerButton(MIN_TEXT, 2)
local closeBtn = headerButton(utf8.char(215), 3)

-- Body (sidebar + content) --------------------------------------------
local body = new("Frame", {
    Name = "Body",
    BackgroundTransparency = 1,
    Position = UDim2.fromOffset(0, HEADER_H),
    Size = UDim2.new(1, 0, 1, -HEADER_H),
    ClipsDescendants = true,
    Parent = dash,
})

local sidebar = new("Frame", {
    Name = "Sidebar",
    Size = UDim2.new(0, SIDEBAR_W, 1, 0),
    BorderSizePixel = 0,
    Parent = body,
})
bind(sidebar, "BackgroundColor3", "panel")

local navList = new("Frame", {
    BackgroundTransparency = 1,
    Position = UDim2.fromOffset(8, 10),
    Size = UDim2.new(1, -16, 0, 162),
    Parent = sidebar,
})
new("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder, Parent = navList })

local restoreBtn = new("TextButton", {
    AnchorPoint = Vector2.new(0, 1),
    Position = UDim2.new(0, 8, 1, -10),
    Size = UDim2.new(1, -16, 0, 34),
    AutoButtonColor = false,
    Text = "RESTORE ALL",
    Font = Enum.Font.GothamBold,
    TextSize = 11,
    Parent = sidebar,
})
bind(restoreBtn, "BackgroundColor3", "card")
bind(restoreBtn, "TextColor3", "accent")
corner(restoreBtn, 8)
stroke(restoreBtn, "accent", 1, 0.5)

local content = new("Frame", {
    Name = "Content",
    BackgroundTransparency = 1,
    Position = UDim2.fromOffset(SIDEBAR_W, 0),
    Size = UDim2.new(1, -SIDEBAR_W, 1, 0),
    Parent = body,
})

-- Toast (messages / errors shown inside the dashboard) ------------------
local toastFrame = new("Frame", {
    AnchorPoint = Vector2.new(0.5, 1),
    Position = UDim2.new(0.5, SIDEBAR_W / 2, 1, -10),
    Size = UDim2.new(1, -SIDEBAR_W - 20, 0, 0),
    AutomaticSize = Enum.AutomaticSize.Y,
    BorderSizePixel = 0,
    Visible = false,
    ZIndex = 20,
    Parent = body,
})
bind(toastFrame, "BackgroundColor3", "panel")
corner(toastFrame, 10)
local toastStroke = new("UIStroke", {
    Thickness = 1,
    ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    Color = Theme.accent,
    Parent = toastFrame,
})
padding(toastFrame, 8, 10, 8, 10)
local toastLabel = new("TextLabel", {
    BackgroundTransparency = 1,
    Size = UDim2.new(1, 0, 0, 0),
    AutomaticSize = Enum.AutomaticSize.Y,
    TextWrapped = true,
    TextXAlignment = Enum.TextXAlignment.Left,
    Font = Enum.Font.GothamMedium,
    TextSize = 11,
    Text = "",
    TextColor3 = Theme.text,
    ZIndex = 21,
    Parent = toastFrame,
})

local toastToken = 0
toast = function(text, isError)
    toastToken = toastToken + 1
    local my = toastToken
    toastLabel.Text = text
    toastLabel.TextColor3 = isError and ERR_COLOR or Theme.text
    toastStroke.Color = isError and ERR_COLOR or Theme.accent
    toastFrame.Visible = true
    task.delay(isError and 7 or 3.5, function()
        if toastToken == my and toastFrame.Parent then
            toastFrame.Visible = false
        end
    end)
end

------------------------------------------------------------------------
-- UI: PAGE BUILDING BLOCKS
------------------------------------------------------------------------
local function newPage(name)
    local sf = new("ScrollingFrame", {
        Name = name,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Size = UDim2.fromScale(1, 1),
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ScrollBarThickness = 3,
        ScrollingDirection = Enum.ScrollingDirection.Y,
        Visible = false,
        Parent = content,
    })
    bind(sf, "ScrollBarImageColor3", "accent")
    padding(sf, 10, 12, 10, 10)
    new("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder, Parent = sf })
    pages[name] = sf
    return sf
end

local function newCard(parent, order)
    local c = new("Frame", {
        BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        LayoutOrder = order,
        Parent = parent,
    })
    bind(c, "BackgroundColor3", "card")
    corner(c, 10)
    local s = stroke(c, "accent", 1, 0.75)
    padding(c, 10, 12, 10, 12)
    new("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder, Parent = c })
    return c, s
end

local function newLabel(parent, text, size, font, colorKey, order)
    local l = new("TextLabel", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        Text = text,
        Font = font,
        TextSize = size,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Left,
        LayoutOrder = order,
        Parent = parent,
    })
    bind(l, "TextColor3", colorKey)
    return l
end

-- Stacked "KEY / value" row. Returns the value label.
local function newRow(parent, key, order, bindValue)
    local row = new("Frame", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 36),
        LayoutOrder = order,
        Parent = parent,
    })
    local k = new("TextLabel", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 14),
        Text = key,
        Font = Enum.Font.GothamMedium,
        TextSize = 10,
        TextXAlignment = Enum.TextXAlignment.Left,
        Parent = row,
    })
    bind(k, "TextColor3", "sub")
    local v = new("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(0, 15),
        Size = UDim2.new(1, 0, 0, 18),
        Text = "-",
        Font = Enum.Font.GothamBold,
        TextSize = 13,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Parent = row,
    })
    if bindValue == false then
        v.TextColor3 = Theme.text
    else
        bind(v, "TextColor3", "text")
    end
    return v
end

-- Red banner used for the File API error (one copy per page that needs it)
local banners = {}
local function newBanner(parent, order)
    local f = new("Frame", {
        BackgroundColor3 = Color3.fromRGB(52, 16, 22),
        BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        LayoutOrder = order,
        Visible = false,
        Parent = parent,
    })
    corner(f, 10)
    new("UIStroke", {
        Color = ERR_COLOR, Thickness = 1, Transparency = 0.3,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = f,
    })
    padding(f, 8, 10, 8, 10)
    local l = new("TextLabel", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        Text = "",
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Left,
        Font = Enum.Font.GothamMedium,
        TextSize = 11,
        TextColor3 = Color3.fromRGB(255, 170, 170),
        Parent = f,
    })
    banners[#banners + 1] = { frame = f, label = l }
end

local function setBanner(msg)
    for _, b in ipairs(banners) do
        b.label.Text = msg or ""
        b.frame.Visible = msg ~= nil
    end
end

local function makeLogo(parent, size, textSize, x, y)
    local box = new("Frame", {
        BackgroundColor3 = Color3.new(1, 1, 1),
        BorderSizePixel = 0,
        Size = UDim2.fromOffset(size, size),
        Position = UDim2.fromOffset(x, y),
        Parent = parent,
    })
    corner(box, 12)
    addGradient(box, 45)
    new("TextLabel", {
        BackgroundTransparency = 1,
        Size = UDim2.fromScale(1, 1),
        Text = "P",
        Font = Enum.Font.GothamBlack,
        TextSize = textSize,
        TextColor3 = Color3.new(1, 1, 1),
        Parent = box,
    })
    return box
end

------------------------------------------------------------------------
-- PAGE: HOME
------------------------------------------------------------------------
local homePage = newPage("HOME")
do
    local card = newCard(homePage, 1)
    local hero = new("Frame", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 48),
        LayoutOrder = 1,
        Parent = card,
    })
    makeLogo(hero, 44, 26, 0, 2)
    local t = new("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(54, 3),
        Size = UDim2.new(1, -54, 0, 22),
        Text = PROJECT_NAME,
        Font = Enum.Font.GothamBlack,
        TextSize = 16,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Parent = hero,
    })
    bind(t, "TextColor3", "text")
    local s = new("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(54, 26),
        Size = UDim2.new(1, -54, 0, 16),
        Text = "FPS optimizer for Blox Fruits",
        Font = Enum.Font.Gotham,
        TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Parent = hero,
    })
    bind(s, "TextColor3", "sub")
end
newBanner(homePage, 2)
do
    local card = newCard(homePage, 3)
    homeRows = {
        mode = newRow(card, "CURRENT PERFORMANCE MODE", 1),
        theme = newRow(card, "CURRENT THEME", 2),
        opt = newRow(card, "OPTIMIZATION STATUS", 3),
        sys = newRow(card, "SYSTEM STATUS", 4, false),
        fps = newRow(card, "FPS MONITOR", 5),
    }
    homeRows.fps.Text = "Live (top-right)"
end

------------------------------------------------------------------------
-- PAGE: PERFORMANCE
------------------------------------------------------------------------
local perfPage = newPage("PERFORMANCE")
newBanner(perfPage, 1)

local onModeClick -- defined after save helpers below

for i, m in ipairs(MODES) do
    local card, cardStroke = newCard(perfPage, i + 1)

    local name = new("TextLabel", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        Text = m.title,
        Font = Enum.Font.GothamBlack,
        TextSize = 14,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Left,
        LayoutOrder = 1,
        Parent = card,
    })
    bind(name, "TextColor3", "text")

    local pillRow = new("Frame", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 18),
        LayoutOrder = 2,
        Parent = card,
    })
    local pill = new("TextLabel", {
        Size = UDim2.fromOffset(74, 18),
        Text = "INACTIVE",
        Font = Enum.Font.GothamBold,
        TextSize = 9,
        BorderSizePixel = 0,
        Parent = pillRow,
    })
    corner(pill, 9)

    newLabel(card, m.desc, 11, Enum.Font.Gotham, "sub", 3)

    local btn = new("TextButton", {
        Size = UDim2.new(1, 0, 0, 32),
        AutoButtonColor = false,
        Text = "ACTIVATE",
        Font = Enum.Font.GothamBold,
        TextSize = 12,
        BorderSizePixel = 0,
        LayoutOrder = 4,
        Parent = card,
    })
    corner(btn, 8)
    local btnStroke = new("UIStroke", {
        Thickness = 1,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
        Enabled = false,
        Parent = btn,
    })
    bind(btnStroke, "Color", "accent")
    btn.Activated:Connect(function()
        onModeClick(m)
    end)

    modeUI[m.id] = { pill = pill, stroke = cardStroke, button = btn, btnStroke = btnStroke }
end

------------------------------------------------------------------------
-- PAGE: SETTINGS
------------------------------------------------------------------------
local settingsPage = newPage("SETTINGS")
local onThemeClick -- defined below
local configStatusValue
do
    local card = newCard(settingsPage, 1)
    newLabel(card, "GUI THEME", 10, Enum.Font.GothamMedium, "sub", 1)
    for i, name in ipairs(THEME_ORDER) do
        local btn = new("TextButton", {
            Size = UDim2.new(1, 0, 0, 40),
            AutoButtonColor = false,
            Text = "",
            BorderSizePixel = 0,
            LayoutOrder = i + 1,
            Parent = card,
        })
        bind(btn, "BackgroundColor3", "panel")
        corner(btn, 8)
        local btnStroke = new("UIStroke", {
            Thickness = 1,
            ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
            Enabled = false,
            Parent = btn,
        })
        bind(btnStroke, "Color", "accent")
        local sw = new("Frame", {
            BackgroundColor3 = THEMES[name].accent,
            BorderSizePixel = 0,
            Size = UDim2.fromOffset(18, 18),
            Position = UDim2.new(0, 10, 0.5, -9),
            Parent = btn,
        })
        corner(sw, 9)
        local lbl = new("TextLabel", {
            BackgroundTransparency = 1,
            Position = UDim2.fromOffset(36, 0),
            Size = UDim2.new(1, -60, 1, 0),
            Text = name,
            Font = Enum.Font.GothamMedium,
            TextSize = 12,
            TextXAlignment = Enum.TextXAlignment.Left,
            Parent = btn,
        })
        bind(lbl, "TextColor3", "text")
        local dot = new("Frame", {
            AnchorPoint = Vector2.new(1, 0.5),
            Position = UDim2.new(1, -12, 0.5, 0),
            Size = UDim2.fromOffset(8, 8),
            BorderSizePixel = 0,
            Visible = false,
            Parent = btn,
        })
        corner(dot, 4)
        bind(dot, "BackgroundColor3", "accent")
        btn.Activated:Connect(function()
            onThemeClick(name)
        end)
        themeUI[name] = { stroke = btnStroke, dot = dot }
    end
end
do
    local card = newCard(settingsPage, 2)
    newLabel(card, "SAVED SETTINGS", 10, Enum.Font.GothamMedium, "sub", 1)
    local pathValue = newRow(card, "CONFIG FILE", 2)
    pathValue.TextSize = 11
    pathValue.Text = CONFIG_PATH
    configStatusValue = newRow(card, "SAVE STATUS", 3, false)
    newLabel(card, "Saves the last performance mode and theme, and loads them next time you join.", 11, Enum.Font.Gotham, "sub", 4)
end

------------------------------------------------------------------------
-- PAGE: ABOUT
------------------------------------------------------------------------
local aboutPage = newPage("ABOUT")
do
    local card, cardStroke = newCard(aboutPage, 1)
    cardStroke.Thickness = 1.5
    cardStroke.Transparency = 0.2

    local hero = new("Frame", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 56),
        LayoutOrder = 1,
        Parent = card,
    })
    makeLogo(hero, 52, 30, 0, 2)
    local t = new("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(62, 6),
        Size = UDim2.new(1, -62, 0, 24),
        Text = PROJECT_NAME,
        Font = Enum.Font.GothamBlack,
        TextSize = 17,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
        Parent = hero,
    })
    bind(t, "TextColor3", "text")
    local v = new("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.fromOffset(62, 32),
        Size = UDim2.new(1, -62, 0, 16),
        Text = "Version " .. VERSION,
        Font = Enum.Font.GothamBold,
        TextSize = 12,
        TextXAlignment = Enum.TextXAlignment.Left,
        Parent = hero,
    })
    bind(v, "TextColor3", "accent")

    local dev = newRow(card, "DEVELOPER", 2)
    dev.Text = DEV_NAME
    newLabel(card, "PROJECT DESCRIPTION", 10, Enum.Font.GothamMedium, "sub", 3)
    newLabel(card,
        "A lightweight FPS optimizer for Blox Fruits. Five performance modes, three themes, saved settings and a one-tap Restore All. It only changes visuals on your own screen.",
        11, Enum.Font.Gotham, "text", 4)
    newLabel(card, "CREDITS", 10, Enum.Font.GothamMedium, "sub", 5)
    newLabel(card,
        "Design and development: " .. DEV_NAME .. "\nEngine: Roblox Luau\nExecutor: Delta (file API for saving)\nNo gameplay changes, no RemoteEvents, no automation.",
        11, Enum.Font.Gotham, "text", 6)
end

------------------------------------------------------------------------
-- NAVIGATION
------------------------------------------------------------------------
local NAV = { "HOME", "PERFORMANCE", "SETTINGS", "ABOUT" }
local currentPage = "HOME"

for i, name in ipairs(NAV) do
    local b = new("TextButton", {
        Name = name,
        Size = UDim2.new(1, 0, 0, 36),
        BackgroundColor3 = Theme.accent,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        AutoButtonColor = false,
        Text = name,
        Font = Enum.Font.GothamBold,
        TextSize = 12,
        TextColor3 = Theme.sub,
        LayoutOrder = i,
        Parent = navList,
    })
    corner(b, 8)
    navButtons[name] = b
    b.Activated:Connect(function()
        currentPage = name
        for n, p in pairs(pages) do
            p.Visible = (n == name)
        end
        refreshNav()
    end)
end

refreshNav = function()
    for name, b in pairs(navButtons) do
        local active = (name == currentPage)
        b.BackgroundColor3 = Theme.accent
        tween(b, TI_FAST, {
            BackgroundTransparency = active and 0.82 or 1,
            TextColor3 = active and Theme.accent or Theme.sub,
        })
    end
end

------------------------------------------------------------------------
-- REFRESH FUNCTIONS (dynamic colors / texts)
------------------------------------------------------------------------
refreshModes = function()
    for _, m in ipairs(MODES) do
        local ui = modeUI[m.id]
        local active = (State.mode == m.id)
        ui.pill.Text = active and "ACTIVE" or "INACTIVE"
        ui.pill.TextColor3 = active and Theme.accent or Theme.sub
        ui.pill.BackgroundColor3 = active and Theme.accent or Theme.panel
        ui.pill.BackgroundTransparency = active and 0.8 or 0
        ui.stroke.Transparency = active and 0.1 or 0.75
        ui.button.Text = active and "DEACTIVATE" or "ACTIVATE"
        ui.button.BackgroundColor3 = active and Theme.panel or Theme.accent
        ui.button.TextColor3 = active and Theme.accent or Color3.new(1, 1, 1)
        ui.button.BackgroundTransparency = fileOk and 0 or 0.65
        ui.btnStroke.Enabled = active
    end
end

refreshThemes = function()
    for name, ui in pairs(themeUI) do
        local selected = (State.theme == name)
        ui.stroke.Enabled = selected
        ui.dot.Visible = selected
    end
end

refreshHome = function()
    if not homeRows then
        return
    end
    local m = MODE_BY_ID[State.mode]
    homeRows.mode.Text = m and m.title or "None (default graphics)"
    homeRows.theme.Text = State.theme
    homeRows.opt.Text = optStatusText

    local sysText, sysColor
    if not fileOk then
        sysText, sysColor = "ERROR: File API unavailable", ERR_COLOR
    elseif sysError then
        sysText, sysColor = "Save error (see message)", ERR_COLOR
    else
        sysText, sysColor = "Ready", Theme.text
    end
    homeRows.sys.Text = sysText
    homeRows.sys.TextColor3 = sysColor

    if configStatusValue then
        configStatusValue.Text = fileOk and (sysError and "Last save failed" or "Ready") or "Unavailable"
        configStatusValue.TextColor3 = (fileOk and not sysError) and Theme.text or ERR_COLOR
    end
end

refreshAll = function()
    refreshNav()
    refreshModes()
    refreshThemes()
    refreshHome()
end

setOptStatus = function(text)
    optStatusText = text
    refreshHome()
end
Optimizer.onStatus = setOptStatus

applyTheme = function(name, animate)
    local t = THEMES[name]
    if not t then
        return
    end
    Theme = t
    State.theme = name
    for _, b in ipairs(themed) do
        if animate then
            tween(b.inst, TI_FAST, { [b.prop] = t[b.key] })
        else
            b.inst[b.prop] = t[b.key]
        end
    end
    for _, g in ipairs(gradients) do
        g.Color = ColorSequence.new(t.accent, t.accentDark)
    end
    refreshAll()
end

------------------------------------------------------------------------
-- ACTIONS: MODES / THEMES / RESTORE ALL
------------------------------------------------------------------------
onModeClick = function(m)
    if not fileOk then
        toast("Optimization is disabled: " .. tostring(fileErr or "File API unavailable."), true)
        return
    end

    if State.mode == m.id then
        -- deactivate: save first, only then change anything
        local ok, err = saveConfig("NONE", State.theme)
        if not ok then
            sysError = tostring(err)
            refreshHome()
            toast("Could not save, mode left unchanged: " .. sysError, true)
            return
        end
        sysError = nil
        Optimizer.revert(false)
        State.mode = "NONE"
        setOptStatus(Optimizer.isRestoring() and "Restoring original graphics..." or "Idle")
        refreshAll()
        toast(m.title .. " deactivated. Original graphics restored.")
        return
    end

    local ok, err = saveConfig(m.id, State.theme)
    if not ok then
        sysError = tostring(err)
        refreshHome()
        toast("Could not save, mode not applied: " .. sysError, true)
        return
    end
    sysError = nil
    State.mode = m.id
    Optimizer.apply(m)
    refreshAll()
    toast(m.title .. " activated. Optimizing in the background.")
end

onThemeClick = function(name)
    if State.theme == name then
        return
    end
    applyTheme(name, true)
    if not fileOk then
        toast("Theme applied for this session only. File API unavailable.", true)
        return
    end
    local ok, err = saveConfig(State.mode, name)
    if ok then
        sysError = nil
        refreshHome()
        toast("Theme saved: " .. name)
    else
        sysError = tostring(err)
        refreshHome()
        toast("Theme applied but NOT saved: " .. sysError, true)
    end
end

local restoreArmed, restoreToken = false, 0

local function doRestoreAll()
    Optimizer.revert(false)
    State.mode = "NONE"
    local ok, err = clearConfig()
    applyTheme(DEFAULT_THEME, true)
    sysError = (not ok and fileOk) and tostring(err) or nil
    setOptStatus(Optimizer.isRestoring() and "Restoring original graphics..." or "Idle")
    refreshAll()
    if ok then
        toast("Restore complete. Pick a mode when you want to optimize again.")
    else
        toast("Graphics restored, but the saved settings could not be cleared: " .. tostring(err), true)
    end
end

restoreBtn.Activated:Connect(function()
    if not restoreArmed then
        restoreArmed = true
        restoreToken = restoreToken + 1
        local my = restoreToken
        restoreBtn.Text = "TAP AGAIN"
        task.delay(3, function()
            if restoreToken == my and restoreArmed and restoreBtn.Parent then
                restoreArmed = false
                restoreBtn.Text = "RESTORE ALL"
            end
        end)
        return
    end
    restoreArmed = false
    restoreToken = restoreToken + 1
    restoreBtn.Text = "RESTORE ALL"
    doRestoreAll()
end)

------------------------------------------------------------------------
-- LAYOUT / RESPONSIVE / DRAGGING
------------------------------------------------------------------------
local dashW, dashH = 650, 420
local minimized = false

local function computeSize()
    local vp = getViewport()
    local w, h = 650, 420
    if IS_MOBILE then
        if vp.X > vp.Y then
            w = math.min(650, vp.X - 40) -- landscape: auto resize
        else
            w = 340                      -- portrait
        end
    end
    w = math.max(280, math.min(w, vp.X - 16))
    h = math.max(280, math.min(h, vp.Y - 16))
    return w, h
end

local function clampPos(frame, x, y)
    local vp = getViewport()
    local sw, sh = frame.Size.X.Offset, frame.Size.Y.Offset
    x = math.clamp(x, sw / 2, math.max(sw / 2, vp.X - sw / 2))
    y = math.clamp(y, sh / 2, math.max(sh / 2, vp.Y - sh / 2))
    return x, y
end

-- Floating "P" button -------------------------------------------------
local fab = new("TextButton", {
    Name = "FloatingP",
    AnchorPoint = Vector2.new(0.5, 0.5),
    Size = UDim2.fromOffset(52, 52),
    Position = UDim2.fromOffset(44, 200),
    BackgroundTransparency = 1,
    AutoButtonColor = false,
    Text = "",
    ZIndex = 50,
    Parent = gui,
})
do
    local disc = new("Frame", {
        BackgroundColor3 = Color3.new(1, 1, 1),
        BorderSizePixel = 0,
        Size = UDim2.fromScale(1, 1),
        ZIndex = 50,
        Parent = fab,
    })
    corner(disc, 26)
    addGradient(disc, 45)
    stroke(disc, "accent", 2, 0.2)
    new("TextLabel", {
        BackgroundTransparency = 1,
        Size = UDim2.fromScale(1, 1),
        Text = "P",
        Font = Enum.Font.GothamBlack,
        TextSize = 24,
        TextColor3 = Color3.new(1, 1, 1),
        ZIndex = 51,
        Parent = fab,
    })
end

local function layoutDash()
    local w, h = computeSize()
    dashW, dashH = w, h
    dash.Size = UDim2.fromOffset(w, minimized and HEADER_H or h)
    local x, y = clampPos(dash, dash.Position.X.Offset, dash.Position.Y.Offset)
    dash.Position = UDim2.fromOffset(x, y)
    local fx, fy = clampPos(fab, fab.Position.X.Offset, fab.Position.Y.Offset)
    fab.Position = UDim2.fromOffset(fx, fy)
end

local camConn = nil
local function hookCamera()
    if camConn then
        camConn:Disconnect()
        camConn = nil
    end
    local cam = Workspace.CurrentCamera
    if cam then
        camConn = track(cam:GetPropertyChangedSignal("ViewportSize"):Connect(layoutDash))
    end
end
hookCamera()
track(Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
    hookCamera()
    layoutDash()
end))

-- Generic dragging (works with mouse and touch). A press that never moved
-- counts as a tap and calls onTap.
local function makeDraggable(handle, target, onTap)
    local dragging, moved = false, false
    local dragInput, startMouse, startX, startY

    handle.InputBegan:Connect(function(input)
        local t = input.UserInputType
        if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then
            dragging, moved = true, false
            dragInput = input
            startMouse = Vector2.new(input.Position.X, input.Position.Y)
            startX, startY = target.Position.X.Offset, target.Position.Y.Offset
            local c
            c = input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then
                    c:Disconnect()
                    if dragging and dragInput == input then
                        dragging = false
                        if not moved and onTap then
                            onTap()
                        end
                    end
                end
            end)
        end
    end)

    track(UserInputService.InputChanged:Connect(function(input)
        if not dragging then
            return
        end
        local t = input.UserInputType
        local isMove = (t == Enum.UserInputType.MouseMovement)
            or (t == Enum.UserInputType.Touch and input == dragInput)
        if not isMove then
            return
        end
        local delta = Vector2.new(input.Position.X, input.Position.Y) - startMouse
        if not moved and delta.Magnitude > 6 then
            moved = true
        end
        if moved then
            local x, y = clampPos(target, startX + delta.X, startY + delta.Y)
            target.Position = UDim2.fromOffset(x, y)
        end
    end))
end

------------------------------------------------------------------------
-- FPS MONITOR (only runs while the dashboard is visible)
------------------------------------------------------------------------
local fpsConn = nil
local function startFps()
    if fpsConn then
        return
    end
    local frames, acc = 0, 0
    fpsConn = RunService.Heartbeat:Connect(function(dt)
        frames = frames + 1
        acc = acc + dt
        if acc >= 0.1 then
            fpsLabel.Text = string.format("%d FPS", math.floor(frames / acc + 0.5))
            frames, acc = 0, 0
        end
    end)
end

local function stopFps()
    if fpsConn then
        fpsConn:Disconnect()
        fpsConn = nil
    end
end

------------------------------------------------------------------------
-- SHOW / HIDE / MINIMIZE
------------------------------------------------------------------------
local dashVisible = false

local function showDash()
    if dashVisible then
        return
    end
    dashVisible = true
    dash.Visible = true
    dashScale.Scale = 0.88
    tween(dashScale, TI_POP, { Scale = 1 })
    startFps()
end

local function hideDash()
    if not dashVisible then
        return
    end
    dashVisible = false
    stopFps()
    local t = tween(dashScale, TI_FAST, { Scale = 0.88 })
    t.Completed:Connect(function()
        if not dashVisible then
            dash.Visible = false
        end
    end)
end

local function setMinimized(state)
    minimized = state
    minBtn.Text = state and "+" or MIN_TEXT
    if state then
        local t = tween(dash, TI_FAST, { Size = UDim2.fromOffset(dashW, HEADER_H) })
        t.Completed:Connect(function()
            if minimized then
                body.Visible = false
            end
        end)
    else
        body.Visible = true
        tween(dash, TI_FAST, { Size = UDim2.fromOffset(dashW, dashH) })
    end
end

minBtn.Activated:Connect(function()
    setMinimized(not minimized)
end)
closeBtn.Activated:Connect(hideDash)

makeDraggable(header, dash, nil)
makeDraggable(fab, fab, function()
    if dashVisible then
        hideDash()
    else
        showDash()
    end
end)

------------------------------------------------------------------------
-- UNLOAD
------------------------------------------------------------------------
local destroyed = false
local function destroyAll()
    if destroyed then
        return
    end
    destroyed = true
    stopFps()
    Optimizer.revert(true) -- put everything back before the script goes away
    for _, c in ipairs(connections) do
        pcall(function()
            c:Disconnect()
        end)
    end
    table.clear(connections)
    pcall(function()
        gui:Destroy()
    end)
    if ENV.PotatoFPSPro and ENV.PotatoFPSPro.Destroy == destroyAll then
        ENV.PotatoFPSPro = nil
    end
end
ENV.PotatoFPSPro = { Destroy = destroyAll, Version = VERSION }

------------------------------------------------------------------------
-- STARTUP
------------------------------------------------------------------------
fileOk, fileErr = probeFileApi()

applyTheme(DEFAULT_THEME, false)
layoutDash()
do
    local vp = getViewport()
    dash.Position = UDim2.fromOffset(vp.X / 2, vp.Y / 2)
    fab.Position = UDim2.fromOffset(44, vp.Y * 0.3)
    layoutDash()
end

if fileOk then
    local cfg, cfgErr = loadConfig()
    if cfg then
        if type(cfg.theme) == "string" and THEMES[cfg.theme] then
            applyTheme(cfg.theme, false)
        end
        local m = (type(cfg.mode) == "string") and MODE_BY_ID[cfg.mode] or nil
        if m then
            State.mode = m.id
            Optimizer.apply(m) -- re-apply the last used performance mode
        end
        refreshAll()
        toast("Saved settings loaded.")
    elseif cfgErr then
        toast(cfgErr, true)
    end
else
    setBanner("File API error: " .. tostring(fileErr)
        .. "\nOptimization is disabled. Nothing was changed and nothing can be saved.")
    toast("File API unavailable. Optimization is disabled.", true)
end

refreshAll()
pages["HOME"].Visible = true
showDash()

print("[" .. PROJECT_NAME .. " " .. VERSION .. "] loaded - by " .. DEV_NAME)
