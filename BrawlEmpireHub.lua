-- BRAWL EMPIRE HUB | LocalScript (StarterPlayerScripts)
-- 1. SERVICES
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UIS = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local Lighting = game:GetService("Lighting")
local Stats = game:GetService("Stats")
local HttpService = game:GetService("HttpService")
local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

-- 2. CONFIG
local Config = {
	Version = "v2.0",
	File = "BrawlEmpire.json",
	Logo = "https://i.imgur.com/Nd5iGsQ.png",
	Links = { Discord = "", TikTok = "" }, -- pon tus enlaces
}
local function rgb(hex) return Color3.fromHex(hex) end
local C = {
	Bg = rgb("0B0A12"), Panel = rgb("14121F"), Second = rgb("1C192B"), Card = rgb("242036"),
	Accent = rgb("8B5CF6"), Pink = rgb("D946EF"), Text = rgb("F8FAFC"), Muted = rgb("9693A8"),
	Border = rgb("39304F"), Green = rgb("34D399"), Yellow = rgb("FBBF24"), Red = rgb("F43F5E"),
}

-- 3. THEME LIBRARY (Image = "rbxassetid://123" o "https://i.imgur.com/xxx.jpg"; Overlay = opacidad de la capa oscura)
local function theme(id, name, a, b, image, overlay)
	return { Id = id, Name = name, A = rgb(a), B = rgb(b), Image = image, Overlay = overlay }
end
local ThemeLibrary = {
	theme("DefaultDark", "Default Dark", "0B0A12", "14121F", "", 0),
	theme("SungJinWoo", "Sung Ji Woo", "2A1260", "07060C", "https://i.imgur.com/T7EPPet.jpeg", 0.3),
	theme("Rakuzan", "Rakuzan", "5B1220", "151225", "https://i.imgur.com/GBaowQ9.jpeg", 0.3),
	theme("Kawaii", "Anime Kawaii", "B4558F", "3F4C8C", "ASSET_ID_KAWAII", 0.55),
	theme("Ninja", "Chinese Ninja", "4A0E12", "08080A", "ASSET_ID_NINJA", 0.4),
	theme("Galaxy", "Purple Galaxy", "3B1578", "090620", "ASSET_ID_GALAXY", 0.35),
	theme("Cyberpunk", "Cyberpunk", "0E4F68", "5A0F63", "ASSET_ID_CYBERPUNK", 0.5),
	theme("Minimal", "Minimal Anime", "4B4860", "1C192B", "ASSET_ID_MINIMAL", 0.45),
	theme("BlackRed", "Black & Red", "050505", "570A14", "https://i.imgur.com/K4uWRv7.jpeg", 0.3),
}

-- Colores de botones y paneles por tema: { acento, acento secundario }
local Accents = {
	DefaultDark = { "8B5CF6", "D946EF" }, SungJinWoo = { "7C4DFF", "B14DFF" }, Rakuzan = { "9333EA", "E0457B" },
	Kawaii = { "EC6FB0", "7C8CF0" }, Ninja = { "D7263D", "F97316" }, Galaxy = { "7C3AED", "C026D3" },
	Cyberpunk = { "0891B2", "DB2BB5" }, Minimal = { "7C74A8", "A78BDA" }, BlackRed = { "E11D48", "8F1D2C" },
}

-- 4. SETTINGS (archivo si existe writefile; si no, solo la sesión)
local Settings = { Theme = "DefaultDark", Notify = true, PillX = 0.5, PillY = 0.1 }
pcall(function()
	local raw = (isfile and isfile(Config.File) and readfile(Config.File)) or player:GetAttribute("BrawlEmpire")
	if raw then
		for k, v in pairs(HttpService:JSONDecode(raw)) do Settings[k] = v end
	end
end)
local function save()
	local raw = HttpService:JSONEncode(Settings)
	player:SetAttribute("BrawlEmpire", raw)
	if writefile then pcall(writefile, Config.File, raw) end
end

-- 5. UTILITIES
local order = 0
local function new(class, props, parent)
	local o = Instance.new(class)
	if o:IsA("GuiObject") then
		order += 1
		o.BorderSizePixel = 0
		o.LayoutOrder = order
	end
	for k, v in pairs(props or {}) do o[k] = v end
	o.Parent = parent
	return o
end
local function tween(o, props, t)
	local tw = TweenService:Create(o, TweenInfo.new(t or 0.2, Enum.EasingStyle.Quart), props)
	tw:Play()
	return tw
end
local function round(o, r) new("UICorner", { CornerRadius = UDim.new(0, r or 8) }, o) return o end
local function line(o, color)
	return new("UIStroke", { Color = color or C.Border, Transparency = 0.35, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, o)
end
local function box(parent, size, pos, color, props)
	local f = new("Frame", { Size = size, Position = pos or UDim2.new(), BackgroundColor3 = color or C.Card, BackgroundTransparency = color and 0 or 1 }, parent)
	for k, v in pairs(props or {}) do f[k] = v end
	return f
end
local function label(parent, str, textSize, size, pos, color, bold)
	return new("TextLabel", { Text = str, TextSize = textSize, Size = size, Position = pos or UDim2.new(), BackgroundTransparency = 1,
		TextColor3 = color or C.Text, Font = bold and Enum.Font.GothamBold or Enum.Font.GothamMedium,
		TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd }, parent)
end
local function button(parent, str, size, pos, callback, color)
	local b = new("TextButton", { Text = str, Size = size, Position = pos or UDim2.new(), BackgroundColor3 = color or C.Card,
		TextColor3 = C.Text, TextSize = 12, Font = Enum.Font.GothamBold, AutoButtonColor = true }, parent)
	round(b)
	b.MouseEnter:Connect(function() tween(b, { TextTransparency = 0.2 }, 0.1) end)
	b.MouseLeave:Connect(function() tween(b, { TextTransparency = 0 }, 0.1) end)
	if callback then b.Activated:Connect(callback) end
	return b
end
local function gradient(o, a, b, rot)
	return new("UIGradient", { Color = ColorSequence.new(a, b), Rotation = rot or 0 }, o)
end
local function list(parent, pad, horizontal)
	return new("UIListLayout", { Padding = UDim.new(0, pad), SortOrder = Enum.SortOrder.LayoutOrder,
		FillDirection = horizontal and Enum.FillDirection.Horizontal or Enum.FillDirection.Vertical }, parent)
end
local function pad(o, n)
	local u = UDim.new(0, n)
	new("UIPadding", { PaddingTop = u, PaddingBottom = u, PaddingLeft = u, PaddingRight = u }, o)
end
local function scroller(parent, size, pos, horizontal)
	return new("ScrollingFrame", { Size = size, Position = pos, BackgroundTransparency = 1, ScrollBarThickness = horizontal and 0 or 3,
		ScrollBarImageColor3 = C.Accent, CanvasSize = UDim2.new(),
		AutomaticCanvasSize = horizontal and Enum.AutomaticSize.X or Enum.AutomaticSize.Y,
		ScrollingDirection = horizontal and Enum.ScrollingDirection.X or Enum.ScrollingDirection.Y }, parent)
end
local imageCache, imageError = {}, ""
local function asset(id) -- rbxassetid:// o link directo https
	if id == "" or id:match("^rbxassetid://%d+$") then return id end
	if not id:match("^https://") then return "" end
	if imageCache[id] then return imageCache[id] end
	local custom = getcustomasset or getsynasset
	if not (writefile and custom) then imageError = "Sin getcustomasset" return "" end
	local base = "BrawlEmpire_" .. id:gsub("%W", ""):sub(-30)
	for _, ext in ipairs({ ".png", ".jpg" }) do -- ya descargada: carga al instante
		if isfile and isfile(base .. ext) then
			local ok, result = pcall(custom, base .. ext)
			if ok then imageCache[id] = result return result end
		end
	end
	local stage = "Falló la descarga"
	local ok, result = pcall(function()
		local send = request or http_request or (syn and syn.request)
		local data
		if send then
			local res = send({ Url = id, Method = "GET", Headers = { ["User-Agent"] = "Mozilla/5.0" } })
			stage = "Falló la descarga (código " .. tostring(res.StatusCode) .. ")"
			assert(res.StatusCode == 200)
			data = res.Body
		else
			data = game:HttpGet(id)
		end
		stage = "El link no dio una imagen"
		local ext = (data:sub(1, 4) == "\137PNG" and ".png") or (data:sub(1, 2) == "\255\216" and ".jpg")
		assert(ext)
		stage = "Falló writefile"
		local file = "BrawlEmpire_" .. id:gsub("%W", ""):sub(-30) .. ext
		writefile(file, data)
		stage = "Falló getcustomasset"
		return custom(file)
	end)
	if not ok then
		imageError = stage == "Falló la descarga" and tostring(result):sub(-34) or stage
		warn("BrawlEmpire imagen:", stage, result)
		return ""
	end
	imageCache[id] = result
	return result
end

-- 6. GUI ROOT
local old = playerGui:FindFirstChild("BrawlEmpire")
if old then old:Destroy() end
local gui = new("ScreenGui", { Name = "BrawlEmpire", ResetOnSpawn = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 50, AutoLocalize = false }, playerGui)
local connections = {}
local function connect(signal, fn) table.insert(connections, signal:Connect(fn)) end

-- 7. DRAG CONTROLLER (un solo arrastre activo: ventana, cápsula o slider)
local active
local function isPress(i)
	return i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch
end
local function isSame(i, moving)
	if not active then return false end
	if i == active.input then return true end
	return active.input.UserInputType == Enum.UserInputType.MouseButton1
		and i.UserInputType == (moving and Enum.UserInputType.MouseMovement or Enum.UserInputType.MouseButton1)
end
connect(UIS.InputChanged, function(i) if isSame(i, true) then active.move(i.Position) end end)
connect(UIS.InputEnded, function(i)
	if isSame(i) then
		local stop = active.stop
		active = nil
		if stop then stop() end
	end
end)
local function clampCenter(target, x, y)
	local s, h = gui.AbsoluteSize, target.AbsoluteSize / 2
	target.Position = UDim2.fromOffset(math.clamp(x, h.X, math.max(h.X, s.X - h.X)), math.clamp(y, h.Y, math.max(h.Y, s.Y - h.Y)))
end
local function draggable(handle, target, onStop)
	handle.InputBegan:Connect(function(i)
		if active or not isPress(i) then return end
		local start = i.Position
		local center = target.AbsolutePosition - gui.AbsolutePosition + target.AbsoluteSize / 2
		active = { input = i, stop = onStop, move = function(p)
			clampCenter(target, center.X + p.X - start.X, center.Y + p.Y - start.Y)
		end }
	end)
end

-- 8. WINDOW
local main = box(gui, UDim2.fromOffset(720, 430), UDim2.fromScale(0.5, 0.5), C.Bg, { AnchorPoint = Vector2.new(0.5, 0.5), ClipsDescendants = true, Active = true })
round(main, 14) line(main, C.Accent)
local backdrop = box(main, UDim2.fromScale(1, 1), nil, Color3.new(1, 1, 1))
round(backdrop, 14)
backdrop.ZIndex = 1
local backGradient = gradient(backdrop, C.Bg, C.Panel, 35)
local art = new("ImageLabel", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ScaleType = Enum.ScaleType.Crop }, main)
round(art, 14)
art.ZIndex = 2
local shade = box(main, UDim2.fromScale(1, 1), nil, C.Bg, { BackgroundTransparency = 1 })
round(shade, 14)
shade.ZIndex = 3

local header = box(main, UDim2.new(1, 0, 0, 52))
header.ZIndex = 4
local brand = box(header, UDim2.fromOffset(178, 52), nil, nil, { Active = true })
local function logo(parent, pos)
	local holder = box(parent, UDim2.fromOffset(38, 38), pos, Color3.new(1, 1, 1))
	round(holder, 10)
	local fill = gradient(holder, C.Accent, C.Pink, 45)
	local text = label(holder, "BE", 14, UDim2.fromScale(1, 1), nil, nil, true)
	text.TextXAlignment = Enum.TextXAlignment.Center
	task.spawn(function() -- "BE" queda de respaldo si el logo no carga
		local image = asset(Config.Logo)
		if image == "" or not holder.Parent then return end
		fill:Destroy()
		text:Destroy()
		holder.BackgroundTransparency = 1
		round(new("ImageLabel", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Image = image, ScaleType = Enum.ScaleType.Fit }, holder), 10)
	end)
end
logo(brand, UDim2.fromOffset(6, 7))
label(brand, "BRAWL EMPIRE", 13, UDim2.fromOffset(126, 17), UDim2.fromOffset(50, 10), nil, true)
label(brand, "PREMIUM INTERFACE " .. Config.Version, 8, UDim2.fromOffset(126, 14), UDim2.fromOffset(50, 28), C.Muted)
local actions = box(header, UDim2.fromOffset(140, 32), UDim2.new(1, -148, 0, 10))
list(actions, 4, true)
local tabBar = scroller(main, UDim2.new(), UDim2.new(), true)
list(tabBar, 4, true)
tabBar.ZIndex = 4
local searchBox = new("TextBox", { Visible = false, PlaceholderText = "Buscar función...", Text = "", ClearTextOnFocus = false,
	BackgroundColor3 = C.Second, TextColor3 = C.Text, PlaceholderColor3 = C.Muted, TextSize = 12, Font = Enum.Font.GothamMedium, ZIndex = 5 }, main)
round(searchBox) line(searchBox, C.Accent)
local body = box(main, UDim2.new(), UDim2.new())
body.ZIndex = 4

-- 9. NOTIFICATIONS
local toasts = box(gui, UDim2.new(0, 240, 1, -20), UDim2.new(1, -250, 0, 10), nil, { ZIndex = 20 })
list(toasts, 6)
local kinds = { Success = { "✓", C.Green }, Warning = { "!", C.Yellow }, Error = { "X", C.Red }, Info = { "i", C.Accent } }
local function notify(title, message, kind, duration)
	if not Settings.Notify then return end
	local k = kinds[kind or "Info"]
	duration = duration or 3
	local holder = box(toasts, UDim2.new(1, 0, 0, 56))
	local t = box(holder, UDim2.fromScale(1, 1), UDim2.fromScale(1.2, 0), C.Second)
	round(t, 10) line(t)
	label(t, k[1], 18, UDim2.fromOffset(24, 50), UDim2.fromOffset(12, 0), k[2], true)
	label(t, title, 12, UDim2.new(1, -48, 0, 18), UDim2.fromOffset(40, 9), nil, true)
	label(t, message, 10, UDim2.new(1, -48, 0, 18), UDim2.fromOffset(40, 28), C.Muted)
	local bar = box(t, UDim2.new(1, -20, 0, 2), UDim2.new(0, 10, 1, -4), k[2])
	tween(t, { Position = UDim2.new() })
	TweenService:Create(bar, TweenInfo.new(duration, Enum.EasingStyle.Linear), { Size = UDim2.fromOffset(0, 2) }):Play()
	task.delay(duration, function()
		if not holder.Parent then return end
		tween(t, { Position = UDim2.fromScale(1.2, 0) }).Completed:Wait()
		holder:Destroy()
	end)
end

-- 10. MODAL MANAGER
local modal
local function closeModal()
	if not modal then return end
	local m = modal
	modal = nil
	tween(m, { BackgroundTransparency = 1 }, 0.15)
	local panel = m:FindFirstChild("Panel")
	tween(panel, { Size = UDim2.fromOffset(panel.Size.X.Offset, 0) }, 0.15).Completed:Connect(function() m:Destroy() end)
end
local function openModal(title, width, height)
	closeModal()
	local s = gui.AbsoluteSize
	width, height = math.min(width, s.X - 20), math.min(height, s.Y - 20)
	modal = new("TextButton", { Text = "", AutoButtonColor = false, Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(), BackgroundTransparency = 1, ZIndex = 10 }, gui)
	local panel = box(modal, UDim2.fromOffset(width, 0), UDim2.fromScale(0.5, 0.5), C.Panel, { Name = "Panel", AnchorPoint = Vector2.new(0.5, 0.5), ClipsDescendants = true, Active = true })
	round(panel, 12) line(panel, C.Accent)
	label(panel, title, 13, UDim2.new(1, -60, 0, 40), UDim2.fromOffset(14, 0), nil, true)
	button(panel, "×", UDim2.fromOffset(30, 30), UDim2.new(1, -36, 0, 5), closeModal)
	tween(modal, { BackgroundTransparency = 0.45 })
	tween(panel, { Size = UDim2.fromOffset(width, height) })
	return panel, width, height
end

-- 11. THEME MANAGER
local function findTheme(id)
	for _, t in ipairs(ThemeLibrary) do if t.Id == id then return t end end
	return ThemeLibrary[1]
end
local heroArt
local function repaint(t)
	local a = Accents[t.Id] or Accents.DefaultDark
	local base, accent = rgb("07060C"), rgb(a[1])
	local palette = { Accent = accent, Pink = rgb(a[2]), Bg = base:Lerp(accent, 0.04), Panel = base:Lerp(accent, 0.09),
		Second = base:Lerp(accent, 0.14), Card = base:Lerp(accent, 0.19), Border = base:Lerp(accent, 0.5) }
	local map = {}
	for k, v in pairs(palette) do map[C[k]:ToHex()] = v C[k] = v end
	local function swap(o, prop) local c = map[o[prop]:ToHex()] if c then o[prop] = c end end
	for _, o in ipairs(gui:GetDescendants()) do
		if o:IsA("GuiObject") then
			swap(o, "BackgroundColor3")
			if o:IsA("TextLabel") or o:IsA("TextButton") or o:IsA("TextBox") then swap(o, "TextColor3") end
			if o:IsA("ScrollingFrame") then swap(o, "ScrollBarImageColor3") end
		elseif o:IsA("UIStroke") then
			swap(o, "Color")
		elseif o:IsA("UIGradient") then
			local keys = {}
			for i, k in ipairs(o.Color.Keypoints) do keys[i] = ColorSequenceKeypoint.new(k.Time, map[k.Value:ToHex()] or k.Value) end
			o.Color = ColorSequence.new(keys)
		end
	end
	kinds.Info[2] = C.Accent
end
local function applyTheme(id)
	local t = findTheme(id)
	Settings.Theme = t.Id
	repaint(t)
	backGradient.Color = ColorSequence.new(t.A, t.B)
	art.Image, heroArt.Image = "", ""
	shade.BackgroundTransparency = 1
	task.spawn(function()
		local image = asset(t.Image)
		if Settings.Theme ~= t.Id then return end
		art.ImageTransparency = 1
		art.Image, heroArt.Image = image, image
		tween(art, { ImageTransparency = 0 }, 0.35)
		tween(shade, { BackgroundTransparency = 1 - t.Overlay }, 0.35)
		if image == "" and t.Image:match("^https://") then notify("Imagen no cargó", imageError, "Error", 8) end
	end)
	save()
end
local function preview(parent, t, size, pos)
	local p = box(parent, size, pos, Color3.new(1, 1, 1))
	round(p) gradient(p, t.A, t.B, 35)
	local img = new("ImageLabel", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ScaleType = Enum.ScaleType.Crop }, p)
	task.spawn(function() img.Image = asset(t.Image) end)
	round(img)
	return p, img
end
local function openThemes()
	local panel, width = openModal("INTERFACE THEMES", 520, 380)
	local selected = findTheme(Settings.Theme)
	local big, bigImg = preview(panel, selected, UDim2.new(1, -24, 0, 70), UDim2.fromOffset(12, 40))
	local bigName = label(big, "  " .. selected.Name, 15, UDim2.fromScale(1, 1), nil, nil, true)
	bigName.TextStrokeTransparency = 0.4
	local grid = scroller(panel, UDim2.new(1, -24, 1, -166), UDim2.fromOffset(12, 118))
	new("UIGridLayout", { CellSize = UDim2.new(1 / (width < 420 and 2 or 4), -7, 0, 78), CellPadding = UDim2.fromOffset(6, 6), SortOrder = Enum.SortOrder.LayoutOrder }, grid)
	pad(grid, 2)
	local marks = {}
	for _, t in ipairs(ThemeLibrary) do
		local card = button(grid, "", UDim2.new(), nil, nil)
		local outline = line(card, C.Accent)
		outline.Enabled = t == selected
		preview(card, t, UDim2.new(1, -8, 1, -26), UDim2.fromOffset(4, 4))
		local name = label(card, (t == selected and "✓ " or "") .. t.Name, 9, UDim2.new(1, -8, 0, 20), UDim2.new(0, 5, 1, -21))
		marks[t] = { outline, name }
		card.Activated:Connect(function()
			selected = t
			for item, m in pairs(marks) do
				m[1].Enabled = item == t
				m[2].Text = (item == t and "✓ " or "") .. item.Name
			end
			big.UIGradient.Color = ColorSequence.new(t.A, t.B)
			bigImg.Image = asset(t.Image)
			bigName.Text = "  " .. t.Name
		end)
	end
	button(panel, "Close", UDim2.new(0.5, -16, 0, 34), UDim2.new(0, 12, 1, -42), closeModal)
	button(panel, "Apply", UDim2.new(0.5, -16, 0, 34), UDim2.new(0.5, 4, 1, -42), function()
		applyTheme(selected.Id)
		notify("Tema aplicado", selected.Name, "Success")
		closeModal()
	end, C.Accent)
end

-- 12. COMPONENTS
local searchable = {}
local function section(column, title)
	local s = box(column, UDim2.fromScale(1, 0), nil, C.Panel, { AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 0.3 })
	round(s, 10) line(s) pad(s, 8) list(s, 6)
	label(s, title, 12, UDim2.new(1, 0, 0, 18), nil, nil, true)
	return s
end
local function row(sec, name, desc, height)
	local r = box(sec, UDim2.new(1, 0, 0, height or 44), nil, C.Card, { BackgroundTransparency = 0.35 })
	round(r)
	label(r, name, 11, UDim2.new(1, -110, 0, 18), UDim2.fromOffset(10, desc and 5 or 13))
	if desc then label(r, desc, 9, UDim2.new(1, -66, 0, 14), UDim2.fromOffset(10, 24), C.Muted) end
	table.insert(searchable, { r, string.lower(name .. " " .. (desc or "")) })
	return r
end
local function toggle(sec, name, desc, default, callback)
	local r = row(sec, name, desc)
	local on = default
	local sw = new("TextButton", { Text = "", AutoButtonColor = false, Size = UDim2.fromOffset(40, 22), Position = UDim2.new(1, -50, 0.5, -11), BackgroundColor3 = on and C.Accent or C.Border }, r)
	round(sw, 11)
	local knob = box(sw, UDim2.fromOffset(16, 16), UDim2.fromOffset(on and 21 or 3, 3), C.Text)
	round(knob, 8)
	sw.Activated:Connect(function()
		on = not on
		tween(sw, { BackgroundColor3 = on and C.Accent or C.Border })
		tween(knob, { Position = UDim2.fromOffset(on and 21 or 3, 3) })
		if callback then callback(on) end
	end)
end
local function slider(sec, name, min, max, default, callback)
	local r = row(sec, name, nil, 56)
	r:FindFirstChildOfClass("TextLabel").Position = UDim2.fromOffset(10, 6)
	local value = label(r, tostring(default), 11, UDim2.fromOffset(50, 18), UDim2.new(1, -60, 0, 6), C.Accent, true)
	value.TextXAlignment = Enum.TextXAlignment.Right
	local hit = box(r, UDim2.new(1, -28, 0, 24), UDim2.fromOffset(14, 28), nil, { Active = true })
	local bar = box(hit, UDim2.new(1, 0, 0, 4), UDim2.new(0, 0, 0.5, -2), C.Border)
	round(bar, 2)
	local fill = box(bar, UDim2.fromScale((default - min) / (max - min), 1), nil, Color3.new(1, 1, 1))
	round(fill, 2) gradient(fill, C.Accent, C.Pink)
	local dot = box(fill, UDim2.fromOffset(12, 12), UDim2.new(1, -6, 0.5, -6), C.Text)
	round(dot, 6)
	hit.InputBegan:Connect(function(i)
		if active or not isPress(i) then return end
		local page = r:FindFirstAncestorOfClass("ScrollingFrame")
		page.ScrollingEnabled = false
		local function move(p)
			local ratio = math.clamp((p.X - bar.AbsolutePosition.X) / math.max(bar.AbsoluteSize.X, 1), 0, 1)
			local v = math.floor(min + (max - min) * ratio + 0.5)
			fill.Size = UDim2.fromScale(ratio, 1)
			value.Text = tostring(v)
			if callback then callback(v) end
		end
		active = { input = i, move = move, stop = function() page.ScrollingEnabled = true end }
		move(i.Position)
	end)
end
local function dropdown(sec, name, options, callback)
	local r = row(sec, name)
	local current, b
	b = button(r, "Elegir ▾", UDim2.fromOffset(94, 30), UDim2.new(1, -102, 0.5, -15), function()
		local panel = openModal(name, 260, 52 + #options * 36)
		local items = scroller(panel, UDim2.new(1, -20, 1, -48), UDim2.fromOffset(10, 42))
		list(items, 4)
		for _, option in ipairs(options) do
			button(items, (option == current and "✓ " or "") .. option, UDim2.new(1, -4, 0, 32), nil, function()
				current = option
				b.Text = option .. " ▾"
				closeModal()
				if callback then callback(option) end
			end, option == current and C.Accent or C.Card)
		end
	end, C.Second)
end
local function input(sec, name, placeholder, callback)
	local r = row(sec, name, nil, 70)
	r:FindFirstChildOfClass("TextLabel").Position = UDim2.fromOffset(10, 6)
	local t = new("TextBox", { Text = "", PlaceholderText = placeholder, ClearTextOnFocus = false, Size = UDim2.new(1, -20, 0, 32), Position = UDim2.fromOffset(10, 30),
		BackgroundColor3 = C.Second, TextColor3 = C.Text, PlaceholderColor3 = C.Muted, TextSize = 11, Font = Enum.Font.GothamMedium }, r)
	round(t)
	local s = line(t)
	t.Focused:Connect(function() tween(s, { Color = C.Accent }) end)
	t.FocusLost:Connect(function(enter)
		tween(s, { Color = C.Border })
		if enter and callback then callback(t.Text) end
	end)
end
local function action(sec, name, text, callback)
	local r = row(sec, name)
	local b = button(r, "", UDim2.fromOffset(94, 30), UDim2.new(1, -102, 0.5, -15), callback, Color3.new(1, 1, 1))
	gradient(b, C.Accent, C.Pink)
	label(b, text, 11, UDim2.fromScale(1, 1), nil, nil, true).TextXAlignment = Enum.TextXAlignment.Center
end
local function info(sec, name, initial)
	local v = label(row(sec, name), initial or "N/A", 11, UDim2.fromOffset(100, 44), UDim2.new(1, -108, 0, 0), C.Accent, true)
	v.TextXAlignment = Enum.TextXAlignment.Right
	return v
end

-- 13. TAB MANAGER
local pages, tabButtons, current = {}, {}, nil
local function filter()
	local q = searchBox.Visible and string.lower(searchBox.Text) or ""
	for _, item in ipairs(searchable) do
		item[1].Visible = q == "" or string.find(item[2], q, 1, true) ~= nil
	end
end
searchBox:GetPropertyChangedSignal("Text"):Connect(filter)
local function showTab(name)
	if current == name then return end
	current = name
	for n, p in pairs(pages) do
		p.frame.Visible = n == name
		tween(tabButtons[n], { BackgroundTransparency = n == name and 0 or 1, TextColor3 = n == name and C.Text or C.Muted })
	end
	pages[name].frame.Position = UDim2.fromOffset(0, 10)
	tween(pages[name].frame, { Position = UDim2.new() })
end
local function addTab(name, icon)
	local b = button(tabBar, icon .. " " .. name, UDim2.fromOffset(86, 32), nil, function() showTab(name) end, C.Accent)
	b.TextSize, b.TextColor3, b.BackgroundTransparency = 10, C.Muted, 1
	tabButtons[name] = b
	local frame = scroller(body, UDim2.fromScale(1, 1), UDim2.new())
	frame.Visible = false
	list(frame, 8)
	local hero = name == "Home" and box(frame, UDim2.new(1, -6, 0, 94), nil, Color3.new(1, 1, 1)) or nil
	local cols = box(frame, UDim2.new(1, -6, 0, 0), nil, nil, { AutomaticSize = Enum.AutomaticSize.Y })
	local layout = list(cols, 8, true)
	local left = box(cols, UDim2.new(), nil, nil, { AutomaticSize = Enum.AutomaticSize.Y })
	local right = box(cols, UDim2.new(), nil, nil, { AutomaticSize = Enum.AutomaticSize.Y })
	list(left, 8) list(right, 8)
	pages[name] = { frame = frame, layout = layout, left = left, right = right, hero = hero }
	return pages[name]
end

-- 14. HOME + TABS
local home = addTab("Home", "🏠")
round(home.hero, 10) gradient(home.hero, C.Second, C.Border)
heroArt = new("ImageLabel", { Size = UDim2.fromScale(0.6, 1), Position = UDim2.fromScale(0.4, 0), BackgroundTransparency = 1, ScaleType = Enum.ScaleType.Crop }, home.hero)
round(heroArt, 10)
new("UIGradient", { Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.5, 0), NumberSequenceKeypoint.new(1, 0) }) }, heroArt)
local title = box(home.hero, UDim2.new(1, -24, 0, 34), UDim2.fromOffset(14, 8))
list(title, 7, true)
for _, word in ipairs({ { "BRAWL", C.Text }, { "EMPIRE", C.Accent } }) do
	local l = label(title, word[1], 28, UDim2.fromScale(0, 1), nil, word[2])
	l.Font, l.TextTruncate, l.AutomaticSize, l.TextStrokeTransparency = Enum.Font.PermanentMarker, Enum.TextTruncate.None, Enum.AutomaticSize.X, 0.5
end
label(home.hero, "NEXT GENERATION HUB  " .. Config.Version, 10, UDim2.new(1, -24, 0, 14), UDim2.fromOffset(14, 46), nil, true).TextStrokeTransparency = 0.5
label(home.hero, "Welcome back, " .. player.DisplayName, 12, UDim2.new(1, -24, 0, 18), UDim2.fromOffset(14, 66)).TextStrokeTransparency = 0.5

local me = section(home.left, "Player Info")
local profile = box(me, UDim2.new(1, 0, 0, 48))
local avatar = new("ImageLabel", { Size = UDim2.fromOffset(46, 46), BackgroundColor3 = C.Card }, profile)
round(avatar, 23)
task.spawn(function()
	local ok, url = pcall(Players.GetUserThumbnailAsync, Players, player.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size150x150)
	if ok and avatar.Parent then avatar.Image = url end
end)
label(profile, player.DisplayName, 13, UDim2.new(1, -58, 0, 18), UDim2.fromOffset(56, 6), nil, true)
label(profile, "@" .. player.Name, 10, UDim2.new(1, -58, 0, 16), UDim2.fromOffset(56, 25), C.Muted)
info(me, "Conexión", "Conectado")
action(me, "Username", "Copiar", function()
	if setclipboard then setclipboard(player.Name) notify("Copiado", player.Name, "Success")
	else notify("Username", player.Name) end
end)

local quick = section(home.right, "Quick Settings")
local community = section(home.right, "Community")
info(community, "Proyecto", "Brawl Empire")
info(community, "Créditos", "Smxth")
for name, url in pairs(Config.Links) do
	action(community, name, "Copiar", function()
		if url == "" then notify(name, "Configura el enlace en Config.Links", "Warning")
		elseif setclipboard then setclipboard(url) notify(name, "Enlace copiado", "Success")
		else notify(name, url) end
	end)
end

local system = section(home.left, "System Overview")
local tiles = box(system, UDim2.fromScale(1, 0), nil, nil, { AutomaticSize = Enum.AutomaticSize.Y })
new("UIGridLayout", { CellSize = UDim2.new(0.5, -3, 0, 42), CellPadding = UDim2.fromOffset(6, 6), SortOrder = Enum.SortOrder.LayoutOrder }, tiles)
local function tile(name, initial)
	local f = box(tiles, UDim2.new(), nil, C.Card, { BackgroundTransparency = 0.35 })
	round(f)
	label(f, name, 9, UDim2.new(1, -16, 0, 14), UDim2.fromOffset(9, 5), C.Muted)
	return label(f, initial or "N/A", 13, UDim2.new(1, -16, 0, 18), UDim2.fromOffset(9, 20), nil, true)
end
local fps, ping = tile("FPS"), tile("Ping")
local session = tile("Sesión", "00:00")
local count = tile("Jugadores")
info(system, "Interfaz", "Activa")

local shadows = Lighting.GlobalShadows
toggle(quick, "Performance Mode", "Desactiva sombras globales", false, function(v)
	Lighting.GlobalShadows = not v and shadows
	notify("Performance", v and "Activado" or "Desactivado", "Success")
end)
toggle(quick, "Notifications", "Avisos emergentes", Settings.Notify, function(v)
	Settings.Notify = v
	save()
end)
action(quick, "Interface Themes", "Abrir", openThemes)

local function changed(title) return function(v) notify(title, tostring(v)) end end
local icons = { Farm = "🌾", ["Sub Farm"] = "🧩", ["Sea / ESP"] = "🌊", Player = "👤", Dungeon = "🏰", Trials = "⚔", Shop = "🛒", Misc = "⚙" }
for _, name in ipairs({ "Farm", "Sub Farm", "Sea / ESP", "Player", "Dungeon", "Trials", "Shop", "Misc" }) do
	local p = addTab(name, icons[name])
	if name == "Farm" then
		local s = section(p.left, "General Settings")
		toggle(s, "Enable Feature", "Demonstration toggle", false, changed("Farm"))
		dropdown(s, "Mode", { "Mode A", "Mode B", "Mode C" }, changed("Selected"))
		slider(section(p.right, "Configuration"), "Intensity", 1, 100, 50)
	elseif name == "Player" then
		toggle(section(p.left, "Player Settings"), "Example Option", "Customize your experience", false)
		slider(section(p.right, "Customization"), "Value", 0, 100, 25)
	elseif name == "Dungeon" then
		dropdown(section(p.left, "Dungeon Settings"), "Difficulty", { "Easy", "Normal", "Hard" })
		action(section(p.right, "Actions"), "Demo", "Run", function() notify("Dungeon", "Demo action executed", "Success") end)
	elseif name == "Misc" then
		local s = section(p.left, "Miscellaneous")
		action(s, "Interface Themes", "Abrir", openThemes)
		input(s, "Texto", "Enter text...", changed("Input received"))
		local n = section(p.right, "Notifications")
		for _, kind in ipairs({ "Success", "Warning", "Error", "Info" }) do
			action(n, kind, "Probar", function() notify(kind, "Notificación de prueba", kind) end)
		end
	else
		info(section(p.left, name), "Funciones", "Sin añadir")
	end
end

-- MINIMIZED CAPSULE
local pill = box(gui, UDim2.fromOffset(270, 44), nil, C.Panel, { AnchorPoint = Vector2.new(0.5, 0.5), Visible = false, Active = true })
round(pill, 22) line(pill, C.Accent)
local grip = box(pill, UDim2.new(1, -78, 1, 0), nil, nil, { Active = true })
logo(grip, UDim2.fromOffset(6, 3))
label(grip, "BRAWL EMPIRE", 11, UDim2.fromOffset(130, 16), UDim2.fromOffset(50, 7), nil, true)
local status = label(grip, "● Activa", 9, UDim2.fromOffset(136, 14), UDim2.fromOffset(50, 24), C.Green)
draggable(grip, pill, function()
	local s, c = gui.AbsoluteSize, pill.Position
	Settings.PillX, Settings.PillY = c.X.Offset / s.X, c.Y.Offset / s.Y
	save()
end)
draggable(brand, main)

local fullSize, busy = main.Size, false
local function placePill()
	clampCenter(pill, Settings.PillX * gui.AbsoluteSize.X, Settings.PillY * gui.AbsoluteSize.Y)
end
local function minimize()
	if busy then return end
	busy, active = true, nil
	closeModal()
	tween(main, { Size = UDim2.fromOffset(fullSize.X.Offset * 0.8, 0) }).Completed:Wait()
	main.Visible, pill.Visible, busy = false, true, false
	placePill()
end
local function restore()
	if busy then return end
	busy = true
	pill.Visible, main.Visible = false, true
	tween(main, { Size = fullSize }, 0.25).Completed:Wait()
	busy = false
end
local function destroy()
	gui:Destroy()
end
gui.Destroying:Connect(function()
	Lighting.GlobalShadows = shadows
	for _, c in ipairs(connections) do c:Disconnect() end
end)
button(pill, "+", UDim2.fromOffset(32, 32), UDim2.new(1, -72, 0, 6), restore, C.Accent)
button(pill, "×", UDim2.fromOffset(32, 32), UDim2.new(1, -37, 0, 6), destroy)

local function headerButton(icon, fn) button(actions, icon, UDim2.fromOffset(32, 32), nil, fn) end
headerButton("🔍", function()
	searchBox.Visible = not searchBox.Visible
	filter()
	if searchBox.Visible then searchBox:CaptureFocus() end
end)
headerButton("⚙", function() showTab("Misc") end)
headerButton("—", minimize)
headerButton("×", destroy)

-- RESPONSIVE
local function relayout()
	local s = gui.AbsoluteSize
	local w, h = math.min(s.X - 16, 720), math.min(s.Y - 16, 440)
	local top = 88
	fullSize = UDim2.fromOffset(w, h)
	if main.Visible then main.Size = fullSize end
	main.Position = UDim2.fromScale(0.5, 0.5)
	tabBar.Position = UDim2.fromOffset(8, 50)
	tabBar.Size = UDim2.fromOffset(w - 16, 32)
	for _, b in pairs(tabButtons) do b.Size = UDim2.fromOffset(math.max(74, (w - 48) // 9), 32) end
	searchBox.Size = UDim2.fromOffset(math.min(220, w - 16), 30)
	searchBox.Position = UDim2.fromOffset(w - math.min(220, w - 16) - 8, top - 4)
	body.Position = UDim2.fromOffset(8, top)
	body.Size = UDim2.fromOffset(w - 16, h - top - 8)
	local two = w >= 540
	for _, p in pairs(pages) do
		p.layout.FillDirection = two and Enum.FillDirection.Horizontal or Enum.FillDirection.Vertical
		local size = two and UDim2.new(0.5, -4, 0, 0) or UDim2.fromScale(1, 0)
		p.left.Size, p.right.Size = size, size
	end
	closeModal()
	if pill.Visible then placePill() end
end
connect(gui:GetPropertyChangedSignal("AbsoluteSize"), relayout)

-- LIVE STATS
local frames, last, start = 0, os.clock(), os.clock()
connect(RunService.RenderStepped, function()
	frames += 1
	local now = os.clock()
	if now - last < 1 then return end
	fps.Text = tostring(math.floor(frames / (now - last) + 0.5))
	frames, last = 0, now
	local ok, ms = pcall(function() return Stats.Network.ServerStatsItem["Data Ping"]:GetValue() end)
	ping.Text = ok and math.floor(ms) .. " ms" or "N/A"
	local t = math.floor(now - start)
	session.Text = string.format("%02d:%02d", t // 60, t % 60)
	count.Text = #Players:GetPlayers() .. " / " .. Players.MaxPlayers
	status.Text = "● " .. fps.Text .. " FPS | " .. ping.Text
end)

if gui.AbsoluteSize.X == 0 then gui:GetPropertyChangedSignal("AbsoluteSize"):Wait() end
relayout()
applyTheme(Settings.Theme)
showTab("Home")
main.Size = UDim2.fromOffset(fullSize.X.Offset * 0.85, fullSize.Y.Offset * 0.85)
tween(main, { Size = fullSize }, 0.3)
notify("Brawl Empire", "Interfaz cargada", "Success")
