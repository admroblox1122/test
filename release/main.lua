-- Clean up previous session if it exists
if getgenv().SYNDX_Unload then
    local ok, err = pcall(getgenv().SYNDX_Unload)
    if not ok then
        warn("SYNDX: Error unloading previous session:", err)
    end
end
-- Track all event connections for this session
local Connections = {}
local Library, Toggles, Options
local function Connect(signal, callback)
    local conn = signal:Connect(callback)
    table.insert(Connections, conn)
    return conn
end

-- Configuration for GitHub fallback (for other players)
-- Replace this with your actual raw GitHub repository link (e.g., "https://raw.githubusercontent.com/yourusername/yourrepo/main")
local githubRepo = "https://raw.githubusercontent.com/username/reponame/main"

-- Safely check and download file from GitHub
local function safeDownload(localPath, githubUrl)
    if writefile and game.HttpGet then
        if makefolder then
            local folders = string.split(localPath, "/")
            local currentPath = ""
            for i = 1, #folders - 1 do
                currentPath = currentPath == "" and folders[i] or (currentPath .. "/" .. folders[i])
                if isfolder and not isfolder(currentPath) then
                    pcall(makefolder, currentPath)
                end
            end
        end
        local ok, content = pcall(function()
            return game:HttpGet(githubUrl)
        end)
        if ok and content and not content:find("404: Not Found") then
            local writeOk, err = pcall(writefile, localPath, content)
            return writeOk
        end
    end
    return false
end

-- Load AssetLoader module (download if missing)
local AssetLoader
if isfile and readfile then
    -- Check if local assetLoader.lua exists; if not, try to download it from GitHub
    local localLoaderPath = "release/assetLoader.lua"
    if not pcall(isfile, localLoaderPath) then
        safeDownload(localLoaderPath, githubRepo .. "/" .. localLoaderPath)
    end

    local ok, res = pcall(function()
        return loadstring(readfile(localLoaderPath))()
    end)
    if ok and res then
        AssetLoader = res
    end
end

if not AssetLoader then
    AssetLoader = {
        new = function()
            return {
                Load = function(_, name) return "rbxassetid://8434771239" end,
                LoadAsync = function(_, name, cb) if cb then cb("rbxassetid://8434771239") end end,
                ApplyTo = function(_, instance, name, prop)
                    prop = prop or "Image"
                    pcall(function() instance[prop] = "rbxassetid://8434771239" end)
                end
            }
        end
    }
end

local loader = AssetLoader.new({
    basePath = "release/image",
    githubPath = githubRepo,
    fallbackAssetId = "rbxassetid://8434771239"
})

-- Initialize persistent states globally
if not getgenv().SYNDX_PersistentBinds then
    getgenv().SYNDX_PersistentBinds = {
        Blink_Key = "F",
        MenuKeybind = "End",
        Noclip_Key = "X",
        SeeThrough_Key = "None"
    }
else
    if getgenv().SYNDX_PersistentBinds.SeeThrough_Key == nil or getgenv().SYNDX_PersistentBinds.SeeThrough_Key == "C" then
        getgenv().SYNDX_PersistentBinds.SeeThrough_Key = "None"
    end
end

if not getgenv().SYNDX_PersistentToggles then
    getgenv().SYNDX_PersistentToggles = {
        InfiniteStamina = false,
        Noclip = false,
        SpeedBoost = false,
        SeeThroughWall = false
    }
else
    if getgenv().SYNDX_PersistentToggles.SeeThroughWall == nil then
        getgenv().SYNDX_PersistentToggles.SeeThroughWall = false
    end
end

-- services
local Players           = game:GetService("Players")
local LocalPlayer       = Players.LocalPlayer
local UserInputService  = game:GetService("UserInputService")
local RunService        = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- config
local Config = {
    SilentAim = {
        Enabled    = true,
        WallBang   = true,
        HitChance  = 100,
        HitPart    = "Head",
        WallCheck  = false,
        Radius     = 200,
    },
    FOV = {
        Enabled  = true,
        UseFOV   = true,
        Dynamic  = false,
        Radius   = 100,
        Color    = Color3.fromRGB(255, 255, 255),
        Snapline = false,
        Thickness = 2,
        Outline = true,
        OutlineThickness = 3,
        Filled = false,
        FilledTransparency = 0.9,
        SnaplineThickness = 1,
        SnaplineOutline = true,
        SnaplineOutlineThickness = 3,
        HighlightTarget = false,
        HighlightColor = Color3.fromRGB(255, 0, 0),
        HighlightTransparency = 0.6,
        SeeThroughWall = false,
    },
    ESP = {
        SnapColor = Color3.fromRGB(255, 255, 255),
    },
    Misc = {
        VehicleFly      = false,
        VehicleFlySpeed = 1,
        BlinkEnabled    = false,
        InstantInteract = false,
        InfiniteStamina = getgenv().SYNDX_PersistentToggles.InfiniteStamina or false,
        Noclip          = getgenv().SYNDX_PersistentToggles.Noclip or false,
        SpeedBoost      = getgenv().SYNDX_PersistentToggles.SpeedBoost or false,
        SpeedValue      = 0.5,
    },
    GunMod = {
        ForceAuto = false,
        NoJam = false,
        InstantBullet = false,
        InstantReload = false,
        InstantEquip = false,
        FireRate = { Enabled = false, Increase = 50 },
    },
    Whitelist = {},
}

-- helpers
local function GetCamera()
    return workspace.CurrentCamera
end

local function IsWhitelisted(player)
    if not player or not player.Name then return false end
    return table.find(Config.Whitelist, player.Name) ~= nil
end

local function GetFOVCenter()
    local Camera = GetCamera()
    if not Camera then return Vector2.new(0, 0) end
    local ok, res = pcall(function()
        if Config.FOV.Dynamic then
            return UserInputService:GetMouseLocation()
        else
            local vp = Camera.ViewportSize
            if vp and vp.X > 0 and vp.Y > 0 then
                return Vector2.new(vp.X / 2, vp.Y / 2)
            else
                return UserInputService:GetMouseLocation()
            end
        end
    end)
    return ok and res or Vector2.new(0, 0)
end

local Target = nil
local SA
local function GetClosestTarget()
    local Camera = GetCamera()
    if not Camera then return nil end
    local FOVCenter = GetFOVCenter()
    if not FOVCenter then return nil end
    local Radius = Config.FOV.UseFOV and Config.FOV.Radius or math.huge

    pcall(function()
        if Config.FOV.Dynamic then
            local vp  = Camera.ViewportSize
            if vp then
                local fov = math.tan(math.rad(Camera.FieldOfView / 2))
                Radius = (Config.FOV.Radius / fov) * (vp.Y / 1080)
            end
        end
    end)

    local ClosestPlayer   = nil
    local ClosestDistance = Radius

    for _, Player in ipairs(Players:GetPlayers()) do
        if Player == LocalPlayer or IsWhitelisted(Player) then continue end
        local char = Player.Character
        if not char then continue end
        local Humanoid = char:FindFirstChild("Humanoid")
        local Head     = char:FindFirstChild("Head")
        if not Humanoid or not Head or Humanoid.Health <= 0 then continue end

        local ScreenPos, OnScreen
        local ok = pcall(function()
            ScreenPos, OnScreen = Camera:WorldToViewportPoint(Head.Position)
        end)
        if not ok or not OnScreen then continue end

        -- Wall Check (Target Wallcheck: Skip locking if there is an obstacle in between)
        if Config.SilentAim.WallCheck and not Config.SilentAim.WallBang then
            local params = RaycastParams.new()
            params.FilterDescendantsInstances = {LocalPlayer.Character, char}
            params.FilterType = Enum.RaycastFilterType.Blacklist
            params.IgnoreWater = true
            
            local rayOrigin = Camera.CFrame.Position
            local rayDirection = Head.Position - rayOrigin
            local checkRay = workspace:Raycast(rayOrigin, rayDirection, params)
            if checkRay then
                continue
            end
        end

        local Dist = (Vector2.new(ScreenPos.X, ScreenPos.Y) - FOVCenter).Magnitude
        if Dist < ClosestDistance then
            ClosestDistance = Dist
            ClosestPlayer   = Player
        end
    end

    Target = ClosestPlayer
    return Target
end

local function DoBlink()
    if not LocalPlayer.Character then return end
    local HRP = LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
    if not HRP then return end
    local Camera = GetCamera()
    if not Camera then return end
    local look    = Camera.CFrame.LookVector
    local flatDir = Vector3.new(look.X, 0, look.Z).Unit
    HRP.CFrame    = HRP.CFrame + (flatDir * 5)
end

local VFly_Active = false
local VFly_BG, VFly_BV, VFly_Conn
local VFlyKeys = {W=false, A=false, S=false, D=false, Q=false, E=false}
local VFlyPad  = nil
local KeybindPad = nil

local function DestroyMobileKeybindsPad()
    if KeybindPad then KeybindPad:Destroy(); KeybindPad = nil end
end

local function CreateMobileKeybindsPad()
    DestroyMobileKeybindsPad()
    local sg = Instance.new("ScreenGui")
    sg.Name          = "MobileKeybindsPad"
    sg.IgnoreGuiInset = true
    sg.ResetOnSpawn  = false
    sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    sg.Parent        = (gethui and gethui()) or LocalPlayer.PlayerGui
    KeybindPad = sg

    local container = Instance.new("Frame")
    container.Name                = "KeybindContainer"
    container.Size                = UDim2.new(0, 150, 0, 150)
    container.Position            = UDim2.new(1, -170, 1, -230)
    container.BackgroundColor3    = Color3.fromRGB(10, 10, 10)
    container.BackgroundTransparency = 0.35
    container.BorderSizePixel     = 0
    container.ZIndex              = 100
    container.Parent              = sg
    Instance.new("UICorner", container).CornerRadius = UDim.new(0, 14)
    local cs = Instance.new("UIStroke", container)
    cs.Color = Color3.fromRGB(140, 82, 255); cs.Thickness = 1.5

    local title = Instance.new("TextLabel")
    title.Size                = UDim2.new(1, 0, 0, 24)
    title.BackgroundColor3    = Color3.fromRGB(20, 10, 35)
    title.BackgroundTransparency = 0
    title.BorderSizePixel     = 0
    title.Text                = "⌨️ Keybinds"
    title.TextColor3          = Color3.fromRGB(200, 160, 255)
    title.TextSize            = 12
    title.Font                = Enum.Font.GothamBold
    title.ZIndex              = 101
    title.Parent              = container
    Instance.new("UICorner", title).CornerRadius = UDim.new(0, 14)

    local closeBtn = Instance.new("TextButton")
    closeBtn.Name = "CloseBtn"
    closeBtn.Size = UDim2.new(0, 20, 0, 20)
    closeBtn.Position = UDim2.new(1, -24, 0, 2)
    closeBtn.BackgroundTransparency = 1
    closeBtn.Text = "✕"
    closeBtn.TextColor3 = Color3.fromRGB(255, 100, 100)
    closeBtn.TextSize = 14
    closeBtn.Font = Enum.Font.GothamBold
    closeBtn.ZIndex = 105
    closeBtn.Parent = container

    closeBtn.MouseButton1Click:Connect(function()
        if Toggles.ShowMobileKeybinds then
            Toggles.ShowMobileKeybinds:SetValue(false)
        else
            DestroyMobileKeybindsPad()
        end
    end)

    local dragDragging, dragStart, dragStartPos
    title.InputBegan:Connect(function(inp)
        if inp.UserInputType == Enum.UserInputType.MouseButton1
        or inp.UserInputType == Enum.UserInputType.Touch then
            dragDragging = true; dragStart = inp.Position; dragStartPos = container.Position
            inp.Changed:Connect(function()
                if inp.UserInputState == Enum.UserInputState.End then dragDragging = false end
            end)
        end
    end)
    UserInputService.InputChanged:Connect(function(inp)
        if dragDragging and (inp.UserInputType == Enum.UserInputType.MouseMovement
        or inp.UserInputType == Enum.UserInputType.Touch) then
            local d = inp.Position - dragStart
            container.Position = UDim2.new(
                dragStartPos.X.Scale, dragStartPos.X.Offset + d.X,
                dragStartPos.Y.Scale, dragStartPos.Y.Offset + d.Y
            )
        end
    end)

    local accent   = Color3.fromRGB(140, 82, 255)
    local dimBg    = Color3.fromRGB(25, 15, 45)
    local activeBg = Color3.fromRGB(110, 55, 220)

    local blinkBtn = Instance.new("TextButton")
    blinkBtn.Size = UDim2.new(0, 120, 0, 40)
    blinkBtn.Position = UDim2.new(0, 15, 0, 42)
    blinkBtn.Text = "Blink"
    blinkBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
    blinkBtn.TextSize = 15
    blinkBtn.Font = Enum.Font.GothamBold
    blinkBtn.BackgroundColor3 = dimBg
    blinkBtn.BackgroundTransparency = 0.1
    blinkBtn.BorderSizePixel = 0
    blinkBtn.ZIndex = 102
    blinkBtn.Parent = container
    Instance.new("UICorner", blinkBtn).CornerRadius = UDim.new(0, 10)
    local st1 = Instance.new("UIStroke", blinkBtn); st1.Color = accent; st1.Thickness = 1

    blinkBtn.MouseButton1Click:Connect(function()
        DoBlink()
    end)

    local noclipBtn = Instance.new("TextButton")
    noclipBtn.Size = UDim2.new(0, 120, 0, 40)
    noclipBtn.Position = UDim2.new(0, 15, 0, 94)
    noclipBtn.Text = "Noclip"
    noclipBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
    noclipBtn.TextSize = 15
    noclipBtn.Font = Enum.Font.GothamBold
    noclipBtn.BackgroundColor3 = dimBg
    noclipBtn.BackgroundTransparency = 0.1
    noclipBtn.BorderSizePixel = 0
    noclipBtn.ZIndex = 102
    noclipBtn.Parent = container
    Instance.new("UICorner", noclipBtn).CornerRadius = UDim.new(0, 10)
    local st2 = Instance.new("UIStroke", noclipBtn); st2.Color = accent; st2.Thickness = 1

    noclipBtn.MouseButton1Click:Connect(function()
        if Toggles and Toggles.Noclip_On then
            Toggles.Noclip_On:SetValue(not Toggles.Noclip_On.Value)
        else
            Config.Misc.Noclip = not Config.Misc.Noclip
            SetNoclip(Config.Misc.Noclip)
        end
    end)

    task.spawn(function()
        while task.wait(0.2) do
            if not KeybindPad then break end
            local blinkKey = Options and Options.Blink_Key and Options.Blink_Key.Value or "F"
            local noclipKey = Options and Options.Noclip_Key and Options.Noclip_Key.Value or "X"
            
            blinkBtn.Text = "Blink: [" .. tostring(blinkKey) .. "]"
            noclipBtn.Text = "Noclip: [" .. tostring(noclipKey) .. "]"
            
            local isNoclip = Toggles and Toggles.Noclip_On and Toggles.Noclip_On.Value or Config.Misc.Noclip
            noclipBtn.BackgroundColor3 = isNoclip and activeBg or dimBg
        end
    end)
end

local function DestroyVFlyMobilePad()
    if VFlyPad then VFlyPad:Destroy(); VFlyPad = nil end
    for k in pairs(VFlyKeys) do VFlyKeys[k] = false end
end

local function CreateVFlyMobilePad()
    DestroyVFlyMobilePad()
    local sg = Instance.new("ScreenGui")
    sg.Name          = "VFlyMobilePad"
    sg.IgnoreGuiInset = true
    sg.ResetOnSpawn  = false
    sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    sg.Parent        = (gethui and gethui()) or LocalPlayer.PlayerGui
    VFlyPad = sg

    local container = Instance.new("Frame")
    container.Name                = "VFlyContainer"
    container.Size                = UDim2.new(0, 210, 0, 210)
    container.Position            = UDim2.new(0, 20, 1, -230)
    container.BackgroundColor3    = Color3.fromRGB(10, 10, 10)
    container.BackgroundTransparency = 0.35
    container.BorderSizePixel     = 0
    container.ZIndex              = 100
    container.Parent              = sg
    Instance.new("UICorner", container).CornerRadius = UDim.new(0, 14)
    local cs = Instance.new("UIStroke", container)
    cs.Color = Color3.fromRGB(140, 82, 255); cs.Thickness = 1.5

    local title = Instance.new("TextLabel")
    title.Size                = UDim2.new(1, 0, 0, 24)
    title.BackgroundColor3    = Color3.fromRGB(20, 10, 35)
    title.BackgroundTransparency = 0
    title.BorderSizePixel     = 0
    title.Text                = "⚡ VehicleFly"
    title.TextColor3          = Color3.fromRGB(200, 160, 255)
    title.TextSize            = 12
    title.Font                = Enum.Font.GothamBold
    title.ZIndex              = 101
    title.Parent              = container
    Instance.new("UICorner", title).CornerRadius = UDim.new(0, 14)

    local closeBtn = Instance.new("TextButton")
    closeBtn.Name = "CloseBtn"
    closeBtn.Size = UDim2.new(0, 20, 0, 20)
    closeBtn.Position = UDim2.new(1, -24, 0, 2)
    closeBtn.BackgroundTransparency = 1
    closeBtn.Text = "✕"
    closeBtn.TextColor3 = Color3.fromRGB(255, 100, 100)
    closeBtn.TextSize = 14
    closeBtn.Font = Enum.Font.GothamBold
    closeBtn.ZIndex = 105
    closeBtn.Parent = container

    closeBtn.MouseButton1Click:Connect(function()
        if Toggles.VF_On then
            Toggles.VF_On:SetValue(false)
        else
            StopVehicleFly()
        end
    end)

    -- Drag
    local dragDragging, dragStart3, dragStartPos3
    title.InputBegan:Connect(function(inp)
        if inp.UserInputType == Enum.UserInputType.MouseButton1
        or inp.UserInputType == Enum.UserInputType.Touch then
            dragDragging = true; dragStart3 = inp.Position; dragStartPos3 = container.Position
            inp.Changed:Connect(function()
                if inp.UserInputState == Enum.UserInputState.End then dragDragging = false end
            end)
        end
    end)
    UserInputService.InputChanged:Connect(function(inp)
        if dragDragging and (inp.UserInputType == Enum.UserInputType.MouseMovement
        or inp.UserInputType == Enum.UserInputType.Touch) then
            local d = inp.Position - dragStart3
            container.Position = UDim2.new(
                dragStartPos3.X.Scale, dragStartPos3.X.Offset + d.X,
                dragStartPos3.Y.Scale, dragStartPos3.Y.Offset + d.Y
            )
        end
    end)

    local accent   = Color3.fromRGB(140, 82, 255)
    local dimBg    = Color3.fromRGB(25, 15, 45)
    local activeBg = Color3.fromRGB(110, 55, 220)

    local function MakeBtn(label, pos, size, keyName)
        local btn = Instance.new("TextButton")
        btn.Size                    = size or UDim2.new(0, 56, 0, 56)
        btn.Position                = pos
        btn.Text                    = label
        btn.TextColor3              = Color3.fromRGB(255, 255, 255)
        btn.TextSize                = 16
        btn.Font                    = Enum.Font.GothamBold
        btn.BackgroundColor3        = dimBg
        btn.BackgroundTransparency  = 0.1
        btn.BorderSizePixel         = 0
        btn.ZIndex                  = 102
        btn.AutoButtonColor         = false
        btn.Parent                  = container
        Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 10)
        local st = Instance.new("UIStroke", btn); st.Color = accent; st.Thickness = 1

        local function setActive(on)
            VFlyKeys[keyName]    = on
            btn.BackgroundColor3 = on and activeBg or dimBg
        end
        btn.InputBegan:Connect(function(inp)
            if inp.UserInputType == Enum.UserInputType.MouseButton1
            or inp.UserInputType == Enum.UserInputType.Touch then setActive(true) end
        end)
        btn.InputEnded:Connect(function(inp)
            if inp.UserInputType == Enum.UserInputType.MouseButton1
            or inp.UserInputType == Enum.UserInputType.Touch then setActive(false) end
        end)
        return btn
    end

    local btnSz = UDim2.new(0, 54, 0, 54)
    local padX, padY, step = 14, 34, 58
    MakeBtn("Q", UDim2.new(0, padX,          0, padY),        btnSz, "Q")
    MakeBtn("W", UDim2.new(0, padX + step,   0, padY),        btnSz, "W")
    MakeBtn("E", UDim2.new(0, padX + step*2, 0, padY),        btnSz, "E")
    MakeBtn("A", UDim2.new(0, padX,          0, padY + step), btnSz, "A")
    local ctr = Instance.new("Frame")
    ctr.Size                = UDim2.new(0, 54, 0, 54)
    ctr.Position            = UDim2.new(0, padX + step, 0, padY + step)
    ctr.BackgroundColor3    = Color3.fromRGB(30, 20, 50)
    ctr.BackgroundTransparency = 0.4
    ctr.BorderSizePixel     = 0
    ctr.ZIndex              = 102
    ctr.Parent              = container
    Instance.new("UICorner", ctr).CornerRadius = UDim.new(1, 0)
    local ctrLbl = Instance.new("TextLabel", ctr)
    ctrLbl.Size                = UDim2.new(1, 0, 1, 0)
    ctrLbl.BackgroundTransparency = 1
    ctrLbl.Text                = "✦"
    ctrLbl.TextColor3          = Color3.fromRGB(140, 82, 255)
    ctrLbl.TextSize            = 20
    ctrLbl.Font                = Enum.Font.GothamBold
    ctrLbl.ZIndex              = 103
    MakeBtn("D", UDim2.new(0, padX + step*2, 0, padY + step),  btnSz, "D")
    MakeBtn("S", UDim2.new(0, padX + step,   0, padY + step*2), btnSz, "S")
end

local function StopVehicleFly()
    VFly_Active = false
    if VFly_BG   then VFly_BG:Destroy();   VFly_BG   = nil end
    if VFly_BV   then VFly_BV:Destroy();   VFly_BV   = nil end
    if VFly_Conn then VFly_Conn:Disconnect(); VFly_Conn = nil end
    DestroyVFlyMobilePad()
end

local function StartVehicleFly()
    if VFly_Active then return end
    local char = LocalPlayer.Character
    local hum  = char and char:FindFirstChildOfClass("Humanoid")
    local seat = hum and hum.SeatPart
    if not seat then
        Library:Notify("Duduk di kendaraan dulu!", 3)
        return
    end

    VFly_Active = true
    local root  = (seat.Parent and seat.Parent:FindFirstChildOfClass("BasePart")) or seat

    VFly_BG = Instance.new("BodyGyro", root)
    VFly_BG.MaxTorque = Vector3.new(9e9, 9e9, 9e9)
    VFly_BG.P         = 9e4
    VFly_BG.CFrame    = GetCamera().CFrame

    VFly_BV = Instance.new("BodyVelocity", root)
    VFly_BV.MaxForce  = Vector3.new(9e9, 9e9, 9e9)
    VFly_BV.Velocity  = Vector3.zero

    CreateVFlyMobilePad()

    VFly_Conn = RunService.Heartbeat:Connect(function()
        if not VFly_Active then
            VFly_Conn:Disconnect()
            VFly_Conn = nil
            return
        end
        if not VFly_BV or not VFly_BG then return end

        local Camera = GetCamera()
        local spd    = Config.Misc.VehicleFlySpeed * 50
        local vel    = Vector3.zero
        local function k(kc) return UserInputService:IsKeyDown(kc) end

        if k(Enum.KeyCode.W) or VFlyKeys.W then vel = vel + Camera.CFrame.LookVector  * spd end
        if k(Enum.KeyCode.S) or VFlyKeys.S then vel = vel - Camera.CFrame.LookVector  * spd end
        if k(Enum.KeyCode.A) or VFlyKeys.A then vel = vel - Camera.CFrame.RightVector * spd end
        if k(Enum.KeyCode.D) or VFlyKeys.D then vel = vel + Camera.CFrame.RightVector * spd end
        if k(Enum.KeyCode.E) or VFlyKeys.E then vel = vel + Vector3.yAxis * spd end
        if k(Enum.KeyCode.Q) or VFlyKeys.Q then vel = vel - Vector3.yAxis * spd end

        VFly_BV.Velocity = vel
        VFly_BG.CFrame   = Camera.CFrame
    end)
end

-- modules
local SilentAim = {}
SilentAim.__index = SilentAim

local DEFAULT_SA_CONFIG = {
    Enabled       = false,
    WallBang      = true,
    HitChance     = 100,
    HitPart       = "Head",
    TraceFilter   = {
        "Move",
        "MouseHover",
        "isWallInFront",
        "UpdateCamera",
        "Pathfind",
    },
}

local RANDOM_SA_PARTS = {
    "Head", "HumanoidRootPart", "UpperTorso", "LowerTorso",
    "LeftUpperArm", "RightUpperArm", "LeftUpperLeg", "RightUpperLeg",
}

function SilentAim.new(config)
    local self = setmetatable({}, SilentAim)
    self.Config = {}
    for k, v in next, DEFAULT_SA_CONFIG do self.Config[k] = v end
    if config then
        for k, v in next, config do self.Config[k] = v end
    end
    self._target     = nil
    self._hook       = nil
    self._installed  = false
    return self
end

function SilentAim:SetTarget(player)
    self._target = player
end

function SilentAim:GetTarget()
    return self._target
end

local function resolveSAPart(hitPart)
    if hitPart == "Random" then
        return RANDOM_SA_PARTS[math.random(1, #RANDOM_SA_PARTS)]
    end
    return hitPart
end

local function shouldSkipSA(traceback, filter)
    for _, kw in ipairs(filter) do
        if traceback:find(kw, 1, true) then
            return true
        end
    end
    return false
end

local function makeFakeSAResult(part, origin)
    local dist = (part.Position - origin).Magnitude
    return {
        Instance = part,
        Position = part.Position,
        Distance = dist,
        Material = Enum.Material.SmoothPlastic,
        Normal   = Vector3.new(0, 1, 0),
    }
end

function SilentAim:Install()
    if self._installed then return end
    assert(getrawmetatable,   "[SilentAim] getrawmetatable tidak tersedia")
    assert(setreadonly,       "[SilentAim] setreadonly tidak tersedia")
    assert(newcclosure,       "[SilentAim] newcclosure tidak tersedia")
    assert(getnamecallmethod, "[SilentAim] getnamecallmethod tidak tersedia")
    assert(setnamecallmethod, "[SilentAim] setnamecallmethod tidak tersedia")

    local mt = getrawmetatable(game)
    setreadonly(mt, false)

    local original = mt.__namecall
    self._hook     = original

    local selfRef    = self
    local filterList = self.Config.TraceFilter

    mt.__namecall = newcclosure(function(instance, ...)
        local method = getnamecallmethod()
        local isRaycast = (
            method == "Raycast" or
            method == "FindPartOnRay" or
            method == "FindPartOnRayWithWhitelist" or
            method == "FindPartOnRayWithIgnoreList"
        )

        if isRaycast and selfRef.Config.Enabled then
            if checkcaller and checkcaller() then
                setnamecallmethod(method)
                return original(instance, ...)
            end

            local tb = debug.traceback("", 2)
            if shouldSkipSA(tb, filterList) then
                setnamecallmethod(method)
                return original(instance, ...)
            end

            if math.random(100) > selfRef.Config.HitChance then
                setnamecallmethod(method)
                return original(instance, ...)
            end

            local target = selfRef._target
            if not target or not target.Character then
                setnamecallmethod(method)
                return original(instance, ...)
            end

            local char = target.Character
            local hum  = char:FindFirstChildOfClass("Humanoid")
            if not hum or hum.Health <= 0 then
                setnamecallmethod(method)
                return original(instance, ...)
            end

            local partName   = resolveSAPart(selfRef.Config.HitPart)
            local targetPart = char:FindFirstChild(partName)
                           or char:FindFirstChild("HumanoidRootPart")
            if not targetPart then
                setnamecallmethod(method)
                return original(instance, ...)
            end

            local args = {...}
            local origin = Vector3.zero
            if method == "Raycast" then
                origin = (typeof(args[1]) == "Vector3") and args[1] or Vector3.zero
            else
                origin = (typeof(args[1]) == "Ray") and args[1].Origin or Vector3.zero
            end

            -- Radius check (max 2000)
            local maxRadius = math.clamp(tonumber(selfRef.Config.Radius) or 2000, 0, 2000)
            local distFromOrigin = (targetPart.Position - origin).Magnitude
            if distFromOrigin > maxRadius then
                setnamecallmethod(method)
                return original(instance, ...)
            end

            -- Wall Check (Target Wallcheck: Silent Aim on only when there is no obstacle in between)
            if selfRef.Config.WallCheck and not selfRef.Config.WallBang then
                local params = RaycastParams.new()
                params.FilterDescendantsInstances = {LocalPlayer.Character, char}
                params.FilterType = Enum.RaycastFilterType.Blacklist
                params.IgnoreWater = true
                local checkRay = workspace:Raycast(origin, targetPart.Position - origin, params)
                if checkRay then
                    -- Obstacle hit, skip silent aim
                    setnamecallmethod(method)
                    return original(instance, ...)
                end
            end

            if selfRef.Config.WallBang then
                if method == "Raycast" then
                    return makeFakeSAResult(targetPart, origin)
                else
                    return targetPart, targetPart.Position, Vector3.new(0, 1, 0), Enum.Material.SmoothPlastic
                end
            end

            local direction = (targetPart.Position - origin).Unit * 5000
            if method == "Raycast" then
                args[2] = direction
            else
                args[1] = Ray.new(origin, direction)
            end

            setnamecallmethod(method)
            return original(instance, table.unpack(args))
        end

        setnamecallmethod(method)
        return original(instance, ...)
    end)

    setreadonly(mt, true)
    self._installed = true
end

function SilentAim:Unload()
    if not self._installed then return end
    local mt = getrawmetatable(game)
    setreadonly(mt, false)
    mt.__namecall = self._hook
    setreadonly(mt, true)
    self._hook      = nil
    self._installed = false
    self._target    = nil
end

function SilentAim:SetEnabled(state)
    self.Config.Enabled = state == true
end

function SilentAim:IsEnabled()
    return self.Config.Enabled
end

function SilentAim:Set(key, value)
    if DEFAULT_SA_CONFIG[key] == nil then
        warn("[SilentAim] Config key tidak dikenal: " .. tostring(key))
        return
    end
    self.Config[key] = value
end

-- ==========================================
-- GUN MODIFICATIONS
-- ==========================================
local GunMod = {
    Old_States = {},
    Gun_Module = nil
}

local function GetGunModule()
    if not GunMod.Gun_Module then
        pcall(function()
            GunMod.Gun_Module = require(LocalPlayer.PlayerScripts["Client.Initializer"].Modules.Tools.GunScript_Local)
        end)
    end
    return GunMod.Gun_Module
end

function GunMod.Mod(Stat, Value)
    local module = GetGunModule()
    if not module or not module.Jammed then return end
    pcall(function()
        local Old_Thread = getthreadidentity()
        setthreadidentity(3)
        for _, Upvalue in pairs(debug.getupvalues(module.Jammed)) do
            if typeof(Upvalue) == "table" then
                for _, Mod in pairs(Upvalue) do
                    if typeof(Mod) == "table" and Mod.Module then
                        setreadonly(Mod.Module, false)
                        Mod.Module[Stat] = Value
                    end
                end
            end
        end
        setthreadidentity(Old_Thread)
    end)
end

function GunMod.Slide()
    local module = GetGunModule()
    if not module or not module.Jammed then return end
    pcall(function()
        local Old_Thread = getthreadidentity()
        setthreadidentity(3)
        for _, Upvalue in pairs(debug.getupvalues(module.Jammed)) do
            if typeof(Upvalue) == "table" then
                for _, Mod in pairs(Upvalue) do
                    if typeof(Mod) == "table" and Mod.Canshoot ~= nil then
                        Mod.Canshoot = true
                    end
                end
            end
        end
        setthreadidentity(Old_Thread)
    end)
end

function GunMod.Get(DefaultValue, NewValue)
    NewValue = tonumber(NewValue) or 0
    if NewValue ~= NewValue then NewValue = 0 end
    DefaultValue = tonumber(DefaultValue) or 0
    if DefaultValue ~= DefaultValue then DefaultValue = 0 end
    NewValue = math.clamp(NewValue, 0, 100)
    return DefaultValue * (NewValue / 100)
end

function GunMod.Modify(Child, delay)
    if not Child or not Child:IsA("Tool") or not Child:FindFirstChild("Setting") then return end
    local ok, hasAmmo = pcall(function() return require(Child.Setting).MaxAmmo end)
    if not ok or not hasAmmo then return end

    local Old_Module = GunMod.Old_States[tostring(Child)]
    if not Old_Module then
        pcall(function()
            GunMod.Old_States[tostring(Child)] = table.clone(require(Child.Setting))
            Old_Module = GunMod.Old_States[tostring(Child)]
        end)
    end
    if not Old_Module then return end

    -- Modify settings module directly
    local settingModule = require(Child.Setting)
    if settingModule then
        setreadonly(settingModule, false)
        settingModule.Auto = Config.GunMod.ForceAuto and true or Old_Module.Auto
        settingModule.JamChance = Config.GunMod.NoJam and 0 or Old_Module.JamChance
        settingModule.FireRate = Config.GunMod.FireRate.Enabled and GunMod.Get(Old_Module.FireRate, Config.GunMod.FireRate.Increase) or Old_Module.FireRate
        settingModule.BulletSpeed = Config.GunMod.InstantBullet and 9e9 or Old_Module.BulletSpeed
        settingModule.ReloadTime = Config.GunMod.InstantReload and 0 or Old_Module.ReloadTime
        settingModule.EquippingTime = Config.GunMod.InstantEquip and 0 or Old_Module.EquippingTime
    end

    -- Modify client handler cache via scanning upvalues (ONLY for equipped tools)
    local isEquipped = (Child.Parent == LocalPlayer.Character)
    if isEquipped then
        local function applyMod()
            GunMod.Mod("Auto", Config.GunMod.ForceAuto and true or Old_Module.Auto)
            GunMod.Mod("JamChance", Config.GunMod.NoJam and 0 or Old_Module.JamChance)
            GunMod.Mod("FireRate", Config.GunMod.FireRate.Enabled and GunMod.Get(Old_Module.FireRate, Config.GunMod.FireRate.Increase) or Old_Module.FireRate)
            GunMod.Mod("BulletSpeed", Config.GunMod.InstantBullet and 9e9 or Old_Module.BulletSpeed)
            GunMod.Mod("ReloadTime", Config.GunMod.InstantReload and 0 or Old_Module.ReloadTime)
            GunMod.Mod("EquippingTime", Config.GunMod.InstantEquip and 0 or Old_Module.EquippingTime)

            if Config.GunMod.InstantEquip then
                GunMod.Slide()
            end
        end

        if delay then
            task.spawn(function()
                task.wait(0.1)
                applyMod()
            end)
        else
            applyMod()
        end
    end
end

function GunMod.SetUp(Character)
    Character.ChildAdded:Connect(function(Child)
        GunMod.Modify(Child, true)
    end)
    Character.ChildRemoved:Connect(function(Child)
        -- No cleanup needed since variables reset on equip
    end)
    local current = Character:FindFirstChildOfClass("Tool")
    if current then
        task.spawn(function() GunMod.Modify(current, true) end)
    end
end

function GunMod.UpdateAll()
    local char = LocalPlayer.Character
    if char then
        for _, item in ipairs(char:GetChildren()) do
            if item:IsA("Tool") then
                GunMod.Modify(item, false)
            end
        end
    end
    for _, item in ipairs(LocalPlayer.Backpack:GetChildren()) do
        if item:IsA("Tool") then
            GunMod.Modify(item, false)
        end
    end
end

-- ==========================================
-- MOVEMENT UTILITIES (Noclip, Stamina, Speed)
-- ==========================================
local Movement_Controller = nil
pcall(function()
    Movement_Controller = require(LocalPlayer.PlayerScripts["Client.Initializer"].Modules.MovementController)
end)

local StaminaConnection = nil
local function SetInfiniteStamina(state)
    if state then
        if StaminaConnection then return end
        StaminaConnection = Connect(RunService.Heartbeat, function()
            if Movement_Controller then
                Movement_Controller.Stamina = 100
            end
        end)
    else
        if StaminaConnection then
            StaminaConnection:Disconnect()
            StaminaConnection = nil
        end
    end
end

local SpeedConnection = nil
local function SetSpeedBoost(state)
    if state then
        if SpeedConnection then return end
        SpeedConnection = Connect(RunService.Heartbeat, function(Delta)
            local char = LocalPlayer.Character
            if char then
                local hum = char:FindFirstChildOfClass("Humanoid")
                if hum and hum.MoveDirection.Magnitude > 0 then
                    local SpeedFactor = (hum.WalkSpeed >= 10) and 1 or 0.54
                    local speedValue = Config.Misc.SpeedValue or 0.5
                    char:TranslateBy(
                        hum.MoveDirection * speedValue
                        * Delta * 10 * SpeedFactor
                    )
                end
            end
        end)
    else
        if SpeedConnection then
            SpeedConnection:Disconnect()
            SpeedConnection = nil
        end
    end
end
local NoclipConnection = nil
local NoclipCachedParts = {}
local function SetNoclip(state)
    if state then
        if NoclipConnection then return end
        
        NoclipConnection = Connect(RunService.Stepped, function()
            local char = LocalPlayer.Character
            if not char then return end
            local hrp = char:FindFirstChild("HumanoidRootPart")
            local hum = char:FindFirstChildOfClass("Humanoid")
            if not hrp or not hum then return end
            
            -- Find all ground/floor parts dynamically by casting rays downward
            -- from the character's feet bounding box, to exclude them from collision clipping
            local groundParts = {}
            local params = RaycastParams.new()
            params.FilterDescendantsInstances = {char}
            params.FilterType = Enum.RaycastFilterType.Blacklist
            params.IgnoreWater = true
            
            local offsets = {
                Vector3.zero,
                Vector3.new(1.2, 0, 0),
                Vector3.new(-1.2, 0, 0),
                Vector3.new(0, 0, 1.2),
                Vector3.new(0, 0, -1.2)
            }
            for _, offset in ipairs(offsets) do
                local result = workspace:Raycast(hrp.Position + offset, Vector3.new(0, -4.5, 0), params)
                if result and result.Instance then
                    groundParts[result.Instance] = true
                end
            end
            local floorPart
            pcall(function()
                floorPart = hum.FloorPart
            end)
            if floorPart then
                groundParts[floorPart] = true
            end
            
            local overlapParams = OverlapParams.new()
            overlapParams.FilterType = Enum.RaycastFilterType.Blacklist
            overlapParams.FilterDescendantsInstances = {char}
            
            local parts = workspace:GetPartBoundsInBox(hrp.CFrame, Vector3.new(4.5, 6, 4.5), overlapParams)
            
            local currentPartsMap = {}
            for _, part in ipairs(parts) do
                if part:IsA("BasePart") and not groundParts[part] then
                    -- Only clip parts that touch the character's upper body (knees and up)
                    local partTopY = part.Position.Y + (part.Size.Y / 2)
                    local kneesY = hrp.Position.Y - 1.5
                    
                    if partTopY > kneesY then
                        currentPartsMap[part] = true
                        if NoclipCachedParts[part] == nil then
                            NoclipCachedParts[part] = part.CanCollide
                        end
                        part.CanCollide = false
                    end
                end
            end
            
            for part, originalCanCollide in pairs(NoclipCachedParts) do
                if not currentPartsMap[part] then
                    pcall(function()
                        part.CanCollide = originalCanCollide
                    end)
                    NoclipCachedParts[part] = nil
                end
            end
        end)
    else
        if NoclipConnection then
            NoclipConnection:Disconnect()
            NoclipConnection = nil
        end
        for part, originalCanCollide in pairs(NoclipCachedParts) do
            pcall(function()
                part.CanCollide = originalCanCollide
            end)
        end
        table.clear(NoclipCachedParts)
        local char = LocalPlayer.Character
        if char then
            local hum = char:FindFirstChildOfClass("Humanoid")
            if hum then
                hum:ChangeState(Enum.HumanoidStateType.GettingUp)
            end
        end
    end
end
SA = SilentAim.new({
    Enabled   = Config.SilentAim.Enabled,
    WallBang  = Config.SilentAim.WallBang,
    HitChance = Config.SilentAim.HitChance,
    HitPart   = Config.SilentAim.HitPart,
})

-- Safe Drawing creation helper
local function Draw(class, properties)
    local obj = Drawing.new(class)
    for k, v in pairs(properties) do
        pcall(function() obj[k] = v end)
    end
    return obj
end

-- fov + target (SYNDX FOV Drawings)
if getgenv().SYNDX_FOVCircleOutline then pcall(function() getgenv().SYNDX_FOVCircleOutline:Remove() end); getgenv().SYNDX_FOVCircleOutline = nil end
if getgenv().SYNDX_FOVCircle then pcall(function() getgenv().SYNDX_FOVCircle:Remove() end); getgenv().SYNDX_FOVCircle = nil end
if getgenv().SYNDX_FOVCircleFill then pcall(function() getgenv().SYNDX_FOVCircleFill:Remove() end); getgenv().SYNDX_FOVCircleFill = nil end
if getgenv().SYNDX_FOVSnaplineOutline then pcall(function() getgenv().SYNDX_FOVSnaplineOutline:Remove() end); getgenv().SYNDX_FOVSnaplineOutline = nil end
if getgenv().SYNDX_FOVSnapline then pcall(function() getgenv().SYNDX_FOVSnapline:Remove() end); getgenv().SYNDX_FOVSnapline = nil end

getgenv().SYNDX_FOVCircleOutline = Draw("Circle", {
    Thickness    = Config.FOV.OutlineThickness or 3,
    Filled       = false,
    Transparency = 0.5,
    Color        = Color3.new(0, 0, 0),
    NumSides     = 100,
    Visible      = false,
})
local FOVCircleOutline = getgenv().SYNDX_FOVCircleOutline

getgenv().SYNDX_FOVCircle = Draw("Circle", {
    Thickness    = Config.FOV.Thickness or 2,
    Filled       = false,
    Transparency = 0.5,
    Color        = Config.FOV.Color,
    NumSides     = 100,
    Visible      = false,
})
local FOVCircle = getgenv().SYNDX_FOVCircle

getgenv().SYNDX_FOVCircleFill = Draw("Circle", {
    Thickness    = Config.FOV.Thickness or 2,
    Filled       = true,
    Transparency = Config.FOV.FilledTransparency or 0.9,
    Color        = Config.FOV.Color,
    NumSides     = 100,
    Visible      = false,
})
local FOVCircleFill = getgenv().SYNDX_FOVCircleFill

getgenv().SYNDX_FOVSnaplineOutline = Draw("Line", {
    Thickness    = Config.FOV.SnaplineOutlineThickness or 3,
    Color        = Color3.new(0, 0, 0),
    Transparency = 0.5,
    Visible      = false,
})
local FOVSnaplineOutline = getgenv().SYNDX_FOVSnaplineOutline

getgenv().SYNDX_FOVSnapline = Draw("Line", {
    Thickness    = Config.FOV.SnaplineThickness or 1,
    Color        = Config.ESP.SnapColor,
    Transparency = 0.5,
    Visible      = false,
})
local FOVSnapline = getgenv().SYNDX_FOVSnapline

local SYNDX_Highlight
pcall(function()
    if getgenv().SYNDX_Highlight then
        pcall(function() getgenv().SYNDX_Highlight:Destroy() end)
        getgenv().SYNDX_Highlight = nil
    end
    getgenv().SYNDX_Highlight = Instance.new("Highlight")
    SYNDX_Highlight = getgenv().SYNDX_Highlight
    SYNDX_Highlight.FillColor = Config.FOV.HighlightColor or Color3.fromRGB(255, 0, 0)
    SYNDX_Highlight.OutlineColor = Color3.fromRGB(255, 255, 255)
    SYNDX_Highlight.FillTransparency = Config.FOV.HighlightTransparency or 0.6
    SYNDX_Highlight.OutlineTransparency = 1
    SYNDX_Highlight.Enabled = true
    SYNDX_Highlight.Parent = (gethui and gethui()) or game:GetService("CoreGui") or workspace
end)

local renderErrorNotified = false
Connect(RunService.RenderStepped, function()
    local ok, err = pcall(function()
        local Camera = GetCamera()
        if not Camera then return end

        Target = GetClosestTarget()
        SA:SetTarget(Target)

        local fovCenter = GetFOVCenter()
        if not fovCenter then return end

        local currentRadius = Config.FOV.Radius
        if Config.FOV.Dynamic then
            local vp = Camera.ViewportSize
            if vp then
                local fov = math.tan(math.rad(Camera.FieldOfView / 2))
                currentRadius = (Config.FOV.Radius / fov) * (vp.Y / 1080)
            end
        end

        if FOVCircle and FOVCircleOutline and FOVCircleFill then
            pcall(function()
                FOVCircle.Position = fovCenter
                FOVCircle.Radius = currentRadius
                FOVCircle.Color = Config.FOV.Color
                FOVCircle.Thickness = Config.FOV.Thickness or 2
                FOVCircle.Visible = Config.FOV.Enabled

                FOVCircleOutline.Position = fovCenter
                FOVCircleOutline.Radius = currentRadius
                FOVCircleOutline.Thickness = Config.FOV.OutlineThickness or 3
                FOVCircleOutline.Visible = FOVCircle.Visible and (Config.FOV.Outline ~= false)

                FOVCircleFill.Position = fovCenter
                FOVCircleFill.Radius = currentRadius
                FOVCircleFill.Color = Config.FOV.Color
                FOVCircleFill.Transparency = Config.FOV.FilledTransparency or 0.9
                FOVCircleFill.Visible = FOVCircle.Visible and (Config.FOV.Filled == true)
            end)
        end

        if FOVSnapline and FOVSnaplineOutline then
            pcall(function()
                if Config.FOV.Snapline and Target and Target.Character then
                    local Head = Target.Character:FindFirstChild("Head")
                    if Head then
                        local sp, vis = Camera:WorldToViewportPoint(Head.Position)
                        if vis then
                            FOVSnapline.Visible = true
                            FOVSnaplineOutline.Visible = Config.FOV.SnaplineOutline ~= false
                            
                            FOVSnapline.From = fovCenter
                            FOVSnaplineOutline.From = fovCenter
                            
                            FOVSnapline.To = Vector2.new(sp.X, sp.Y)
                            FOVSnaplineOutline.To = FOVSnapline.To
                            
                            FOVSnapline.Color = Config.ESP.SnapColor
                            FOVSnapline.Thickness = Config.FOV.SnaplineThickness or 1
                            FOVSnaplineOutline.Thickness = Config.FOV.SnaplineOutlineThickness or 3
                        else
                            FOVSnapline.Visible = false
                            FOVSnaplineOutline.Visible = false
                        end
                    else
                        FOVSnapline.Visible = false
                        FOVSnaplineOutline.Visible = false
                    end
                else
                    FOVSnapline.Visible = false
                    FOVSnaplineOutline.Visible = false
                end
            end)
        end

        -- See Through Wall (Translucent walls inside FOV area)
        local xrayFolder = getgenv().SYNDX_XrayFolder or {}
        if not getgenv().SYNDX_XrayFolder then
            getgenv().SYNDX_XrayFolder = xrayFolder
        end
        if Config.FOV.SeeThroughWall then
            local currentHits = {}
            local fovCenter = GetFOVCenter()
            local currentRadius = Config.FOV.Radius
            if Config.FOV.Dynamic then
                local vp = Camera.ViewportSize
                if vp then
                    local fov = math.tan(math.rad(Camera.FieldOfView / 2))
                    currentRadius = (Config.FOV.Radius / fov) * (vp.Y / 1080)
                end
            end
            
            local pointsToCast = {
                fovCenter,
                fovCenter + Vector2.new(currentRadius, 0),
                fovCenter + Vector2.new(-currentRadius, 0),
                fovCenter + Vector2.new(0, currentRadius),
                fovCenter + Vector2.new(0, -currentRadius),
                fovCenter + Vector2.new(currentRadius * 0.5, currentRadius * 0.5),
                fovCenter + Vector2.new(-currentRadius * 0.5, currentRadius * 0.5),
                fovCenter + Vector2.new(currentRadius * 0.5, -currentRadius * 0.5),
                fovCenter + Vector2.new(-currentRadius * 0.5, -currentRadius * 0.5),
            }
            
            for _, point in ipairs(pointsToCast) do
                local viewportRay = Camera:ViewportPointToRay(point.X, point.Y)
                local rayOrigin = viewportRay.Origin
                local rayDirection = viewportRay.Direction * 1000
                
                local localIgnore = {LocalPlayer.Character}
                for i = 1, 10 do
                    local castParams = RaycastParams.new()
                    castParams.FilterDescendantsInstances = localIgnore
                    castParams.FilterType = Enum.RaycastFilterType.Blacklist
                    castParams.IgnoreWater = true
                    
                    local rayResult = workspace:Raycast(rayOrigin, rayDirection, castParams)
                    if rayResult and rayResult.Instance and rayResult.Instance:IsA("BasePart") then
                        local hitPart = rayResult.Instance
                        table.insert(localIgnore, hitPart)
                        currentHits[hitPart] = true
                        
                        if not xrayFolder[hitPart] then
                            xrayFolder[hitPart] = {
                                Part = hitPart,
                                OriginalTransparency = hitPart.Transparency,
                                OriginalLocalTransparency = hitPart.LocalTransparencyModifier
                            }
                        end
                        hitPart.Transparency = 0.7
                        hitPart.LocalTransparencyModifier = 0.7
                    else
                        break
                    end
                end
            end
            
            -- Clean up parts that are no longer targeted
            for part, data in pairs(xrayFolder) do
                if not currentHits[part] then
                    if part.Parent then
                        pcall(function()
                            part.Transparency = data.OriginalTransparency
                            part.LocalTransparencyModifier = data.OriginalLocalTransparency
                        end)
                    end
                    xrayFolder[part] = nil
                end
            end
        else
            -- Clean up all xray parts
            for part, data in pairs(xrayFolder) do
                pcall(function()
                    if part.Parent then
                        part.Transparency = data.OriginalTransparency
                        part.LocalTransparencyModifier = data.OriginalLocalTransparency
                    end
                end)
            end
            table.clear(xrayFolder)
        end
        if SYNDX_Highlight then
            if Config.FOV.HighlightTarget and Target and Target.Character then
                pcall(function()
                    if SYNDX_Highlight.Adornee ~= Target.Character then
                        SYNDX_Highlight.Adornee = Target.Character
                    end
                    SYNDX_Highlight.Enabled = true
                end)
            else
                pcall(function()
                    SYNDX_Highlight.Adornee = nil
                    SYNDX_Highlight.Enabled = false
                end)
            end
        end
    end)

    if not ok and not renderErrorNotified then
        renderErrorNotified = true
        warn("RenderStepped Error: " .. tostring(err))
        pcall(function()
            Library:Notify("Render Error: " .. tostring(err), 8)
        end)
    end
end)

-- esp engine
local ESPFonts  = {}
local EspOptions, MiscOptions do
    if getgenv().Esp then getgenv().Esp.Unload() end

    local HttpService  = cloneref(game:GetService("HttpService"))
    local TweenService = cloneref(game:GetService("TweenService"))
    local _Players     = cloneref(game:GetService("Players"))
    local _RunService  = cloneref(game:GetService("RunService"))

    local vec2       = Vector2.new
    local dim2       = UDim2.new
    local dim        = UDim.new
    local rect       = Rect.new
    local rgb        = Color3.fromRGB
    local rgbseq     = ColorSequence.new
    local rgbkey     = ColorSequenceKeypoint.new
    local numseq     = NumberSequence.new
    local numkey     = NumberSequenceKeypoint.new
    local dim_offset = UDim2.fromOffset

    MiscOptions = {
        ["Enabled"]                    = true,
        ["Render_Distance"]            = 2000,
        ["Boxes"]                      = true,
        ["BoxType"]                    = "Normal",
        ["Box Gradient 1"]             = {Color = rgb(255,255,255), Transparency = 0.9},
        ["Box Gradient 2"]             = {Color = rgb(16,66,150), Transparency = 0.4},
        ["Box Gradient Rotation"]      = 90,
        ["Box Fill"]                   = false,
        ["Box Fill 1"]                 = {Color = rgb(255,255,255), Transparency = 0.9},
        ["Box Fill 2"]                 = {Color = rgb(255,255,255), Transparency = 0.9},
        ["Box Fill Rotation"]          = 0,
        ["Healthbar"]                  = true,
        ["Healthbar_Position"]         = "Left",
        ["Healthbar_Number"]           = false,
        ["Healthbar_Low"]              = {Color = rgb(255,0,0),   Transparency = 1},
        ["Healthbar_Medium"]           = {Color = rgb(255,255,0), Transparency = 1},
        ["Healthbar_High"]             = {Color = rgb(0,255,0),   Transparency = 1},
        ["Healthbar_Animations"]       = false,
        ["Healthbar_Font"]             = "RobotoMono",
        ["Healthbar_Text_Size"]        = 11,
        ["Healthbar_Thickness"]        = 1,
        ["Healthbar_Tween"]            = false,
        ["Healthbar_EasingStyle"]      = "Circular",
        ["Healthbar_EasingDirection"]  = "InOut",
        ["Healthbar_Easing_Speed"]     = 1,
        ["Name_Text"]                  = true,
        ["Name_Text_Color"]            = {Color = rgb(255,255,255)},
        ["Name_Text_Position"]         = "Top",
        ["Name_Text_Font"]             = "RobotoMono",
        ["Name_Text_Size"]             = 11,
        ["Distance_Text"]              = true,
        ["Distance_Text_Color"]        = {Color = rgb(255,255,255)},
        ["Distance_Text_Position"]     = "Bottom",
        ["Distance_Text_Font"]         = "RobotoMono",
        ["Distance_Text_Size"]         = 11,
        ["Weapon_Text"]                = true,
        ["Weapon_Text_Color"]          = {Color = rgb(255,255,255)},
        ["Weapon_Text_Position"]       = "Bottom",
        ["Weapon_Text_Font"]           = "RobotoMono",
        ["Weapon_Text_Size"]           = 11,
    }

    EspOptions = setmetatable({}, {
        __index    = MiscOptions,
        __newindex = function(self, key, value)
            MiscOptions[key] = value
            if getgenv().Esp then
                Esp.RefreshElements(key, value)
            end
        end
    })

    local Fonts = {}
    do
        local function RegisterFont(Name, Weight, Style, Id, Url)
            if isfile and isfile(Id) and isfile(Name..".font") then
                return getcustomasset(Name..".font")
            end
            local fontData = game:HttpGet(Url)
            writefile(Id, fontData)
            local Data = {
                name  = Name,
                faces = {{name="Normal", weight=Weight, style=Style, assetId=getcustomasset(Id)}}
            }
            writefile(Name..".font", HttpService:JSONEncode(Data))
            return getcustomasset(Name..".font")
        end

        local FontNames = {
            ["ProggyClean"]   = "ProggyClean.ttf",
            ["Tahoma"]        = "fs-tahoma-8px.ttf",
            ["Verdana"]       = "Verdana-Font.ttf",
            ["SmallestPixel"] = "smallest_pixel-7.ttf",
            ["ProggyTiny"]    = "ProggyTiny.ttf",
            ["Minecraftia"]   = "Minecraftia-Regular.ttf",
            ["Tahoma Bold"]   = "tahoma_bold.ttf",
            ["RobotoMono"]    = "RobotoMono-Regular.ttf",
        }
        for name, suffix in FontNames do
            local url = "https://github.com/i77lhm/storage/raw/refs/heads/main/fonts/" .. suffix
            if name == "RobotoMono" then
                url = "https://github.com/google/fonts/raw/main/apache/robotomono/RobotoMono-Regular.ttf"
            end
            local rf  = RegisterFont(name, 400, "Normal", suffix, url)
            Fonts[name]    = Font.new(rf, Enum.FontWeight.Regular, Enum.FontStyle.Normal)
            ESPFonts[name] = Font.new(rf, Enum.FontWeight.Regular, Enum.FontStyle.Normal)
        end
    end

    getgenv().Esp = {
        Players     = {},
        ScreenGui   = Instance.new("ScreenGui", gethui()),
        Cache       = Instance.new("ScreenGui", gethui()),
        Connections = {},
    }

    do
        Esp.ScreenGui.IgnoreGuiInset = true
        Esp.ScreenGui.Name = "EspObject"
        Esp.Cache.Enabled  = false

        function Esp:Create(instance, options)
            local Ins = Instance.new(instance)
            for prop, value in options do Ins[prop] = value end
            return Ins
        end

        function Esp:Connection(signal, callback)
            local Connection = signal:Connect(callback)
            Esp.Connections[#Esp.Connections+1] = Connection
            return Connection
        end

        Esp.ConvertScreenPoint = function(self, world_position)
            local camera       = GetCamera()
            local ViewportSize = camera.ViewportSize
            local LocalPos     = camera.CFrame:pointToObjectSpace(world_position)
            local AspectRatio  = ViewportSize.X / ViewportSize.Y
            local HalfY        = -LocalPos.Z * math.tan(math.rad(camera.FieldOfView / 2))
            local HalfX        = AspectRatio * HalfY
            local FarPlaneCorner = Vector3.new(-HalfX, HalfY, LocalPos.Z)
            local RelativePos  = LocalPos - FarPlaneCorner
            local ScreenX      = RelativePos.X / (HalfX * 2)
            local ScreenY      = -RelativePos.Y / (HalfY * 2)
            local OnScreen     = -LocalPos.Z > 0 and ScreenX >= 0 and ScreenX <= 1 and ScreenY >= 0 and ScreenY <= 1
            return Vector3.new(ScreenX * ViewportSize.X, ScreenY * ViewportSize.Y, -LocalPos.Z), OnScreen
        end

        Esp.BoxSolve = function(self, torso)
            if not torso then return nil, nil, nil end
            local camera         = GetCamera()
            local ViewportTop    = torso.Position + (torso.CFrame.UpVector * 1.8) + camera.CFrame.UpVector
            local ViewportBottom = torso.Position - (torso.CFrame.UpVector * 2.5) - camera.CFrame.UpVector
            local Distance       = (torso.Position - camera.CFrame.p).Magnitude
            local Top,    TopIsRendered    = Esp:ConvertScreenPoint(ViewportTop)
            local Bottom, BottomIsRendered = Esp:ConvertScreenPoint(ViewportBottom)
            local Width   = math.max(math.floor(math.abs(Top.X - Bottom.X)), 3)
            local Height  = math.max(math.floor(math.max(math.abs(Bottom.Y - Top.Y), Width / 2)), 3)
            local BoxSize = vec2(math.floor(math.max(Height / 1.5, Width)), Height)
            local BoxPos  = vec2(math.floor(Top.X * 0.5 + Bottom.X * 0.5 - BoxSize.X * 0.5), math.floor(math.min(Top.Y, Bottom.Y)))
            return BoxSize, BoxPos, TopIsRendered, Distance
        end

        function Esp:Lerp(s, f, t)
            t = t or 1/8
            return s * (1-t) + f * t
        end

        function Esp:Tween(Object, Properties, Info)
            local tween = TweenService:Create(Object, Info, Properties)
            tween:Play()
            return tween
        end

        function Esp.CreateObject(player, typechar)
            local Data = {
                Items = {}, Info = {Character=nil, Humanoid=nil, Health=0},
                Drawings = {}, Type = typechar or "player", Connections = {},
            }

            function Data:Connection(signal, callback)
                local conn = signal:Connect(callback)
                table.insert(self.Connections, conn)
                return conn
            end

            local Items = Data.Items
            do
                Items.Holder = Esp:Create("Frame", {
                    Parent=Esp.ScreenGui, Name="\0", BackgroundTransparency=1,
                    Position=dim2(0.5,0,0.5,0), BorderColor3=rgb(0,0,0),
                    Size=dim2(0,211,0,240), BorderSizePixel=0, BackgroundColor3=rgb(255,255,255)
                })
                Items.HolderGradient = Esp:Create("UIGradient", {
                    Rotation=0, Name="\0",
                    Color=rgbseq{rgbkey(0,rgb(255,255,255)),rgbkey(1,rgb(255,255,255))},
                    Parent=Items.Holder, Enabled=true
                })
                Items.Left = Esp:Create("Frame", {
                    Parent=Items.Holder, Size=dim2(0,0,1,0), Name="\0",
                    BackgroundTransparency=1, Position=dim2(0,-1,0,0),
                    BorderColor3=rgb(0,0,0), ZIndex=2, BorderSizePixel=0, BackgroundColor3=rgb(255,255,255)
                })
                Items.HealthbarTextsLeft = Esp:Create("Frame", {
                    Visible=true, BorderColor3=rgb(0,0,0), Parent=Esp.Cache, Name="\0",
                    BackgroundTransparency=1, LayoutOrder=-100, BorderSizePixel=0,
                    ZIndex=0, AutomaticSize=Enum.AutomaticSize.X, BackgroundColor3=rgb(255,255,255)
                })
                Esp:Create("UIListLayout", {
                    FillDirection=Enum.FillDirection.Horizontal,
                    HorizontalAlignment=Enum.HorizontalAlignment.Right,
                    VerticalFlex=Enum.UIFlexAlignment.Fill,
                    Parent=Items.Left, Padding=dim(0,1), SortOrder=Enum.SortOrder.LayoutOrder
                })
                Items.LeftTexts = Esp:Create("Frame", {
                    LayoutOrder=-100, Parent=Items.Left, BackgroundTransparency=1,
                    Name="\0", BorderColor3=rgb(0,0,0), BorderSizePixel=0,
                    AutomaticSize=Enum.AutomaticSize.X, BackgroundColor3=rgb(255,255,255)
                })
                Esp:Create("UIListLayout", {Parent=Items.LeftTexts, Padding=dim(0,1), SortOrder=Enum.SortOrder.LayoutOrder})
                Items.Bottom = Esp:Create("Frame", {
                    Parent=Items.Holder, Size=dim2(1,0,0,0), Name="\0",
                    BackgroundTransparency=1, Position=dim2(0,0,1,1),
                    BorderColor3=rgb(0,0,0), ZIndex=2, BorderSizePixel=0, BackgroundColor3=rgb(255,255,255)
                })
                Esp:Create("UIListLayout", {
                    SortOrder=Enum.SortOrder.LayoutOrder,
                    HorizontalAlignment=Enum.HorizontalAlignment.Center,
                    HorizontalFlex=Enum.UIFlexAlignment.Fill,
                    Parent=Items.Bottom, Padding=dim(0,1)
                })
                Items.BottomTexts = Esp:Create("Frame", {
                    LayoutOrder=1, Parent=Items.Bottom, BackgroundTransparency=1,
                    Name="\0", BorderColor3=rgb(0,0,0), BorderSizePixel=0,
                    AutomaticSize=Enum.AutomaticSize.XY, BackgroundColor3=rgb(255,255,255)
                })
                Esp:Create("UIListLayout", {Parent=Items.BottomTexts, Padding=dim(0,1), SortOrder=Enum.SortOrder.LayoutOrder})
                Items.Top = Esp:Create("Frame", {
                    Parent=Items.Holder, Size=dim2(1,0,0,0), Name="\0",
                    BackgroundTransparency=1, Position=dim2(0,0,0,-1),
                    BorderColor3=rgb(0,0,0), ZIndex=2, BorderSizePixel=0, BackgroundColor3=rgb(255,255,255)
                })
                Esp:Create("UIListLayout", {
                    VerticalAlignment=Enum.VerticalAlignment.Bottom,
                    SortOrder=Enum.SortOrder.LayoutOrder,
                    HorizontalAlignment=Enum.HorizontalAlignment.Center,
                    HorizontalFlex=Enum.UIFlexAlignment.Fill,
                    Parent=Items.Top, Padding=dim(0,1)
                })
                Items.TopTexts = Esp:Create("Frame", {
                    LayoutOrder=-100, Parent=Items.Top, BackgroundTransparency=1,
                    Name="\0", BorderColor3=rgb(0,0,0), BorderSizePixel=0,
                    AutomaticSize=Enum.AutomaticSize.XY, BackgroundColor3=rgb(255,255,255)
                })
                Esp:Create("UIListLayout", {Parent=Items.TopTexts, Padding=dim(0,1), SortOrder=Enum.SortOrder.LayoutOrder})
                Items.Right = Esp:Create("Frame", {
                    Parent=Esp.Cache, Size=dim2(0,0,1,0), Name="\0",
                    BackgroundTransparency=1, Position=dim2(1,1,0,0),
                    BorderColor3=rgb(0,0,0), ZIndex=2, BorderSizePixel=0, BackgroundColor3=rgb(255,255,255)
                })
                Esp:Create("UIListLayout", {
                    FillDirection=Enum.FillDirection.Horizontal,
                    VerticalFlex=Enum.UIFlexAlignment.Fill,
                    Parent=Items.Right, Padding=dim(0,1), SortOrder=Enum.SortOrder.LayoutOrder
                })
                Items.RightTexts = Esp:Create("Frame", {
                    LayoutOrder=100, Parent=Items.Right, BackgroundTransparency=1,
                    Name="\0", BorderColor3=rgb(0,0,0), BorderSizePixel=0,
                    AutomaticSize=Enum.AutomaticSize.X, BackgroundColor3=rgb(255,255,255)
                })
                Esp:Create("UIListLayout", {Parent=Items.RightTexts, Padding=dim(0,1), SortOrder=Enum.SortOrder.LayoutOrder})
                Items.HealthbarTextsRight = Esp:Create("Frame", {
                    Visible=true, BorderColor3=rgb(0,0,0), Parent=Esp.Cache, Name="\0",
                    BackgroundTransparency=1, LayoutOrder=99, BorderSizePixel=0,
                    ZIndex=0, AutomaticSize=Enum.AutomaticSize.X, BackgroundColor3=rgb(255,255,255)
                })
                Items.Corners = Esp:Create("Frame", {
                    Parent=Esp.Cache, Name="\0", BackgroundTransparency=1,
                    BorderColor3=rgb(0,0,0), Size=dim2(1,0,1,0),
                    BorderSizePixel=0, BackgroundColor3=rgb(255,255,255)
                })
                Items.BottomLeftX = Esp:Create("ImageLabel", {
                    ScaleType=Enum.ScaleType.Slice, Parent=Items.Corners, BorderColor3=rgb(0,0,0),
                    Name="\0", BackgroundColor3=rgb(255,255,255), Size=dim2(0.4,0,0,3),
                    AnchorPoint=vec2(0,1), Image="rbxassetid://83548615999411",
                    BackgroundTransparency=1, Position=dim2(0,0,1,0), ZIndex=2,
                    BorderSizePixel=0, SliceCenter=rect(vec2(1,1),vec2(99,2))
                })
                Esp:Create("UIGradient", {Parent=Items.BottomLeftX})
                Items.BottomLeftY = Esp:Create("ImageLabel", {
                    ScaleType=Enum.ScaleType.Slice, Parent=Items.Corners, BorderColor3=rgb(0,0,0),
                    Name="\0", BackgroundColor3=rgb(255,255,255), Size=dim2(0,3,0.25,0),
                    AnchorPoint=vec2(0,1), Image="rbxassetid://101715268403902",
                    BackgroundTransparency=1, Position=dim2(0,0,1,-2), ZIndex=500,
                    BorderSizePixel=0, SliceCenter=rect(vec2(1,0),vec2(2,96))
                })
                Esp:Create("UIGradient", {Rotation=-90, Parent=Items.BottomLeftY})
                Items.BottomRighX = Esp:Create("ImageLabel", {
                    ScaleType=Enum.ScaleType.Slice, Parent=Items.Corners, BorderColor3=rgb(0,0,0),
                    Name="\0", BackgroundColor3=rgb(255,255,255), Size=dim2(0.4,0,0,3),
                    AnchorPoint=vec2(1,1), Image="rbxassetid://83548615999411",
                    BackgroundTransparency=1, Position=dim2(1,0,1,0), ZIndex=2,
                    BorderSizePixel=0, SliceCenter=rect(vec2(1,1),vec2(99,2))
                })
                Esp:Create("UIGradient", {Parent=Items.BottomRighX})
                Items.BottomRightY = Esp:Create("ImageLabel", {
                    ScaleType=Enum.ScaleType.Slice, Parent=Items.Corners, BorderColor3=rgb(0,0,0),
                    Name="\0", BackgroundColor3=rgb(255,255,255), Size=dim2(0,3,0.25,0),
                    AnchorPoint=vec2(1,1), Image="rbxassetid://101715268403902",
                    BackgroundTransparency=1, Position=dim2(1,0,1,-2), ZIndex=500,
                    BorderSizePixel=0, SliceCenter=rect(vec2(1,0),vec2(2,96))
                })
                Esp:Create("UIGradient", {Rotation=90, Parent=Items.BottomRightY})
                Items.TopLeftY = Esp:Create("ImageLabel", {
                    ScaleType=Enum.ScaleType.Slice, BorderColor3=rgb(0,0,0), Parent=Items.Corners,
                    Name="\0", BackgroundColor3=rgb(255,255,255), Size=dim2(0,3,0.25,0),
                    Image="rbxassetid://102467475629368", BackgroundTransparency=1,
                    Position=dim2(0,0,0,2), ZIndex=500, BorderSizePixel=0,
                    SliceCenter=rect(vec2(1,0),vec2(2,98))
                })
                Esp:Create("UIGradient", {Rotation=90, Parent=Items.TopLeftY})
                Items.TopRightY = Esp:Create("ImageLabel", {
                    ScaleType=Enum.ScaleType.Slice, Parent=Items.Corners, BorderColor3=rgb(0,0,0),
                    Name="\0", BackgroundColor3=rgb(255,255,255), Size=dim2(0,3,0.25,0),
                    AnchorPoint=vec2(1,0), Image="rbxassetid://102467475629368",
                    BackgroundTransparency=1, Position=dim2(1,0,0,2), ZIndex=500,
                    BorderSizePixel=0, SliceCenter=rect(vec2(1,0),vec2(2,98))
                })
                Esp:Create("UIGradient", {Rotation=-90, Parent=Items.TopRightY})
                Items.TopRightX = Esp:Create("ImageLabel", {
                    ScaleType=Enum.ScaleType.Slice, Parent=Items.Corners, BorderColor3=rgb(0,0,0),
                    Name="\0", BackgroundColor3=rgb(255,255,255), Size=dim2(0.4,0,0,3),
                    AnchorPoint=vec2(1,0), Image="rbxassetid://83548615999411",
                    BackgroundTransparency=1, Position=dim2(1,0,0,0), ZIndex=2,
                    BorderSizePixel=0, SliceCenter=rect(vec2(1,1),vec2(99,2))
                })
                Esp:Create("UIGradient", {Parent=Items.TopRightX})
                Items.TopLeftX = Esp:Create("ImageLabel", {
                    ScaleType=Enum.ScaleType.Slice, BorderColor3=rgb(0,0,0), Parent=Items.Corners,
                    Name="\0", BackgroundColor3=rgb(255,255,255), Image="rbxassetid://83548615999411",
                    BackgroundTransparency=1, Size=dim2(0.4,0,0,3), ZIndex=2,
                    BorderSizePixel=0, SliceCenter=rect(vec2(1,1),vec2(99,2))
                })
                Esp:Create("UIGradient", {Parent=Items.TopLeftX})
                Items.Box = Esp:Create("Frame", {
                    Parent=Esp.Cache, Name="\0", BackgroundTransparency=1,
                    Position=dim2(0,1,0,1), BorderColor3=rgb(0,0,0),
                    Size=dim2(1,-2,1,-2), BorderSizePixel=0, BackgroundColor3=rgb(255,255,255)
                })
                Esp:Create("UIStroke", {Parent=Items.Box, LineJoinMode=Enum.LineJoinMode.Miter})
                Items.Inner = Esp:Create("Frame", {
                    Parent=Items.Box, Name="\0", BackgroundTransparency=1,
                    Position=dim2(0,1,0,1), BorderColor3=rgb(0,0,0),
                    Size=dim2(1,-2,1,-2), BorderSizePixel=0, BackgroundColor3=rgb(255,255,255)
                })
                Items.UIStroke = Esp:Create("UIStroke", {
                    Color=rgb(255,255,255), LineJoinMode=Enum.LineJoinMode.Miter, Parent=Items.Inner
                })
                Items.BoxGradient = Esp:Create("UIGradient", {Parent=Items.UIStroke})
                Items.Inner2 = Esp:Create("Frame", {
                    Parent=Items.Inner, Name="\0", BackgroundTransparency=1,
                    Position=dim2(0,1,0,1), BorderColor3=rgb(0,0,0),
                    Size=dim2(1,-2,1,-2), BorderSizePixel=0, BackgroundColor3=rgb(255,255,255)
                })
                Esp:Create("UIStroke", {Parent=Items.Inner2, LineJoinMode=Enum.LineJoinMode.Miter})
                Items.Healthbar = Esp:Create("Frame", {
                    Name="Left", Parent=Esp.Cache, BorderColor3=rgb(0,0,0),
                    Size=dim2(0,3,0,3), BorderSizePixel=0, BackgroundColor3=rgb(0,0,0)
                })
                Items.HealthbarAccent = Esp:Create("Frame", {
                    Parent=Items.Healthbar, Name="\0", Position=dim2(0,1,0,1),
                    BorderColor3=rgb(0,0,0), Size=dim2(1,-2,1,-2),
                    BorderSizePixel=0, BackgroundColor3=rgb(255,255,255)
                })
                Items.HealthbarFade = Esp:Create("Frame", {
                    Parent=Items.Healthbar, Name="\0", Position=dim2(0,1,0,1),
                    BorderColor3=rgb(0,0,0), Size=dim2(1,-2,1,-2),
                    BorderSizePixel=0, BackgroundColor3=rgb(0,0,0)
                })
                Items.HealthbarGradient = Esp:Create("UIGradient", {
                    Enabled=true, Parent=Items.HealthbarAccent, Rotation=90,
                    Color=rgbseq{rgbkey(0,rgb(0,255,0)),rgbkey(0.5,rgb(255,125,0)),rgbkey(1,rgb(255,0,0))}
                })
                Items.HealthbarText = Esp:Create("TextLabel", {
                    FontFace=Fonts.Verdana, TextColor3=rgb(255,255,255), BorderColor3=rgb(0,0,0),
                    Parent=Esp.Cache, Name="\0", BackgroundTransparency=1,
                    Size=dim2(0,0,0,0), BorderSizePixel=0, AutomaticSize=Enum.AutomaticSize.XY,
                    TextSize=11, BackgroundColor3=rgb(255,255,255)
                })
                Esp:Create("UIStroke", {Parent=Items.HealthbarText, LineJoinMode=Enum.LineJoinMode.Miter})
                Items.Text = Esp:Create("TextLabel", {
                    FontFace=Fonts.Verdana, TextColor3=rgb(255,255,255), BorderColor3=rgb(0,0,0),
                    Parent=Esp.Cache, Name="Left", Text=player.Name,
                    BackgroundTransparency=1, Size=dim2(1,0,0,0), BorderSizePixel=0,
                    AutomaticSize=Enum.AutomaticSize.XY, TextSize=11, BackgroundColor3=rgb(255,255,255)
                })
                Esp:Create("UIStroke", {Parent=Items.Text, LineJoinMode=Enum.LineJoinMode.Miter})
                Items.Distance = Esp:Create("TextLabel", {
                    LayoutOrder=5, FontFace=Fonts.Verdana, TextColor3=rgb(255,255,255),
                    BorderColor3=rgb(0,0,0), Parent=Esp.Cache, Name="Left",
                    BackgroundTransparency=1, Size=dim2(1,0,0,0), BorderSizePixel=0,
                    AutomaticSize=Enum.AutomaticSize.XY, TextSize=11, BackgroundColor3=rgb(255,255,255)
                })
                Esp:Create("UIStroke", {Parent=Items.Distance, LineJoinMode=Enum.LineJoinMode.Miter})
                Items.Weapon = Esp:Create("TextLabel", {
                    LayoutOrder=-5, FontFace=Fonts.Verdana, TextColor3=rgb(255,255,255),
                    BorderColor3=rgb(0,0,0), Parent=Esp.Cache, Name="Left",
                    BackgroundTransparency=1, Size=dim2(1,0,0,0), BorderSizePixel=0,
                    AutomaticSize=Enum.AutomaticSize.XY, TextSize=11,
                    Text="[None]", BackgroundColor3=rgb(255,255,255)
                })
                Esp:Create("UIStroke", {Parent=Items.Weapon, LineJoinMode=Enum.LineJoinMode.Miter})
            end

            Data.ToolAdded = function(item)
                if not item or not item:IsA("Tool") then
                    Items.Weapon.Text = "[None]"; return
                end
                Items.Weapon.Text = "[" .. item.Name .. "]"
            end

            Data.HealthChanged = function(Value)
                if not MiscOptions.Healthbar then return end
                local Multiplier = Value / (Data.Info.Humanoid and Data.Info.Humanoid.MaxHealth or 100)
                local isHorizontal = MiscOptions.Healthbar_Position == "Top" or MiscOptions.Healthbar_Position == "Bottom"
                local Color  = MiscOptions.Healthbar_Low.Color:Lerp(MiscOptions.Healthbar_Medium.Color, Multiplier)
                local Color2 = Color:Lerp(MiscOptions.Healthbar_High.Color, Multiplier)

                if MiscOptions.Healthbar_Number and Items.HealthbarText.Parent == Esp.Cache then
                    EspOptions.Healthbar         = MiscOptions.Healthbar_Position
                    EspOptions.Healthbar_Number  = true
                end

                Items.HealthbarFade.Visible   = Multiplier < 1
                Items.HealthbarFade.Size      = dim2(isHorizontal and 1-Multiplier or 1, -2, isHorizontal and 1 or 1-Multiplier, -2)
                Items.HealthbarFade.Position  = dim2(isHorizontal and Multiplier or 0, 1, 0, 1)
                Items.HealthbarText.Text      = math.floor(Value)
                Items.HealthbarText.Position  = dim2(isHorizontal and Multiplier or 0, isHorizontal and -(Items.HealthbarText.TextBounds.X/2) or 0, isHorizontal and 0 or 1-Multiplier, 0)
                Items.HealthbarText.TextColor3 = Color2
                Data.Info.Health = Value
            end

            Data.RefreshDescendants = function()
                local Character = (typechar and player) or player.Character or player.CharacterAdded:Wait()
                local Humanoid  = Character:FindFirstChild("Humanoid") or Character:WaitForChild("Humanoid")
                Data.Info.Character = typechar and player or Character
                Data.Info.Humanoid  = Humanoid
                Data.Info.rootpart  = Humanoid.RootPart
                Data:Connection(Humanoid.HealthChanged, Data.HealthChanged)
                Data:Connection(Character.ChildAdded,   Data.ToolAdded)
                Data:Connection(Character.ChildRemoved, Data.ToolAdded)
                Data.ToolAdded(Character:FindFirstChildOfClass("Tool"))
                Data.HealthChanged(Data.Info.Humanoid.Health)
            end

            function Data:Destroy()
                for _, conn in ipairs(self.Connections or {}) do conn:Disconnect() end
                self.Connections = nil
                pcall(function() for _,v in self.Items do v:Destroy() end end)
                if Esp.Players[player] then Esp.Players[player] = nil end
                self.Info     = nil
                self.Items    = nil
                self.Drawings = nil
            end

            Data.RefreshDescendants()
            Data.CharacterAdded = Data:Connection(player.CharacterAdded, Data.RefreshDescendants)

            for _, ItemParentor in {Items.Left, Items.Right, Items.Top, Items.Bottom} do
                Data:Connection(ItemParentor.ChildAdded, function()
                    task.wait(0.1)
                    if ItemParentor.Parent == nil then return end
                    ItemParentor.Parent = Items.Holder
                end)
                Data:Connection(ItemParentor.ChildRemoved, function()
                    task.wait(0.1)
                    if #ItemParentor:GetChildren() == 0 then
                        if ItemParentor.Parent == nil then return end
                        ItemParentor.Parent = Esp.Cache
                    end
                end)
            end

            for _, HealthHolder in {"Right","Left"} do
                local Parent = Items["HealthbarTexts"..HealthHolder]
                Data:Connection(Parent.ChildAdded, function()
                    task.wait(0.1)
                    if Parent.Parent == nil then return end
                    Parent.Parent = Items[HealthHolder]
                end)
                Data:Connection(Parent.ChildRemoved, function()
                    task.wait(0.1)
                    if #Parent:GetChildren() == 0 then
                        if Parent.Parent == nil then return end
                        Parent.Parent = Esp.Cache
                    end
                end)
            end

            Esp.Players[player.Name or tostring(player)] = Data
            return Data
        end

        Esp.Update = function()
            if not Esp or MiscOptions.Enabled == false then return end
            for _, Data in Esp.Players do
                if not Data.Info then continue end
                local Character = Data.Info.Character
                local Humanoid  = Data.Info.Humanoid
                if not Character or not Humanoid then continue end
                local Items = Data.Items
                if not Items then continue end
                local BoxSize, BoxPos, OnScreen, Distance = Esp:BoxSolve(Humanoid.RootPart)
                local Holder = Items.Holder
                if not OnScreen or Distance > MiscOptions.Render_Distance then
                    if Holder.Visible then Holder.Visible = false end
                    continue
                end
                if not Holder.Visible then Holder.Visible = true end
                local Pos = dim_offset(BoxPos.X, BoxPos.Y)
                if Pos ~= Holder.Position then Holder.Position = Pos end
                local Size = dim2(0, BoxSize.X, 0, BoxSize.Y)
                if Size ~= Holder.Size then Holder.Size = Size end
                local Text = tostring(math.round(Distance)) .. "m"
                if Items.Distance.Text ~= Text then Items.Distance.Text = Text end
            end
        end

        Esp.RefreshElements = function(key, value)
            if not Esp or not Esp.Players then return end
            for _, Data in Esp.Players do
                pcall(function()
                    local Items = Data and Data.Items
                    if not Items or not Items.Holder or Items.Holder.Parent == nil then return end

                    if key == "Enabled"    then Items.Holder.Visible = value end
                    if key == "BoxType" then
                        local isCorner = value == "Corner"
                        Items.Box.Parent     = isCorner and Esp.Cache or Items.Holder
                        Items.Corners.Parent = isCorner and Items.Holder or Esp.Cache
                    end
                    if key == "Boxes" then
                        local isCorner = Items.Corners.Parent == Items.Holder
                        local dest     = value and Items.Holder or Esp.Cache
                        if isCorner then Items.Corners.Parent = dest else Items.Box.Parent = dest end
                    end
                    if key == "Box Gradient 1" then
                        local C = rgbseq{Items.BoxGradient.Color.Keypoints[1], rgbkey(1, value.Color)}
                        for _,corner in Items.Corners:GetChildren() do corner:FindFirstChildOfClass("UIGradient").Color = C end
                        Items.BoxGradient.Color = C
                    end
                    if key == "Box Gradient 2" then
                        local C = rgbseq{rgbkey(0, value.Color), Items.BoxGradient.Color.Keypoints[2]}
                        for _,corner in Items.Corners:GetChildren() do corner:FindFirstChildOfClass("UIGradient").Color = C end
                        Items.BoxGradient.Color = C
                    end
                    if key == "Box Gradient Rotation" then Items.BoxGradient.Rotation = value end
                    if key == "Box Fill"              then Items.Holder.BackgroundTransparency = value and 0 or 1 end
                    if key == "Box Fill 1" then
                        local P = Items.HolderGradient
                        P.Transparency = numseq{numkey(0, 1-value.Transparency), P.Transparency.Keypoints[2]}
                        P.Color        = rgbseq{rgbkey(0, value.Color), P.Color.Keypoints[2]}
                    end
                    if key == "Box Fill 2" then
                        local P = Items.HolderGradient
                        P.Transparency = numseq{P.Transparency.Keypoints[1], numkey(1, 1-value.Transparency)}
                        P.Color        = rgbseq{P.Color.Keypoints[1], rgbkey(1, value.Color)}
                    end
                    if key == "Box Fill Rotation"    then Items.HolderGradient.Rotation = value end
                    if key == "Healthbar" then
                        Items.Healthbar.Parent     = value and Items[Items.Healthbar.Name] or Esp.Cache
                        Items.HealthbarText.Parent = (Items.HealthbarText.Parent ~= Esp.Cache and value)
                            and Items["HealthbarTexts"..Items.Healthbar.Name] or Esp.Cache
                    end
                    if key == "Healthbar_Position" then
                        local isEnabled = Items.Healthbar.Parent ~= Esp.Cache
                        Items.Healthbar.Parent     = isEnabled and Items[value] or Esp.Cache
                        Items.Healthbar.Name       = value
                        Items.HealthbarText.Parent = isEnabled and Items["HealthbarTexts"..Items.Healthbar.Name] or Esp.Cache
                        Items.HealthbarGradient.Rotation = (value=="Bottom" or value=="Top") and 0 or 90
                        Data.HealthChanged(Data.Info.Humanoid.Health)
                    end
                    if key == "Healthbar_Number" then
                        if Items.Healthbar.Parent == Esp.Cache then return end
                        Items.HealthbarText.Parent = value and Items["HealthbarTexts"..Items.Healthbar.Name] or Esp.Cache
                    end
                    if key == "Healthbar_Low" then
                        local C = rgbseq{Items.HealthbarGradient.Color.Keypoints[1], Items.HealthbarGradient.Color.Keypoints[2], rgbkey(1, value.Color)}
                        Items.HealthbarGradient.Color = C
                    end
                    if key == "Healthbar_Medium" then
                        local C = rgbseq{Items.HealthbarGradient.Color.Keypoints[1], rgbkey(0.5, value.Color), Items.HealthbarGradient.Color.Keypoints[3]}
                        Items.HealthbarGradient.Color = C
                    end
                    if key == "Healthbar_High" then
                        local C = rgbseq{rgbkey(0, value.Color), Items.HealthbarGradient.Color.Keypoints[2], Items.HealthbarGradient.Color.Keypoints[3]}
                        Items.HealthbarGradient.Color = C
                    end
                    if key == "Healthbar_Thickness" then Items.Healthbar.Size = dim2(0, value+2, 0, value+2) end
                    if key == "Healthbar_Text_Size"  then Items.HealthbarText.TextSize = value end
                    if key == "Healthbar_Font"       then Items.HealthbarText.FontFace = ESPFonts[value] end

                    local Text, Match
                    if string.match(key,"Name")     then Text = Items.Text;     Match = "Name"     end
                    if string.match(key,"Distance") then Text = Items.Distance; Match = "Distance" end
                    if string.match(key,"Weapon")   then Text = Items.Weapon;   Match = "Weapon"   end

                    if Text then
                        if key == Match.."_Text" then
                            Text.Parent = value and (Items[Text.Name.."Texts"] or Items.BottomTexts) or Esp.Cache
                        end
                        if key == Match.."_Text_Position" then
                            local isEnabled = Text.Parent ~= Esp.Cache
                            Text.Parent = isEnabled and Items[value.."Texts"] or Esp.Cache
                            Text.Name   = tostring(value)
                            if value == "Top" or value == "Bottom" then
                                Text.AutomaticSize  = Enum.AutomaticSize.Y
                                Text.TextXAlignment = Enum.TextXAlignment.Center
                            else
                                Text.AutomaticSize  = Enum.AutomaticSize.XY
                                Text.TextXAlignment = Enum.TextXAlignment[value=="Right" and "Left" or "Right"]
                            end
                        end
                        if key == Match.."_Text_Color" then Text.TextColor3 = value.Color end
                        if key == Match.."_Text_Font"  then Text.FontFace   = ESPFonts[value] end
                        if key == Match.."_Text_Size"  then Text.TextSize   = value end
                    end
                end)
            end
        end

        function Esp.Unload()
            for _, player in _Players:GetPlayers() do Esp.RemovePlayer(player) end
            for _, connection in Esp.Connections do connection:Disconnect() end
            if Esp.Loop then _RunService:UnbindFromRenderStep("Run Loop"); Esp.Loop = nil end
            Esp.Cache:Destroy()
            Esp.ScreenGui:Destroy()
            getgenv().Esp = nil
        end

        function Esp.RemovePlayer(player)
            local Path = Esp.Players[player.Name]
            if Path then Path:Destroy() end
        end
    end

    for _, player in _Players:GetPlayers() do
        if player == _Players.LocalPlayer then continue end
        Esp.CreateObject(player)
    end

    Esp:Connection(_Players.PlayerRemoving, Esp.RemovePlayer)
    Esp:Connection(_Players.PlayerAdded, function(player)
        Esp.CreateObject(player)
        for index, value in MiscOptions do EspOptions[index] = value end
    end)

    Esp.Loop = _RunService:BindToRenderStep("Run Loop", 0, Esp.Update)
    for index, value in MiscOptions do EspOptions[index] = value end
end

-- ui: aimbot tab
local repo = "https://raw.githubusercontent.com/deividcomsono/Obsidian/main/"
Library = loadstring(game:HttpGet(repo .. "Library.lua"))()
local ThemeManager = loadstring(game:HttpGet(repo .. "addons/ThemeManager.lua"))()
local SaveManager = loadstring(game:HttpGet(repo .. "addons/SaveManager.lua"))()

Options = Library.Options
Toggles = Library.Toggles

Library.ShowToggleFrameInKeybinds = true
local Window = Library:CreateWindow({
    Title           = "SYNDX",
    Footer          = "South Bronx",
    Icon            = loader:Load("asset2.png"),
    NotifySide      = "Right",
    ShowCustomCursor = true,
    MobileButtonsSide = "Left"
})
local Tabs = {
    Combat     = Window:AddTab("Combat",      "crosshair"),
    Visuals    = Window:AddTab("Visuals",     "eye"),
    Misc       = Window:AddTab("Misc",        "list"),
    VehicleFly = Window:AddTab("Vehicle Fly", "plane"),
    Whitelist  = Window:AddTab("Whitelist",   "users"),
    Settings   = Window:AddTab("Settings",    "settings"),
}

local SASect  = Tabs.Combat:AddLeftGroupbox("Silent Aim Settings")
local SAExtra = Tabs.Combat:AddRightGroupbox("Target")

SASect:AddToggle("SA_On", {
    Text = "Enabled", Default = true,
    Callback = function(v) SA:SetEnabled(v) end
})
SASect:AddDropdown("SA_Method", {
    Text = "Method",
    Values = {"Raycast","FindPartOnRay","FindPartOnRayWithWhitelist","FindPartOnRayWithIgnoreList"},
    Default = 1, Multi = false,
    Callback = function(v) Config.SilentAim.Method = v end
})
SASect:AddSlider("SA_HitChance", {
    Text = "Hit Chance", Min = 0, Max = 100, Default = 100,
    Rounding = 0, Suffix = "%",
    Callback = function(v) SA:Set("HitChance", v) end
})

SAExtra:AddDropdown("SA_HitPart", {
    Text = "Hit Part",
    Values = {"Head","HumanoidRootPart","Torso","LeftArm","RightArm","Random"},
    Default = 1, Multi = false,
    Callback = function(v) SA:Set("HitPart", v) end
})
SAExtra:AddToggle("SA_UseFOV", {
    Text = "Use FOV", Default = true,
    Callback = function(v) Config.FOV.UseFOV = v end
})
SAExtra:AddToggle("SA_HighlightTarget", {
    Text = "Highlight Target", Default = false,
    Callback = function(v) Config.FOV.HighlightTarget = v end
}):AddColorPicker("SA_HighlightColor", {
    Default = Color3.fromRGB(255, 0, 0),
    Title = "Highlight Color",
    Callback = function(v)
        Config.FOV.HighlightColor = v
        if SYNDX_Highlight then
            pcall(function() SYNDX_Highlight.FillColor = v end)
        end
    end
})
SAExtra:AddToggle("SA_WallBang", {
    Text = "Wall Bang", Default = true,
    Callback = function(v) SA:Set("WallBang", v) end
})
SAExtra:AddToggle("SA_WallCheck", {
    Text = "Wall Check", Default = false,
    Callback = function(v) Config.SilentAim.WallCheck = v; SA:Set("WallCheck", v) end
})
SAExtra:AddSlider("SA_Radius", {
    Text = "Silent Aim Radius", Min = 0, Max = 2000, Default = 200,
    Rounding = 0, Suffix = " studs",
    Callback = function(v) Config.SilentAim.Radius = v; SA:Set("Radius", v) end
})

local FOVSect  = Tabs.Combat:AddLeftGroupbox("FOV Settings")
local FOVSect2 = Tabs.Combat:AddRightGroupbox("FOV Style")

FOVSect:AddToggle("FOV_Draw", {
    Text = "Draw Circle", Default = true,
    Callback = function(v) Config.FOV.Enabled = v end
}):AddColorPicker("FOV_Color", {
    Default = Color3.fromRGB(255, 255, 255),
    Title = "Circle Color",
    Callback = function(v)
        Config.FOV.Color = v
        if FOVCircle then
            pcall(function() FOVCircle.Color = v end)
        end
    end
})
FOVSect:AddToggle("FOV_Dynamic", {
    Text = "Dynamic (mouse)", Default = false,
    Callback = function(v) Config.FOV.Dynamic = v end
})
FOVSect:AddSlider("FOV_Radius", {
    Text = "Radius", Min = 10, Max = 600, Default = 100,
    Rounding = 0, Suffix = "px",
    Callback = function(v) Config.FOV.Radius = v end
})
FOVSect:AddSlider("FOV_Thickness", {
    Text = "Circle Thickness", Min = 1, Max = 10, Default = 2,
    Rounding = 1, Suffix = "px",
    Callback = function(v) Config.FOV.Thickness = v end
})
FOVSect:AddSlider("FOV_OutlineThickness", {
    Text = "Circle Outline Thickness", Min = 1, Max = 10, Default = 3,
    Rounding = 1, Suffix = "px",
    Callback = function(v) Config.FOV.OutlineThickness = v end
})

local SeeThroughToggle = FOVSect:AddToggle("FOV_SeeThroughWall", {
    Text = "See Through Wall", Default = getgenv().SYNDX_PersistentToggles.SeeThroughWall or false,
    Callback = function(v) Config.FOV.SeeThroughWall = v end
})

SeeThroughToggle:AddKeyPicker("SeeThrough_Key", {
    Default = getgenv().SYNDX_PersistentBinds.SeeThrough_Key or "None",
    NoUI = false,
    Mode = "Toggle",
    Text = "See Through Wall",
    Callback = function(v)
        Config.FOV.SeeThroughWall = v
        if SeeThroughToggle then
            SeeThroughToggle:SetValue(v)
        end
    end
})

FOVSect2:AddToggle("FOV_Outline", {
    Text = "Circle Outline", Default = true,
    Callback = function(v) Config.FOV.Outline = v end
})
FOVSect2:AddToggle("FOV_Filled", {
    Text = "Circle Filled", Default = false,
    Callback = function(v) Config.FOV.Filled = v end
})
FOVSect2:AddSlider("FOV_FilledTrans", {
    Text = "Circle Filled Transparency", Min = 0.0, Max = 1.0, Default = 0.9,
    Rounding = 2, Suffix = "",
    Callback = function(v) Config.FOV.FilledTransparency = v end
})
FOVSect2:AddToggle("FOV_Snap", {
    Text = "FOV Snapline", Default = false,
    Callback = function(v) Config.FOV.Snapline = v end
}):AddColorPicker("FOV_SnapColor", {
    Default = Color3.fromRGB(255, 255, 255),
    Title = "Snap Color",
    Callback = function(v)
        Config.ESP.SnapColor = v
        if FOVSnapline then
            pcall(function() FOVSnapline.Color = v end)
        end
    end
})
FOVSect2:AddSlider("Snap_Thickness", {
    Text = "Snapline Thickness", Min = 1, Max = 10, Default = 1,
    Rounding = 1, Suffix = "px",
    Callback = function(v) Config.FOV.SnaplineThickness = v end
})
FOVSect2:AddToggle("Snap_Outline", {
    Text = "Snapline Outline", Default = true,
    Callback = function(v) Config.FOV.SnaplineOutline = v end
})
FOVSect2:AddSlider("Snap_OutlineThickness", {
    Text = "Snapline Outline Thickness", Min = 1, Max = 10, Default = 3,
    Rounding = 1, Suffix = "px",
    Callback = function(v) Config.FOV.SnaplineOutlineThickness = v end
})

local GunModSect = Tabs.Combat:AddRightGroupbox("Weapon Modifications")

GunModSect:AddLabel("⚠️ might get kick!")

GunModSect:AddToggle("GM_ForceAuto", {
    Text = "Force Auto", Default = false,
    Callback = function(v)
        Config.GunMod.ForceAuto = v
        GunMod.UpdateAll()
    end
})

GunModSect:AddToggle("GM_NoJam", {
    Text = "No Jam", Default = false,
    Callback = function(v)
        Config.GunMod.NoJam = v
        GunMod.UpdateAll()
    end
})

GunModSect:AddToggle("GM_InstantBullet", {
    Text = "<font color='#FFE500'>Instant Bullet</font> ⚠️", Default = false,
    Callback = function(v)
        Config.GunMod.InstantBullet = v
        GunMod.UpdateAll()
    end
})

GunModSect:AddToggle("GM_InstantReload", {
    Text = "<font color='#FFE500'>Instant Reload</font> ⚠️", Default = false,
    Callback = function(v)
        Config.GunMod.InstantReload = v
        GunMod.UpdateAll()
    end
})

GunModSect:AddToggle("GM_InstantEquip", {
    Text = "Instant Equip", Default = false,
    Callback = function(v)
        Config.GunMod.InstantEquip = v
        GunMod.UpdateAll()
    end
})

GunModSect:AddToggle("GM_FireRateEnabled", {
    Text = "<font color='#FFE500'>Modify Fire Rate</font> ⚠️", Default = false,
    Callback = function(v)
        Config.GunMod.FireRate.Enabled = v
        GunMod.UpdateAll()
    end
})

local FireRateSlider = GunModSect:AddSlider("GM_FireRateIncrease", {
    Text = "<font color='#FFE500'>Fire Rate Delay</font> ⚠️", Min = 1, Max = 100, Default = 50,
    Rounding = 0, Suffix = "%",
    Callback = function(v)
        Config.GunMod.FireRate.Increase = v
        GunMod.UpdateAll()
    end
})

GunModSect:AddLabel("💡 Rec: 60% - 80% (Lower delay = Faster firing speed)")

-- Find Fill frame of the slider to apply dynamic colors
local FireRateFill
for _, val in ipairs(debug.getupvalues(FireRateSlider.Display)) do
    if typeof(val) == "Instance" and val:IsA("Frame") then
        FireRateFill = val
        break
    end
end

if FireRateFill then
    local function updateSliderColor(v)
        local pct = (v - 1) / 99
        local yellow = Color3.fromRGB(255, 255, 0)
        local green = Color3.fromRGB(46, 204, 113)
        local customColor = yellow:Lerp(green, pct)
        FireRateFill.BackgroundColor3 = customColor
        if Library.Registry[FireRateFill] then
            Library.Registry[FireRateFill].BackgroundColor3 = function()
                return customColor
            end
        end
    end

    -- Update on slider callback/changed
    FireRateSlider:OnChanged(function(v)
        updateSliderColor(v)
        
        -- Dynamic recommendation text
        local speedText = "Safe"
        if v < 40 then
            speedText = "<font color='#FF3A3A'>Extreme</font> ⚠️"
        elseif v < 60 then
            speedText = "<font color='#FFE500'>Fast</font> ⚠️"
        elseif v <= 80 then
            speedText = "<font color='#00FF80'>Recommended</font>"
        else
            speedText = "<font color='#00FF00'>Slower (Safe)</font>"
        end
        FireRateSlider:SetText("<font color='#FFE500'>Fire Rate Delay</font>: " .. speedText)
    end)

    -- Wrap UpdateColors to maintain our custom color behavior
    local oldUpdateColors = FireRateSlider.UpdateColors
    FireRateSlider.UpdateColors = function(self)
        oldUpdateColors(self)
        if not self.Disabled then
            updateSliderColor(self.Value)
        end
    end

    -- Initial color application
    updateSliderColor(FireRateSlider.Value)
    -- Trigger OnChanged to set the initial text
    if FireRateSlider.Changed then
        FireRateSlider.Changed(FireRateSlider.Value)
    end
end

-- ui: visuals tab
local ESPToggle = Tabs.Visuals:AddLeftGroupbox("ESP Toggles")
local ESPColors = Tabs.Visuals:AddRightGroupbox("ESP Settings")

ESPToggle:AddToggle("ESP_On", {
    Text = "ESP Enabled", Default = true,
    Callback = function(v) MiscOptions["Enabled"]=v; Esp.RefreshElements("Enabled",v) end
})
ESPToggle:AddToggle("ESP_Box", {
    Text = "Boxes", Default = true,
    Callback = function(v) MiscOptions["Boxes"]=v; Esp.RefreshElements("Boxes",v) end
})
ESPToggle:AddDropdown("ESP_BoxType", {
    Text = "Box Type", Values = {"Normal","Corner"}, Default = 1, Multi = false,
    Callback = function(v) MiscOptions["BoxType"]=v; Esp.RefreshElements("BoxType",v) end
})
ESPToggle:AddToggle("ESP_Fill", {
    Text = "Filled Boxes", Default = false,
    Callback = function(v) MiscOptions["Box Fill"]=v; Esp.RefreshElements("Box Fill",v) end
})
ESPToggle:AddToggle("ESP_Name", {
    Text = "Names", Default = true,
    Callback = function(v) MiscOptions["Name_Text"]=v; Esp.RefreshElements("Name_Text",v) end
})
ESPToggle:AddToggle("ESP_Dist", {
    Text = "Distance", Default = true,
    Callback = function(v) MiscOptions["Distance_Text"]=v; Esp.RefreshElements("Distance_Text",v) end
})
ESPToggle:AddToggle("ESP_Weap", {
    Text = "Weapon", Default = true,
    Callback = function(v) MiscOptions["Weapon_Text"]=v; Esp.RefreshElements("Weapon_Text",v) end
})
ESPColors:AddToggle("ESP_Health", {
    Text = "Healthbar", Default = true,
    Callback = function(v) MiscOptions["Healthbar"]=v; Esp.RefreshElements("Healthbar",v) end
})
ESPColors:AddDropdown("ESP_HPPos", {
    Text = "Healthbar Position", Values = {"Left","Right","Top","Bottom"}, Default = 1, Multi = false,
    Callback = function(v) MiscOptions["Healthbar_Position"]=v; Esp.RefreshElements("Healthbar_Position",v) end
})
ESPColors:AddLabel("Box Color 1"):AddColorPicker("ESP_C1", {
    Default = Color3.fromRGB(255,255,255), Title = "Box Color 1",
    Callback = function(v)
        local t = {Color=v, Transparency=0}
        MiscOptions["Box Gradient 1"]=t; Esp.RefreshElements("Box Gradient 1",t)
    end
})
ESPColors:AddLabel("Box Color 2"):AddColorPicker("ESP_C2", {
    Default = Color3.fromRGB(16,66,150), Title = "Box Color 2",
    Callback = function(v)
        local t = {Color=v, Transparency=0}
        MiscOptions["Box Gradient 2"]=t; Esp.RefreshElements("Box Gradient 2",t)
    end
})
ESPColors:AddLabel("Name Color"):AddColorPicker("ESP_CName", {
    Default = Color3.fromRGB(255,255,255), Title = "Name Color",
    Callback = function(v)
        local t = {Color=v}
        MiscOptions["Name_Text_Color"]=t; Esp.RefreshElements("Name_Text_Color",t)
    end
})
ESPColors:AddLabel("Distance Color"):AddColorPicker("ESP_CDist", {
    Default = Color3.fromRGB(255,255,255), Title = "Distance Color",
    Callback = function(v)
        local t = {Color=v}
        MiscOptions["Distance_Text_Color"]=t; Esp.RefreshElements("Distance_Text_Color",t)
    end
})
ESPColors:AddLabel("Weapon Color"):AddColorPicker("ESP_CWeap", {
    Default = Color3.fromRGB(255,255,255), Title = "Weapon Color",
    Callback = function(v)
        local t = {Color=v}
        MiscOptions["Weapon_Text_Color"]=t; Esp.RefreshElements("Weapon_Text_Color",t)
    end
})
ESPColors:AddDropdown("ESP_Font", {
    Text = "ESP Font",
    Values = {"Verdana","Tahoma","Tahoma Bold","ProggyClean","ProggyTiny","SmallestPixel","Minecraftia","RobotoMono"},
    Default = 8, Multi = false,
    Callback = function(v)
        for _,k in ipairs({"Name_Text_Font","Distance_Text_Font","Weapon_Text_Font","Healthbar_Font"}) do
            MiscOptions[k]=v; Esp.RefreshElements(k,v)
        end
    end
})
ESPColors:AddSlider("ESP_TextSize", {
    Text = "Text Size", Min = 8, Max = 20, Default = 11, Rounding = 0, Suffix = "px",
    Callback = function(v)
        for _,k in ipairs({"Name_Text_Size","Distance_Text_Size","Weapon_Text_Size"}) do
            MiscOptions[k]=v; Esp.RefreshElements(k,v)
        end
    end
})
ESPColors:AddSlider("ESP_RenderDist", {
    Text = "Render Distance", Min = 50, Max = 2000, Default = 2000, Rounding = 0, Suffix = "m",
    Callback = function(v) MiscOptions["Render_Distance"]=v end
})

-- ui: misc tab
local MovementSect = Tabs.Misc:AddLeftGroupbox("Movement Utilities")
local BlinkSect = Tabs.Misc:AddRightGroupbox("Blink TP")

MovementSect:AddToggle("Stamina_On", {
    Text = "Infinite Stamina", Default = getgenv().SYNDX_PersistentToggles.InfiniteStamina or false,
    Callback = function(v)
        Config.Misc.InfiniteStamina = v
        SetInfiniteStamina(v)
    end
})

MovementSect:AddToggle("Speed_On", {
    Text = "Speed Boost", Default = getgenv().SYNDX_PersistentToggles.SpeedBoost or false,
    Callback = function(v)
        Config.Misc.SpeedBoost = v
        SetSpeedBoost(v)
    end
})

MovementSect:AddSlider("Speed_Value", {
    Text = "Speed Value", Min = 0.1, Max = 1.5, Default = 0.5,
    Rounding = 1, Suffix = " studs",
    Callback = function(v)
        Config.Misc.SpeedValue = v
    end
})

local NoclipToggle = MovementSect:AddToggle("Noclip_On", {
    Text = "Noclip", Default = getgenv().SYNDX_PersistentToggles.Noclip or false,
    Callback = function(v)
        Config.Misc.Noclip = v
        SetNoclip(v)
    end
})

NoclipToggle:AddKeyPicker("Noclip_Key", {
    Default = getgenv().SYNDX_PersistentBinds.Noclip_Key or "X",
    SyncToggleState = true,
    Mode = "Toggle",
    Text = "Noclip",
    NoUI = false,
})

MovementSect:AddToggle("InstantInteract_On", {
    Text = "Instant Interact", Default = false,
    Callback = function(v)
        Config.Misc.InstantInteract = v
    end
})

BlinkSect:AddToggle("Blink_On", {
    Text = "Blink Enabled", Default = false,
    Callback = function(v) Config.Misc.BlinkEnabled = v end
})

local BlinkKey = BlinkSect:AddLabel("Blink Bind"):AddKeyPicker("Blink_Key", {
    Default = getgenv().SYNDX_PersistentBinds.Blink_Key or "F",
    SyncToggleState = false,
    Mode = "Press",
    Text = "Blink",
    NoUI = false,
    Callback = function()
        DoBlink()
    end
})

BlinkSect:AddButton({
    Text = "Blink Now",
    Func = function() DoBlink() end,
    DoubleClick = false
})

-- ui: vehicle fly tab
local VFlySect  = Tabs.VehicleFly:AddLeftGroupbox("Controls")

VFlySect:AddToggle("VF_On", {
    Text = "Vehicle Fly", Default = false,
    Callback = function(v)
        Config.Misc.VehicleFly = v
        if v then StartVehicleFly() else StopVehicleFly() end
    end
})
VFlySect:AddSlider("VF_Speed", {
    Text = "Fly Speed", Min = 1, Max = 20, Default = 1, Rounding = 0,
    Callback = function(v) Config.Misc.VehicleFlySpeed = v end
})
VFlySect:AddLabel("WASD + Q (down) / E (up) while seated")

-- ui: whitelist tab
local WLAddSect = Tabs.Whitelist:AddLeftGroupbox("Add Player")
local WLRemSect = Tabs.Whitelist:AddRightGroupbox("Remove Player")
local WL_AddSel, WL_RemSel = nil, nil

local function GetOnlineNames()
    local t = {}
    for _, p in ipairs(Players:GetPlayers()) do
        if p == LocalPlayer then continue end
        if table.find(Config.Whitelist, p.Name) then continue end
        table.insert(t, p.Name)
    end
    return #t > 0 and t or {"(no players)"}
end

local WLListLabel = WLRemSect:AddLabel("Whitelisted: (kosong)")

local function UpdateWhitelistLabel()
    pcall(function()
        if #Config.Whitelist == 0 then
            WLListLabel:SetText("Whitelisted: (kosong)")
        else
            WLListLabel:SetText("Whitelisted: " .. table.concat(Config.Whitelist, ", "))
        end
    end)
end

local WLAddDropdown, WLRemDropdown

local function UpdateWhitelistDropdowns()
    WL_AddSel = nil
    WL_RemSel = nil
    pcall(function()
        if WLAddDropdown then WLAddDropdown:SetValues(GetOnlineNames()) end
        if WLRemDropdown then
            local remItems = #Config.Whitelist > 0 and Config.Whitelist or {"(empty)"}
            WLRemDropdown:SetValues(remItems)
        end
    end)
    UpdateWhitelistLabel()
end

Connect(Players.PlayerAdded, function()
    task.wait(0.5)
    pcall(UpdateWhitelistDropdowns)
end)
Connect(Players.PlayerRemoving, function()
    task.wait(0.5)
    pcall(UpdateWhitelistDropdowns)
end)

WLAddDropdown = WLAddSect:AddDropdown("WL_AddDrop", {
    Text = "Select Player",
    Values = GetOnlineNames(),
    Default = 1, Multi = false,
    Callback = function(v) if v ~= "(no players)" then WL_AddSel = v end end
})

WLAddSect:AddButton({
    Text = "Add to Whitelist",
    Func = function()
        if not WL_AddSel then Library:Notify("Pilih player dulu.", 3); return end
        if not table.find(Config.Whitelist, WL_AddSel) then
            table.insert(Config.Whitelist, WL_AddSel)
            Library:Notify("Added: " .. WL_AddSel, 3)
            pcall(UpdateWhitelistDropdowns)
        end
        WL_AddSel = nil
    end
})

WLRemDropdown = WLRemSect:AddDropdown("WL_RemDrop", {
    Text = "Select Player",
    Values = #Config.Whitelist > 0 and Config.Whitelist or {"(empty)"},
    Default = 1, Multi = false,
    Callback = function(v) if v ~= "(empty)" then WL_RemSel = v end end
})

WLRemSect:AddButton({
    Text = "Remove",
    Func = function()
        if not WL_RemSel then Library:Notify("Pilih player dulu.", 3); return end
        local i = table.find(Config.Whitelist, WL_RemSel)
        if i then
            table.remove(Config.Whitelist, i)
            Library:Notify("Removed: " .. WL_RemSel, 3)
            pcall(UpdateWhitelistDropdowns)
        end
        WL_RemSel = nil
    end
})

WLRemSect:AddButton({
    Text = "Clear All",
    Func = function()
        table.clear(Config.Whitelist)
        Library:Notify("Cleared.", 3)
        pcall(UpdateWhitelistDropdowns)
    end
})

pcall(UpdateWhitelistLabel)

-- ui: settings tab
local MenuGroup = Tabs.Settings:AddLeftGroupbox("Menu")
MenuGroup:AddButton({
    Text = "Unload",
    Func = function()
        if getgenv().SYNDX_Unload then
            getgenv().SYNDX_Unload()
        end
    end
})
MenuGroup:AddLabel("Menu bind"):AddKeyPicker("MenuKeybind", { Default = "End", NoUI = true, Text = "Menu keybind" })
Library.ToggleKeybind = Options.MenuKeybind

ThemeManager:SetLibrary(Library)
SaveManager:SetLibrary(Library)
SaveManager:IgnoreThemeSettings()
SaveManager:SetIgnoreIndexes({ "MenuKeybind" })

ThemeManager:SetFolder("SYNDX")
SaveManager:SetFolder("SYNDX/Configs")

SaveManager:BuildConfigSection(Tabs.Settings)
ThemeManager:ApplyToTab(Tabs.Settings)

-- MOBILE UI TOGGLE
local MobileToggleGui = Instance.new("ScreenGui")
MobileToggleGui.Name = "SYNDX_MobileToggle"
MobileToggleGui.ResetOnSpawn = false
MobileToggleGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
MobileToggleGui.Parent = (gethui and gethui()) or LocalPlayer:WaitForChild("PlayerGui")
local MobileBtn = Instance.new("ImageButton")
MobileBtn.Name = "ToggleBtn"
MobileBtn.Size = UDim2.new(0, 50, 0, 50)
MobileBtn.Position = UDim2.new(0, 10, 0, 10)
MobileBtn.BackgroundColor3 = Color3.fromRGB(20, 10, 35)
MobileBtn.BorderSizePixel = 0
MobileBtn.Parent = MobileToggleGui

loader:ApplyTo(MobileBtn, "asset1.png")
Instance.new("UICorner", MobileBtn).CornerRadius = UDim.new(0, 10)
local stroke = Instance.new("UIStroke", MobileBtn)
stroke.Color = Color3.fromRGB(140, 82, 255)
stroke.Thickness = 1.5

-- Toggle UI on click
MobileBtn.MouseButton1Click:Connect(function()
    Library:Toggle()
end)

-- Make Button Draggable
local dragging, dragInput, dragStart, startPos
MobileBtn.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        dragging = true
        dragStart = input.Position
        startPos = MobileBtn.Position
        
        input.Changed:Connect(function()
            if input.UserInputState == Enum.UserInputState.End then
                dragging = false
            end
        end)
    end
end)

MobileBtn.InputChanged:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
        dragInput = input
    end
end)

Connect(UserInputService.InputChanged, function(input)
    if input == dragInput and dragging then
        local delta = input.Position - dragStart
        MobileBtn.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
    end
end)

MenuGroup:AddToggle("ShowMobileBtn", {
    Text = "Show Mobile Toggle",
    Default = true,
    Callback = function(v)
        MobileToggleGui.Enabled = v
    end
})

MenuGroup:AddToggle("ShowMobileKeybinds", {
    Text = "Show Mobile Keybinds",
    Default = Library.IsMobile or false,
    Callback = function(v)
        if v then CreateMobileKeybindsPad() else DestroyMobileKeybindsPad() end
    end
})

-- main
SA:SetEnabled(Config.SilentAim.Enabled)
SA:Install()

-- Set up gun mods initial connection
Connect(LocalPlayer.CharacterAdded, GunMod.SetUp)
if LocalPlayer.Character then
    task.spawn(function() GunMod.SetUp(LocalPlayer.Character) end)
end

-- Initialize Movement states
SetInfiniteStamina(Config.Misc.InfiniteStamina)
SetSpeedBoost(Config.Misc.SpeedBoost)
SetNoclip(Config.Misc.Noclip)

-- Set up instant interact hook
local ProximityPromptService = game:GetService("ProximityPromptService")
Connect(ProximityPromptService.PromptButtonHoldBegan, function(Prompt, Player)
    if Player == LocalPlayer and Prompt and Prompt.HoldDuration ~= 0 and Config.Misc.InstantInteract then
        if fireproximityprompt then
            fireproximityprompt(Prompt)
        else
            local oldHold = Prompt.HoldDuration
            Prompt.HoldDuration = 0
            Prompt:InputHoldBegin()
            task.wait(0.05)
            Prompt:InputHoldEnd()
            Prompt.HoldDuration = oldHold
        end
    end
end)

-- Apply default theme Mint if no autoload exists
pcall(function()
    ThemeManager:ApplyTheme("Mint")
end)

SaveManager:LoadAutoloadConfig()

-- Register unload handler
getgenv().SYNDX_Unload = function()
    -- Save keybinds before unloading
    if Options then
        if Options.Blink_Key then
            getgenv().SYNDX_PersistentBinds.Blink_Key = Options.Blink_Key.Value
        end
        if Options.MenuKeybind then
            getgenv().SYNDX_PersistentBinds.MenuKeybind = Options.MenuKeybind.Value
        end
        if Options.Noclip_Key then
            getgenv().SYNDX_PersistentBinds.Noclip_Key = Options.Noclip_Key.Value
        end
        if Options.SeeThrough_Key then
            getgenv().SYNDX_PersistentBinds.SeeThrough_Key = Options.SeeThrough_Key.Value
        end
    end
    -- Save toggle states
    if Toggles then
        if Toggles.Stamina_On then
            getgenv().SYNDX_PersistentToggles.InfiniteStamina = Toggles.Stamina_On.Value
        end
        if Toggles.Speed_On then
            getgenv().SYNDX_PersistentToggles.SpeedBoost = Toggles.Speed_On.Value
        end
        if Toggles.Noclip_On then
            getgenv().SYNDX_PersistentToggles.Noclip = Toggles.Noclip_On.Value
        end
        if Toggles.FOV_SeeThroughWall then
            getgenv().SYNDX_PersistentToggles.SeeThroughWall = Toggles.FOV_SeeThroughWall.Value
        end
    end

    -- 1. Unload SilentAim
    if SA then
        pcall(function() SA:Unload() end)
    end

    if getgenv().SYNDX_Highlight then
        pcall(function() getgenv().SYNDX_Highlight:Destroy() end)
        getgenv().SYNDX_Highlight = nil
    end

    -- 2. Stop/Unload Noclip and Stamina
    pcall(function() SetNoclip(false) end)
    pcall(function() SetInfiniteStamina(false) end)
    pcall(function() SetSpeedBoost(false) end)

    -- 3. Stop VehicleFly
    pcall(function() StopVehicleFly() end)

    -- 4. Unload ESP
    if getgenv().Esp and typeof(getgenv().Esp.Unload) == "function" then
        pcall(getgenv().Esp.Unload)
    end

    -- 5. Disconnect tracked connections
    for _, conn in ipairs(Connections) do
        pcall(function() conn:Disconnect() end)
    end
    table.clear(Connections)

    -- 6. Remove drawings
    if getgenv().SYNDX_FOVCircleOutline then pcall(function() getgenv().SYNDX_FOVCircleOutline:Remove() end); getgenv().SYNDX_FOVCircleOutline = nil end
    if getgenv().SYNDX_FOVCircle then pcall(function() getgenv().SYNDX_FOVCircle:Remove() end); getgenv().SYNDX_FOVCircle = nil end
    if getgenv().SYNDX_FOVCircleFill then pcall(function() getgenv().SYNDX_FOVCircleFill:Remove() end); getgenv().SYNDX_FOVCircleFill = nil end
    if getgenv().SYNDX_FOVSnaplineOutline then pcall(function() getgenv().SYNDX_FOVSnaplineOutline:Remove() end); getgenv().SYNDX_FOVSnaplineOutline = nil end
    if getgenv().SYNDX_FOVSnapline then pcall(function() getgenv().SYNDX_FOVSnapline:Remove() end); getgenv().SYNDX_FOVSnapline = nil end
    if getgenv().SilentAimTargetDraw then pcall(function() getgenv().SilentAimTargetDraw:Remove() end); getgenv().SilentAimTargetDraw = nil end

    -- 7. Destroy Mobile UI Toggle
    local oldMobile = (gethui and gethui():FindFirstChild("SYNDX_MobileToggle")) or (LocalPlayer:FindFirstChild("PlayerGui") and LocalPlayer.PlayerGui:FindFirstChild("SYNDX_MobileToggle"))
    if oldMobile then
        pcall(function() oldMobile:Destroy() end)
    end

    -- Destroy Mobile Keybinds Pad
    pcall(function() DestroyMobileKeybindsPad() end)

    -- 8. Unload Library GUI
    if Library and typeof(Library.Unload) == "function" then
        pcall(Library.Unload)
    end
end

print("SYNDX loaded")
