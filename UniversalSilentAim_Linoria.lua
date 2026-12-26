--[[
    Universal Silent Aim - Linoria UI build
    Self-contained Luau. Loads Linoria/Library.lua from this repository.

    Uses the shared game metatable:
      __namecall -> workspace:Raycast / FindPartOnRay*
      __index    -> Mouse.Target / Mouse.Hit / Mouse.UnitRay

    Default aim bind: RightAlt
    Menu bind: End
]]

local Configuration = {
    Aiming = {
        Enabled = true,
        SilentAimMethod = "Raycast",
        TargetPart = "Head",
    },
    FOV = {
        ShowCircle = true,
        Radius = 130,
    },
}

-- // Tear down the previous Linoria instance and its global signals
if getgenv().UniversalSilentAimCleanup then
    pcall(getgenv().UniversalSilentAimCleanup)
    getgenv().UniversalSilentAimCleanup = nil
end

-- // Clear any UI left by an older run
for _, gui in ipairs(game:GetService("CoreGui"):GetChildren()) do
    if gui:IsA("ScreenGui") then
        local isOurs = gui:GetAttribute("UniversalSilentAimUI")
        if not isOurs then
            for _, descendant in ipairs(gui:GetDescendants()) do
                if descendant:IsA("TextLabel") and descendant.Text == "Universal Silent Aim" then
                    isOurs = true
                    break
                end
            end
        end
        if isOurs then
            pcall(function()
                gui:Destroy()
            end)
        end
    end
end

local Library = loadstring(game:HttpGet("https://raw.githubusercontent.com/IsItMerci/universal-silent-aim/main/Linoria/Library.lua"))()
Library.ScreenGui:SetAttribute("UniversalSilentAimUI", true)
Library.Font = Enum.Font.Gotham
getgenv().UniversalSilentAimCleanup = function()
    Library:Unload()
end

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local HttpService = game:GetService("HttpService")

local Camera = workspace.CurrentCamera
local LocalPlayer = Players.LocalPlayer
local Mouse = LocalPlayer:GetMouse()

local ValidTargetParts = { "Head", "HumanoidRootPart" }

local ExpectedArguments = {
    Raycast = {
        ArgCountRequired = 3,
        Args = { "Instance", "Vector3", "Vector3", "RaycastParams" },
    },
    FindPartOnRay = {
        ArgCountRequired = 2,
        Args = { "Instance", "Ray", "Instance", "boolean", "boolean" },
    },
    FindPartOnRayWithIgnoreList = {
        ArgCountRequired = 3,
        Args = { "Instance", "Ray", "table", "boolean", "boolean" },
    },
    FindPartOnRayWithWhitelist = {
        ArgCountRequired = 3,
        Args = { "Instance", "Ray", "table", "boolean" },
    },
}

-- // Config persistence
local ConfigFolder = "UniversalSilentAim"
local ConfigFile = ConfigFolder .. "/" .. tostring(game.PlaceId) .. ".json"

local function saveConfig()
    if typeof(writefile) ~= "function" then
        return
    end
    if typeof(isfolder) == "function" and not isfolder(ConfigFolder) then
        makefolder(ConfigFolder)
    end
    local data = {
        Aiming = {
            Enabled = Configuration.Aiming.Enabled,
            SilentAimMethod = Configuration.Aiming.SilentAimMethod,
            TargetPart = Configuration.Aiming.TargetPart,
        },
        FOV = {
            ShowCircle = Configuration.FOV.ShowCircle,
            Radius = Configuration.FOV.Radius,
        },
    }
    local ok, encoded = pcall(function()
        return HttpService:JSONEncode(data)
    end)
    if ok then
        pcall(writefile, ConfigFile, encoded)
    end
end

local function loadConfig()
    if typeof(readfile) ~= "function" then
        return
    end
    local ok, contents = pcall(readfile, ConfigFile)
    if not ok then
        return
    end
    local decodedOk, data = pcall(function()
        return HttpService:JSONDecode(contents)
    end)
    if not decodedOk or typeof(data) ~= "table" then
        return
    end
    for sectionName, section in pairs(data) do
        if typeof(section) == "table" and typeof(Configuration[sectionName]) == "table" then
            for key, value in pairs(section) do
                local current = Configuration[sectionName][key]
                if current ~= nil and typeof(value) == typeof(current) then
                    Configuration[sectionName][key] = value
                end
            end
        end
    end
    Configuration.FOV.Radius = math.clamp(Configuration.FOV.Radius, 60, 250)
end

loadConfig()

-- // Helpers
local function validateArguments(args, aimMethod)
    local spec = ExpectedArguments[aimMethod]
    if not spec or #args < spec.ArgCountRequired then
        return false
    end
    local matches = 0
    for position, argument in ipairs(args) do
        if typeof(argument) == spec.Args[position] then
            matches += 1
        end
    end
    return matches >= spec.ArgCountRequired
end

local function getMousePosition()
    local inset = GuiService:GetGuiInset()
    return Vector2.new(Mouse.X, Mouse.Y + inset.Y)
end

local function getClosestPart()
    local mousePosition = getMousePosition()
    local closestPart, closestDistance = nil, Configuration.FOV.Radius

    for _, player in ipairs(Players:GetPlayers()) do
        if player == LocalPlayer then
            continue
        end

        local character = player.Character
        if not character then
            continue
        end

        local humanoid = character:FindFirstChildOfClass("Humanoid")
        if not humanoid or humanoid.Health <= 0 then
            continue
        end

        local rootPart = character:FindFirstChild("HumanoidRootPart")
        if not rootPart then
            continue
        end

        local screenPosition, onScreen = Camera:WorldToViewportPoint(rootPart.Position)
        if not onScreen then
            continue
        end

        local distance = (mousePosition - Vector2.new(screenPosition.X, screenPosition.Y)).Magnitude
        if distance <= closestDistance then
            closestDistance = distance
            local chosenPart = Configuration.Aiming.TargetPart
            if chosenPart == "Random" then
                chosenPart = ValidTargetParts[math.random(1, #ValidTargetParts)]
            end
            closestPart = character:FindFirstChild(chosenPart) or rootPart
        end
    end

    return closestPart
end

-- // One target lookup per frame
local frameCounter = 0
RunService.RenderStepped:Connect(function()
    frameCounter += 1
end)

local cachedFrame, cachedPart = -1, nil
local function selectedPart()
    if cachedFrame == frameCounter then
        return cachedPart
    end
    cachedFrame = frameCounter
    cachedPart = getClosestPart()
    return cachedPart
end

-- // Visuals: rotating, gently pulsing ring of dots
local DotCount = 32
local DotSize = 2.5
local SpinSpeed = 1.7
local PulseAmplitude = 2
local PulseSpeed = 3.6
local RingColor = Library.AccentColor

local dots = {}
if Drawing then
    for index = 1, DotCount do
        local dot = Drawing.new("Circle")
        dot.Radius = DotSize
        dot.NumSides = 12
        dot.Filled = true
        dot.Thickness = 0
        dot.Visible = false
        dot.ZIndex = 999
        dot.Color = RingColor
        dots[index] = dot
    end
end

RunService.RenderStepped:Connect(function()
    local ringRadius = Configuration.FOV.Radius
    if #dots == 0 or not Configuration.FOV.ShowCircle then
        for _, dot in ipairs(dots) do
            dot.Visible = false
        end
        return
    end

    local mousePosition = getMousePosition()
    local now = tick()
    local spin = now * SpinSpeed

    for index, dot in ipairs(dots) do
        local angle = spin + (index / DotCount) * (math.pi * 2)
        local wave = math.sin(now * PulseSpeed + index * 0.4) * PulseAmplitude
        local distance = ringRadius + wave
        dot.Position = mousePosition + Vector2.new(math.cos(angle), math.sin(angle)) * distance
        dot.Visible = true
    end
end)

-- // UI (compact, two tabs)
local Window = Library:CreateWindow({
    Title = "Universal Silent Aim",
    Center = true,
    AutoShow = true,
    TabPadding = 8,
    MenuFadeTime = 0.15,
    Size = UDim2.fromOffset(440, 330),
})

local Tabs = {
    General = Window:AddTab("General"),
    Settings = Window:AddTab("Settings"),
}

local GeneralLeft = Tabs.General:AddLeftGroupbox("Silent Aim")
local GeneralRight = Tabs.General:AddRightGroupbox("FOV")
local SettingsLeft = Tabs.Settings:AddLeftGroupbox("Menu")

GeneralLeft:AddToggle("Enabled", {
    Text = "Enabled",
    Default = Configuration.Aiming.Enabled,
}):AddKeyPicker("AimKeybind", {
    Default = "RightAlt",
    SyncToggleState = true,
    Mode = "Toggle",
    Text = "Silent aim",
})

GeneralLeft:AddDropdown("SilentAimMethod", {
    Text = "Aim method",
    Values = { "Raycast", "FindPartOnRay", "FindPartOnRayWithIgnoreList", "FindPartOnRayWithWhitelist", "Mouse" },
    Default = Configuration.Aiming.SilentAimMethod,
})

GeneralLeft:AddDropdown("TargetPart", {
    Text = "Target part",
    Values = { "Head", "HumanoidRootPart", "Random" },
    Default = Configuration.Aiming.TargetPart,
})

GeneralRight:AddToggle("ShowCircle", {
    Text = "Show circle",
    Default = Configuration.FOV.ShowCircle,
})

GeneralRight:AddSlider("Radius", {
    Text = "Radius",
    Default = Configuration.FOV.Radius,
    Min = 60,
    Max = 250,
    Rounding = 0,
    Compact = true,
})

SettingsLeft:AddLabel("Menu bind"):AddKeyPicker("MenuKeybind", {
    Default = "End",
    NoUI = true,
    Text = "Menu keybind",
})

local ThemeOrder = { "Modern Dark", "Default", "BBot", "Fatality", "Jester", "Mint", "Tokyo Night", "Ubuntu", "Quartz" }
local ThemePalettes = {
    ["Modern Dark"] = { FontColor = "f5f6f8", MainColor = "191b21", AccentColor = "ffffff", BackgroundColor = "0f1014", OutlineColor = "31343f" },
    Default     = { FontColor = "ffffff", MainColor = "1c1c1c", AccentColor = "0055ff", BackgroundColor = "141414", OutlineColor = "323232" },
    BBot        = { FontColor = "ffffff", MainColor = "1e1e1e", AccentColor = "7e48a3", BackgroundColor = "232323", OutlineColor = "141414" },
    Fatality    = { FontColor = "ffffff", MainColor = "1e1842", AccentColor = "c50754", BackgroundColor = "191335", OutlineColor = "3c355d" },
    Jester      = { FontColor = "ffffff", MainColor = "242424", AccentColor = "db4467", BackgroundColor = "1c1c1c", OutlineColor = "373737" },
    Mint        = { FontColor = "ffffff", MainColor = "242424", AccentColor = "3db488", BackgroundColor = "1c1c1c", OutlineColor = "373737" },
    ["Tokyo Night"] = { FontColor = "ffffff", MainColor = "191925", AccentColor = "6759b3", BackgroundColor = "16161f", OutlineColor = "323232" },
    Ubuntu      = { FontColor = "ffffff", MainColor = "3e3e3e", AccentColor = "e2581e", BackgroundColor = "323232", OutlineColor = "191919" },
    Quartz      = { FontColor = "ffffff", MainColor = "232330", AccentColor = "426e87", BackgroundColor = "1d1b26", OutlineColor = "27232f" },
}

local function applyTheme(name)
    local palette = ThemePalettes[name]
    if not palette then
        return
    end
    for key, hex in pairs(palette) do
        Library[key] = Color3.fromHex(hex)
    end
    Library.AccentColorDark = Library:GetDarkerColor(Library.AccentColor)
    RingColor = Library.AccentColor
    for _, dot in ipairs(dots) do
        dot.Color = RingColor
    end
    Library:UpdateColorsUsingRegistry()
end

SettingsLeft:AddDropdown("Themes", {
    Text = "Themes",
    Values = ThemeOrder,
    Default = "Modern Dark",
})

-- // Modern rounded corners, clean typography, tuned slider and tabs
local function findSliderOuter(instance)
    local current = instance
    for _ = 1, 4 do
        if not current or not current:IsA("Frame") then
            return nil
        end
        if current.Size == UDim2.new(1, -4, 0, 13)
            or current.Size == UDim2.new(1, -4, 0, 18)
        then
            return current
        end
        current = current.Parent
    end
    return nil
end

local function styleSlider(outer)
    outer.Size = UDim2.new(1, -4, 0, 18)
    outer.BorderSizePixel = 0

    local inner = outer:FindFirstChildOfClass("Frame")
    local fill = inner and inner:FindFirstChildOfClass("Frame")
    local borderPatch = fill and fill:FindFirstChildOfClass("Frame")

    if borderPatch then
        borderPatch.BackgroundTransparency = 1
        local patchCorner = borderPatch:FindFirstChildOfClass("UICorner")
        if patchCorner then
            patchCorner:Destroy()
        end
    end

    for _, frame in ipairs({ outer, inner, fill }) do
        if frame then
            frame.BorderSizePixel = 0
            local corner = frame:FindFirstChildOfClass("UICorner")
            if not corner then
                corner = Instance.new("UICorner")
                corner.Parent = frame
            end
            corner.CornerRadius = UDim.new(0, 9)
            if frame ~= outer then
                local stroke = frame:FindFirstChildOfClass("UIStroke")
                if stroke then
                    stroke:Destroy()
                end
            end
        end
    end
end

local function applyModern(instance)
    if not instance:IsA("GuiObject") then
        return
    end

    local sliderOuter = findSliderOuter(instance)
    if sliderOuter then
        styleSlider(sliderOuter)
        return
    end

    -- // Keep the tab-to-content bridge square
    if instance:IsA("Frame")
        and instance.Size == UDim2.new(1, 0, 0, 1)
        and instance.Position == UDim2.new(0, 0, 1, 0)
    then
        return
    end

    if instance:IsA("TextObject") then
        instance.TextStrokeTransparency = 1
    end

    if instance:IsA("Frame") or instance:IsA("TextButton") or instance:IsA("TextBox") then
        instance.BorderSizePixel = 0

        if not instance:FindFirstChildOfClass("UICorner") then
            local radius = 5
            if instance.Parent == Library.ScreenGui then
                radius = 10
            elseif instance.AbsoluteSize.Y >= 30 then
                radius = 7
            end

            local corner = Instance.new("UICorner")
            corner.CornerRadius = UDim.new(0, radius)
            corner.Parent = instance
        end
    end

    if instance:IsA("Frame")
        and instance.BorderMode == Enum.BorderMode.Inset
        and not instance:FindFirstChildOfClass("UIStroke")
    then
        local stroke = Instance.new("UIStroke")
        stroke.Thickness = 1
        stroke.Color = Library.OutlineColor
        stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
        stroke.Parent = instance
        Library:AddToRegistry(stroke, { Color = "OutlineColor" })
    end
end

local function styleTabs()
    local tabLayout
    for _, descendant in ipairs(Library.ScreenGui:GetDescendants()) do
        if descendant:IsA("UIListLayout")
            and descendant.FillDirection == Enum.FillDirection.Horizontal
        then
            tabLayout = descendant
            break
        end
    end
    if not tabLayout then
        return
    end

    local tabArea = tabLayout.Parent
    tabLayout.Padding = UDim.new(0, 8)

    for _, tabButton in ipairs(tabArea:GetChildren()) do
        if tabButton:IsA("Frame") then
            local corner = tabButton:FindFirstChildOfClass("UICorner")
            if corner then
                corner.CornerRadius = UDim.new(0, 7)
            end

            local stroke = tabButton:FindFirstChildOfClass("UIStroke")
            if not stroke then
                stroke = Instance.new("UIStroke")
                stroke.Thickness = 1
                stroke.Color = Library.OutlineColor
                stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
                stroke.Parent = tabButton
                Library:AddToRegistry(stroke, { Color = "OutlineColor" })
            end

            local blocker
            for _, child in ipairs(tabButton:GetChildren()) do
                if child:IsA("Frame") and child.Name ~= "BottomPatch" then
                    local childCorner = child:FindFirstChildOfClass("UICorner")
                    if childCorner then
                        childCorner:Destroy()
                    end
                    local childStroke = child:FindFirstChildOfClass("UIStroke")
                    if childStroke then
                        childStroke:Destroy()
                    end
                    if child.Size == UDim2.new(1, 0, 0, 1)
                        and child.Position == UDim2.new(0, 0, 1, 0)
                    then
                        blocker = child
                        blocker.Size = UDim2.new(1, 0, 0, 4)
                    end
                end
            end

            -- // Active tab squares off its bottom edge and joins the section
            local bottomPatch = tabButton:FindFirstChild("BottomPatch")
            if not bottomPatch then
                bottomPatch = Instance.new("Frame")
                bottomPatch.Name = "BottomPatch"
                bottomPatch.BorderSizePixel = 0
                bottomPatch.Size = UDim2.new(1, 2, 0, 7)
                bottomPatch.Position = UDim2.new(0, -1, 1, -7)
                bottomPatch.ZIndex = 2
                bottomPatch.BackgroundColor3 = tabButton.BackgroundColor3
                bottomPatch.Visible = false
                bottomPatch.Parent = tabButton
                tabButton:GetPropertyChangedSignal("BackgroundColor3"):Connect(function()
                    bottomPatch.BackgroundColor3 = tabButton.BackgroundColor3
                end)
            end

            local label = tabButton:FindFirstChildOfClass("TextLabel")
            if label then
                label.ZIndex = 3
            end
            local tab = label and Window.Tabs[label.Text]
            if tab then
                local showTab, hideTab = tab.ShowTab, tab.HideTab
                tab.ShowTab = function(...)
                    showTab(...)
                    bottomPatch.Visible = true
                end
                tab.HideTab = function(...)
                    hideTab(...)
                    bottomPatch.Visible = false
                end
                if blocker and blocker.BackgroundTransparency == 0 then
                    bottomPatch.Visible = true
                end
            end
        end
    end
end

Library.ScreenGui.DescendantAdded:Connect(applyModern)
for _, descendant in ipairs(Library.ScreenGui:GetDescendants()) do
    applyModern(descendant)
end
styleTabs()

local Toggles, Options = getgenv().Toggles, getgenv().Options

local function onChanged(component, callback)
    if component and type(component.OnChanged) == "function" then
        component:OnChanged(callback)
    end
end

if Options.MenuKeybind then
    Library.ToggleKeybind = Options.MenuKeybind
end

onChanged(Toggles.Enabled, function(value)
    Configuration.Aiming.Enabled = value
    saveConfig()
end)

onChanged(Options.SilentAimMethod, function(value)
    Configuration.Aiming.SilentAimMethod = value
    saveConfig()
end)

onChanged(Options.TargetPart, function(value)
    Configuration.Aiming.TargetPart = value
    saveConfig()
end)

onChanged(Options.ShowCircle, function(value)
    Configuration.FOV.ShowCircle = value
    saveConfig()
end)

onChanged(Options.Radius, function(value)
    Configuration.FOV.Radius = math.clamp(value, 60, 250)
    saveConfig()
end)

onChanged(Options.Themes, applyTheme)
applyTheme("Modern Dark")

-- // Hooks
local oldNamecall
oldNamecall = hookmetamethod(game, "__namecall", newcclosure(function(...)
    local args = table.pack(...)
    local aimMethod = getnamecallmethod()
    local self = args[1]

    if Configuration.Aiming.Enabled
        and not checkcaller()
        and self == workspace
        and Configuration.Aiming.SilentAimMethod == aimMethod
        and validateArguments(args, aimMethod)
    then
        local hitPart = selectedPart()
        if hitPart then
            local destination = hitPart.Position

            if aimMethod == "Raycast" then
                args[3] = (destination - args[2]).Unit * 1000
            else
                local origin = args[2].Origin
                args[2] = Ray.new(origin, (destination - origin).Unit * 1000)
            end

            return oldNamecall(table.unpack(args, 1, args.n))
        end
    end

    return oldNamecall(...)
end))

local oldIndex
oldIndex = hookmetamethod(game, "__index", newcclosure(function(self, index)
    if Configuration.Aiming.Enabled
        and not checkcaller()
        and self == Mouse
        and Configuration.Aiming.SilentAimMethod == "Mouse"
    then
        local hitPart = selectedPart()
        if hitPart then
            local lowered = string.lower(tostring(index))
            if lowered == "target" then
                return hitPart
            elseif lowered == "hit" then
                return hitPart.CFrame
            elseif lowered == "unitray" then
                local origin = oldIndex(self, "Origin")
                return Ray.new(origin, (hitPart.Position - origin).Unit)
            end
        end
    end

    return oldIndex(self, index)
end))

return Configuration
