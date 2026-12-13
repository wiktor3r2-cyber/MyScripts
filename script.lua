--[[ Zbieracz v8
     RightShift = GUI
     Kaucja i prezenty z zewnatrz, smietniki w srodek
]]

local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")

local LP = Players.LocalPlayer
local GENV = (getgenv and getgenv()) or _G

if GENV.CollectCleanup then
    pcall(GENV.CollectCleanup)
end

local TARGETS = {
    { name = "Kaucja (puszki + butelki)", obj = "kaucj", act = "zbierz", hold = 0, key = Enum.KeyCode.E, inside = false },
    { name = "Puszki", obj = "puszka", act = "zbierz", hold = 0, key = Enum.KeyCode.E, inside = false },
    { name = "Butelki", obj = "butelka", act = "zbierz", hold = 0, key = Enum.KeyCode.E, inside = false },
    { name = "Prezenty", obj = "prezent", act = "otworz", hold = 0, key = Enum.KeyCode.F, inside = false },
    { name = "Smietniki", obj = "smietnik", act = "przeszukaj", hold = 2, key = Enum.KeyCode.E, inside = true },
}

local Config = {
    TargetIndex = 1,
    Offset = 3,
    Cooldown = 0.35,
    AutoOpen = true,
    PressKey = true,
    SkipRecent = true,
    Respawn = 25,
    GuiKey = Enum.KeyCode.RightShift,
}

local State = { GuiOpen = true, Busy = false }
local Conns = {}
local Running = true
local Prompts = {}
local Visited = {}

local function bind(signal, fn)
    local c = signal:Connect(fn)
    table.insert(Conns, c)
    return c
end

local function target()
    return TARGETS[Config.TargetIndex]
end

local function getRoot()
    local c = LP.Character
    if not c then
        return nil
    end
    return c:FindFirstChild("HumanoidRootPart")
end

local function vim()
    local ok, service = pcall(function()
        return game:GetService("VirtualInputManager")
    end)
    if ok then
        return service
    end
    return nil
end

---------------------------------------------------------------------------
-- klawisze
---------------------------------------------------------------------------
local VK = {
    [Enum.KeyCode.E] = 0x45,
    [Enum.KeyCode.F] = 0x46,
}

local function sendKey(code, down)
    local v = vim()
    if v then
        local ok = pcall(function()
            v:SendKeyEvent(down, code, false, game)
        end)
        if ok then
            return true
        end
    end
    local vk = VK[code]
    if vk then
        if down and type(keypress) == "function" then
            return pcall(keypress, vk)
        end
        if not down and type(keyrelease) == "function" then
            return pcall(keyrelease, vk)
        end
    end
    return false
end

local function tapKey(code, holdTime)
    if not code then
        return false
    end
    local okDown = sendKey(code, true)
    task.wait(math.max(holdTime or 0, 0.06))
    sendKey(code, false)
    return okDown
end

---------------------------------------------------------------------------
-- pozycje
---------------------------------------------------------------------------
local function posOf(prompt)
    local p = prompt.Parent
    if not p then
        return nil
    end
    if p:IsA("BasePart") then
        return p.Position
    end
    if p:IsA("Attachment") then
        local part = p.Parent
        if part and part:IsA("BasePart") then
            return part.Position
        end
        return nil
    end
    if p:IsA("Model") then
        local ok, cf = pcall(function()
            return p:GetPivot()
        end)
        if ok and cf then
            return cf.Position
        end
    end
    return nil
end

local function keyOf(prompt)
    local p = posOf(prompt)
    if not p then
        return nil
    end
    local parent = prompt.Parent
    local name = parent and parent.Name or prompt.Name
    return name .. "|" .. math.floor(p.X / 2) .. "|" .. math.floor(p.Y / 2) .. "|" .. math.floor(p.Z / 2)
end

local function isFresh(prompt)
    if not Config.SkipRecent then
        return true
    end
    local k = keyOf(prompt)
    if not k then
        return true
    end
    local ts = Visited[k]
    if not ts then
        return true
    end
    return (os.clock() - ts) >= Config.Respawn
end

local function markVisited(prompt)
    local k = keyOf(prompt)
    if k then
        Visited[k] = os.clock()
    end
end

local function pruneVisited()
    local limit = Config.Respawn * 3
    for k, ts in pairs(Visited) do
        if os.clock() - ts > limit then
            Visited[k] = nil
        end
    end
end

---------------------------------------------------------------------------
-- dopasowanie
---------------------------------------------------------------------------
local function names(prompt)
    local parts = { prompt.Name, prompt.ActionText or "", prompt.ObjectText or "" }
    local p = prompt.Parent
    if p then
        table.insert(parts, p.Name)
    end
    return string.lower(table.concat(parts, " "))
end

local function matches(prompt, t)
    if not prompt.Enabled then
        return false
    end
    local hay = names(prompt)
    local hasObj = string.find(hay, t.obj, 1, true) ~= nil
    local hasAct = string.find(hay, t.act, 1, true) ~= nil
    return hasObj and hasAct
end

local function distOf(prompt)
    local root = getRoot()
    local p = posOf(prompt)
    if not root or not p then
        return nil
    end
    return (root.Position - p).Magnitude
end

local function scanFor(t)
    local out = {}
    for _, inst in ipairs(workspace:GetDescendants()) do
        if inst:IsA("ProximityPrompt") and matches(inst, t) and isFresh(inst) then
            local d = distOf(inst)
            if d then
                table.insert(out, { prompt = inst, dist = d })
            end
        end
    end
    table.sort(out, function(a, b)
        return a.dist < b.dist
    end)
    return out
end

local function scan()
    pruneVisited()
    Prompts = scanFor(target())
    return #Prompts
end

local function tpTo(prompt, inside)
    local root = getRoot()
    local p = posOf(prompt)
    if not root or not p then
        return false
    end

    local pos
    if inside then
        pos = p + Vector3.new(0, 1, 0)
    else
        pos = p + Vector3.new(0, 2, Config.Offset)
    end

    root.CFrame = CFrame.new(pos, p)
    pcall(function()
        root.AssemblyLinearVelocity = Vector3.new(0, 0, 0)
    end)
    return true
end

---------------------------------------------------------------------------
-- odpalanie
---------------------------------------------------------------------------
local function fallback(prompt, hold)
    if type(fireproximityprompt) == "function" then
        local ok = pcall(fireproximityprompt, prompt)
        if ok then
            return true
        end
    end
    local waitTime = math.max(prompt.HoldDuration or 0, hold or 0)
    return pcall(function()
        prompt:InputHoldBegin()
        task.wait(waitTime + 0.15)
        prompt:InputHoldEnd()
    end)
end

local function goTo(prompt, doOpen, t)
    local cfg = t or target()
    tpTo(prompt, cfg.inside)
    if not doOpen then
        return
    end

    task.wait(0.3)

    if Config.PressKey and cfg.key then
        local holdTime = math.max(prompt.HoldDuration or 0, cfg.hold or 0)
        tapKey(cfg.key, holdTime + 0.1)
        task.wait(0.15)
        if prompt.Enabled and prompt.Parent then
            fallback(prompt, cfg.hold)
        end
        markVisited(prompt)
        return
    end

    fallback(prompt, cfg.hold)
    markVisited(prompt)
end

local function runTarget(t)
    local list = scanFor(t)
    print("[COLLECT] " .. t.name .. ": " .. #list)

    for i = 1, #list do
        if not Running then
            return
        end
        local e = list[i]
        if e.prompt and e.prompt.Parent and e.prompt.Enabled then
            goTo(e.prompt, true, t)
            task.wait(Config.Cooldown + (t.hold or 0))
        end
    end
end

local function collectAll()
    if State.Busy then
        return
    end
    State.Busy = true
    pruneVisited()
    runTarget(target())
    State.Busy = false
end

local function collectEverything()
    if State.Busy then
        return
    end
    State.Busy = true
    pruneVisited()
    for _, t in ipairs(TARGETS) do
        if not Running then
            break
        end
        runTarget(t)
    end
    State.Busy = false
    print("[COLLECT] koniec")
end

---------------------------------------------------------------------------
-- GUI
---------------------------------------------------------------------------
local function mk(class, parent, props)
    local i = Instance.new(class)
    for k, v in pairs(props or {}) do
        i[k] = v
    end
    if parent then
        i.Parent = parent
    end
    return i
end

local function corner(p, r)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, r)
    c.Parent = p
end

local list = nil

local function refresh()
    if not list then
        return
    end
    for _, c in ipairs(list:GetChildren()) do
        if c:IsA("TextButton") then
            c:Destroy()
        end
    end

    scan()

    for _, e in ipairs(Prompts) do
        local row = mk("TextButton", list, {
            Size = UDim2.new(1, -8, 0, 20),
            BackgroundColor3 = Color3.fromRGB(34, 42, 36),
            BorderSizePixel = 0,
            Font = Enum.Font.Gotham,
            TextSize = 11,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextColor3 = Color3.fromRGB(220, 240, 220),
            Text = "  " .. (e.prompt.ObjectText ~= "" and e.prompt.ObjectText or e.prompt.Parent.Name)
                .. "  [" .. math.floor(e.dist) .. "]",
        })
        corner(row, 4)
        bind(row.MouseButton1Click, function()
            goTo(e.prompt, Config.AutoOpen)
        end)
    end

    list.CanvasSize = UDim2.new(0, 0, 0, #Prompts * 22 + 6)
end

local function build()
    local g = Instance.new("ScreenGui")
    g.Name = "Collector"
    g.ResetOnSpawn = false
    g.IgnoreGuiInset = true
    g.Parent = LP:WaitForChild("PlayerGui")

    local f = mk("Frame", g, {
        Size = UDim2.new(0, 250, 0, 440),
        Position = UDim2.new(0, 20, 0, 100),
        BackgroundColor3 = Color3.fromRGB(20, 20, 26),
        BorderSizePixel = 0,
        Active = true,
    })
    corner(f, 8)

    local title = mk("TextLabel", f, {
        Size = UDim2.new(1, 0, 0, 26),
        BackgroundColor3 = Color3.fromRGB(32, 42, 36),
        BorderSizePixel = 0,
        Text = "ZBIERACZ",
        Font = Enum.Font.GothamBold,
        TextSize = 12,
        TextColor3 = Color3.fromRGB(200, 255, 210),
    })
    corner(title, 8)

    local targetBtn = mk("TextButton", f, {
        Size = UDim2.new(1, -16, 0, 24),
        Position = UDim2.new(0, 8, 0, 30),
        BackgroundColor3 = Color3.fromRGB(45, 75, 120),
        BorderSizePixel = 0,
        Text = "Cel: " .. target().name,
        Font = Enum.Font.GothamBold,
        TextSize = 11,
        TextColor3 = Color3.fromRGB(235, 235, 235),
    })
    corner(targetBtn, 6)

    list = mk("ScrollingFrame", f, {
        Size = UDim2.new(1, -16, 0, 110),
        Position = UDim2.new(0, 8, 0, 60),
        BackgroundColor3 = Color3.fromRGB(14, 16, 14),
        BorderSizePixel = 0,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        ScrollBarThickness = 4,
    })
    corner(list, 4)
    local lay = Instance.new("UIListLayout")
    lay.Parent = list
    lay.Padding = UDim.new(0, 2)

    local y = 178

    local function button(text, bg, onClick)
        local b = mk("TextButton", f, {
            Size = UDim2.new(1, -16, 0, 24),
            Position = UDim2.new(0, 8, 0, y),
            BackgroundColor3 = bg,
            BorderSizePixel = 0,
            Text = text,
            Font = Enum.Font.GothamBold,
            TextSize = 11,
            TextColor3 = Color3.fromRGB(235, 235, 235),
        })
        corner(b, 6)
        bind(b.MouseButton1Click, onClick)
        y = y + 27
        return b
    end

    bind(targetBtn.MouseButton1Click, function()
        Config.TargetIndex = Config.TargetIndex % #TARGETS + 1
        targetBtn.Text = "Cel: " .. target().name
        refresh()
    end)

    button("ODSWIEZ", Color3.fromRGB(45, 75, 120), refresh)

    button("ZBIERZ KAUCJE", Color3.fromRGB(40, 110, 60), function()
        Config.TargetIndex = 1
        targetBtn.Text = "Cel: " .. target().name
        task.spawn(collectAll)
        refresh()
    end)

    button("ZBIERZ WSZYSTKO (wszystkie cele)", Color3.fromRGB(30, 90, 120), function()
        task.spawn(collectEverything)
    end)

    button("ZBIERZ WYBRANY CEL", Color3.fromRGB(40, 110, 60), function()
        task.spawn(collectAll)
    end)

    local autoBtn = button("Klik = zbieraj: ON", Color3.fromRGB(40, 110, 60), function()
        Config.AutoOpen = not Config.AutoOpen
        autoBtn.Text = "Klik = zbieraj: " .. (Config.AutoOpen and "ON" or "OFF")
        if Config.AutoOpen then
            autoBtn.BackgroundColor3 = Color3.fromRGB(40, 110, 60)
        else
            autoBtn.BackgroundColor3 = Color3.fromRGB(45, 45, 55)
        end
    end)

    local keyBtn = button("Klawisz: ON", Color3.fromRGB(40, 110, 60), function()
        Config.PressKey = not Config.PressKey
        keyBtn.Text = "Klawisz: " .. (Config.PressKey and "ON" or "OFF")
        if Config.PressKey then
            keyBtn.BackgroundColor3 = Color3.fromRGB(40, 110, 60)
        else
            keyBtn.BackgroundColor3 = Color3.fromRGB(45, 45, 55)
        end
    end)

    local respawnBtn = button("Odnowienie: " .. Config.Respawn .. "s", Color3.fromRGB(45, 45, 55), function()
        Config.Respawn = Config.Respawn + 5
        if Config.Respawn > 120 then
            Config.Respawn = 10
        end
        respawnBtn.Text = "Odnowienie: " .. Config.Respawn .. "s"
        refresh()
    end)

    button("WYCZYSC POMINIETE", Color3.fromRGB(80, 60, 120), function()
        Visited = {}
        refresh()
    end)

    local dragging = false
    local ds = nil
    local sp = nil

    bind(title.InputBegan, function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            ds = i.Position
            sp = f.Position
        end
    end)

    bind(UIS.InputChanged, function(i)
        if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
            local d = i.Position - ds
            f.Position = UDim2.new(0, sp.X.Offset + d.X, 0, sp.Y.Offset + d.Y)
        end
    end)

    bind(UIS.InputEnded, function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end)

    refresh()
    return g
end

local gui = build()

bind(UIS.InputBegan, function(input, gp)
    if gp or UIS:GetFocusedTextBox() then
        return
    end
    if input.KeyCode == Config.GuiKey then
        State.GuiOpen = not State.GuiOpen
        gui.Visible = State.GuiOpen
        if State.GuiOpen then
            refresh()
        end
    end
end)

GENV.CollectCleanup = function()
    Running = false
    for _, c in ipairs(Conns) do
        pcall(function()
            c:Disconnect()
        end)
    end
    Conns = {}
    if gui then
        gui:Destroy()
    end
    GENV.CollectCleanup = nil
end

print("[COLLECT] zaladowane. RightShift = GUI")
