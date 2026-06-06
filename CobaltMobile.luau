--[[
    Cobalt Mobile
    A mobile-friendly network spy / remote traffic monitor for Roblox.

    Based on Cobalt by deivid & upio
    GitHub: https://github.com/notpoiu/cobalt

    Mobile UI redesign:
      - Full-screen layout instead of fixed 640×420 window
      - Bottom navigation bar  (Spy / Settings / Plugins)
      - Stack-push navigation: Remote List → Call List → Call Detail
      - 48 px row heights, 44 px minimum tap targets throughout
      - Long-press (0.4 s) to open context bottom-sheet (replaces right-click)
      - Floating Action Button (60×60 px, bottom-right) to restore window
      - Touch-aware drag handle on the top bar
      - Sonner toast notifications kept from original
]]

-- ─────────────────────────────────────────────────────────────────────────────
-- 0. GUARD
-- ─────────────────────────────────────────────────────────────────────────────
if getgenv().CobaltMobileInitialized then
    warn("Cobalt Mobile is already running.")
    return
end
getgenv().CobaltMobileInitialized = true

-- ─────────────────────────────────────────────────────────────────────────────
-- 1. SERVICES
-- ─────────────────────────────────────────────────────────────────────────────
local TweenService      = cloneref(game:GetService("TweenService"))
local Players           = cloneref(game:GetService("Players"))
local RunService        = cloneref(game:GetService("RunService"))
local HttpService       = cloneref(game:GetService("HttpService"))
local UserInputService  = cloneref(game:GetService("UserInputService"))
local TextService       = cloneref(game:GetService("TextService"))
local StarterGui        = cloneref(game:GetService("StarterGui"))
local CoreGui           = cloneref(game:GetService("CoreGui"))

-- ─────────────────────────────────────────────────────────────────────────────
-- 2. CONSTANTS / THEME
-- ─────────────────────────────────────────────────────────────────────────────
local TWEEN_FAST  = TweenInfo.new(0.18, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
local TWEEN_MED   = TweenInfo.new(0.30, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
local TWEEN_SLOW  = TweenInfo.new(0.45, Enum.EasingStyle.Exponential)

local C = {
    Bg        = Color3.fromRGB(12, 12, 12),
    Surface   = Color3.fromRGB(22, 22, 22),
    Card      = Color3.fromRGB(30, 30, 30),
    Border    = Color3.fromRGB(42, 42, 42),
    Accent    = Color3.fromRGB(99, 102, 241),   -- indigo
    AccentDim = Color3.fromRGB(55, 58, 140),
    Green     = Color3.fromRGB(52, 199, 89),
    Red       = Color3.fromRGB(235, 67, 67),
    Yellow    = Color3.fromRGB(255, 196, 0),
    Text      = Color3.new(1, 1, 1),
    TextDim   = Color3.fromRGB(160, 160, 160),
    TextMuted = Color3.fromRGB(90, 90, 90),
}

local REMOTE_COLORS = {
    RemoteEvent          = Color3.fromRGB(99, 179, 237),
    UnreliableRemoteEvent= Color3.fromRGB(154, 205, 50),
    RemoteFunction       = Color3.fromRGB(240, 147, 43),
    BindableEvent        = Color3.fromRGB(178, 132, 232),
    BindableFunction     = Color3.fromRGB(231, 107, 149),
}

local REMOTE_ICONS = {   -- rbxasset fallbacks from original Cobalt
    RemoteEvent           = "rbxassetid://110803789420086",
    UnreliableRemoteEvent = "rbxassetid://126244162339059",
    RemoteFunction        = "rbxassetid://108537517159060",
    BindableEvent         = "rbxassetid://116839398727495",
    BindableFunction      = "rbxassetid://112264959079193",
}

local FONT_INTER  = Font.new("rbxassetid://12187365364",  Enum.FontWeight.Regular)
local FONT_BOLD   = Font.new("rbxassetid://12187365364",  Enum.FontWeight.Bold)
local FONT_MONO   = Font.fromId(16658246179)

-- Row heights adjusted for mobile touch
local ROW_REMOTE  = 52   -- remote list rows
local ROW_CALL    = 48   -- call list rows
local TOPBAR_H    = 50   -- top bar
local BOTTOMNAV_H = 56   -- bottom navigation bar
local FAB_SIZE    = 60   -- floating action button

-- ─────────────────────────────────────────────────────────────────────────────
-- 3. EXECUTOR SUPPORT CHECKS (lightweight)
-- ─────────────────────────────────────────────────────────────────────────────
local ExecName = (typeof(identifyexecutor) == "function" and identifyexecutor()) or "Unknown"

local function hasFunc(f)
    return typeof(rawget(getfenv(0), f) or nil) == "function"
end

local ExecSupport = {
    getrawmetatable = hasFunc("getrawmetatable"),
    hookfunction    = hasFunc("hookfunction"),
    newcclosure     = hasFunc("newcclosure"),
    checkcaller     = hasFunc("checkcaller"),
    setclipboard    = hasFunc("setclipboard"),
    writefile       = hasFunc("writefile"),
    getcallingscript= hasFunc("getcallingscript"),
    getnamecallmethod = hasFunc("getnamecallmethod"),
    compareinstances= hasFunc("compareinstances"),
}

local _newcclosure = newcclosure or function(f) return f end
local _checkcaller = checkcaller or function() return false end
local _getcallingscript = getcallingscript or function() return nil end
local _getrawmetatable = getrawmetatable or debug.getmetatable or function() return {} end

-- ─────────────────────────────────────────────────────────────────────────────
-- 4. SAVE MANAGER (settings persistence)
-- ─────────────────────────────────────────────────────────────────────────────
local SaveManager = {}
do
    local KEY_PREFIX = "CobaltMobile_"
    local Cache = {}

    local function FullKey(k) return KEY_PREFIX .. k end

    function SaveManager:GetState(key, default)
        if Cache[key] ~= nil then return Cache[key] end
        if typeof(readfile) == "function" then
            local ok, raw = pcall(readfile, FullKey(key) .. ".json")
            if ok and raw then
                local ok2, val = pcall(function()
                    return HttpService:JSONDecode(raw)
                end)
                if ok2 then
                    Cache[key] = val
                    return val
                end
            end
        end
        Cache[key] = default
        return default
    end

    function SaveManager:SetState(key, value)
        Cache[key] = value
        if typeof(writefile) == "function" then
            local ok, encoded = pcall(function()
                return HttpService:JSONEncode(value)
            end)
            if ok then
                pcall(writefile, FullKey(key) .. ".json", encoded)
            end
        end
    end
end

-- ─────────────────────────────────────────────────────────────────────────────
-- 5. LOG DATA STRUCTURES
-- ─────────────────────────────────────────────────────────────────────────────
local Logs = { Outgoing = {}, Incoming = {} }
local Hooks = {}
local Connections = {}
local Unloaded = false

local function Connect(signal)
    local c = signal
    table.insert(Connections, c)
    return c
end

local FunctionForClasses = {
    Incoming = {
        RemoteEvent           = "OnClientEvent",
        RemoteFunction        = "OnClientInvoke",
        UnreliableRemoteEvent = "OnClientEvent",
        BindableEvent         = "Event",
        BindableFunction      = "OnInvoke",
    },
    Outgoing = {
        RemoteEvent           = "FireServer",
        RemoteFunction        = "InvokeServer",
        UnreliableRemoteEvent = "FireServer",
        BindableEvent         = "Fire",
        BindableFunction      = "Invoke",
    },
}

local AllowedClasses = {
    RemoteEvent           = true,
    RemoteFunction        = true,
    UnreliableRemoteEvent = true,
    BindableEvent         = true,
    BindableFunction      = true,
}

local IgnoredByDefault = {
    BindableEvent    = SaveManager:GetState("FilterBindableEvent",    true),
    BindableFunction = SaveManager:GetState("FilterBindableFunction", true),
}

local IgnoredRemoteInstances  = {}
local BlockedRemoteInstances  = {}

-- Communicator (event bus that drives UI updates)
local Communicator = Instance.new("BindableEvent")

local function NewLog(Instance, Type, Method)
    local Log = {
        Instance    = Instance,
        Type        = Type,
        Method      = Method,
        Calls       = {},
        GameCalls   = {},
        SpamHistory = {},
        Ignored     = false,
        Blocked     = false,
        Button      = nil,
        Index       = 0,
    }

    function Log:Call(Info)
        local idx = #self.Calls + 1
        self.Calls[idx] = Info
        if not Info.IsExecutor then
            table.insert(self.GameCalls, idx)
        end
        Communicator:Fire(Instance, Type, idx)
    end

    function Log:Toggle_Ignore()
        self.Ignored = not self.Ignored
        IgnoredRemoteInstances[Instance] = self.Ignored or nil
    end

    function Log:Toggle_Block()
        self.Blocked = not self.Blocked
        BlockedRemoteInstances[Instance] = self.Blocked or nil
    end

    Logs[Type][Instance] = Log
    return Log
end

local function GetOrNewLog(Instance, Type, Method)
    return Logs[Type][Instance] or NewLog(Instance, Type, Method)
end

local function ShouldIgnore(Instance)
    if IgnoredRemoteInstances[Instance] then return true end
    if IgnoredByDefault[Instance.ClassName] then return true end
    return false
end

-- ─────────────────────────────────────────────────────────────────────────────
-- 6. HOOKS (namecall + function)
-- ─────────────────────────────────────────────────────────────────────────────
local NamecallMethods = {
    FireServer  = true, fireServer  = true,
    InvokeServer= true, invokeServer= true,
    Fire        = true, fire        = true,
    Invoke      = true, invoke      = true,
}

local function getcallingfunction()
    for i = 3, 10 do
        local f, s = debug.info(i, "fs")
        if not f then break end
        if s ~= "[C]" then return f end
    end
    return nil
end

local function getcallingline()
    for i = 3, 10 do
        local s, l = debug.info(i, "sl")
        if not s then break end
        if s ~= "[C]" then return l end
    end
    return nil
end

-- Namecall hook
if ExecSupport.getrawmetatable then
    local mt = _getrawmetatable(game)
    local oldNamecall = mt.__namecall

    local NewNamecall = _newcclosure(function(...)
        local self = ...
        local Method = getnamecallmethod and getnamecallmethod() or ""

        if
            typeof(self) == "Instance"
            and AllowedClasses[self.ClassName]
            and not rawequal(self, Communicator)
            and NamecallMethods[Method]
            and not ShouldIgnore(self)
        then
            local Log = GetOrNewLog(self, "Outgoing", Method)

            local Info = {
                Arguments = table.pack(select(2, ...)),
                Origin    = _getcallingscript(),
                Function  = getcallingfunction(),
                Line      = getcallingline(),
                IsExecutor= _checkcaller(),
            }

            if Log.Blocked then return end
            if not Log.Ignored then
                Log:Call(Info)
            end
        end

        return oldNamecall(...)
    end)

    pcall(function()
        if makewriteable then makewriteable(mt) end
        mt.__namecall = NewNamecall
        Hooks["__namecall"] = { mt = mt, old = oldNamecall }
    end)
end

-- Function hooks (FireServer, InvokeServer, Fire, Invoke)
do
    local Temp = {
        Instance.new("RemoteEvent"),
        Instance.new("RemoteFunction"),
        Instance.new("UnreliableRemoteEvent"),
        Instance.new("BindableEvent"),
        Instance.new("BindableFunction"),
    }

    local FuncsToHook = {
        Temp[1].FireServer,
        Temp[2].InvokeServer,
        Temp[3].FireServer,
        Temp[4].Fire,
        Temp[5].Invoke,
    }

    for _, t in Temp do t:Destroy() end

    if ExecSupport.hookfunction then
        for _, Func in FuncsToHook do
            local Method = debug.info(Func, "n")
            Hooks[Func] = hookfunction(Func, _newcclosure(function(...)
                local self = ...
                if
                    typeof(self) == "Instance"
                    and AllowedClasses[self.ClassName]
                    and not rawequal(self, Communicator)
                    and not ShouldIgnore(self)
                then
                    local Log = GetOrNewLog(self, "Outgoing", Method)
                    local Info = {
                        Arguments = table.pack(select(2, ...)),
                        Origin    = _getcallingscript(),
                        Function  = getcallingfunction(),
                        Line      = getcallingline(),
                        IsExecutor= _checkcaller(),
                    }
                    if Log.Blocked then return end
                    if not Log.Ignored then Log:Call(Info) end
                end
                return Hooks[Func](...)
            end))
        end
    end
end

-- ─────────────────────────────────────────────────────────────────────────────
-- 7. CODE GENERATION (simplified port)
-- ─────────────────────────────────────────────────────────────────────────────
local function QuickSerialize(v)
    local t = typeof(v)
    if t == "string"  then return string.format("%q", v) end
    if t == "number"  then
        if v ~= v       then return "0/0" end
        if v ==  math.huge then return "math.huge" end
        if v == -math.huge then return "-math.huge" end
        if v % 1 ~= 0   then return string.format("%.6g", v) end
        return tostring(v)
    end
    if t == "boolean"   then return tostring(v) end
    if t == "nil"       then return "nil" end
    if t == "Vector2"   then return string.format("Vector2.new(%g, %g)", v.X, v.Y) end
    if t == "Vector3"   then return string.format("Vector3.new(%g, %g, %g)", v.X, v.Y, v.Z) end
    if t == "CFrame"    then
        local c = {v:GetComponents()}
        for i, n in ipairs(c) do c[i] = string.format("%g", n) end
        return "CFrame.new(" .. table.concat(c, ", ") .. ")"
    end
    if t == "Instance"  then
        if not v or not v.Parent then return "nil --[[Nil Instance]]" end
        local ok, path = pcall(function() return v:GetFullName() end)
        return ok and ("game." .. path) or "nil"
    end
    if t == "table" then
        local parts = {}
        for k, val in pairs(v) do
            local ks = typeof(k) == "string" and k or ("[" .. QuickSerialize(k) .. "]")
            table.insert(parts, ks .. " = " .. QuickSerialize(val))
        end
        return "{" .. table.concat(parts, ", ") .. "}"
    end
    if t == "EnumItem"  then return tostring(v) end
    if t == "Color3"    then return string.format("Color3.fromRGB(%d, %d, %d)", v.R*255, v.G*255, v.B*255) end
    if t == "UDim2"     then return string.format("UDim2.new(%g, %g, %g, %g)", v.X.Scale, v.X.Offset, v.Y.Scale, v.Y.Offset) end
    if t == "UDim"      then return string.format("UDim.new(%g, %g)", v.Scale, v.Offset) end
    return tostring(v) .. " --[[" .. t .. "]]"
end

local function BuildCallCode(Log, CallInfo)
    local lines = {
        "-- Generated by Cobalt Mobile",
        "-- https://github.com/notpoiu/cobalt",
        "",
    }

    local inst = CallInfo.Instance
    local instPath = "nil"
    if inst then
        local ok, fp = pcall(function() return inst:GetFullName() end)
        instPath = ok and ("game." .. fp) or "nil"
    end

    local method = FunctionForClasses.Outgoing[inst and inst.ClassName or ""] or "FireServer"

    local args = CallInfo.Arguments or {}
    local argParts = {}
    for i = 1, (args.n or #args) do
        table.insert(argParts, QuickSerialize(args[i]))
    end

    table.insert(lines, "local Remote = " .. instPath)
    table.insert(lines, "Remote:" .. method .. "(" .. table.concat(argParts, ", ") .. ")")

    return table.concat(lines, "\n")
end

-- ─────────────────────────────────────────────────────────────────────────────
-- 8. SYNTAX HIGHLIGHTER (ported from original, compact)
-- ─────────────────────────────────────────────────────────────────────────────
local function HighlightCode(code)
    -- colour scheme matching original Cobalt
    local kw  = "#f86d7c"
    local str = "#adf195"
    local num = "#ffc600"
    local txt = "#ffffff"
    local blt = "#84d6f7"
    local cmt = "#666666"

    local LuaKW = {
        ["and"]=1,["break"]=1,["do"]=1,["else"]=1,["elseif"]=1,
        ["end"]=1,["for"]=1,["function"]=1,["if"]=1,["in"]=1,
        ["local"]=1,["nil"]=1,["not"]=1,["or"]=1,["repeat"]=1,
        ["return"]=1,["then"]=1,["true"]=1,["false"]=1,["until"]=1,
        ["while"]=1,["export"]=1,
    }
    local RbxBuiltins = {
        ["game"]=1,["workspace"]=1,["script"]=1,["math"]=1,["string"]=1,
        ["table"]=1,["task"]=1,["wait"]=1,["Enum"]=1,["error"]=1,
        ["warn"]=1,["tick"]=1,["assert"]=1,
    }

    local function col(c, s)
        -- escape < > & for RichText
        s = s:gsub("&","&amp;"):gsub("<","&lt;"):gsub(">","&gt;")
        return string.format('<font color="%s">%s</font>', c, s)
    end

    local result = {}
    local i = 1
    local len = #code

    while i <= len do
        -- line comment
        if code:sub(i,i+1) == "--" and code:sub(i,i+2) ~= "--[" then
            local j = code:find("\n", i) or len+1
            table.insert(result, col(cmt, code:sub(i, j-1)))
            i = j
        -- long comment
        elseif code:sub(i,i+3) == "--[[" then
            local j = code:find("%]%]", i+4) or len
            table.insert(result, col(cmt, code:sub(i, j+1)))
            i = j+2
        -- string
        elseif code:sub(i,i) == '"' or code:sub(i,i) == "'" then
            local q = code:sub(i,i)
            local j = i+1
            while j <= len do
                if code:sub(j,j) == "\\" then j=j+2
                elseif code:sub(j,j) == q then break
                else j=j+1 end
            end
            table.insert(result, col(str, code:sub(i,j)))
            i = j+1
        -- long string
        elseif code:sub(i,i+1) == "[[" then
            local j = code:find("%]%]", i+2) or len
            table.insert(result, col(str, code:sub(i, j+1)))
            i = j+2
        -- number
        elseif code:sub(i,i):match("%d") or (code:sub(i,i) == "." and code:sub(i+1,i+1):match("%d")) then
            local j = i
            while j <= len and (code:sub(j,j):match("[%d%.xXa-fA-F_]") or code:sub(j,j) == "e" or code:sub(j,j) == "E") do
                j = j+1
            end
            table.insert(result, col(num, code:sub(i, j-1)))
            i = j
        -- identifier / keyword
        elseif code:sub(i,i):match("[%a_]") then
            local j = i
            while j <= len and code:sub(j,j):match("[%w_]") do j=j+1 end
            local word = code:sub(i, j-1)
            if LuaKW[word] then
                table.insert(result, col(kw, word))
            elseif RbxBuiltins[word] then
                table.insert(result, col(blt, word))
            else
                table.insert(result, col(txt, word))
            end
            i = j
        else
            local ch = code:sub(i,i)
            ch = ch:gsub("&","&amp;"):gsub("<","&lt;"):gsub(">","&gt;")
            table.insert(result, col(txt, ch))
            i = i+1
        end
    end

    return table.concat(result)
end

-- ─────────────────────────────────────────────────────────────────────────────
-- 9. LOCAL PLAYER
-- ─────────────────────────────────────────────────────────────────────────────
local LocalPlayer = Players.LocalPlayer
if not LocalPlayer then
    Players.PlayerAdded:Wait()
    LocalPlayer = Players.LocalPlayer
end

-- ─────────────────────────────────────────────────────────────────────────────
-- 10. UI FACTORY (thin wrapper)
-- ─────────────────────────────────────────────────────────────────────────────
local function New(cls, props)
    local obj = Instance.new(cls)
    -- apply defaults
    if cls == "Frame" or cls == "ScrollingFrame" then
        obj.BorderSizePixel = 0
    elseif cls == "TextLabel" or cls == "TextButton" then
        obj.BorderSizePixel = 0
        obj.FontFace = FONT_INTER
        obj.TextColor3 = C.Text
        obj.BackgroundTransparency = 1
        if cls == "TextButton" then
            obj.AutoButtonColor = false
        end
    elseif cls == "ImageLabel" or cls == "ImageButton" then
        obj.BorderSizePixel = 0
        obj.BackgroundTransparency = 1
    elseif cls == "TextBox" then
        obj.BorderSizePixel = 0
        obj.FontFace = FONT_INTER
        obj.TextColor3 = C.Text
        obj.BackgroundTransparency = 1
    end

    for k, v in pairs(props) do
        if type(k) == "string" then
            if type(v) == "table" then
                -- nested instance
                local child = New(k, v)
                child.Parent = obj
            else
                obj[k] = v
            end
        elseif type(k) == "number" and typeof(v) == "Instance" then
            v.Parent = obj
        end
    end
    return obj
end

local function Corner(r)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, r or 8)
    return c
end

local function Pad(l, r, t, b)
    local p = Instance.new("UIPadding")
    p.PaddingLeft   = UDim.new(0, l or 0)
    p.PaddingRight  = UDim.new(0, r or 0)
    p.PaddingTop    = UDim.new(0, t or 0)
    p.PaddingBottom = UDim.new(0, b or 0)
    return p
end

local function ListLayout(dir, halign, pad)
    local l = Instance.new("UIListLayout")
    l.FillDirection       = dir or Enum.FillDirection.Vertical
    l.HorizontalAlignment = halign or Enum.HorizontalAlignment.Left
    l.SortOrder           = Enum.SortOrder.LayoutOrder
    l.Padding             = UDim.new(0, pad or 0)
    return l
end

local function Stroke(color, thickness)
    local s = Instance.new("UIStroke")
    s.Color              = color or C.Border
    s.Thickness          = thickness or 1
    s.ApplyStrokeMode    = Enum.ApplyStrokeMode.Border
    return s
end

local function Tween(obj, info, goals)
    return TweenService:Create(obj, info, goals):Play()
end

-- Ripple tap effect for buttons
local function ConnectTap(btn, callback, holdDuration)
    holdDuration = holdDuration or 0
    local holdStart = nil
    local holdFired = false

    local down = btn.InputBegan:Connect(function(inp)
        if inp.UserInputType ~= Enum.UserInputType.Touch
        and inp.UserInputType ~= Enum.UserInputType.MouseButton1 then return end
        holdStart = tick()
        holdFired = false
        Tween(btn, TWEEN_FAST, {BackgroundTransparency = 0.6})
    end)

    local up = btn.InputEnded:Connect(function(inp)
        if inp.UserInputType ~= Enum.UserInputType.Touch
        and inp.UserInputType ~= Enum.UserInputType.MouseButton1 then return end
        Tween(btn, TWEEN_FAST, {BackgroundTransparency = 1})
        if not holdFired and callback then
            callback()
        end
    end)

    if holdDuration > 0 then
        Connect(RunService.Heartbeat:Connect(function()
            if holdStart and not holdFired then
                if tick() - holdStart >= holdDuration then
                    holdFired = true
                    holdStart = nil
                    callback("hold")
                end
            end
        end))
    end

    return function()
        down:Disconnect()
        up:Disconnect()
    end
end

-- ─────────────────────────────────────────────────────────────────────────────
-- 11. ROOT SCREEN GUI
-- ─────────────────────────────────────────────────────────────────────────────
local function GetScreenParent()
    local sg = Instance.new("ScreenGui")
    for _, container in {gethui and gethui() or CoreGui, CoreGui} do
        local ok = pcall(function() sg.Parent = container end)
        if ok then sg:Destroy() return container end
    end
    return LocalPlayer:WaitForChild("PlayerGui")
end

local ScreenGui = New("ScreenGui", {
    Name             = "CobaltMobile",
    ResetOnSpawn     = false,
    ZIndexBehavior   = Enum.ZIndexBehavior.Sibling,
    IgnoreGuiInset   = true,
    Parent           = GetScreenParent(),
})

-- ─────────────────────────────────────────────────────────────────────────────
-- 12. MAIN FRAME  (full screen)
-- ─────────────────────────────────────────────────────────────────────────────
local MainFrame = New("Frame", {
    Name            = "MainFrame",
    Size            = UDim2.fromScale(1, 1),
    BackgroundColor3= C.Bg,
    ZIndex          = 1,
    Parent          = ScreenGui,
    Corner(0),
})

-- ─────────────────────────────────────────────────────────────────────────────
-- 13. FLOATING ACTION BUTTON  (shown when window is hidden)
-- ─────────────────────────────────────────────────────────────────────────────
local FAB = New("TextButton", {
    Name             = "FAB",
    AnchorPoint      = Vector2.new(1, 1),
    Position         = UDim2.new(1, -16, 1, -72),
    Size             = UDim2.fromOffset(FAB_SIZE, FAB_SIZE),
    BackgroundColor3 = C.Accent,
    Text             = "",
    Visible          = false,
    ZIndex           = 100,
    Parent           = ScreenGui,
    Corner(FAB_SIZE / 2),
})
New("TextLabel", {
    Size       = UDim2.fromScale(1, 1),
    Text       = "◉",
    TextSize   = 26,
    TextColor3 = C.Text,
    Parent     = FAB,
})

FAB.MouseButton1Click:Connect(function()
    FAB.Visible = false
    MainFrame.Visible = true
end)

-- ─────────────────────────────────────────────────────────────────────────────
-- 14. TOP BAR
-- ─────────────────────────────────────────────────────────────────────────────
local TopBar = New("Frame", {
    Name             = "TopBar",
    Size             = UDim2.new(1, 0, 0, TOPBAR_H),
    BackgroundColor3 = C.Surface,
    ZIndex           = 5,
    Parent           = MainFrame,
    Stroke(C.Border),
})

-- drag the entire window with the top bar (touch-friendly)
do
    local dragging, dragStart, startPos = false, nil, nil

    TopBar.InputBegan:Connect(function(inp)
        if inp.UserInputType == Enum.UserInputType.Touch
        or inp.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging  = true
            dragStart = inp.Position
            startPos  = MainFrame.Position
        end
    end)

    UserInputService.InputChanged:Connect(function(inp)
        if not dragging then return end
        if inp.UserInputType == Enum.UserInputType.Touch
        or inp.UserInputType == Enum.UserInputType.MouseMovement then
            local delta = inp.Position - dragStart
            MainFrame.Position = UDim2.new(
                startPos.X.Scale, startPos.X.Offset + delta.X,
                startPos.Y.Scale, startPos.Y.Offset + delta.Y
            )
        end
    end)

    UserInputService.InputEnded:Connect(function(inp)
        if inp.UserInputType == Enum.UserInputType.Touch
        or inp.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = false
        end
    end)
end

-- Back button (hidden by default, shown when in sub-view)
local BackBtn = New("TextButton", {
    Name             = "BackBtn",
    Size             = UDim2.fromOffset(TOPBAR_H, TOPBAR_H),
    BackgroundColor3 = C.Surface,
    Text             = "←",
    TextSize         = 22,
    TextColor3       = C.TextDim,
    Visible          = false,
    ZIndex           = 6,
    Parent           = TopBar,
})

local TitleLabel = New("TextLabel", {
    Name           = "Title",
    AnchorPoint    = Vector2.new(0.5, 0.5),
    Position       = UDim2.fromScale(0.5, 0.5),
    Size           = UDim2.new(1, -160, 1, 0),
    Text           = "◉ Cobalt Mobile",
    TextSize       = 18,
    FontFace       = FONT_BOLD,
    TextColor3     = C.Text,
    TextTruncate   = Enum.TextTruncate.AtEnd,
    ZIndex         = 6,
    Parent         = TopBar,
})

-- Right-side icon buttons in top bar
local TopBarRight = New("Frame", {
    AnchorPoint      = Vector2.new(1, 0),
    Position         = UDim2.fromScale(1, 0),
    Size             = UDim2.new(0, 110, 1, 0),
    BackgroundTransparency = 1,
    ZIndex           = 6,
    Parent           = TopBar,
    ListLayout(Enum.FillDirection.Horizontal, Enum.HorizontalAlignment.Right, 0),
})

local function TopBarBtn(symbol, tooltip)
    local b = New("TextButton", {
        Size             = UDim2.fromOffset(TOPBAR_H, TOPBAR_H),
        BackgroundTransparency = 1,
        Text             = symbol,
        TextSize         = 20,
        TextColor3       = C.TextDim,
        ZIndex           = 6,
        Parent           = TopBarRight,
    })
    return b
end

local MinimiseBtn = TopBarBtn("─", "Hide")
local SearchBtn   = TopBarBtn("⌕", "Search")

MinimiseBtn.MouseButton1Click:Connect(function()
    MainFrame.Visible = false
    FAB.Visible       = true
end)

-- ─────────────────────────────────────────────────────────────────────────────
-- 15. BOTTOM NAVIGATION BAR
-- ─────────────────────────────────────────────────────────────────────────────
local BottomNav = New("Frame", {
    Name             = "BottomNav",
    AnchorPoint      = Vector2.new(0, 1),
    Position         = UDim2.fromScale(0, 1),
    Size             = UDim2.new(1, 0, 0, BOTTOMNAV_H),
    BackgroundColor3 = C.Surface,
    ZIndex           = 5,
    Parent           = MainFrame,
    Stroke(C.Border),
    ListLayout(Enum.FillDirection.Horizontal, Enum.HorizontalAlignment.Center, 0),
})
Instance.new("UIListLayout", BottomNav).HorizontalFlex = Enum.UIFlexAlignment.Fill

-- Content area between top bar and bottom nav
local ContentArea = New("Frame", {
    Name             = "ContentArea",
    Position         = UDim2.fromOffset(0, TOPBAR_H),
    Size             = UDim2.new(1, 0, 1, -(TOPBAR_H + BOTTOMNAV_H)),
    BackgroundTransparency = 1,
    ZIndex           = 2,
    Parent           = MainFrame,
})

-- Tab pages
local Pages = {}

local function NavTab(icon, label, pageKey)
    local btn = New("TextButton", {
        BackgroundTransparency = 1,
        BackgroundColor3       = C.AccentDim,
        Size                   = UDim2.new(0.33, 0, 1, 0),
        Text                   = "",
        ZIndex                 = 6,
        Parent                 = BottomNav,
        Corner(0),
    })
    local iconL = New("TextLabel", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position    = UDim2.new(0.5, 0, 0.35, 0),
        Size        = UDim2.new(1, 0, 0, 22),
        Text        = icon,
        TextSize    = 20,
        TextColor3  = C.TextDim,
        ZIndex      = 7,
        Parent      = btn,
    })
    local labelL = New("TextLabel", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position    = UDim2.new(0.5, 0, 0.75, 0),
        Size        = UDim2.new(1, 0, 0, 14),
        Text        = label,
        TextSize    = 12,
        TextColor3  = C.TextDim,
        ZIndex      = 7,
        Parent      = btn,
    })

    local page = New("Frame", {
        Name                   = pageKey,
        Size                   = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Visible                = false,
        ZIndex                 = 2,
        Parent                 = ContentArea,
    })

    Pages[pageKey] = {
        btn    = btn,
        page   = page,
        iconL  = iconL,
        labelL = labelL,
    }

    return btn, page
end

local SpyBtn,      SpyPage      = NavTab("⎉", "Spy",      "spy")
local SettingsBtn, SettingsPage = NavTab("⚙", "Settings", "settings")
local PluginsBtn,  PluginsPage  = NavTab("⬡", "Plugins",  "plugins")

local ActivePage = nil

local function SwitchPage(key)
    if ActivePage == key then return end
    for k, data in pairs(Pages) do
        local active = (k == key)
        data.page.Visible   = active
        data.iconL.TextColor3  = active and C.Accent  or C.TextDim
        data.labelL.TextColor3 = active and C.Accent  or C.TextDim
        Tween(data.btn, TWEEN_FAST, {
            BackgroundTransparency = active and 0.85 or 1
        })
    end
    ActivePage = key
end

SpyBtn.MouseButton1Click:Connect(function()      SwitchPage("spy") end)
SettingsBtn.MouseButton1Click:Connect(function() SwitchPage("settings") end)
PluginsBtn.MouseButton1Click:Connect(function()  SwitchPage("plugins") end)

-- ─────────────────────────────────────────────────────────────────────────────
-- 16. TOAST NOTIFICATION  (Sonner-style, mobile adapted)
-- ─────────────────────────────────────────────────────────────────────────────
local ToastLayer = New("Frame", {
    AnchorPoint          = Vector2.new(0.5, 1),
    Position             = UDim2.new(0.5, 0, 1, -BOTTOMNAV_H - 8),
    Size                 = UDim2.new(1, -24, 0, 200),
    BackgroundTransparency = 1,
    ZIndex               = 9000,
    ClipsDescendants     = true,
    Parent               = MainFrame,
    ListLayout(Enum.FillDirection.Vertical, Enum.HorizontalAlignment.Center, 6),
})
ToastLayer.UIListLayout.VerticalAlignment = Enum.VerticalAlignment.Bottom

local ToastQueue = {}

local function Toast(text, variant)
    variant = variant or "info"
    local iconMap = { info = "ℹ", success = "✓", warning = "⚠", error = "✕" }
    local colorMap= {
        info    = C.TextDim,
        success = C.Green,
        warning = C.Yellow,
        error   = C.Red,
    }

    local toastFr = New("Frame", {
        Size             = UDim2.new(1, 0, 0, 46),
        BackgroundColor3 = C.Card,
        ZIndex           = 9001,
        Parent           = ToastLayer,
        Corner(10),
        Stroke(C.Border),
        Pad(12, 12, 0, 0),
    })
    New("TextLabel", {
        AnchorPoint  = Vector2.new(0, 0.5),
        Position     = UDim2.fromScale(0, 0.5),
        Size         = UDim2.new(0, 28, 1, 0),
        Text         = iconMap[variant] or "ℹ",
        TextSize     = 18,
        TextColor3   = colorMap[variant] or C.TextDim,
        ZIndex       = 9002,
        Parent       = toastFr,
    })
    New("TextLabel", {
        AnchorPoint  = Vector2.new(0, 0.5),
        Position     = UDim2.fromOffset(32, 0),
        AnchorPoint  = Vector2.new(0, 0.5),
        Position     = UDim2.new(0, 32, 0.5, 0),
        Size         = UDim2.new(1, -32, 1, 0),
        Text         = text,
        TextSize     = 14,
        TextColor3   = C.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex       = 9002,
        Parent       = toastFr,
    })

    toastFr.BackgroundTransparency = 1
    Tween(toastFr, TWEEN_MED, {BackgroundTransparency = 0})

    table.insert(ToastQueue, toastFr)
    task.delay(3.5, function()
        Tween(toastFr, TWEEN_MED, {BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0)})
        task.wait(0.35)
        toastFr:Destroy()
        local idx = table.find(ToastQueue, toastFr)
        if idx then table.remove(ToastQueue, idx) end
    end)
end

-- ─────────────────────────────────────────────────────────────────────────────
-- 17. BOTTOM SHEET  (replaces right-click context menu on mobile)
-- ─────────────────────────────────────────────────────────────────────────────
local SheetBackdrop = New("TextButton", {
    Size                   = UDim2.fromScale(1, 1),
    BackgroundColor3       = Color3.new(0, 0, 0),
    BackgroundTransparency = 0.5,
    Text                   = "",
    Visible                = false,
    ZIndex                 = 8000,
    Parent                 = MainFrame,
})

local SheetFrame = New("Frame", {
    AnchorPoint      = Vector2.new(0, 1),
    Position         = UDim2.fromScale(0, 2),    -- off-screen initially
    Size             = UDim2.new(1, 0, 0, 0),
    BackgroundColor3 = C.Surface,
    ZIndex           = 8001,
    Parent           = MainFrame,
    Corner(16),
    Pad(0, 0, 12, 0),
})
-- pill handle
New("Frame", {
    AnchorPoint      = Vector2.new(0.5, 0),
    Position         = UDim2.new(0.5, 0, 0, 8),
    Size             = UDim2.fromOffset(40, 4),
    BackgroundColor3 = C.Border,
    Corner(2),
    Parent           = SheetFrame,
})

local SheetList = New("Frame", {
    Position        = UDim2.fromOffset(0, 20),
    Size            = UDim2.new(1, 0, 1, -20),
    BackgroundTransparency = 1,
    ZIndex          = 8002,
    Parent          = SheetFrame,
    ListLayout(Enum.FillDirection.Vertical, Enum.HorizontalAlignment.Left, 0),
})

local function OpenBottomSheet(options)
    -- clear previous items
    for _, c in SheetList:GetChildren() do
        if c:IsA("GuiObject") then c:Destroy() end
    end

    local rowH  = 52
    local rows  = #options
    local sheetH= rows * rowH + 32

    for _, opt in ipairs(options) do
        local row = New("TextButton", {
            Size             = UDim2.new(1, 0, 0, rowH),
            BackgroundColor3 = C.Card,
            BackgroundTransparency = 1,
            Text             = "",
            ZIndex           = 8003,
            Parent           = SheetList,
            Pad(20, 20, 0, 0),
        })
        New("TextLabel", {
            Size           = UDim2.fromScale(1, 1),
            Text           = opt.icon .. "  " .. opt.text,
            TextSize       = 16,
            TextColor3     = opt.color or C.Text,
            TextXAlignment = Enum.TextXAlignment.Left,
            ZIndex         = 8004,
            Parent         = row,
        })

        local sep = New("Frame", {
            AnchorPoint      = Vector2.new(0, 1),
            Position         = UDim2.fromScale(0, 1),
            Size             = UDim2.new(1, -24, 0, 1),
            BackgroundColor3 = C.Border,
            ZIndex           = 8003,
            Parent           = row,
        })

        ConnectTap(row, function()
            SheetBackdrop.Visible = false
            Tween(SheetFrame, TWEEN_MED, {Position = UDim2.new(0, 0, 1, 0)})
            if opt.callback then opt.callback() end
        end)
    end

    SheetFrame.Size         = UDim2.new(1, 0, 0, sheetH)
    SheetFrame.Position     = UDim2.new(0, 0, 1, sheetH)
    SheetBackdrop.Visible   = true
    Tween(SheetFrame, TWEEN_MED, {Position = UDim2.new(0, 0, 1, -sheetH)})
end

SheetBackdrop.MouseButton1Click:Connect(function()
    SheetBackdrop.Visible = false
    Tween(SheetFrame, TWEEN_MED, {Position = UDim2.new(0, 0, 1, SheetFrame.Size.Y.Offset)})
end)

-- ─────────────────────────────────────────────────────────────────────────────
-- 18. SPY PAGE  —  Stack: Remote List → Call List → Call Detail
-- ─────────────────────────────────────────────────────────────────────────────
-- Stack layers inside SpyPage
local SpyStack = {}    -- array of frame refs, top = active

local RemoteListView = New("Frame", {
    Size                   = UDim2.fromScale(1, 1),
    BackgroundTransparency = 1,
    ZIndex                 = 3,
    Parent                 = SpyPage,
})

local CallListView = New("Frame", {
    Position               = UDim2.fromOffset(ScreenGui.AbsoluteSize.X, 0),
    Size                   = UDim2.fromScale(1, 1),
    BackgroundTransparency = 1,
    ZIndex                 = 3,
    Visible                = false,
    Parent                 = SpyPage,
})

local CallDetailView = New("Frame", {
    Position               = UDim2.fromOffset(ScreenGui.AbsoluteSize.X, 0),
    Size                   = UDim2.fromScale(1, 1),
    BackgroundTransparency = 1,
    ZIndex                 = 3,
    Visible                = false,
    Parent                 = SpyPage,
})

local function PushView(view)
    if #SpyStack > 0 then
        local prev = SpyStack[#SpyStack]
        Tween(prev, TWEEN_MED, {Position = UDim2.fromOffset(-prev.AbsoluteSize.X * 0.3, 0)})
    end
    view.Visible = true
    view.Position = UDim2.fromOffset(view.AbsoluteSize.X, 0)
    Tween(view, TWEEN_MED, {Position = UDim2.fromOffset(0, 0)})
    table.insert(SpyStack, view)
    BackBtn.Visible = #SpyStack > 1
end

local function PopView()
    if #SpyStack <= 1 then return end
    local top = table.remove(SpyStack)
    Tween(top, TWEEN_MED, {Position = UDim2.fromOffset(top.AbsoluteSize.X, 0)})
    task.delay(TWEEN_MED.Time, function()
        top.Visible = false
        top.Position = UDim2.fromOffset(top.AbsoluteSize.X, 0)
    end)
    local prev = SpyStack[#SpyStack]
    Tween(prev, TWEEN_MED, {Position = UDim2.fromOffset(0, 0)})
    BackBtn.Visible = #SpyStack > 1
end

BackBtn.MouseButton1Click:Connect(PopView)

table.insert(SpyStack, RemoteListView)

-- ── 18.1  Remote List View ───────────────────────────────────────────────────
-- Outgoing / Incoming tab switcher
local TabBar = New("Frame", {
    Size             = UDim2.new(1, 0, 0, 40),
    BackgroundColor3 = C.Surface,
    ZIndex           = 4,
    Parent           = RemoteListView,
    Stroke(C.Border),
    ListLayout(Enum.FillDirection.Horizontal, Enum.HorizontalAlignment.Left, 0),
})
TabBar.UIListLayout.HorizontalFlex = Enum.UIFlexAlignment.Fill

local function RemoteTabButton(text)
    local b = New("TextButton", {
        Size             = UDim2.new(0.5, 0, 1, 0),
        BackgroundColor3 = C.AccentDim,
        BackgroundTransparency = 1,
        Text             = text,
        TextSize         = 15,
        FontFace         = FONT_BOLD,
        TextColor3       = C.TextDim,
        ZIndex           = 5,
        Parent           = TabBar,
    })
    -- bottom indicator bar
    local indicator = New("Frame", {
        AnchorPoint      = Vector2.new(0, 1),
        Position         = UDim2.fromScale(0, 1),
        Size             = UDim2.new(1, 0, 0, 2),
        BackgroundColor3 = C.Accent,
        BackgroundTransparency = 1,
        ZIndex           = 6,
        Parent           = b,
    })
    return b, indicator
end

local OutTabBtn, OutIndicator = RemoteTabButton("Outgoing")
local IncTabBtn, IncIndicator = RemoteTabButton("Incoming")

local RemoteScroll = New("ScrollingFrame", {
    Position               = UDim2.fromOffset(0, 40),
    Size                   = UDim2.new(1, 0, 1, -40),
    BackgroundTransparency = 1,
    ScrollBarThickness     = 3,
    ScrollBarImageColor3   = C.Border,
    AutomaticCanvasSize    = Enum.AutomaticSize.Y,
    CanvasSize             = UDim2.fromScale(0, 0),
    ZIndex                 = 4,
    Parent                 = RemoteListView,
    ListLayout(Enum.FillDirection.Vertical, Enum.HorizontalAlignment.Left, 0),
})

local ActiveRemoteType = "Outgoing"
local CurrentLog       = nil
local CurrentCallLog   = nil   -- the Log being shown in CallListView

local function SetRemoteTab(tabType)
    ActiveRemoteType = tabType
    local isOut = tabType == "Outgoing"
    Tween(OutTabBtn,   TWEEN_FAST, {BackgroundTransparency = isOut  and 0.85 or 1})
    Tween(IncTabBtn,   TWEEN_FAST, {BackgroundTransparency = isOut  and 1 or 0.85})
    Tween(OutIndicator,TWEEN_FAST, {BackgroundTransparency = isOut  and 0 or 1})
    Tween(IncIndicator,TWEEN_FAST, {BackgroundTransparency = isOut  and 1 or 0})
    OutTabBtn.TextColor3 = isOut  and C.Accent or C.TextDim
    IncTabBtn.TextColor3 = isOut  and C.TextDim or C.Accent
end

SetRemoteTab("Outgoing")

OutTabBtn.MouseButton1Click:Connect(function() SetRemoteTab("Outgoing") end)
IncTabBtn.MouseButton1Click:Connect(function() SetRemoteTab("Incoming") end)

-- Map: Instance → remote row Frame
local RemoteRows = {}

local function MakeRemoteRow(log)
    local inst     = log.Instance
    local cls      = inst.ClassName
    local color    = REMOTE_COLORS[cls] or C.TextDim
    local icon     = REMOTE_ICONS[cls]

    local row = New("Frame", {
        Size             = UDim2.new(1, 0, 0, ROW_REMOTE),
        BackgroundColor3 = C.Card,
        BackgroundTransparency = 1,
        ZIndex           = 5,
        Parent           = RemoteScroll,
        Pad(12, 12, 0, 0),
    })

    -- left color stripe
    New("Frame", {
        Size             = UDim2.new(0, 3, 1, -16),
        AnchorPoint      = Vector2.new(0, 0.5),
        Position         = UDim2.fromScale(0, 0.5),
        BackgroundColor3 = color,
        Corner(2),
        Parent           = row,
    })

    -- remote icon
    local iconImg = New("ImageLabel", {
        Position  = UDim2.fromOffset(16, 0),
        AnchorPoint = Vector2.new(0, 0.5),
        Position  = UDim2.new(0, 16, 0.5, 0),
        Size      = UDim2.fromOffset(22, 22),
        Image     = icon or "",
        ZIndex    = 6,
        Parent    = row,
    })

    -- remote name
    local nameL = New("TextLabel", {
        AnchorPoint  = Vector2.new(0, 0.5),
        Position     = UDim2.new(0, 46, 0.5, -7),
        Size         = UDim2.new(1, -100, 0, 20),
        Text         = inst.Name,
        TextSize     = 15,
        FontFace     = FONT_BOLD,
        TextColor3   = C.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex       = 6,
        Parent       = row,
    })

    -- class label below name
    New("TextLabel", {
        AnchorPoint  = Vector2.new(0, 0.5),
        Position     = UDim2.new(0, 46, 0.5, 8),
        Size         = UDim2.new(1, -100, 0, 14),
        Text         = cls,
        TextSize     = 12,
        TextColor3   = C.TextMuted,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex       = 6,
        Parent       = row,
    })

    -- call count badge
    local badge = New("Frame", {
        AnchorPoint      = Vector2.new(1, 0.5),
        Position         = UDim2.new(1, 0, 0.5, 0),
        Size             = UDim2.fromOffset(40, 22),
        BackgroundColor3 = C.AccentDim,
        ZIndex           = 6,
        Parent           = row,
        Corner(11),
    })
    local callCountL = New("TextLabel", {
        Size       = UDim2.fromScale(1, 1),
        Text       = "0",
        TextSize   = 12,
        FontFace   = FONT_BOLD,
        TextColor3 = C.Text,
        ZIndex     = 7,
        Parent     = badge,
    })

    -- separator line
    New("Frame", {
        AnchorPoint      = Vector2.new(0, 1),
        Position         = UDim2.fromScale(0, 1),
        Size             = UDim2.new(1, -12, 0, 1),
        BackgroundColor3 = C.Border,
        ZIndex           = 5,
        Parent           = row,
    })

    -- tap to open calls
    local tapBtn = New("TextButton", {
        Size             = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Text             = "",
        ZIndex           = 8,
        Parent           = row,
    })

    ConnectTap(tapBtn, function(kind)
        if kind == "hold" then
            -- long press → bottom sheet
            OpenBottomSheet({
                {
                    icon = "⊡",
                    text = log.Ignored and "Un-ignore Remote" or "Ignore Remote",
                    callback = function()
                        log:Toggle_Ignore()
                        Toast((log.Ignored and "Ignoring " or "Un-ignoring ") .. inst.Name)
                        if log.Ignored then
                            row.Parent = nil
                        end
                    end,
                },
                {
                    icon  = "⊠",
                    text  = log.Blocked and "Unblock Remote" or "Block Remote",
                    color = log.Blocked and C.Green or C.Red,
                    callback = function()
                        log:Toggle_Block()
                        Toast((log.Blocked and "Blocking " or "Unblocking ") .. inst.Name)
                    end,
                },
                {
                    icon = "⊘",
                    text = "Clear Calls",
                    callback = function()
                        table.clear(log.Calls)
                        table.clear(log.GameCalls)
                        callCountL.Text = "0"
                        Toast("Cleared calls for " .. inst.Name)
                    end,
                },
                {
                    icon = "⎘",
                    text = "Copy Remote Path",
                    callback = function()
                        local ok, path = pcall(function() return inst:GetFullName() end)
                        if ok and setclipboard then
                            pcall(setclipboard, "game." .. path)
                            Toast("Copied path to clipboard")
                        else
                            Toast("setclipboard not available", "error")
                        end
                    end,
                },
            })
        else
            -- normal tap → show call list
            CurrentCallLog = log
            OpenCallList(log)
        end
    end, 0.4)

    -- status indicator (blocked/ignored) badge
    local statusDot = New("Frame", {
        AnchorPoint      = Vector2.new(1, 0),
        Position         = UDim2.new(1, 0, 0, 4),
        Size             = UDim2.fromOffset(8, 8),
        BackgroundColor3 = C.Green,
        BackgroundTransparency = 1,
        Corner(4),
        ZIndex           = 9,
        Parent           = row,
    })

    return {
        frame      = row,
        callCountL = callCountL,
        nameL      = nameL,
        statusDot  = statusDot,
        badge      = badge,
        log        = log,
    }
end

-- ── 18.2  Call List View ─────────────────────────────────────────────────────
local CallListHeader = New("Frame", {
    Size             = UDim2.new(1, 0, 0, 44),
    BackgroundColor3 = C.Surface,
    ZIndex           = 4,
    Parent           = CallListView,
    Stroke(C.Border),
    Pad(12, 12, 0, 0),
})

local CallListTitle = New("TextLabel", {
    AnchorPoint  = Vector2.new(0, 0.5),
    Position     = UDim2.fromScale(0, 0.5),
    Size         = UDim2.new(1, -60, 1, 0),
    Text         = "Calls",
    TextSize     = 16,
    FontFace     = FONT_BOLD,
    TextColor3   = C.Text,
    TextXAlignment = Enum.TextXAlignment.Left,
    ZIndex       = 5,
    Parent       = CallListHeader,
})

local ClearCallsBtn = New("TextButton", {
    AnchorPoint      = Vector2.new(1, 0.5),
    Position         = UDim2.fromScale(1, 0.5),
    Size             = UDim2.fromOffset(70, 30),
    BackgroundColor3 = C.Card,
    Text             = "Clear",
    TextSize         = 13,
    TextColor3       = C.TextDim,
    ZIndex           = 5,
    Parent           = CallListHeader,
    Corner(6),
})

local CallScroll = New("ScrollingFrame", {
    Position               = UDim2.fromOffset(0, 44),
    Size                   = UDim2.new(1, 0, 1, -44),
    BackgroundTransparency = 1,
    ScrollBarThickness     = 3,
    ScrollBarImageColor3   = C.Border,
    AutomaticCanvasSize    = Enum.AutomaticSize.Y,
    CanvasSize             = UDim2.fromScale(0, 0),
    ZIndex                 = 4,
    Parent                 = CallListView,
    ListLayout(Enum.FillDirection.Vertical, Enum.HorizontalAlignment.Left, 0),
})

local OpenCallDetail   -- forward declaration

local function BuildCallRow(callIndex, callInfo, log)
    local args = callInfo.Arguments or {}
    local argCount = args.n or #args

    local row = New("Frame", {
        Size             = UDim2.new(1, 0, 0, ROW_CALL),
        BackgroundColor3 = C.Card,
        BackgroundTransparency = 1,
        ZIndex           = 5,
        Parent           = CallScroll,
        Pad(14, 14, 0, 0),
    })

    -- index label
    New("TextLabel", {
        AnchorPoint  = Vector2.new(0, 0.5),
        Position     = UDim2.fromScale(0, 0.5),
        Size         = UDim2.fromOffset(34, ROW_CALL),
        Text         = "#" .. callIndex,
        TextSize     = 12,
        TextColor3   = C.TextMuted,
        FontFace     = FONT_MONO,
        ZIndex       = 6,
        Parent       = row,
    })

    -- arg summary
    local argParts = {}
    for i = 1, math.min(argCount, 3) do
        table.insert(argParts, QuickSerialize(args[i]))
    end
    if argCount > 3 then table.insert(argParts, "...") end
    local argStr = "(" .. table.concat(argParts, ", ") .. ")"

    New("TextLabel", {
        AnchorPoint    = Vector2.new(0, 0.5),
        Position       = UDim2.new(0, 38, 0.5, 0),
        Size           = UDim2.new(1, -100, 1, 0),
        Text           = argStr,
        TextSize       = 13,
        TextColor3     = C.TextDim,
        FontFace       = FONT_MONO,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate   = Enum.TextTruncate.AtEnd,
        ZIndex         = 6,
        Parent         = row,
    })

    -- arg count badge
    if argCount > 0 then
        local b = New("Frame", {
            AnchorPoint      = Vector2.new(1, 0.5),
            Position         = UDim2.fromScale(1, 0.5),
            Size             = UDim2.fromOffset(34, 20),
            BackgroundColor3 = C.Card,
            ZIndex           = 6,
            Parent           = row,
            Corner(10),
            Stroke(C.Border),
        })
        New("TextLabel", {
            Size       = UDim2.fromScale(1, 1),
            Text       = argCount .. " arg" .. (argCount == 1 and "" or "s"),
            TextSize   = 11,
            TextColor3 = C.TextDim,
            ZIndex     = 7,
            Parent     = b,
        })
    end

    -- separator
    New("Frame", {
        AnchorPoint      = Vector2.new(0, 1),
        Position         = UDim2.fromScale(0, 1),
        Size             = UDim2.new(1, -12, 0, 1),
        BackgroundColor3 = C.Border,
        ZIndex           = 5,
        Parent           = row,
    })

    -- tap for detail
    local tapBtn = New("TextButton", {
        Size             = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Text             = "",
        ZIndex           = 8,
        Parent           = row,
    })

    ConnectTap(tapBtn, function(kind)
        if kind == "hold" then
            OpenBottomSheet({
                {
                    icon = "⎘",
                    text = "Copy Call Code",
                    callback = function()
                        local code = BuildCallCode(log, setmetatable({Instance=log.Instance, Type=log.Type}, {__index=callInfo}))
                        if setclipboard then
                            pcall(setclipboard, code)
                            Toast("Copied code to clipboard")
                        else
                            Toast("setclipboard not available", "error")
                        end
                    end,
                },
                {
                    icon = "◷",
                    text = "Copy Arguments",
                    callback = function()
                        local parts = {}
                        for i = 1, (args.n or #args) do
                            table.insert(parts, QuickSerialize(args[i]))
                        end
                        if setclipboard then
                            pcall(setclipboard, table.concat(parts, ", "))
                            Toast("Copied arguments")
                        end
                    end,
                },
            })
        else
            OpenCallDetail(callIndex, callInfo, log)
        end
    end, 0.4)

    return row
end

function OpenCallList(log)
    -- clear previous rows
    for _, c in CallScroll:GetChildren() do
        if c:IsA("GuiObject") then c:Destroy() end
    end

    CallListTitle.Text = log.Instance.Name .. "  ·  " .. log.Type
    CallScroll.CanvasPosition = Vector2.zero

    -- populate rows (latest first)
    local calls = log.Calls
    for i = #calls, math.max(1, #calls - 99), -1 do
        BuildCallRow(i, calls[i], log)
    end

    PushView(CallListView)

    ClearCallsBtn.MouseButton1Click:Connect(function()
        table.clear(log.Calls)
        table.clear(log.GameCalls)
        for _, c in CallScroll:GetChildren() do
            if c:IsA("GuiObject") then c:Destroy() end
        end
        Toast("Cleared calls for " .. log.Instance.Name)
    end)
end

-- ── 18.3  Call Detail View ───────────────────────────────────────────────────
local DetailTabBar = New("Frame", {
    Size             = UDim2.new(1, 0, 0, 44),
    BackgroundColor3 = C.Surface,
    ZIndex           = 4,
    Parent           = CallDetailView,
    Stroke(C.Border),
    ListLayout(Enum.FillDirection.Horizontal, Enum.HorizontalAlignment.Left, 0),
})
DetailTabBar.UIListLayout.HorizontalFlex = Enum.UIFlexAlignment.Fill

local DetailScroll = New("ScrollingFrame", {
    Position               = UDim2.fromOffset(0, 44),
    Size                   = UDim2.new(1, 0, 1, -44),
    BackgroundTransparency = 1,
    ScrollBarThickness     = 3,
    ScrollBarImageColor3   = C.Border,
    AutomaticCanvasSize    = Enum.AutomaticSize.Y,
    CanvasSize             = UDim2.fromScale(0, 0),
    ZIndex                 = 4,
    Parent                 = CallDetailView,
})

local DetailContent = New("Frame", {
    Size                   = UDim2.fromScale(1, 1),
    BackgroundTransparency = 1,
    ZIndex                 = 5,
    Parent                 = DetailScroll,
    Pad(14, 14, 10, 14),
    ListLayout(Enum.FillDirection.Vertical, Enum.HorizontalAlignment.Left, 10),
})

local DetailCode = New("Frame", {
    Size                   = UDim2.fromScale(1, 1),
    BackgroundTransparency = 1,
    ZIndex                 = 5,
    Visible                = false,
    Parent                 = DetailScroll,
    Pad(0, 0, 10, 14),
})

local CodeLabel = New("TextLabel", {
    AutomaticSize  = Enum.AutomaticSize.XY,
    Text           = "",
    TextSize       = 13,
    FontFace       = FONT_MONO,
    TextColor3     = C.Text,
    TextXAlignment = Enum.TextXAlignment.Left,
    RichText       = true,
    ZIndex         = 6,
    Parent         = DetailCode,
    Pad(14, 14, 0, 0),
})

local CopyCodeBtn = New("TextButton", {
    AnchorPoint      = Vector2.new(1, 0),
    Position         = UDim2.new(1, -14, 0, 10),
    Size             = UDim2.fromOffset(70, 28),
    BackgroundColor3 = C.AccentDim,
    Text             = "Copy",
    TextSize         = 13,
    TextColor3       = C.Text,
    ZIndex           = 7,
    Parent           = DetailCode,
    Corner(6),
})

local ActiveDetailTab = "args"

local function DetailTab(text, key)
    local b = New("TextButton", {
        Size             = UDim2.new(0, 0, 1, 0),
        AutomaticSize    = Enum.AutomaticSize.X,
        BackgroundColor3 = C.AccentDim,
        BackgroundTransparency = 1,
        Text             = text,
        TextSize         = 14,
        FontFace         = FONT_BOLD,
        TextColor3       = C.TextDim,
        ZIndex           = 5,
        Parent           = DetailTabBar,
        Pad(16, 16, 0, 0),
    })
    local ind = New("Frame", {
        AnchorPoint      = Vector2.new(0, 1),
        Position         = UDim2.fromScale(0, 1),
        Size             = UDim2.new(1, 0, 0, 2),
        BackgroundColor3 = C.Accent,
        BackgroundTransparency = 1,
        ZIndex           = 6,
        Parent           = b,
    })

    b.MouseButton1Click:Connect(function()
        ActiveDetailTab = key
        -- update all tabs
        for _, c in DetailTabBar:GetChildren() do
            if c:IsA("TextButton") then
                c.TextColor3 = C.TextDim
                local i = c:FindFirstChild("Frame")
                if i then i.BackgroundTransparency = 1 end
            end
        end
        b.TextColor3 = C.Accent
        ind.BackgroundTransparency = 0
        DetailContent.Visible = key == "args"
        DetailCode.Visible    = key == "code"
    end)

    return b, ind
end

local ArgsTabBtn, ArgsTabInd = DetailTab("Arguments", "args")
local CodeTabBtn, CodeTabInd = DetailTab("Code",      "code")

-- set args as default active
ArgsTabBtn.TextColor3 = C.Accent
ArgsTabInd.BackgroundTransparency = 0

local function MakeArgRow(idx, value)
    local row = New("Frame", {
        Size             = UDim2.new(1, 0, 0, 0),
        AutomaticSize    = Enum.AutomaticSize.Y,
        BackgroundColor3 = C.Card,
        ZIndex           = 6,
        Parent           = DetailContent,
        Corner(8),
        Pad(12, 12, 10, 10),
    })

    New("TextLabel", {
        Size           = UDim2.new(1, 0, 0, 16),
        Text           = "arg[" .. idx .. "]  ·  " .. typeof(value),
        TextSize       = 11,
        TextColor3     = C.TextMuted,
        FontFace       = FONT_BOLD,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex         = 7,
        Parent         = row,
    })

    New("TextLabel", {
        Position       = UDim2.fromOffset(0, 18),
        Size           = UDim2.new(1, 0, 0, 0),
        AutomaticSize  = Enum.AutomaticSize.Y,
        Text           = QuickSerialize(value),
        TextSize       = 13,
        FontFace       = FONT_MONO,
        TextColor3     = C.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextWrapped    = true,
        ZIndex         = 7,
        Parent         = row,
    })

    return row
end

function OpenCallDetail(callIndex, callInfo, log)
    -- clear
    for _, c in DetailContent:GetChildren() do
        if c:IsA("GuiObject") then c:Destroy() end
    end

    ActiveDetailTab = "args"
    DetailContent.Visible = true
    DetailCode.Visible    = false
    ArgsTabBtn.TextColor3 = C.Accent
    ArgsTabInd.BackgroundTransparency = 0
    CodeTabBtn.TextColor3 = C.TextDim
    CodeTabInd.BackgroundTransparency = 1

    local args = callInfo.Arguments or {}
    local n    = args.n or #args

    if n == 0 then
        New("TextLabel", {
            Size           = UDim2.new(1, 0, 0, 40),
            Text           = "No arguments.",
            TextSize       = 14,
            TextColor3     = C.TextMuted,
            ZIndex         = 6,
            Parent         = DetailContent,
        })
    else
        for i = 1, n do
            MakeArgRow(i, args[i])
        end
    end

    -- build code
    local data = setmetatable({Instance = log.Instance, Type = log.Type}, {__index = callInfo})
    local code = BuildCallCode(log, data)
    CodeLabel.Text = HighlightCode(code)

    CopyCodeBtn.MouseButton1Click:Connect(function()
        if setclipboard then
            pcall(setclipboard, code)
            Toast("Code copied to clipboard")
        else
            Toast("setclipboard not available", "error")
        end
    end)

    DetailScroll.CanvasPosition = Vector2.zero
    PushView(CallDetailView)
end

-- ─────────────────────────────────────────────────────────────────────────────
-- 19. REAL-TIME UPDATE — wire Communicator events to UI
-- ─────────────────────────────────────────────────────────────────────────────
Communicator.Event:Connect(function(inst, logType, callIndex)
    if Unloaded then return end

    local log = Logs[logType][inst]
    if not log then return end

    -- only show rows matching the active tab
    if logType ~= ActiveRemoteType then return end

    local rowData = RemoteRows[inst]
    if not rowData then
        rowData = MakeRemoteRow(log)
        RemoteRows[inst] = rowData
    end

    -- ensure row is parented
    if rowData.frame.Parent ~= RemoteScroll then
        rowData.frame.Parent = RemoteScroll
    end

    -- update call count
    local count = #log.Calls
    rowData.callCountL.Text = tostring(count)

    -- if we're currently looking at this log's call list, append new row live
    if CurrentCallLog == log and CallListView.Visible then
        BuildCallRow(callIndex, log.Calls[callIndex], log)
    end
end)

-- Also update rows when switching tabs
local function RefreshRemoteList()
    for inst, rowData in pairs(RemoteRows) do
        rowData.frame.Parent = nil
    end

    for inst, log in pairs(Logs[ActiveRemoteType]) do
        if #log.Calls > 0 and not log.Ignored then
            local rowData = RemoteRows[inst]
            if not rowData then
                rowData = MakeRemoteRow(log)
                RemoteRows[inst] = rowData
            end
            rowData.callCountL.Text = tostring(#log.Calls)
            rowData.frame.Parent = RemoteScroll
        end
    end
end

OutTabBtn.MouseButton1Click:Connect(RefreshRemoteList)
IncTabBtn.MouseButton1Click:Connect(RefreshRemoteList)

-- ─────────────────────────────────────────────────────────────────────────────
-- 20. SEARCH  (full-screen overlay, slide from top)
-- ─────────────────────────────────────────────────────────────────────────────
local SearchOverlay = New("Frame", {
    Size             = UDim2.fromScale(1, 1),
    BackgroundColor3 = C.Bg,
    Visible          = false,
    ZIndex           = 7000,
    Parent           = MainFrame,
    Pad(0, 0, TOPBAR_H, 0),
})

local SearchTopRow = New("Frame", {
    Size             = UDim2.new(1, 0, 0, 52),
    BackgroundColor3 = C.Surface,
    ZIndex           = 7001,
    Parent           = SearchOverlay,
    Stroke(C.Border),
    Pad(12, 12, 0, 0),
    ListLayout(Enum.FillDirection.Horizontal, Enum.HorizontalAlignment.Left, 8),
})

local SearchBox = New("TextBox", {
    Size           = UDim2.new(1, -50, 1, 0),
    PlaceholderText= "Search remotes…",
    Text           = "",
    TextSize       = 16,
    TextColor3     = C.Text,
    PlaceholderColor3 = C.TextMuted,
    TextXAlignment = Enum.TextXAlignment.Left,
    ZIndex         = 7002,
    Parent         = SearchTopRow,
    Pad(4, 4, 0, 0),
})

local SearchClose = New("TextButton", {
    Size     = UDim2.fromOffset(44, 44),
    Text     = "✕",
    TextSize = 18,
    TextColor3 = C.TextDim,
    ZIndex   = 7002,
    Parent   = SearchTopRow,
})

local SearchResults = New("ScrollingFrame", {
    Position               = UDim2.fromOffset(0, 52),
    Size                   = UDim2.new(1, 0, 1, -52),
    BackgroundTransparency = 1,
    ScrollBarThickness     = 3,
    AutomaticCanvasSize    = Enum.AutomaticSize.Y,
    CanvasSize             = UDim2.fromScale(0, 0),
    ZIndex                 = 7001,
    Parent                 = SearchOverlay,
    ListLayout(Enum.FillDirection.Vertical, Enum.HorizontalAlignment.Left, 0),
})

local function OpenSearch()
    SearchOverlay.Visible = true
    SearchBox:CaptureFocus()
end

local function CloseSearch()
    SearchOverlay.Visible = false
    SearchBox.Text = ""
    for _, c in SearchResults:GetChildren() do
        if c:IsA("GuiObject") then c:Destroy() end
    end
end

SearchClose.MouseButton1Click:Connect(CloseSearch)
SearchBtn.MouseButton1Click:Connect(OpenSearch)

local function RebuildSearchResults(query)
    for _, c in SearchResults:GetChildren() do
        if c:IsA("GuiObject") then c:Destroy() end
    end

    query = query:lower()

    for logType, category in pairs(Logs) do
        for inst, log in pairs(category) do
            if inst.Name:lower():find(query, 1, true) then
                local row = New("Frame", {
                    Size             = UDim2.new(1, 0, 0, ROW_REMOTE),
                    BackgroundTransparency = 1,
                    ZIndex           = 7002,
                    Parent           = SearchResults,
                    Pad(14, 14, 0, 0),
                })

                New("TextLabel", {
                    AnchorPoint  = Vector2.new(0, 0.5),
                    Position     = UDim2.fromScale(0, 0.5),
                    Size         = UDim2.new(0.7, 0, 0, 20),
                    Text         = inst.Name,
                    TextSize     = 15,
                    FontFace     = FONT_BOLD,
                    TextColor3   = C.Text,
                    TextXAlignment = Enum.TextXAlignment.Left,
                    ZIndex       = 7003,
                    Parent       = row,
                })

                New("TextLabel", {
                    AnchorPoint  = Vector2.new(1, 0.5),
                    Position     = UDim2.fromScale(1, 0.5),
                    Size         = UDim2.new(0.3, 0, 1, 0),
                    Text         = logType .. " · " .. inst.ClassName,
                    TextSize     = 12,
                    TextColor3   = C.TextMuted,
                    TextXAlignment = Enum.TextXAlignment.Right,
                    ZIndex       = 7003,
                    Parent       = row,
                })

                New("Frame", {
                    AnchorPoint      = Vector2.new(0, 1),
                    Position         = UDim2.fromScale(0, 1),
                    Size             = UDim2.new(1, 0, 0, 1),
                    BackgroundColor3 = C.Border,
                    ZIndex           = 7002,
                    Parent           = row,
                })

                local tapBtn = New("TextButton", {
                    Size             = UDim2.fromScale(1, 1),
                    BackgroundTransparency = 1,
                    Text             = "",
                    ZIndex           = 7004,
                    Parent           = row,
                })
                tapBtn.MouseButton1Click:Connect(function()
                    CloseSearch()
                    SwitchPage("spy")
                    SetRemoteTab(logType)
                    RefreshRemoteList()
                    CurrentCallLog = log
                    OpenCallList(log)
                end)
            end
        end
    end
end

SearchBox:GetPropertyChangedSignal("Text"):Connect(function()
    local q = SearchBox.Text
    if #q >= 1 then
        RebuildSearchResults(q)
    else
        for _, c in SearchResults:GetChildren() do
            if c:IsA("GuiObject") then c:Destroy() end
        end
    end
end)

-- ─────────────────────────────────────────────────────────────────────────────
-- 21. SETTINGS PAGE  (mobile-adapted)
-- ─────────────────────────────────────────────────────────────────────────────
local SettingsScroll = New("ScrollingFrame", {
    Size                   = UDim2.fromScale(1, 1),
    BackgroundTransparency = 1,
    ScrollBarThickness     = 3,
    AutomaticCanvasSize    = Enum.AutomaticSize.Y,
    CanvasSize             = UDim2.fromScale(0, 0),
    ZIndex                 = 3,
    Parent                 = SettingsPage,
    ListLayout(Enum.FillDirection.Vertical, Enum.HorizontalAlignment.Left, 0),
    Pad(0, 0, 12, 24),
})

local function SettingsSection(title)
    local hdr = New("TextLabel", {
        Size           = UDim2.new(1, 0, 0, 38),
        Text           = title,
        TextSize       = 12,
        FontFace       = FONT_BOLD,
        TextColor3     = C.TextMuted,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex         = 4,
        Parent         = SettingsScroll,
        Pad(18, 18, 16, 4),
    })
    return hdr
end

local function SettingsRow(label, trailing)
    local row = New("Frame", {
        Size             = UDim2.new(1, 0, 0, 52),
        BackgroundTransparency = 1,
        ZIndex           = 4,
        Parent           = SettingsScroll,
        Pad(18, 18, 0, 0),
    })
    New("TextLabel", {
        AnchorPoint  = Vector2.new(0, 0.5),
        Position     = UDim2.fromScale(0, 0.5),
        Size         = UDim2.new(0.6, 0, 1, 0),
        Text         = label,
        TextSize     = 15,
        TextColor3   = C.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex       = 5,
        Parent       = row,
    })
    New("Frame", {
        AnchorPoint      = Vector2.new(0, 1),
        Position         = UDim2.fromScale(0, 1),
        Size             = UDim2.new(1, 0, 0, 1),
        BackgroundColor3 = C.Border,
        ZIndex           = 4,
        Parent           = row,
    })
    return row
end

local function SettingsToggle(label, stateKey, default, callback)
    local row  = SettingsRow(label)
    local value = SaveManager:GetState(stateKey, default)

    local track = New("Frame", {
        AnchorPoint      = Vector2.new(1, 0.5),
        Position         = UDim2.fromScale(1, 0.5),
        Size             = UDim2.fromOffset(44, 26),
        BackgroundColor3 = value and C.Green or C.Card,
        ZIndex           = 6,
        Parent           = row,
        Corner(13),
    })
    local knob = New("Frame", {
        AnchorPoint      = value and Vector2.new(1, 0.5) or Vector2.new(0, 0.5),
        Position         = value and UDim2.new(1, -3, 0.5, 0) or UDim2.new(0, 3, 0.5, 0),
        Size             = UDim2.fromOffset(20, 20),
        BackgroundColor3 = C.Text,
        ZIndex           = 7,
        Parent           = track,
        Corner(10),
    })

    local tapBtn = New("TextButton", {
        Size             = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Text             = "",
        ZIndex           = 8,
        Parent           = row,
    })

    tapBtn.MouseButton1Click:Connect(function()
        value = not value
        SaveManager:SetState(stateKey, value)
        Tween(track, TWEEN_FAST, {BackgroundColor3 = value and C.Green or C.Card})
        Tween(knob, TWEEN_FAST, {
            AnchorPoint = value and Vector2.new(1, 0.5) or Vector2.new(0, 0.5),
            Position    = value and UDim2.new(1, -3, 0.5, 0) or UDim2.new(0, 3, 0.5, 0),
        })
        if callback then callback(value) end
    end)

    return row
end

local function SettingsAction(label, sublabel, onTap)
    local row = SettingsRow(label)
    if sublabel then
        local sub = row:FindFirstChildOfClass("TextLabel")
        New("TextLabel", {
            AnchorPoint    = Vector2.new(0, 0),
            Position       = UDim2.new(0, 0, 0.5, 0),
            Size           = UDim2.new(0.7, 0, 0.5, 0),
            Text           = sublabel,
            TextSize       = 12,
            TextColor3     = C.TextMuted,
            TextXAlignment = Enum.TextXAlignment.Left,
            ZIndex         = 5,
            Parent         = row,
        })
        if sub then
            sub.Size = UDim2.new(0.7, 0, 0.5, 0)
        end
    end
    New("TextLabel", {
        AnchorPoint  = Vector2.new(1, 0.5),
        Position     = UDim2.fromScale(1, 0.5),
        Size         = UDim2.fromOffset(20, 20),
        Text         = "›",
        TextSize     = 22,
        TextColor3   = C.TextMuted,
        ZIndex       = 5,
        Parent       = row,
    })
    local tapBtn = New("TextButton", {
        Size             = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Text             = "",
        ZIndex           = 6,
        Parent           = row,
    })
    ConnectTap(tapBtn, onTap)
    return row
end

-- Populate settings
SettingsSection("EXECUTOR")
do
    local infoRow = New("Frame", {
        Size             = UDim2.new(1, 0, 0, 60),
        BackgroundColor3 = C.Card,
        ZIndex           = 4,
        Parent           = SettingsScroll,
        Corner(10),
        Pad(18, 18, 10, 10),
    })
    New("TextLabel", {
        Size           = UDim2.fromScale(1, 0.5),
        Text           = "Executor: " .. ExecName,
        TextSize       = 14,
        FontFace       = FONT_BOLD,
        TextColor3     = C.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex         = 5,
        Parent         = infoRow,
    })
    local caps = {}
    for k, v in pairs(ExecSupport) do
        if v then table.insert(caps, k) end
    end
    New("TextLabel", {
        Position       = UDim2.fromScale(0, 0.5),
        Size           = UDim2.fromScale(1, 0.5),
        Text           = "Caps: " .. table.concat(caps, ", "),
        TextSize       = 11,
        TextColor3     = C.TextMuted,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate   = Enum.TextTruncate.AtEnd,
        ZIndex         = 5,
        Parent         = infoRow,
    })
end

SettingsSection("FILTER")
SettingsToggle("Ignore BindableEvent",    "FilterBindableEvent",    true,  function(v) IgnoredByDefault.BindableEvent    = v end)
SettingsToggle("Ignore BindableFunction", "FilterBindableFunction", true,  function(v) IgnoredByDefault.BindableFunction = v end)
SettingsToggle("Auto-ignore Spammy",      "AutoIgnoreSpammy",       false, nil)
SettingsToggle("Show Executor Calls",     "ShowExecutorLogs",       true,  nil)
SettingsToggle("Log Blocked Remotes",     "LogBlockedRemotes",      false, nil)

SettingsSection("CODE GENERATION")
SettingsToggle("Show Cobalt Watermark",   "ShowWatermark",          true,  nil)

SettingsSection("ACTIONS")
SettingsAction("Clear All Logs", "Wipe every remote & call", function()
    for t, cat in pairs(Logs) do
        for inst, log in pairs(cat) do
            table.clear(log.Calls)
            table.clear(log.GameCalls)
            log.Index = 0
        end
    end
    for _, rowData in pairs(RemoteRows) do
        rowData.frame.Parent = nil
        rowData.callCountL.Text = "0"
    end
    table.clear(RemoteRows)
    Toast("All logs cleared", "success")
end)

SettingsAction("Unload Cobalt Mobile", "Stop intercepting, remove UI", function()
    OpenBottomSheet({
        {
            icon  = "⊠",
            text  = "Confirm Unload",
            color = C.Red,
            callback = function()
                Unloaded = true
                -- restore hooks
                if ExecSupport.getrawmetatable and Hooks["__namecall"] then
                    local mt = Hooks["__namecall"].mt
                    pcall(function()
                        if makewriteable then makewriteable(mt) end
                        mt.__namecall = Hooks["__namecall"].old
                    end)
                end
                for Func, Original in pairs(Hooks) do
                    if typeof(Func) == "function" and ExecSupport.hookfunction then
                        pcall(hookfunction, Func, Original)
                    end
                end
                for _, c in ipairs(Connections) do pcall(function() c:Disconnect() end) end
                Communicator:Destroy()
                ScreenGui:Destroy()
                FAB:Destroy()
                getgenv().CobaltMobileInitialized = false
                Toast("Cobalt Mobile unloaded", "info")
            end,
        },
        {icon = "─", text = "Cancel", callback = function() end},
    })
end)

SettingsSection("CREDITS")
do
    local credits = {
        {"upio & deivid",  "Original Cobalt developers"},
        {"shadcn",         "UI design inspiration"},
        {"lucide",         "Icon library"},
    }
    for _, cr in credits do
        local row = New("Frame", {
            Size             = UDim2.new(1, 0, 0, 48),
            BackgroundTransparency = 1,
            ZIndex           = 4,
            Parent           = SettingsScroll,
            Pad(18, 18, 0, 0),
        })
        New("TextLabel", {
            Size           = UDim2.new(1, 0, 0.5, 0),
            Text           = cr[1],
            TextSize       = 14,
            FontFace       = FONT_BOLD,
            TextColor3     = C.Text,
            TextXAlignment = Enum.TextXAlignment.Left,
            ZIndex         = 5,
            Parent         = row,
        })
        New("TextLabel", {
            Position       = UDim2.fromScale(0, 0.5),
            Size           = UDim2.fromScale(1, 0.5),
            Text           = cr[2],
            TextSize       = 12,
            TextColor3     = C.TextMuted,
            TextXAlignment = Enum.TextXAlignment.Left,
            ZIndex         = 5,
            Parent         = row,
        })
        New("Frame", {
            AnchorPoint      = Vector2.new(0, 1),
            Position         = UDim2.fromScale(0, 1),
            Size             = UDim2.new(1, 0, 0, 1),
            BackgroundColor3 = C.Border,
            ZIndex           = 4,
            Parent           = row,
        })
    end
end

-- ─────────────────────────────────────────────────────────────────────────────
-- 22. PLUGINS PAGE  (placeholder — list loaded plugins via global if available)
-- ─────────────────────────────────────────────────────────────────────────────
New("TextLabel", {
    AnchorPoint  = Vector2.new(0.5, 0.5),
    Position     = UDim2.fromScale(0.5, 0.5),
    Size         = UDim2.new(0.85, 0, 0, 80),
    Text         = "⬡\nPlugins\n\nPlugins from the full Cobalt\nsource can be loaded here.",
    TextSize     = 14,
    TextColor3   = C.TextMuted,
    ZIndex       = 3,
    Parent       = PluginsPage,
})

-- ─────────────────────────────────────────────────────────────────────────────
-- 23. INITIALISE
-- ─────────────────────────────────────────────────────────────────────────────
SwitchPage("spy")
Toast("Cobalt Mobile ready — " .. ExecName, "success")
