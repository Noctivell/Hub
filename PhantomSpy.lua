--[[
    ╔══════════════════════════════════════════╗
    ║         ◈ PHANTOM SPY  v2.0              ║
    ║   Elite Roblox Network Monitor           ║
    ║   Hooks: RE · RF · BE · BF · URE         ║
    ║   Style: Retro CRT Terminal              ║
    ╚══════════════════════════════════════════╝
    
    FEATURES (beats Cobalt + SimpleSpy + Hydroxide):
    · __namecall hook  →  all outgoing calls
    · OnClientEvent    →  all incoming calls
    · BindableEvent.Event + BindableFunction
    · UnreliableRemoteEvent (in + out)
    · Actor support (getactors / run_on_actor)
    · Per-remote Block / Unblock
    · Per-remote Ignore (silent skip)
    · Replay last captured call
    · R2S script generator → clipboard
    · Copy full remote path → clipboard
    · File log → writefile (workspace)
    · Search filter bar
    · Type toggles: RE | RF | BE | BF | URE
    · Direction toggle: IN / OUT / BOTH
    · Tabs: EVENTS | BLOCKED | SETTINGS
    · Draggable from title bar (mouse + touch)
    · Minimize → collapses to title bar only
    · X → destroys GUI
    · Right-click / long-press context menu
    · Debounced render (no lag on flood)
    · Retro CRT green-on-black aesthetic
]]

-- ══════════════════════════════════════════════════
--  SERVICES
-- ══════════════════════════════════════════════════
local Players        = game:GetService("Players")
local UserInputSvc   = game:GetService("UserInputService")
local RunSvc         = game:GetService("RunService")
local CoreGui        = game:GetService("CoreGui")
local TweenSvc       = game:GetService("TweenService")

local LocalPlayer = Players.LocalPlayer

-- ══════════════════════════════════════════════════
--  EXECUTOR COMPAT SHIMS
-- ══════════════════════════════════════════════════
local getrawmt    = getrawmetatable or debug and debug.getmetatable
local setro       = setreadonly    or (debug and debug.setreadonly) or function() end
local hookfn      = hookfunction   or (debug and debug.hookfunction)
local newcc       = newcclosure    or function(f) return f end
local gncm        = getnamecallmethod
local setclip     = setclipboard   or (Clipboard and Clipboard.set) or function() end
local wfile       = writefile      or function() end

-- ══════════════════════════════════════════════════
--  CONFIG
-- ══════════════════════════════════════════════════
local CFG = {
    ScriptName   = "PHANTOM SPY",
    Version      = "v2.0",
    MaxLogs      = 800,
    RefreshDelay = 0.05,   -- seconds between UI rebuilds

    -- Retro CRT palette
    C = {
        BG          = Color3.fromRGB(6,  10,  6 ),
        BGLight     = Color3.fromRGB(14, 20,  14),
        BGPanel     = Color3.fromRGB(10, 15,  10),
        BGHover     = Color3.fromRGB(0,  40,  15),
        Green       = Color3.fromRGB(0,  255, 80 ),
        GreenDim    = Color3.fromRGB(0,  160, 50 ),
        GreenFaint  = Color3.fromRGB(0,  55,  18 ),
        GreenGlow   = Color3.fromRGB(80, 255, 130),
        Cyan        = Color3.fromRGB(0,  220, 220),
        Yellow      = Color3.fromRGB(200,220, 0  ),
        Orange      = Color3.fromRGB(255,140, 0  ),
        Magenta     = Color3.fromRGB(200,0,   220),
        Red         = Color3.fromRGB(255,55,  55 ),
        White       = Color3.fromRGB(190,255, 195),
        Border      = Color3.fromRGB(0,  80,  25 ),
        BorderHi    = Color3.fromRGB(0,  255, 80 ),
    },

    -- Per-type color + label
    Types = {
        RemoteEvent          = { color = Color3.fromRGB(0, 255, 80),  label = "RE"  },
        RemoteFunction       = { color = Color3.fromRGB(0, 220, 220), label = "RF"  },
        BindableEvent        = { color = Color3.fromRGB(200,220,0),   label = "BE"  },
        BindableFunction     = { color = Color3.fromRGB(200,0, 220),  label = "BF"  },
        UnreliableRemoteEvent= { color = Color3.fromRGB(255,140,0),   label = "URE" },
    },
}

local C = CFG.C

-- ══════════════════════════════════════════════════
--  STATE
-- ══════════════════════════════════════════════════
local State = {
    Logs         = {},
    LogCount     = 0,
    Blocked      = {},  -- [path] = true
    Ignored      = {},  -- [path] = true

    FilterText   = "",
    Tab          = 1,   -- 1=Events 2=Blocked 3=Settings
    Minimized    = false,

    ShowRE       = true,
    ShowRF       = true,
    ShowBE       = true,
    ShowBF       = true,
    ShowURE      = true,
    ShowIN       = true,
    ShowOUT      = true,
}

-- ══════════════════════════════════════════════════
--  SERIALIZER  (handles all roblox types cleanly)
-- ══════════════════════════════════════════════════
local function Ser(v, d)
    d = d or 0
    if d > 5 then return "..." end
    local t = typeof(v)
    if t=="nil"     then return "nil"
    elseif t=="boolean" then return tostring(v)
    elseif t=="number"  then
        return v == math.floor(v) and tostring(v) or string.format("%.4f", v)
    elseif t=="string"  then return string.format("%q", v)
    elseif t=="Instance" then
        return string.format("[%s] %s", v.ClassName, v:GetFullName())
    elseif t=="Vector3" then
        return string.format("Vector3(%g, %g, %g)", v.X, v.Y, v.Z)
    elseif t=="Vector2" then
        return string.format("Vector2(%g, %g)", v.X, v.Y)
    elseif t=="CFrame"  then
        local p = v.Position
        local rx,ry,rz = v:ToEulerAnglesXYZ()
        return string.format("CFrame(%.2f,%.2f,%.2f | %.1f°,%.1f°,%.1f°)",
            p.X,p.Y,p.Z, math.deg(rx),math.deg(ry),math.deg(rz))
    elseif t=="Color3"  then
        return string.format("Color3(%d,%d,%d)",
            math.round(v.R*255), math.round(v.G*255), math.round(v.B*255))
    elseif t=="UDim2"   then
        return string.format("UDim2(%g{%g},%g{%g})",v.X.Scale,v.X.Offset,v.Y.Scale,v.Y.Offset)
    elseif t=="UDim"    then return string.format("UDim(%g,%g)",v.Scale,v.Offset)
    elseif t=="BrickColor" then return string.format("BrickColor(%q)", v.Name)
    elseif t=="EnumItem"   then return string.format("Enum.%s.%s", tostring(v.EnumType), v.Name)
    elseif t=="Rect"    then
        return string.format("Rect(%g,%g,%g,%g)",v.Min.X,v.Min.Y,v.Max.X,v.Max.Y)
    elseif t=="NumberRange" then
        return string.format("NumberRange(%g,%g)",v.Min,v.Max)
    elseif t=="NumberSequence"  then return "NumberSequence{..}"
    elseif t=="ColorSequence"   then return "ColorSequence{..}"
    elseif t=="buffer"  then return string.format("buffer[%d]", buffer.len(v))
    elseif t=="table"   then
        local parts, n = {}, 0
        for k,val in next, v do
            n += 1
            if n > 24 then table.insert(parts, "..."); break end
            local ks = type(k)=="string" and k or ("["..Ser(k,d+1).."]")
            table.insert(parts, ks.."="..Ser(val,d+1))
        end
        return "{"..table.concat(parts,", ").."}"
    else
        return "["..t.."]"
    end
end

local function SerArgs(args)
    local out = {}
    for i,v in ipairs(args) do out[i] = Ser(v) end
    return table.concat(out, ", ")
end

-- ══════════════════════════════════════════════════
--  R2S SCRIPT GENERATOR
-- ══════════════════════════════════════════════════
local function GenScript(log)
    local name = log.path:match("[^%.]+$") or log.path
    local argStr = SerArgs(log.args)
    local lines = {
        "-- ◈ Phantom Spy — Auto-Generated Script",
        string.format("-- Remote : %s (%s)", log.path, log.rtype),
        string.format("-- Dir    : %s  |  Time: %s", log.direction, log.time),
        "",
        "local remote = (function()",
        string.format('    for _, v in ipairs(game:GetDescendants()) do'),
        string.format('        if v.ClassName == "%s" and v.Name == "%s" then', log.rtype, name),
        '            return v',
        '        end',
        '    end',
        'end)()',
        "",
        "if not remote then warn('Remote not found'); return end",
        "",
    }

    if log.rtype == "RemoteEvent" then
        table.insert(lines, log.direction == "OUT"
            and string.format("remote:FireServer(%s)", argStr)
            or  string.format("remote:FireClient(game.Players.LocalPlayer, %s)", argStr))
    elseif log.rtype == "UnreliableRemoteEvent" then
        table.insert(lines, string.format("remote:FireServer(%s)", argStr))
    elseif log.rtype == "RemoteFunction" then
        table.insert(lines, log.direction == "OUT"
            and string.format("local result = remote:InvokeServer(%s)\nprint(result)", argStr)
            or  string.format("local result = remote:InvokeClient(game.Players.LocalPlayer, %s)\nprint(result)", argStr))
    elseif log.rtype == "BindableEvent" then
        table.insert(lines, string.format("remote:Fire(%s)", argStr))
    elseif log.rtype == "BindableFunction" then
        table.insert(lines, string.format("local result = remote:Invoke(%s)\nprint(result)", argStr))
    end

    return table.concat(lines, "\n")
end

-- ══════════════════════════════════════════════════
--  UI FACTORY HELPERS
-- ══════════════════════════════════════════════════
local Font = Enum.Font.Code

local function New(cls, props)
    local o = Instance.new(cls)
    for k,v in pairs(props) do
        if k ~= "Parent" and k ~= "Children" then
            pcall(function() o[k] = v end)
        end
    end
    if props.Children then
        for _, child in ipairs(props.Children) do
            child.Parent = o
        end
    end
    if props.Parent then o.Parent = props.Parent end
    return o
end

local function Stroke(parent, color, thick)
    return New("UIStroke", {
        Color = color or C.Border, Thickness = thick or 1,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
        Parent = parent,
    })
end

local function Btn(props, cb)
    local b = New("TextButton", {
        Font         = Font,
        TextSize     = props.TextSize or 11,
        TextColor3   = props.TextColor or C.Green,
        BackgroundColor3 = props.BG or C.BGLight,
        BorderSizePixel  = 0,
        AutoButtonColor  = false,
        Text         = props.Text or "",
        Size         = props.Size or UDim2.new(0,60,0,22),
        Position     = props.Pos  or UDim2.new(0,0,0,0),
        ZIndex       = props.Z    or 4,
        Parent       = props.Parent,
    })
    Stroke(b, props.StrokeColor or C.Border, 1)
    b.MouseEnter:Connect(function() b.BackgroundColor3 = C.BGHover end)
    b.MouseLeave:Connect(function() b.BackgroundColor3 = props.BG or C.BGLight end)
    if cb then b.MouseButton1Click:Connect(cb) end
    return b
end

local function Lbl(props)
    return New("TextLabel", {
        Font             = Font,
        TextSize         = props.TextSize  or 11,
        TextColor3       = props.TextColor or C.Green,
        BackgroundTransparency = props.BT  or 1,
        BackgroundColor3 = props.BG        or C.BG,
        BorderSizePixel  = 0,
        Text             = props.Text      or "",
        Size             = props.Size      or UDim2.new(1,0,0,16),
        Position         = props.Pos       or UDim2.new(0,0,0,0),
        TextXAlignment   = props.XA        or Enum.TextXAlignment.Left,
        TextTruncate     = props.Truncate  or Enum.TextTruncate.None,
        ZIndex           = props.Z         or 4,
        Parent           = props.Parent,
    })
end

-- ══════════════════════════════════════════════════
--  DESTROY EXISTING INSTANCE
-- ══════════════════════════════════════════════════
pcall(function()
    local old = CoreGui:FindFirstChild("PhantomSpy_GUI")
    if old then old:Destroy() end
    local old2 = LocalPlayer.PlayerGui:FindFirstChild("PhantomSpy_GUI")
    if old2 then old2:Destroy() end
end)

-- ══════════════════════════════════════════════════
--  ROOT GUI
-- ══════════════════════════════════════════════════
local Root = New("ScreenGui", {
    Name                 = "PhantomSpy_GUI",
    ResetOnSpawn         = false,
    ZIndexBehavior       = Enum.ZIndexBehavior.Sibling,
    IgnoreGuiInset       = true,
})

-- protect and parent
pcall(function()
    if syn and syn.protect_gui then syn.protect_gui(Root) end
    Root.Parent = CoreGui
end)
if not Root.Parent then
    pcall(function() Root.Parent = CoreGui end)
end
if not Root.Parent then
    Root.Parent = LocalPlayer.PlayerGui
end

-- ══════════════════════════════════════════════════
--  MAIN FRAME  (560 × 400)
-- ══════════════════════════════════════════════════
local W, H = 560, 410

local Main = New("Frame", {
    Name             = "Main",
    Size             = UDim2.new(0, W, 0, H),
    Position         = UDim2.new(0.5, -W/2, 0.5, -H/2),
    BackgroundColor3 = C.BG,
    BorderSizePixel  = 0,
    ZIndex           = 1,
    ClipsDescendants = false,
    Active           = true,
    Parent           = Root,
})
Stroke(Main, C.BorderHi, 1)

-- scanline overlay (purely aesthetic)
New("Frame", {
    Size             = UDim2.new(1,0,1,0),
    BackgroundColor3 = Color3.fromRGB(0,25,8),
    BackgroundTransparency = 0.96,
    BorderSizePixel  = 0,
    ZIndex           = 200,
    Active           = false,
    Parent           = Main,
})

-- ══════════════════════════════════════════════════
--  TITLE BAR
-- ══════════════════════════════════════════════════
local TitleH = 30

local TitleBar = New("Frame", {
    Name             = "TitleBar",
    Size             = UDim2.new(1,0,0,TitleH),
    Position         = UDim2.new(0,0,0,0),
    BackgroundColor3 = C.BGLight,
    BorderSizePixel  = 0,
    ZIndex           = 5,
    Parent           = Main,
})
Stroke(TitleBar, C.BorderHi, 1)

-- decorative left accent
New("Frame", {
    Size             = UDim2.new(0,3,1,0),
    BackgroundColor3 = C.Green,
    BorderSizePixel  = 0,
    ZIndex           = 6,
    Parent           = TitleBar,
})

Lbl({
    Text      = "◈ " .. CFG.ScriptName .. "  " .. CFG.Version,
    TextSize  = 13,
    TextColor = C.GreenGlow,
    Size      = UDim2.new(1,-72,1,0),
    Pos       = UDim2.new(0,12,0,0),
    Z         = 6,
    Parent    = TitleBar,
})

-- game name subtitle
Lbl({
    Text      = "[ "..game.Name:sub(1,28).." ]",
    TextSize  = 9,
    TextColor = C.GreenFaint,
    Size      = UDim2.new(0,180,0,12),
    Pos       = UDim2.new(0,12,1,-13),
    Z         = 6,
    Parent    = TitleBar,
})

-- Minimize ─
local MinBtn = Btn({
    Text      = "─",
    TextSize  = 14,
    TextColor = C.GreenDim,
    BG        = C.BGLight,
    Size      = UDim2.new(0,28,0,24),
    Pos       = UDim2.new(1,-60,0,3),
    Z         = 6,
    Parent    = TitleBar,
})

-- Close ✕
local CloseBtn = Btn({
    Text        = "✕",
    TextSize    = 12,
    TextColor   = C.Red,
    BG          = C.BGLight,
    StrokeColor = C.Red,
    Size        = UDim2.new(0,26,0,24),
    Pos         = UDim2.new(1,-28,0,3),
    Z           = 6,
    Parent      = TitleBar,
})
-- override leave color for close
CloseBtn.MouseLeave:Connect(function() CloseBtn.BackgroundColor3 = C.BGLight end)

-- ══════════════════════════════════════════════════
--  BODY  (below title bar)
-- ══════════════════════════════════════════════════
local Body = New("Frame", {
    Name             = "Body",
    Size             = UDim2.new(1,0,1,-TitleH),
    Position         = UDim2.new(0,0,0,TitleH),
    BackgroundColor3 = C.BG,
    BorderSizePixel  = 0,
    ZIndex           = 1,
    ClipsDescendants = true,
    Parent           = Main,
})

-- ── TAB BAR ──────────────────────────────────────
local TabH   = 26
local TabBar = New("Frame", {
    Size             = UDim2.new(1,0,0,TabH),
    BackgroundColor3 = C.BGPanel,
    BorderSizePixel  = 0,
    ZIndex           = 4,
    Parent           = Body,
})
New("Frame", {
    Size = UDim2.new(1,0,0,1), Position = UDim2.new(0,0,1,-1),
    BackgroundColor3 = C.Border, BorderSizePixel = 0, ZIndex = 5, Parent = TabBar,
})

local TabLabels = {"EVENTS","BLOCKED","SETTINGS"}
local TabBtns   = {}
for i, lbl in ipairs(TabLabels) do
    local tw = 88
    local tb = Btn({
        Text      = lbl,
        TextSize  = 10,
        TextColor = i==1 and C.Green or C.GreenDim,
        BG        = i==1 and C.BGLight or C.BGPanel,
        Size      = UDim2.new(0,tw,1,0),
        Pos       = UDim2.new(0,(i-1)*tw,0,0),
        Z         = 5,
        Parent    = TabBar,
    })
    tb.MouseLeave:Connect(function()
        tb.BackgroundColor3 = (State.Tab==i) and C.BGLight or C.BGPanel
    end)
    TabBtns[i] = tb
end

-- ── FILTER BAR ───────────────────────────────────
local FilterH   = 32
local FilterBar = New("Frame", {
    Name             = "FilterBar",
    Size             = UDim2.new(1,0,0,FilterH),
    Position         = UDim2.new(0,0,0,TabH),
    BackgroundColor3 = C.BGPanel,
    BorderSizePixel  = 0,
    ZIndex           = 4,
    Parent           = Body,
})
New("Frame", {
    Size = UDim2.new(1,0,0,1), Position = UDim2.new(0,0,1,-1),
    BackgroundColor3 = C.Border, BorderSizePixel = 0, ZIndex = 5, Parent = FilterBar,
})

local SearchBox = New("TextBox", {
    Text              = "",
    PlaceholderText   = "search remotes...",
    PlaceholderColor3 = C.GreenFaint,
    Font              = Font,
    TextSize          = 10,
    TextColor3        = C.Green,
    BackgroundColor3  = C.BG,
    BorderSizePixel   = 0,
    Size              = UDim2.new(0,185,0,22),
    Position          = UDim2.new(0,5,0.5,-11),
    ZIndex            = 5,
    ClearTextOnFocus  = false,
    Parent            = FilterBar,
})
Stroke(SearchBox, C.Border, 1)
New("UIPadding",{PaddingLeft=UDim.new(0,4),Parent=SearchBox})

-- type filter toggles
local TypeCfg = {
    { key="ShowRE",  lbl="RE",  x=196 },
    { key="ShowRF",  lbl="RF",  x=228 },
    { key="ShowBE",  lbl="BE",  x=260 },
    { key="ShowBF",  lbl="BF",  x=292 },
    { key="ShowURE", lbl="URE", x=324 },
}
local TypeBtns = {}
for _, tc in ipairs(TypeCfg) do
    local on = State[tc.key]
    local tb = Btn({
        Text        = tc.lbl,
        TextSize    = 9,
        TextColor   = on and C.Green or C.GreenFaint,
        BG          = on and C.GreenFaint or C.BG,
        StrokeColor = on and C.Border or C.GreenFaint,
        Size        = UDim2.new(0,29,0,22),
        Pos         = UDim2.new(0,tc.x,0.5,-11),
        Z           = 5,
        Parent      = FilterBar,
    })
    tb.MouseLeave:Connect(function()
        local active = State[tc.key]
        tb.BackgroundColor3 = active and C.GreenFaint or C.BG
    end)
    TypeBtns[tc.key] = tb
end

-- direction toggle
local DirBtn = Btn({
    Text      = "◄►",
    TextSize  = 9,
    TextColor = C.Cyan,
    BG        = C.GreenFaint,
    Size      = UDim2.new(0,34,0,22),
    Pos       = UDim2.new(0,360,0.5,-11),
    Z         = 5,
    Parent    = FilterBar,
})
DirBtn.MouseLeave:Connect(function() DirBtn.BackgroundColor3 = C.GreenFaint end)

-- clear button
local ClearBtn = Btn({
    Text        = "CLR",
    TextSize    = 9,
    TextColor   = C.Red,
    BG          = C.BG,
    StrokeColor = C.Red,
    Size        = UDim2.new(0,30,0,22),
    Pos         = UDim2.new(1,-72,0.5,-11),
    Z           = 5,
    Parent      = FilterBar,
})

-- file log button
local FileBtn = Btn({
    Text        = "LOG",
    TextSize    = 9,
    TextColor   = C.Yellow,
    BG          = C.BG,
    StrokeColor = C.Yellow,
    Size        = UDim2.new(0,30,0,22),
    Pos         = UDim2.new(1,-36,0.5,-11),
    Z           = 5,
    Parent      = FilterBar,
})

-- ── LOG SCROLL ───────────────────────────────────
local StatusH = 20
local LogY    = TabH + FilterH
local LogH    = H - TitleH - TabH - FilterH - StatusH

local LogScroll = New("ScrollingFrame", {
    Name                  = "LogScroll",
    Size                  = UDim2.new(1,0,0,LogH),
    Position              = UDim2.new(0,0,0,LogY),
    BackgroundColor3      = C.BG,
    BorderSizePixel       = 0,
    ScrollBarThickness    = 4,
    ScrollBarImageColor3  = C.GreenDim,
    ScrollBarImageTransparency = 0.3,
    CanvasSize            = UDim2.new(0,0,0,0),
    AutomaticCanvasSize   = Enum.AutomaticCanvasSize.Y,
    ZIndex                = 3,
    Parent                = Body,
})
New("UIListLayout",{
    SortOrder=Enum.SortOrder.LayoutOrder,
    Padding=UDim.new(0,1),
    Parent=LogScroll,
})
New("UIPadding",{
    PaddingLeft  = UDim.new(0,4),
    PaddingRight = UDim.new(0,8),
    PaddingTop   = UDim.new(0,2),
    PaddingBottom= UDim.new(0,4),
    Parent       = LogScroll,
})

-- ── STATUS BAR ───────────────────────────────────
local StatusBar = New("Frame", {
    Name             = "StatusBar",
    Size             = UDim2.new(1,0,0,StatusH),
    Position         = UDim2.new(0,0,1,-StatusH),
    BackgroundColor3 = C.BGPanel,
    BorderSizePixel  = 0,
    ZIndex           = 4,
    Parent           = Body,
})
New("Frame",{
    Size=UDim2.new(1,0,0,1), BackgroundColor3=C.Border,
    BorderSizePixel=0, ZIndex=5, Parent=StatusBar,
})

local StatusLbl = Lbl({
    Text      = "◈ PHANTOM SPY | STARTING...",
    TextSize  = 9,
    TextColor = C.GreenDim,
    Size      = UDim2.new(0.62,0,1,0),
    Pos       = UDim2.new(0,6,0,0),
    Z         = 5,
    Parent    = StatusBar,
})
local CountLbl = Lbl({
    Text      = "LOGS: 0",
    TextSize  = 9,
    TextColor = C.GreenDim,
    XA        = Enum.TextXAlignment.Right,
    Size      = UDim2.new(0.38,-6,1,0),
    Pos       = UDim2.new(0.62,0,0,0),
    Z         = 5,
    Parent    = StatusBar,
})

-- ══════════════════════════════════════════════════
--  BLOCKED PANEL  (tab 2)
-- ══════════════════════════════════════════════════
local BlockedPanel = New("Frame", {
    Size             = UDim2.new(1,0,1,-TabH),
    Position         = UDim2.new(0,0,0,TabH),
    BackgroundColor3 = C.BG,
    BorderSizePixel  = 0,
    ZIndex           = 3,
    Visible          = false,
    Parent           = Body,
})
local BlockedScroll = New("ScrollingFrame", {
    Size                 = UDim2.new(1,0,1,0),
    BackgroundColor3     = C.BG,
    BorderSizePixel      = 0,
    ScrollBarThickness   = 4,
    ScrollBarImageColor3 = C.GreenDim,
    AutomaticCanvasSize  = Enum.AutomaticCanvasSize.Y,
    CanvasSize           = UDim2.new(0,0,0,0),
    ZIndex               = 4,
    Parent               = BlockedPanel,
})
New("UIListLayout",{SortOrder=Enum.SortOrder.LayoutOrder,Padding=UDim.new(0,2),Parent=BlockedScroll})
New("UIPadding",{PaddingLeft=UDim.new(0,6),PaddingRight=UDim.new(0,8),PaddingTop=UDim.new(0,6),Parent=BlockedScroll})

-- ══════════════════════════════════════════════════
--  SETTINGS PANEL  (tab 3)
-- ══════════════════════════════════════════════════
local SettPanel = New("Frame", {
    Size             = UDim2.new(1,0,1,-TabH),
    Position         = UDim2.new(0,0,0,TabH),
    BackgroundColor3 = C.BG,
    BorderSizePixel  = 0,
    ZIndex           = 3,
    Visible          = false,
    Parent           = Body,
})
New("UIPadding",{PaddingLeft=UDim.new(0,12),PaddingTop=UDim.new(0,10),Parent=SettPanel})

local settLines = {
    {"◈ PHANTOM SPY — FEATURE OVERVIEW", C.GreenGlow, 13},
    {"", C.GreenFaint, 11},
    {"HOOKS (outgoing via __namecall):", C.Cyan, 11},
    {"  RemoteEvent:FireServer / FireClient", C.GreenDim, 10},
    {"  RemoteFunction:InvokeServer / InvokeClient", C.GreenDim, 10},
    {"  BindableEvent:Fire  |  BindableFunction:Invoke", C.GreenDim, 10},
    {"  UnreliableRemoteEvent:FireServer", C.GreenDim, 10},
    {"", C.GreenFaint, 11},
    {"HOOKS (incoming via signal connect):", C.Cyan, 11},
    {"  OnClientEvent · Event · OnClientInvoke", C.GreenDim, 10},
    {"", C.GreenFaint, 11},
    {"PER-REMOTE ACTIONS (right-click entry):", C.Cyan, 11},
    {"  Copy Script (R2S)  ·  Copy Path", C.GreenDim, 10},
    {"  Block / Unblock  ·  Ignore  ·  Replay", C.GreenDim, 10},
    {"", C.GreenFaint, 11},
    {"FILTERS: type toggle · direction · search", C.Green, 10},
    {"FILE LOG: saves to executor workspace folder", C.Green, 10},
    {"MAX LOGS: "..CFG.MaxLogs.."  (oldest trimmed)", C.GreenDim, 10},
    {"", C.GreenFaint, 11},
    {"◈ Drag from title bar · Minimize · Close ✕", C.GreenDim, 10},
    {"◈ Touch-screen / mobile compatible", C.GreenDim, 10},
}

for i, row in ipairs(settLines) do
    Lbl({
        Text      = row[1],
        TextSize  = row[3],
        TextColor = row[2],
        Size      = UDim2.new(1,-20,0,row[3]+3),
        Pos       = UDim2.new(0,0,0,(i-1)*(row[3]+4)),
        Z         = 4,
        Parent    = SettPanel,
    })
end

-- ══════════════════════════════════════════════════
--  CONTEXT MENU
-- ══════════════════════════════════════════════════
local CtxMenu = New("Frame", {
    Name             = "ContextMenu",
    Size             = UDim2.new(0,155,0,0),
    BackgroundColor3 = C.BGLight,
    BorderSizePixel  = 0,
    ZIndex           = 90,
    Visible          = false,
    ClipsDescendants = true,
    Parent           = Root,
})
Stroke(CtxMenu, C.BorderHi, 1)
New("UIListLayout",{SortOrder=Enum.SortOrder.LayoutOrder,Padding=UDim.new(0,1),Parent=CtxMenu})

local ctxOptions = {
    {"Copy Script",   C.Green},
    {"Copy Path",     C.GreenDim},
    {"Block Remote",  C.Red},
    {"Ignore Remote", C.Yellow},
    {"Replay Call",   C.Cyan},
    {"──────────",    C.GreenFaint},
    {"Close",         C.GreenFaint},
}
local CtxBtns = {}
for i, opt in ipairs(ctxOptions) do
    local b
    if opt[1]:find("──") then
        b = New("Frame",{
            Size=UDim2.new(1,0,0,5),BackgroundColor3=C.Border,
            BorderSizePixel=0,LayoutOrder=i,ZIndex=91,Parent=CtxMenu,
        })
    else
        b = Btn({
            Text      = "  "..opt[1],
            TextSize  = 10,
            TextColor = opt[2],
            BG        = C.BGLight,
            Size      = UDim2.new(1,0,0,19),
            Z         = 91,
            Parent    = CtxMenu,
        })
        b.LayoutOrder = i
        b.TextXAlignment = Enum.TextXAlignment.Left
        b.MouseLeave:Connect(function() b.BackgroundColor3 = C.BGLight end)
    end
    CtxBtns[opt[1]] = b
end
CtxMenu.Size = UDim2.new(0,155,0, #ctxOptions * 19 + 8)

local CtxLog = nil

local function ShowCtx(log, px, py)
    CtxLog = log
    local vp = workspace.CurrentCamera.ViewportSize
    local cx = math.min(px, vp.X - 162)
    local cy = math.min(py, vp.Y - CtxMenu.AbsoluteSize.Y - 4)
    CtxMenu.Position = UDim2.new(0, cx, 0, cy)

    -- update block label
    if CtxBtns["Block Remote"] then
        CtxBtns["Block Remote"].Text = "  "..(State.Blocked[log.path] and "Unblock Remote" or "Block Remote")
    end
    if CtxBtns["Ignore Remote"] then
        CtxBtns["Ignore Remote"].Text = "  "..(State.Ignored[log.path] and "Unignore Remote" or "Ignore Remote")
    end

    CtxMenu.Visible = true
end

local function HideCtx()
    CtxMenu.Visible = false
    CtxLog = nil
end

-- ══════════════════════════════════════════════════
--  LOG ENTRY RENDERER
-- ══════════════════════════════════════════════════
local function TimeStr()
    local c = os.clock()
    local s = math.floor(c) % 60
    local ms = math.floor((c % 1) * 1000)
    return string.format("%02d.%03d", s, ms)
end

local function BuildEntry(log, parent)
    local tcfg      = CFG.Types[log.rtype] or {color=C.Green, label="?"}
    local dirColor  = log.direction=="IN" and C.Cyan or C.Green
    local dirArrow  = log.direction=="IN" and "◄" or "►"
    local rname     = log.path:match("[^%.]+$") or log.path
    local argPrev   = SerArgs(log.args)
    if #argPrev > 88 then argPrev = argPrev:sub(1,85).."..." end

    local row = New("Frame", {
        Size             = UDim2.new(1,0,0,38),
        BackgroundColor3 = log.direction=="IN"
            and Color3.fromRGB(8,16,14)
            or  Color3.fromRGB(7,13,9),
        BorderSizePixel  = 0,
        LayoutOrder      = log.id,
        ZIndex           = 4,
        Active           = true,
        Parent           = parent,
    })

    -- left color accent
    New("Frame", {
        Size = UDim2.new(0,3,1,0),
        BackgroundColor3 = tcfg.color,
        BorderSizePixel  = 0,
        ZIndex = 5, Parent = row,
    })

    -- type tag pill
    local tagLbl = Lbl({
        Text      = tcfg.label,
        TextSize  = 8,
        TextColor = tcfg.color,
        BT        = 0,
        BG        = C.BG,
        XA        = Enum.TextXAlignment.Center,
        Size      = UDim2.new(0,27,0,13),
        Pos       = UDim2.new(0,7,0,4),
        Z         = 6,
        Parent    = row,
    })
    Stroke(tagLbl, tcfg.color, 1)

    -- direction
    Lbl({
        Text      = dirArrow.." "..log.direction,
        TextSize  = 8,
        TextColor = dirColor,
        Size      = UDim2.new(0,28,0,13),
        Pos       = UDim2.new(0,38,0,4),
        Z         = 5, Parent = row,
    })

    -- blocked badge
    if State.Blocked[log.path] then
        Lbl({
            Text      = "⊘BLKD",
            TextSize  = 7,
            TextColor = C.Red,
            XA        = Enum.TextXAlignment.Right,
            Size      = UDim2.new(0,40,0,13),
            Pos       = UDim2.new(1,-45,0,4),
            Z         = 6, Parent = row,
        })
    end

    -- timestamp (top right)
    Lbl({
        Text      = log.time,
        TextSize  = 8,
        TextColor = C.GreenFaint,
        XA        = Enum.TextXAlignment.Right,
        Size      = UDim2.new(0,46,0,13),
        Pos       = UDim2.new(1,-50,0,4),
        Z         = 5, Parent = row,
    })

    -- remote name
    Lbl({
        Text      = rname,
        TextSize  = 11,
        TextColor = C.White,
        Truncate  = Enum.TextTruncate.AtEnd,
        Size      = UDim2.new(1,-100,0,15),
        Pos       = UDim2.new(0,70,0,2),
        Z         = 5, Parent = row,
    })

    -- args preview
    Lbl({
        Text      = argPrev=="" and "(no args)" or argPrev,
        TextSize  = 9,
        TextColor = argPrev=="" and C.GreenFaint or C.GreenDim,
        Truncate  = Enum.TextTruncate.AtEnd,
        Size      = UDim2.new(1,-10,0,13),
        Pos       = UDim2.new(0,7,0,21),
        Z         = 5, Parent = row,
    })

    -- separator
    New("Frame", {
        Size = UDim2.new(1,0,0,1), Position = UDim2.new(0,0,1,-1),
        BackgroundColor3 = C.GreenFaint, BackgroundTransparency = 0.55,
        BorderSizePixel  = 0, ZIndex = 5, Parent = row,
    })

    -- right-click / long-press
    row.InputEnded:Connect(function(inp)
        if inp.UserInputType == Enum.UserInputType.MouseButton2
        or inp.UserInputType == Enum.UserInputType.Touch then
            local p = inp.Position
            ShowCtx(log, p.X, p.Y)
        end
    end)

    return row
end

-- ══════════════════════════════════════════════════
--  REFRESH LOGIC  (debounced)
-- ══════════════════════════════════════════════════
local refreshPending = false

local function RebuildLogs()
    -- clear children
    for _, c in ipairs(LogScroll:GetChildren()) do
        if not c:IsA("UIListLayout") and not c:IsA("UIPadding") then
            c:Destroy()
        end
    end

    local filter = State.FilterText:lower()
    local shown  = 0

    -- type key map
    local typeKeyMap = {
        RemoteEvent           = "ShowRE",
        RemoteFunction        = "ShowRF",
        BindableEvent         = "ShowBE",
        BindableFunction      = "ShowBF",
        UnreliableRemoteEvent = "ShowURE",
    }

    for i = math.max(1, #State.Logs - CFG.MaxLogs + 1), #State.Logs do
        local log = State.Logs[i]
        if State.Ignored[log.path] then continue end

        -- type filter
        local tk = typeKeyMap[log.rtype]
        if tk and not State[tk] then continue end

        -- direction filter
        if log.direction == "IN" and not State.ShowIN   then continue end
        if log.direction == "OUT" and not State.ShowOUT then continue end

        -- text filter
        if filter ~= "" and not log.path:lower():find(filter, 1, true) then continue end

        BuildEntry(log, LogScroll)
        shown += 1
    end

    CountLbl.Text = string.format("LOGS: %d | SHOW: %d", #State.Logs, shown)

    -- auto-scroll to bottom
    LogScroll.CanvasPosition = Vector2.new(0, math.huge)
end

local function QueueRefresh()
    if refreshPending then return end
    refreshPending = true
    task.delay(CFG.RefreshDelay, function()
        refreshPending = false
        if State.Tab == 1 then
            RebuildLogs()
        end
    end)
end

-- ══════════════════════════════════════════════════
--  BLOCKED PANEL REBUILD
-- ══════════════════════════════════════════════════
local function RebuildBlocked()
    for _, c in ipairs(BlockedScroll:GetChildren()) do
        if not c:IsA("UIListLayout") and not c:IsA("UIPadding") then c:Destroy() end
    end

    local any = false
    for path in pairs(State.Blocked) do
        any = true
        local name = path:match("[^%.]+$") or path
        local row = New("Frame", {
            Size = UDim2.new(1,0,0,26),
            BackgroundColor3 = C.BGPanel,
            BorderSizePixel  = 0,
            ZIndex = 5,
            Parent = BlockedScroll,
        })
        Stroke(row, C.Red, 1)

        Lbl({
            Text      = "⊘  "..name,
            TextSize  = 11,
            TextColor = C.Red,
            Size      = UDim2.new(0.7,0,1,0),
            Pos       = UDim2.new(0,6,0,0),
            Truncate  = Enum.TextTruncate.AtEnd,
            Z         = 6, Parent = row,
        })

        Btn({
            Text        = "UNBLOCK",
            TextSize    = 9,
            TextColor   = C.Green,
            BG          = C.BG,
            StrokeColor = C.Green,
            Size        = UDim2.new(0,58,0,18),
            Pos         = UDim2.new(1,-64,0.5,-9),
            Z           = 6,
            Parent      = row,
        }, function()
            State.Blocked[path] = nil
            RebuildBlocked()
        end)
    end

    if not any then
        Lbl({
            Text      = "no blocked remotes",
            TextColor = C.GreenFaint,
            TextSize  = 11,
            XA        = Enum.TextXAlignment.Center,
            Size      = UDim2.new(1,0,0,24),
            Z         = 5, Parent = BlockedScroll,
        })
    end
end

-- ══════════════════════════════════════════════════
--  TAB SWITCHING
-- ══════════════════════════════════════════════════
local function SwitchTab(idx)
    State.Tab = idx

    for i, tb in ipairs(TabBtns) do
        tb.TextColor3       = i==idx and C.Green or C.GreenDim
        tb.BackgroundColor3 = i==idx and C.BGLight or C.BGPanel
    end

    local ev = idx==1
    local bl = idx==2
    local st = idx==3

    FilterBar.Visible    = ev
    LogScroll.Visible    = ev
    StatusBar.Visible    = ev
    BlockedPanel.Visible = bl
    SettPanel.Visible    = st

    if ev    then RebuildLogs()
    elseif bl then RebuildBlocked()
    end
end

for i, tb in ipairs(TabBtns) do
    tb.MouseButton1Click:Connect(function() SwitchTab(i) end)
end

-- ══════════════════════════════════════════════════
--  DRAG
-- ══════════════════════════════════════════════════
do
    local dragging, ds, sp = false, nil, nil

    TitleBar.InputBegan:Connect(function(inp)
        if inp.UserInputType == Enum.UserInputType.MouseButton1
        or inp.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            ds = inp.Position
            sp = Main.Position
        end
    end)

    UserInputSvc.InputChanged:Connect(function(inp)
        if not dragging then return end
        if inp.UserInputType ~= Enum.UserInputType.MouseMovement
        and inp.UserInputType ~= Enum.UserInputType.Touch then return end
        local d  = inp.Position - ds
        local vp = workspace.CurrentCamera.ViewportSize
        local nx = math.clamp(sp.X.Offset + d.X, 0, vp.X - Main.AbsoluteSize.X)
        local ny = math.clamp(sp.Y.Offset + d.Y, 0, vp.Y - Main.AbsoluteSize.Y)
        Main.Position = UDim2.new(0, nx, 0, ny)
    end)

    UserInputSvc.InputEnded:Connect(function(inp)
        if inp.UserInputType == Enum.UserInputType.MouseButton1
        or inp.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end)
end

-- ══════════════════════════════════════════════════
--  MINIMIZE / CLOSE
-- ══════════════════════════════════════════════════
MinBtn.MouseButton1Click:Connect(function()
    State.Minimized = not State.Minimized
    Body.Visible   = not State.Minimized
    Main.Size      = State.Minimized and UDim2.new(0,W,0,TitleH) or UDim2.new(0,W,0,H)
    MinBtn.Text    = State.Minimized and "▢" or "─"
end)

CloseBtn.MouseButton1Click:Connect(function()
    Root:Destroy()
end)

-- ══════════════════════════════════════════════════
--  CONTEXT MENU ACTIONS
-- ══════════════════════════════════════════════════
local function FlashStatus(msg, dur)
    StatusLbl.Text = msg
    task.delay(dur or 2.5, function()
        StatusLbl.Text = "◈ PHANTOM SPY | ACTIVE"
    end)
end

if CtxBtns["Copy Script"] then
    CtxBtns["Copy Script"].MouseButton1Click:Connect(function()
        if not CtxLog then return end
        pcall(setclip, GenScript(CtxLog))
        HideCtx()
        FlashStatus("◈ COPIED — R2S script in clipboard")
    end)
end

if CtxBtns["Copy Path"] then
    CtxBtns["Copy Path"].MouseButton1Click:Connect(function()
        if not CtxLog then return end
        pcall(setclip, CtxLog.path)
        HideCtx()
        FlashStatus("◈ COPIED — "..CtxLog.path)
    end)
end

if CtxBtns["Block Remote"] then
    CtxBtns["Block Remote"].MouseButton1Click:Connect(function()
        if not CtxLog then return end
        local p = CtxLog.path
        if State.Blocked[p] then
            State.Blocked[p] = nil
            FlashStatus("◈ UNBLOCKED — "..(p:match("[^%.]+$") or p))
        else
            State.Blocked[p] = true
            FlashStatus("◈ BLOCKED — "..(p:match("[^%.]+$") or p))
        end
        HideCtx()
        QueueRefresh()
    end)
end

if CtxBtns["Ignore Remote"] then
    CtxBtns["Ignore Remote"].MouseButton1Click:Connect(function()
        if not CtxLog then return end
        local p = CtxLog.path
        if State.Ignored[p] then
            State.Ignored[p] = nil
            FlashStatus("◈ UNIGNORED — "..(p:match("[^%.]+$") or p))
        else
            State.Ignored[p] = true
            FlashStatus("◈ IGNORED — "..(p:match("[^%.]+$") or p))
        end
        HideCtx()
        QueueRefresh()
    end)
end

if CtxBtns["Replay Call"] then
    CtxBtns["Replay Call"].MouseButton1Click:Connect(function()
        if not CtxLog then return end
        local log = CtxLog
        HideCtx()

        -- find remote by path
        local ok, remote = pcall(function()
            local cur = game
            for _, seg in ipairs(string.split(log.path, ".")) do
                cur = cur[seg]
            end
            return cur
        end)

        if ok and remote then
            pcall(function()
                if log.rtype == "RemoteEvent" or log.rtype == "UnreliableRemoteEvent" then
                    remote:FireServer(table.unpack(log.args))
                elseif log.rtype == "RemoteFunction" then
                    remote:InvokeServer(table.unpack(log.args))
                elseif log.rtype == "BindableEvent" then
                    remote:Fire(table.unpack(log.args))
                elseif log.rtype == "BindableFunction" then
                    remote:Invoke(table.unpack(log.args))
                end
            end)
            FlashStatus("◈ REPLAYED — "..(log.path:match("[^%.]+$") or "?"))
        else
            FlashStatus("◈ REPLAY FAIL — remote not found")
        end
    end)
end

if CtxBtns["Close"] then
    CtxBtns["Close"].MouseButton1Click:Connect(HideCtx)
end

-- hide context on outside click
Root.InputBegan:Connect(function(inp)
    if CtxMenu.Visible
    and (inp.UserInputType == Enum.UserInputType.MouseButton1
      or inp.UserInputType == Enum.UserInputType.Touch) then
        -- only hide if not clicking the menu itself
        local ap = CtxMenu.AbsolutePosition
        local as = CtxMenu.AbsoluteSize
        local mx = inp.Position.X
        local my = inp.Position.Y
        if mx < ap.X or mx > ap.X+as.X or my < ap.Y or my > ap.Y+as.Y then
            HideCtx()
        end
    end
end)

-- ══════════════════════════════════════════════════
--  FILTER CONTROLS
-- ══════════════════════════════════════════════════
SearchBox:GetPropertyChangedSignal("Text"):Connect(function()
    State.FilterText = SearchBox.Text
    QueueRefresh()
end)

for _, tc in ipairs(TypeCfg) do
    TypeBtns[tc.key].MouseButton1Click:Connect(function()
        State[tc.key] = not State[tc.key]
        local on = State[tc.key]
        local b  = TypeBtns[tc.key]
        b.TextColor3       = on and C.Green or C.GreenFaint
        b.BackgroundColor3 = on and C.GreenFaint or C.BG
        QueueRefresh()
    end)
end

DirBtn.MouseButton1Click:Connect(function()
    if State.ShowIN and State.ShowOUT then
        State.ShowOUT = false
        DirBtn.Text = "◄IN"
        DirBtn.TextColor3 = C.Cyan
    elseif State.ShowIN then
        State.ShowIN  = false
        State.ShowOUT = true
        DirBtn.Text = "OUT►"
        DirBtn.TextColor3 = C.Green
    else
        State.ShowIN  = true
        State.ShowOUT = true
        DirBtn.Text = "◄►"
        DirBtn.TextColor3 = C.Cyan
    end
    QueueRefresh()
end)

ClearBtn.MouseButton1Click:Connect(function()
    State.Logs     = {}
    State.LogCount = 0
    QueueRefresh()
    CountLbl.Text = "LOGS: 0 | SHOW: 0"
end)

FileBtn.MouseButton1Click:Connect(function()
    if type(writefile) ~= "function" then
        FlashStatus("◈ writefile unavailable on this executor")
        return
    end
    local lines = {
        "-- ◈ PHANTOM SPY LOG",
        string.format("-- Game: %s | Place: %d", game.Name, game.PlaceId),
        string.format("-- Time: %s | Total: %d logs", os.date(), #State.Logs),
        string.rep("-", 70),
    }
    for _, log in ipairs(State.Logs) do
        table.insert(lines, string.format("[%s][%s][%s] %s  ARGS(%s)",
            log.time, log.rtype, log.direction, log.path, SerArgs(log.args)))
    end
    local fname = string.format("PhantomSpy_%d.txt", os.time())
    pcall(writefile, fname, table.concat(lines, "\n"))
    FlashStatus("◈ SAVED → " .. fname, 4)
end)

-- ══════════════════════════════════════════════════
--  LOGGER CORE
-- ══════════════════════════════════════════════════
local function Log(rtype, remote, direction, args)
    if State.Ignored[remote:GetFullName()] then return end

    State.LogCount += 1
    local entry = {
        id        = State.LogCount,
        rtype     = rtype,
        path      = remote:GetFullName(),
        direction = direction,
        args      = args or {},
        time      = TimeStr(),
    }

    table.insert(State.Logs, entry)
    if #State.Logs > CFG.MaxLogs * 2 then
        table.remove(State.Logs, 1)
    end

    QueueRefresh()
end

-- ══════════════════════════════════════════════════
--  HOOK ENGINE
-- ══════════════════════════════════════════════════
local function StartHooks()
    -- ── OUTGOING via __namecall ───────────────────
    local mt = getrawmt and getrawmt(game)
    if mt then
        local orig = mt.__namecall
        setro(mt, false)
        mt.__namecall = newcc(function(self, ...)
            local m  = gncm and gncm() or ""
            local cn = (pcall(function() return self.ClassName end)) and self.ClassName or ""
            local shouldBlock = State.Blocked[pcall(function() return self:GetFullName() end) and self:GetFullName() or ""]

            if cn == "RemoteEvent" then
                if m == "FireServer" then
                    if shouldBlock then return end
                    pcall(Log, "RemoteEvent", self, "OUT", {...})
                elseif m == "FireClient" then
                    local a = {select(2,...)}  -- skip player
                    pcall(Log, "RemoteEvent", self, "IN", a)
                elseif m == "FireAllClients" then
                    pcall(Log, "RemoteEvent", self, "IN", {...})
                end
            elseif cn == "UnreliableRemoteEvent" then
                if m == "FireServer" then
                    if shouldBlock then return end
                    pcall(Log, "UnreliableRemoteEvent", self, "OUT", {...})
                end
            elseif cn == "RemoteFunction" then
                if m == "InvokeServer" then
                    if shouldBlock then return nil end
                    pcall(Log, "RemoteFunction", self, "OUT", {...})
                elseif m == "InvokeClient" then
                    local a = {select(2,...)}
                    pcall(Log, "RemoteFunction", self, "IN", a)
                end
            elseif cn == "BindableEvent" then
                if m == "Fire" then
                    if shouldBlock then return end
                    pcall(Log, "BindableEvent", self, "OUT", {...})
                end
            elseif cn == "BindableFunction" then
                if m == "Invoke" then
                    if shouldBlock then return nil end
                    pcall(Log, "BindableFunction", self, "OUT", {...})
                end
            end

            return orig(self, ...)
        end)
        setro(mt, true)
    end

    -- ── INCOMING via signal connect ───────────────
    local function HookIncoming(inst)
        local cn = pcall(function() return inst.ClassName end) and inst.ClassName or ""

        if cn == "RemoteEvent" or cn == "UnreliableRemoteEvent" then
            pcall(function()
                inst.OnClientEvent:Connect(function(...)
                    pcall(Log, cn, inst, "IN", {...})
                end)
            end)
        elseif cn == "RemoteFunction" then
            -- wrap OnClientInvoke if already set, or set a transparent one
            pcall(function()
                local prev = inst.OnClientInvoke
                inst.OnClientInvoke = function(...)
                    pcall(Log, "RemoteFunction", inst, "IN", {...})
                    if type(prev) == "function" then return prev(...) end
                end
            end)
        elseif cn == "BindableEvent" then
            pcall(function()
                inst.Event:Connect(function(...)
                    pcall(Log, "BindableEvent", inst, "IN", {...})
                end)
            end)
        end
    end

    -- scan all existing descendants
    pcall(function()
        for _, d in ipairs(game:GetDescendants()) do
            local cn = pcall(function() return d.ClassName end) and d.ClassName or ""
            if cn=="RemoteEvent" or cn=="RemoteFunction"
            or cn=="UnreliableRemoteEvent"
            or cn=="BindableEvent" or cn=="BindableFunction" then
                task.defer(HookIncoming, d)
            end
        end
    end)

    -- watch for new ones
    game.DescendantAdded:Connect(function(d)
        local cn = pcall(function() return d.ClassName end) and d.ClassName or ""
        if cn=="RemoteEvent" or cn=="RemoteFunction"
        or cn=="UnreliableRemoteEvent"
        or cn=="BindableEvent" or cn=="BindableFunction" then
            task.defer(HookIncoming, d)
        end
    end)

    -- ── ACTOR SUPPORT ────────────────────────────
    pcall(function()
        local getActors = getactors or function()
            local list = {}
            for _, v in ipairs(game:GetDescendants()) do
                if v:IsA("Actor") then table.insert(list, v) end
            end
            return list
        end

        for _, actor in ipairs(getActors()) do
            if run_on_actor then
                pcall(run_on_actor, actor, function()
                    for _, d in ipairs(actor:GetDescendants()) do
                        pcall(HookIncoming, d)
                    end
                    actor.DescendantAdded:Connect(function(d)
                        pcall(HookIncoming, d)
                    end)
                end)
            else
                -- fallback: just hook descendants directly
                for _, d in ipairs(actor:GetDescendants()) do
                    pcall(HookIncoming, d)
                end
            end
        end
    end)
end

-- ══════════════════════════════════════════════════
--  BOOT
-- ══════════════════════════════════════════════════
SwitchTab(1)
StatusLbl.Text = "◈ HOOKING REMOTES..."

task.spawn(function()
    local ok, err = pcall(StartHooks)
    if ok then
        StatusLbl.Text = string.format("◈ PHANTOM SPY | %s | ACTIVE", game.Name:sub(1,18))
    else
        StatusLbl.Text = "◈ HOOK ERROR: " .. tostring(err):sub(1,40)
        warn("[PhantomSpy] Hook error:", err)
    end
end)

print(string.rep("═",44))
print("  ◈ PHANTOM SPY v2.0 — LOADED")
print("  Hooks: RE · RF · BE · BF · URE")
print("  Place: " .. game.Name .. " [" .. game.PlaceId .. "]")
print(string.rep("═",44))
