--[[
    Universal Silent Aim
    Self-contained Luau. No UI library.

    Uses the shared game metatable:
      __namecall -> workspace:Raycast / FindPartOnRay*
      __index    -> Mouse.Target / Mouse.Hit / Mouse.UnitRay

    Toggle: RightAlt
]]

local Configuration = {
    Aiming = {
        Enabled = true,
        SilentAimMethod = "Raycast", -- "Raycast", "FindPartOnRay", "FindPartOnRayWithIgnoreList", "FindPartOnRayWithWhitelist", "Mouse"
        TargetPart = "Head", -- "Head", "HumanoidRootPart", "Random"
    },
    FOV = {
        ShowCircle = true,
        Radius = 130,
        RadiusMin = 60,
        RadiusMax = 250,
        RingColor = Color3.fromRGB(245, 246, 248),
    },
}

-- // Clear any UI left by an earlier version
if getgenv().UniversalSilentAimCleanup then
    pcall(getgenv().UniversalSilentAimCleanup)
    getgenv().UniversalSilentAimCleanup = nil
end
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
    Configuration.FOV.Radius = math.clamp(
        Configuration.FOV.Radius,
        Configuration.FOV.RadiusMin,
        Configuration.FOV.RadiusMax
    )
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
local SpinSpeed = 1.7 -- radians per second
local PulseAmplitude = 2
local PulseSpeed = 3.6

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
        dot.Color = Configuration.FOV.RingColor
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
        dot.Color = Configuration.FOV.RingColor
        dot.Visible = true
    end
end)

-- // Input
UserInputService.InputBegan:Connect(function(input)
    if input.KeyCode ~= Enum.KeyCode.RightAlt then
        return
    end
    Configuration.Aiming.Enabled = not Configuration.Aiming.Enabled
    saveConfig()
end)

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
