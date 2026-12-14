-- outdoor suite :: ENTRENCHED
-- Version 1.3.1
-- Menu: RightShift  |  Aim: hold E  |  Silent aim: its own tab
-- Pure ScreenGui ESP + camera aim. No Drawing dependency.

local VERSION = "1.3.1"

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
local VirtualUser = game:GetService("VirtualUser")

local LocalPlayer = Players.LocalPlayer

----------------------------------------------------------------------
-- theme
----------------------------------------------------------------------
local THEME = {
	bg = Color3.fromRGB(11, 12, 16),
	sidebar = Color3.fromRGB(14, 16, 21),
	panel = Color3.fromRGB(19, 21, 28),
	panel2 = Color3.fromRGB(25, 28, 36),
	stroke = Color3.fromRGB(44, 48, 60),
	accent = Color3.fromRGB(214, 168, 79),
	accentDim = Color3.fromRGB(122, 96, 46),
	enemy = Color3.fromRGB(255, 86, 98),
	ally = Color3.fromRGB(96, 165, 250),
	seen = Color3.fromRGB(96, 224, 145),
	unseen = Color3.fromRGB(255, 72, 88),
	text = Color3.fromRGB(236, 238, 243),
	muted = Color3.fromRGB(138, 146, 162),
	green = Color3.fromRGB(104, 211, 145),
	amber = Color3.fromRGB(245, 180, 80),
	red = Color3.fromRGB(255, 86, 98),
}

----------------------------------------------------------------------
-- config + state
----------------------------------------------------------------------
local cfg = {
	aim_enabled = true,
	aim_mode = "Hold",
	aim_key = "E",
	aim_part = "Head",
	aim_priority = "FOV",
	aim_fov = 180,
	aim_max_dist = 700,
	aim_smooth = 6,
	aim_prediction = 0.10,
	aim_team_check = true,
	aim_visible = false,
	aim_fire = false,
	aim_fov_draw = true,

	silent_enabled = false,
	silent_part = "Head",
	silent_fov = 250,
	silent_max_dist = 900,
	silent_prediction = 0.10,
	silent_team_check = true,
	silent_visible = false,
	silent_fov_draw = true,
	silent_snap_mode = "Click",
	silent_snap_frames = 1,

	esp_enabled = true,
	esp_boxes = true,
	esp_style = "Brackets",
	esp_health = true,
	esp_names = true,
	esp_distance = true,
	esp_lines = true,
	esp_line_origin = "Top",
	esp_visible_colors = true,
	esp_headdot = true,
	esp_chams = true,
	esp_team_check = true,
	esp_max_dist = 800,
}

local KEYCODES = {
	E = Enum.KeyCode.E,
	Q = Enum.KeyCode.Q,
	F = Enum.KeyCode.F,
	R = Enum.KeyCode.R,
	G = Enum.KeyCode.G,
	LeftAlt = Enum.KeyCode.LeftAlt,
}

local ENV = (getgenv and getgenv()) or _G
local hookMM = hookmetamethod or (ENV and ENV.hookmetamethod) or nil
local rawMeta = getrawmetatable or (ENV and ENV.getrawmetatable) or nil
local setRO = setreadonly or (ENV and ENV.setreadonly) or nil
local HOOK_MM = type(hookMM) == "function" and type(rawMeta) == "function"
local HOOK_RAW = type(rawMeta) == "function"

local menuOpen = false
local aimKeyDown = false
local aimToggled = false
local silentMouseDown = false
local showToast = nil
local lastFire = 0
local frameErrors = 0
local lastFrameErrorLog = 0
local status = { targets = 0, markers = 0, aim = "idle", locked = nil }
local markerCount = 0
local syncers = {}
local api = { _buttons = {} }

local function clamp(v, lo, hi)
	if v < lo then return lo end
	if v > hi then return hi end
	return v
end

local function roundStep(v, step)
	if step <= 0 then return v end
	return tonumber(string.format("%.4f", math.floor(v / step + 0.5) * step)) or v
end

----------------------------------------------------------------------
-- log
----------------------------------------------------------------------
local LOG_MAX = 160
local logLines = {}
local logListeners = {}

local function timestamp()
	local ok, stamp = pcall(os.date, "%H:%M:%S")
	if ok and type(stamp) == "string" then return stamp end
	return string.format("%05.1f", os.clock())
end

local function log(kind, message)
	kind = kind or "info"
	local line = { kind = kind, text = tostring(message), stamp = timestamp() }
	logLines[#logLines + 1] = line
	while #logLines > LOG_MAX do
		table.remove(logLines, 1)
	end
	print(string.format("[outdoor] %s", line.text))
	for _, listener in ipairs(logListeners) do
		pcall(listener, line)
	end
end

local function setConfig(key, value, quiet)
	if cfg[key] == nil then return false end
	if cfg[key] == value then
		local sync = syncers[key]
		if sync then pcall(sync, value) end
		return true
	end
	cfg[key] = value
	if key == "aim_mode" or key == "aim_key" then
		aimKeyDown = false
		if key == "aim_mode" then aimToggled = false end
	end
	if (key == "aim_enabled" or key == "silent_enabled") and value == true then
		local other = (key == "aim_enabled") and "silent_enabled" or "aim_enabled"
		if cfg[other] == true then
			cfg[other] = false
			local otherSync = syncers[other]
			if otherSync then pcall(otherSync, false) end
			local which = (key == "aim_enabled") and "camera aimbot on - silent aim disabled" or "silent aim on - camera aimbot disabled"
			log("warn", "only one aim type at a time: " .. which)
			if showToast ~= nil then
				showToast("ONE AIM TYPE AT A TIME", THEME.amber)
			end
		end
	end
	local sync = syncers[key]
	if sync then pcall(sync, value) end
	if not quiet then
		log("info", string.format("%s = %s", tostring(key), tostring(value)))
	end
	return true
end

local function registerSync(key, fn)
	syncers[key] = fn
	pcall(fn, cfg[key])
end

----------------------------------------------------------------------
-- gui utilities
----------------------------------------------------------------------
local function getPlayerGui()
	if LocalPlayer == nil then return nil end
	local ok, gui = pcall(function()
		return LocalPlayer:FindFirstChildOfClass("PlayerGui") or LocalPlayer:WaitForChild("PlayerGui", 5)
	end)
	if ok then return gui end
	return nil
end

local function new(class, props, parent)
	local inst = Instance.new(class)
	if props then
		for k, v in pairs(props) do
			if k ~= "Parent" then
				inst[k] = v
			end
		end
	end
	if parent ~= nil then
		inst.Parent = parent
	end
	return inst
end

local function roundCorner(inst, px)
	new("UICorner", { CornerRadius = UDim.new(0, px) }, inst)
	return inst
end

local function addStroke(inst, color, thickness, transparency)
	local stroke = new("UIStroke", {
		Color = color,
		Thickness = thickness,
		Transparency = transparency or 0,
	}, inst)
	return stroke
end

local menuGui = nil
local menuWindow = nil
local silentMethodLabel = nil
local sframe = nil
local statusLabel = nil
local tabButtons = {}
local pages = {}
local currentTab = "aim"
local termFrame = nil
local termScroll = nil
local termNodes = {}


----------------------------------------------------------------------
-- menu widgets
----------------------------------------------------------------------
local function createBuilder(page)
	local b = { page = page, y = 0, cursor = 0, panel = nil, panelTop = 0 }

	function b:close()
		if self.panel == nil then return end
		self.panel.Size = UDim2.new(1, -10, 0, self.cursor + 8)
		local bottom = self.panelTop + self.cursor + 8
		self.y = bottom + 10
		self.panel = nil
	end

	function b:section(title)
		self:close()
		local header = new("TextLabel", {
			Text = string.upper(title),
			BackgroundTransparency = 1,
			Size = UDim2.new(1, -10, 0, 16),
			Position = UDim2.new(0, 4, 0, self.y),
			Font = Enum.Font.GothamBold,
			TextSize = 11,
			TextColor3 = THEME.accent,
			TextXAlignment = Enum.TextXAlignment.Left,
		}, self.page)
		header.Name = "section_" .. title
		self.y = self.y + 20
		self.panelTop = self.y
		self.cursor = 4
		self.panel = roundCorner(new("Frame", {
			BackgroundColor3 = THEME.panel,
			BackgroundTransparency = 0.04,
			Size = UDim2.new(1, -10, 0, 0),
			Position = UDim2.new(0, 0, 0, self.y),
			BorderSizePixel = 0,
		}, self.page), 10)
		addStroke(self.panel, THEME.stroke, 1, 0.35)
	end

	function b:toggle(key, label, desc)
		local y = self.cursor
		local row = new("Frame", {
			BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 0, 50),
			Position = UDim2.new(0, 0, 0, y),
		}, self.panel)

		local title = new("TextLabel", {
			Text = label,
			BackgroundTransparency = 1,
			Size = UDim2.new(1, -80, 0, 18),
			Position = UDim2.new(0, 14, 0, 7),
			Font = Enum.Font.GothamMedium,
			TextSize = 13,
			TextColor3 = THEME.text,
			TextXAlignment = Enum.TextXAlignment.Left,
		}, row)
		local sub = new("TextLabel", {
			Text = desc or "",
			BackgroundTransparency = 1,
			Size = UDim2.new(1, -80, 0, 14),
			Position = UDim2.new(0, 14, 0, 26),
			Font = Enum.Font.Gotham,
			TextSize = 10,
			TextColor3 = THEME.muted,
			TextXAlignment = Enum.TextXAlignment.Left,
		}, row)
		local switch = roundCorner(new("Frame", {
			BackgroundColor3 = THEME.panel2,
			Size = UDim2.new(0, 40, 0, 22),
			Position = UDim2.new(1, -54, 0, 14),
			BorderSizePixel = 0,
		}, row), 11)
		addStroke(switch, THEME.stroke, 1, 0.2)
		local knob = roundCorner(new("Frame", {
			BackgroundColor3 = THEME.muted,
			Size = UDim2.new(0, 16, 0, 16),
			Position = UDim2.new(0, 3, 0, 3),
			BorderSizePixel = 0,
		}, switch), 8)

		local function sync(value)
			local on = value and true or false
			switch.BackgroundColor3 = on and THEME.accent or THEME.panel2
			knob.BackgroundColor3 = on and THEME.bg or THEME.muted
			knob.Position = UDim2.new(0, on and 21 or 3, 0, 3)
		end

		local button = new("TextButton", {
			Text = "",
			BackgroundTransparency = 1,
			AutoButtonColor = false,
			Size = UDim2.new(1, 0, 1, 0),
			Position = UDim2.new(0, 0, 0, 0),
			BorderSizePixel = 0,
		}, row)
		button.Name = "toggle_" .. key
		button.MouseButton1Click:Connect(function()
			setConfig(key, not cfg[key])
		end)

		registerSync(key, sync)
		api._buttons[key] = button
		self.cursor = y + 50
	end

	function b:slider(key, label, minValue, maxValue, step, desc)
		local y = self.cursor
		local row = new("Frame", {
			BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 0, 58),
			Position = UDim2.new(0, 0, 0, y),
		}, self.panel)

		new("TextLabel", {
			Text = label,
			BackgroundTransparency = 1,
			Size = UDim2.new(1, -110, 0, 18),
			Position = UDim2.new(0, 14, 0, 6),
			Font = Enum.Font.GothamMedium,
			TextSize = 13,
			TextColor3 = THEME.text,
			TextXAlignment = Enum.TextXAlignment.Left,
		}, row)
		if desc then
			new("TextLabel", {
				Text = desc,
				BackgroundTransparency = 1,
				Size = UDim2.new(1, -110, 0, 14),
				Position = UDim2.new(0, 14, 0, 23),
				Font = Enum.Font.Gotham,
				TextSize = 10,
				TextColor3 = THEME.muted,
				TextXAlignment = Enum.TextXAlignment.Left,
			}, row)
		end
		local valueLabel = new("TextLabel", {
			Text = "",
			BackgroundTransparency = 1,
			Size = UDim2.new(0, 70, 0, 18),
			Position = UDim2.new(1, -84, 0, 6),
			Font = Enum.Font.GothamBold,
			TextSize = 12,
			TextColor3 = THEME.accent,
			TextXAlignment = Enum.TextXAlignment.Right,
		}, row)

		local trackY = desc and 46 or 38
		local track = roundCorner(new("Frame", {
			BackgroundColor3 = THEME.panel2,
			Size = UDim2.new(1, -28, 0, 6),
			Position = UDim2.new(0, 14, 0, trackY),
			BorderSizePixel = 0,
			Active = true,
		}, row), 3)
		local fill = roundCorner(new("Frame", {
			BackgroundColor3 = THEME.accentDim,
			Size = UDim2.new(0, 0, 1, 0),
			Position = UDim2.new(0, 0, 0, 0),
			BorderSizePixel = 0,
		}, track), 3)
		local knob = roundCorner(new("Frame", {
			BackgroundColor3 = THEME.accent,
			Size = UDim2.new(0, 14, 0, 14),
			Position = UDim2.new(0, 0, 0, -4),
			AnchorPoint = Vector2.new(0.5, 0),
			BorderSizePixel = 0,
		}, track), 7)

		local function fmt(value)
			if step < 1 then return string.format("%.2f", value) end
			return tostring(math.floor(value + 0.5))
		end

		local function sync(value)
			local span = maxValue - minValue
			local frac = 0
			if span > 0 then frac = clamp((value - minValue) / span, 0, 1) end
			fill.Size = UDim2.new(frac, 0, 1, 0)
			knob.Position = UDim2.new(frac, 0, 0, -4)
			valueLabel.Text = fmt(value)
		end

		local dragging = false
		local function setFromX(x)
			local absX = 0
			local absW = 0
			pcall(function()
				absX = track.AbsolutePosition.X
				absW = track.AbsoluteSize.X
			end)
			if absW <= 1 then return end
			local frac = clamp((x - absX) / absW, 0, 1)
			local value = roundStep(minValue + (maxValue - minValue) * frac, step)
			setConfig(key, value, true)
		end

		track.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				dragging = true
				setFromX(input.Position.X)
			end
		end)
		UserInputService.InputChanged:Connect(function(input)
			if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
				setFromX(input.Position.X)
			end
		end)
		UserInputService.InputEnded:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				dragging = false
			end
		end)

		registerSync(key, sync)
		self.cursor = y + 58
	end

	function b:dropdown(key, label, options, desc)
		local y = self.cursor
		local row = new("Frame", {
			BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 0, 50),
			Position = UDim2.new(0, 0, 0, y),
		}, self.panel)

		new("TextLabel", {
			Text = label,
			BackgroundTransparency = 1,
			Size = UDim2.new(1, -150, 0, 18),
			Position = UDim2.new(0, 14, 0, 7),
			Font = Enum.Font.GothamMedium,
			TextSize = 13,
			TextColor3 = THEME.text,
			TextXAlignment = Enum.TextXAlignment.Left,
		}, row)
		if desc then
			new("TextLabel", {
				Text = desc,
				BackgroundTransparency = 1,
				Size = UDim2.new(1, -150, 0, 14),
				Position = UDim2.new(0, 14, 0, 26),
				Font = Enum.Font.Gotham,
				TextSize = 10,
				TextColor3 = THEME.muted,
				TextXAlignment = Enum.TextXAlignment.Left,
			}, row)
		end

		local button = roundCorner(new("TextButton", {
			Text = "",
			BackgroundColor3 = THEME.panel2,
			AutoButtonColor = false,
			Size = UDim2.new(0, 122, 0, 26),
			Position = UDim2.new(1, -136, 0, 12),
			BorderSizePixel = 0,
			Font = Enum.Font.GothamMedium,
			TextSize = 12,
			TextColor3 = THEME.text,
		}, row), 7)
		addStroke(button, THEME.stroke, 1, 0.2)
		local valueText = new("TextLabel", {
			Text = "",
			BackgroundTransparency = 1,
			Size = UDim2.new(1, -18, 1, 0),
			Position = UDim2.new(0, 9, 0, 0),
			Font = Enum.Font.GothamMedium,
			TextSize = 12,
			TextColor3 = THEME.text,
			TextXAlignment = Enum.TextXAlignment.Center,
		}, button)
		new("TextLabel", {
			Text = ">",
			BackgroundTransparency = 1,
			Size = UDim2.new(0, 12, 1, 0),
			Position = UDim2.new(1, -16, 0, 0),
			Font = Enum.Font.GothamBold,
			TextSize = 11,
			TextColor3 = THEME.muted,
			TextXAlignment = Enum.TextXAlignment.Center,
		}, button)

		local function sync(value)
			valueText.Text = tostring(value)
		end
		registerSync(key, sync)

		api._buttons[key] = button
		button.MouseButton1Click:Connect(function()
			local index = 1
			for i, option in ipairs(options) do
				if option == cfg[key] then index = i break end
			end
			index = index % #options + 1
			setConfig(key, options[index])
		end)
		self.cursor = y + 50
	end

	function b:finish()
		self:close()
		self.page.Size = UDim2.new(1, -10, 0, self.y)
		return self.y
	end

	return b
end

local switchTab = nil

local function makeTab(key, label, y, parent)
	local button = roundCorner(new("TextButton", {
		Text = "",
		BackgroundColor3 = THEME.panel,
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		Size = UDim2.new(0, 118, 0, 34),
		Position = UDim2.new(0, 15, 0, y),
		BorderSizePixel = 0,
	}, parent), 8)
	local bar = roundCorner(new("Frame", {
		BackgroundColor3 = THEME.accent,
		Size = UDim2.new(0, 3, 0, 16),
		Position = UDim2.new(0, 8, 0.5, -8),
		BorderSizePixel = 0,
		Visible = false,
	}, button), 2)
	local text = new("TextLabel", {
		Text = label,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -24, 1, 0),
		Position = UDim2.new(0, 20, 0, 0),
		Font = Enum.Font.GothamMedium,
		TextSize = 12,
		TextColor3 = THEME.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, button)
	tabButtons[key] = { button = button, bar = bar, text = text }
	button.MouseButton1Click:Connect(function()
		switchTab(key)
	end)
	return button
end


local function appendTerminal(line)
	if termFrame == nil then return end
	local color = THEME.text
	if line.kind == "hit" or line.kind == "ok" then
		color = THEME.green
	elseif line.kind == "warn" then
		color = THEME.amber
	elseif line.kind == "danger" then
		color = THEME.red
	else
		color = THEME.muted
	end
	local item = new("TextLabel", {
		Text = string.format("[%s] %s", line.stamp, line.text),
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -20, 0, 17),
		Position = UDim2.new(0, 10, 0, 0),
		Font = Enum.Font.Code,
		TextSize = 12,
		TextColor3 = color,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextWrapped = true,
	}, termFrame)
	termNodes[#termNodes + 1] = item
	while #termNodes > 80 do
		local oldest = table.remove(termNodes, 1)
		if oldest then oldest:Destroy() end
	end
	for index, node in ipairs(termNodes) do
		node.Position = UDim2.new(0, 10, 0, (index - 1) * 18 + 6)
	end
	termFrame.Size = UDim2.new(1, -4, 0, #termNodes * 18 + 12)
	pcall(function()
		termScroll.CanvasSize = UDim2.new(0, 0, 0, #termNodes * 18 + 12)
		termScroll.CanvasPosition = Vector2.new(0, math.max(0, #termNodes * 18 - 180))
	end)
end

local setMenu = nil

local function buildMenu()
	local playerGui = getPlayerGui()
	if playerGui == nil then
		return false
	end

	menuGui = new("ScreenGui", {
		Name = "OutdoorEntrenched",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 10000,
		Enabled = true,
	}, playerGui)

	local dim = new("Frame", {
		BackgroundColor3 = Color3.fromRGB(0, 0, 0),
		BackgroundTransparency = 1,
		Size = UDim2.new(0, 0, 0, 0),
	}, menuGui)

	menuWindow = roundCorner(new("Frame", {
		BackgroundColor3 = THEME.bg,
		Size = UDim2.new(0, 640, 0, 452),
		Position = UDim2.new(0.5, -320, 0.5, -226),
		BorderSizePixel = 0,
	}, menuGui), 14)
	menuWindow.Name = "window"
	addStroke(menuWindow, THEME.stroke, 1, 0.1)

	local topLine = new("Frame", {
		BackgroundColor3 = THEME.accent,
		BackgroundTransparency = 0.15,
		Size = UDim2.new(1, -28, 0, 2),
		Position = UDim2.new(0, 14, 0, 0),
		BorderSizePixel = 0,
	}, menuWindow)
	roundCorner(topLine, 1)
	new("UIGradient", {
		Color = ColorSequence.new(THEME.bg, THEME.accent),
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.5, 0),
			NumberSequenceKeypoint.new(1, 1),
		}),
	}, topLine)

	local header = new("Frame", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 64),
		Position = UDim2.new(0, 0, 0, 0),
		Active = true,
	}, menuWindow)
	header.Name = "header"

	new("TextLabel", {
		Text = "ENTRENCHED",
		BackgroundTransparency = 1,
		Size = UDim2.new(0, 320, 0, 22),
		Position = UDim2.new(0, 22, 0, 17),
		Font = Enum.Font.GothamBold,
		TextSize = 17,
		TextColor3 = THEME.text,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, header)
	new("TextLabel", {
		Text = "OUTDOOR SUITE  /  v" .. VERSION,
		BackgroundTransparency = 1,
		Size = UDim2.new(0, 320, 0, 15),
		Position = UDim2.new(0, 22, 0, 38),
		Font = Enum.Font.Gotham,
		TextSize = 10,
		TextColor3 = THEME.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, header)

	statusLabel = new("TextLabel", {
		Text = "TARGETS 0  |  IDLE",
		BackgroundTransparency = 1,
		Size = UDim2.new(0, 250, 0, 16),
		Position = UDim2.new(1, -292, 0, 22),
		Font = Enum.Font.Code,
		TextSize = 11,
		TextColor3 = THEME.muted,
		TextXAlignment = Enum.TextXAlignment.Right,
	}, header)

	local close = roundCorner(new("TextButton", {
		Text = "x",
		BackgroundColor3 = THEME.panel2,
		AutoButtonColor = false,
		Size = UDim2.new(0, 26, 0, 26),
		Position = UDim2.new(1, -40, 0, 19),
		BorderSizePixel = 0,
		Font = Enum.Font.GothamBold,
		TextSize = 12,
		TextColor3 = THEME.muted,
	}, header), 8)
	addStroke(close, THEME.stroke, 1, 0.2)
	close.MouseButton1Click:Connect(function()
		setMenu(false)
	end)

	local divider = new("Frame", {
		BackgroundColor3 = THEME.stroke,
		BackgroundTransparency = 0.5,
		Size = UDim2.new(1, -28, 0, 1),
		Position = UDim2.new(0, 14, 0, 64),
		BorderSizePixel = 0,
	}, menuWindow)

	local sidebar = new("Frame", {
		BackgroundColor3 = THEME.sidebar,
		BackgroundTransparency = 1,
		Size = UDim2.new(0, 150, 1, -108),
		Position = UDim2.new(0, 14, 0, 78),
		BorderSizePixel = 0,
	}, menuWindow)

	makeTab("aim", "AIMBOT", 0, sidebar)
	makeTab("silent", "SILENT AIM", 42, sidebar)
	makeTab("esp", "VISUALS", 84, sidebar)
	makeTab("log", "ACTIVITY", 126, sidebar)

	local navLabel = new("TextLabel", {
		Text = "AIM  /  SILENT  /  DRAWING  /  LOG",
		BackgroundTransparency = 1,
		Size = UDim2.new(0, 122, 0, 12),
		Position = UDim2.new(0, 22, 0, 180),
		Font = Enum.Font.Gotham,
		TextSize = 9,
		TextColor3 = THEME.stroke,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, sidebar)
	navLabel.Name = "navHint"

	new("TextLabel", {
		Text = "RShift  menu\nE  aim\nRight click  cycle option",
		BackgroundTransparency = 1,
		Size = UDim2.new(0, 124, 0, 54),
		Position = UDim2.new(0, 22, 1, -64),
		Font = Enum.Font.Gotham,
		TextSize = 10,
		TextColor3 = THEME.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Bottom,
		TextWrapped = true,
	}, sidebar)

	sframe = new("ScrollingFrame", {
		BackgroundColor3 = THEME.bg,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -178, 1, -124),
		Position = UDim2.new(0, 164, 0, 78),
		BorderSizePixel = 0,
		ScrollBarThickness = 2,
		ScrollBarImageColor3 = THEME.stroke,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		CanvasSize = UDim2.new(0, 0, 1, 0),
	}, menuWindow)

	local aimPage = new("Frame", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -10, 0, 0),
		Position = UDim2.new(0, 0, 0, 0),
	}, sframe)
	aimPage.Name = "aimPage"
	local espPage = new("Frame", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -10, 0, 0),
		Position = UDim2.new(0, 0, 0, 0),
		Visible = false,
	}, sframe)
	espPage.Name = "espPage"
	local silentPage = new("Frame", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -10, 0, 0),
		Position = UDim2.new(0, 0, 0, 0),
		Visible = false,
	}, sframe)
	silentPage.Name = "silentPage"
	local logPage = new("Frame", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -10, 0, 0),
		Position = UDim2.new(0, 0, 0, 0),
		Visible = false,
	}, sframe)
	logPage.Name = "logPage"

	pages.aim = aimPage
	pages.silent = silentPage
	pages.esp = espPage
	pages.log = logPage

	local aimBuilder = createBuilder(aimPage)
	aimBuilder:section("aimbot")
	aimBuilder:toggle("aim_enabled", "Enable aimbot", "Camera aim with prediction and smoothing")
	aimBuilder:dropdown("aim_mode", "Activation", { "Hold", "Toggle", "Always" }, "How the aim key behaves")
	aimBuilder:dropdown("aim_key", "Aim key", { "E", "Q", "F", "R", "G", "LeftAlt" }, "Hold or toggle this key")
	aimBuilder:dropdown("aim_part", "Hit part", { "Head", "UpperTorso", "Torso", "HumanoidRootPart" }, "Part to place the crosshair on")
	aimBuilder:dropdown("aim_priority", "Priority", { "FOV", "Distance", "Low HP" }, "How the next target is chosen")
	aimBuilder:slider("aim_fov", "Field of view", 40, 600, 5, "Pixels from the centre of the screen")
	aimBuilder:slider("aim_max_dist", "Aim range", 50, 3000, 25, "Studs from the camera")
	aimBuilder:slider("aim_smooth", "Smoothing", 1, 30, 1, "1 snaps, 30 glides")
	aimBuilder:slider("aim_prediction", "Prediction", 0, 0.5, 0.01, "Leads moving targets")
	aimBuilder:section("filters")
	aimBuilder:toggle("aim_team_check", "Ignore teammates", "Uses the game team list")
	aimBuilder:toggle("aim_visible", "Visible only", "Skip targets behind cover")
	aimBuilder:toggle("aim_fov_draw", "Draw FOV ring", "Circle around the aim area")
	aimBuilder:toggle("aim_fire", "Auto fire", "Clicks when the crosshair is on target")
	aimBuilder:finish()

	local silentBuilder = createBuilder(silentPage)
	silentBuilder:section("silent aim")
	silentBuilder:toggle("silent_enabled", "Enable silent aim", "Spoofs shots at the target. Disables camera aimbot.")
	silentBuilder:dropdown("silent_part", "Hit part", { "Head", "UpperTorso", "Torso", "HumanoidRootPart" }, "Part to redirect shots into")
	silentBuilder:slider("silent_fov", "Field of view", 20, 600, 5, "Pixels from the centre of the screen")
	silentBuilder:slider("silent_max_dist", "Range", 50, 3000, 25, "Studs from the camera")
	silentBuilder:slider("silent_prediction", "Prediction", 0, 0.5, 0.01, "Leads moving targets")
	silentBuilder:dropdown("silent_snap_mode", "Snap style", { "Click", "Hold" }, "Click = bend only the shot frames, Hold = stay on target while firing")
	silentBuilder:slider("silent_snap_frames", "Snap frames", 1, 6, 1, "Frames the camera covers per shot. 1 = least visible.")
	silentBuilder:section("filters")
	silentBuilder:toggle("silent_team_check", "Ignore teammates", "Uses the game team list")
	silentBuilder:toggle("silent_visible", "Visible only", "Skip targets behind cover")
	silentBuilder:toggle("silent_fov_draw", "Draw FOV ring", "Circle around the silent aim area")
	local silentHeight = silentBuilder:finish()

	local methodText
	if HOOK_MM then
		methodText = "Method: mouse hook. Shots bend to the target and the camera never moves."
	elseif HOOK_RAW then
		methodText = "Method: raw mouse hook. Shots bend to the target and the camera never moves."
	else
		methodText = "Method: click snap. This executor blocks mouse hooks, so the camera bends for the shot frame only, then snaps back. Bullets follow the camera at click time."
	end
	silentMethodLabel = new("TextLabel", {
		Text = methodText,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -14, 0, 34),
		Position = UDim2.new(0, 4, 0, silentHeight),
		Font = Enum.Font.Gotham,
		TextSize = 10,
		TextColor3 = THEME.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextWrapped = true,
	}, silentPage)
	silentMethodLabel.Name = "silentMethod"
	silentPage.Size = UDim2.new(1, -10, 0, silentHeight + 40)

	local espBuilder = createBuilder(espPage)
	espBuilder:section("visuals")
	espBuilder:toggle("esp_enabled", "Enable ESP", "Screen overlay markers for players")
	espBuilder:toggle("esp_boxes", "Boxes", "Corner brackets or full outline")
	espBuilder:dropdown("esp_style", "Box style", { "Brackets", "Full" }, "Corner brackets or a full rectangle")
	espBuilder:toggle("esp_visible_colors", "Seen colours", "Green when visible, red behind cover")
	espBuilder:toggle("esp_health", "Health bar", "Vertical bar beside the box")
	espBuilder:toggle("esp_names", "Names", "Player name above the box")
	espBuilder:toggle("esp_distance", "Distance", "Studs below the box")
	espBuilder:toggle("esp_lines", "Snaplines", "Line from the screen edge to the target")
	espBuilder:dropdown("esp_line_origin", "Line origin", { "Top", "Bottom", "Center" }, "Where snaplines start")
	espBuilder:toggle("esp_headdot", "Head dot", "Dot on the head position")
	espBuilder:toggle("esp_chams", "Highlights", "Player model highlight")
	espBuilder:toggle("esp_team_check", "Ignore teammates", "Uses the game team list")
	espBuilder:slider("esp_max_dist", "Max distance", 50, 2000, 25, "Studs from the camera")
	espBuilder:finish()

	new("TextLabel", {
		Text = "SESSION LOG",
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -10, 0, 16),
		Position = UDim2.new(0, 4, 0, 0),
		Font = Enum.Font.GothamBold,
		TextSize = 11,
		TextColor3 = THEME.accent,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, logPage)

	termScroll = new("ScrollingFrame", {
		BackgroundColor3 = THEME.panel,
		BackgroundTransparency = 0.05,
		Size = UDim2.new(1, -8, 0, 250),
		Position = UDim2.new(0, 0, 0, 22),
		BorderSizePixel = 0,
		ScrollBarThickness = 2,
		ScrollBarImageColor3 = THEME.stroke,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		CanvasSize = UDim2.new(0, 0, 0, 0),
	}, logPage)
	roundCorner(termScroll, 8)
	addStroke(termScroll, THEME.stroke, 1, 0.4)
	termFrame = new("Frame", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -4, 0, 0),
		Position = UDim2.new(0, 0, 0, 0),
	}, termScroll)
	termFrame.Name = "lines"

	new("TextLabel", {
		Text = "Log keeps the last 80 lines. Errors and toggle changes appear here.",
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -10, 0, 16),
		Position = UDim2.new(0, 4, 0, 280),
		Font = Enum.Font.Gotham,
		TextSize = 10,
		TextColor3 = THEME.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, logPage)
	logPage.Size = UDim2.new(1, -10, 0, 304)

	for _, line in ipairs(logLines) do
		appendTerminal(line)
	end
	logListeners[#logListeners + 1] = appendTerminal

	local pill = roundCorner(new("TextButton", {
		Text = "OUTDOOR   [RShift]",
		BackgroundColor3 = THEME.bg,
		BackgroundTransparency = 0.25,
		AutoButtonColor = false,
		Size = UDim2.new(0, 150, 0, 28),
		Position = UDim2.new(0, 16, 1, -16),
		AnchorPoint = Vector2.new(0, 1),
		BorderSizePixel = 0,
		Font = Enum.Font.GothamBold,
		TextSize = 10,
		TextColor3 = THEME.accent,
	}, menuGui), 8)
	addStroke(pill, THEME.accentDim, 1, 0.3)
	pill.MouseButton1Click:Connect(function()
		setMenu(true)
	end)

	local drag = { active = false, startX = 0, startY = 0, winX = 0, winY = 0 }
	header.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			drag.active = true
			local ok, abs = pcall(function() return menuWindow.AbsolutePosition end)
			drag.winX = ok and abs.X or 0
			drag.winY = ok and abs.Y or 0
			drag.startX = input.Position.X
			drag.startY = input.Position.Y
		end
	end)
	UserInputService.InputChanged:Connect(function(input)
		if not drag.active then return end
		if input.UserInputType == Enum.UserInputType.MouseMovement then
			local dx = input.Position.X - drag.startX
			local dy = input.Position.Y - drag.startY
			menuWindow.Position = UDim2.new(0, drag.winX + dx, 0, drag.winY + dy)
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			drag.active = false
		end
	end)

	menuGui.Enabled = false
	return true
end


----------------------------------------------------------------------
-- screen overlay
----------------------------------------------------------------------
local overlayGui = nil
local markerFolder = nil
local fovRing = nil
local fovStroke = nil
local espPool = {}
local toastFrame = nil
local toastText = nil
local toastUntil = 0
local ensureOverlay = nil

function showToast(text, color)
	ensureOverlay()
	if toastFrame == nil then return end
	toastText.Text = tostring(text)
	toastText.TextColor3 = color or THEME.amber
	toastFrame.Visible = true
	toastUntil = os.clock() + 2.2
end

function ensureOverlay()
	if overlayGui ~= nil and overlayGui.Parent ~= nil then return end
	local playerGui = getPlayerGui()
	if playerGui == nil then return end

	overlayGui = new("ScreenGui", {
		Name = "OutdoorEntrenchedOverlay",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 9998,
	}, playerGui)

	markerFolder = new("Folder", { Name = "markers" }, overlayGui)

	fovRing = new("Frame", {
		BackgroundTransparency = 1,
		Size = UDim2.new(0, 360, 0, 360),
		Position = UDim2.new(0.5, 0, 0.5, 0),
		AnchorPoint = Vector2.new(0.5, 0.5),
		BorderSizePixel = 0,
		Visible = false,
	}, overlayGui)
	new("UICorner", { CornerRadius = UDim.new(1, 0) }, fovRing)
	fovRing.Name = "fovRing"
	fovStroke = addStroke(fovRing, THEME.accent, 1.5, 0.35)

	toastFrame = roundCorner(new("Frame", {
		BackgroundColor3 = THEME.bg,
		BackgroundTransparency = 0.05,
		Size = UDim2.new(0, 330, 0, 34),
		Position = UDim2.new(0.5, -165, 0, 74),
		BorderSizePixel = 0,
		Visible = false,
	}, overlayGui), 8)
	toastFrame.Name = "toast"
	addStroke(toastFrame, THEME.accentDim, 1, 0.15)
	toastText = new("TextLabel", {
		Text = "",
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -20, 1, 0),
		Position = UDim2.new(0, 10, 0, 0),
		Font = Enum.Font.GothamBold,
		TextSize = 11,
		TextColor3 = THEME.amber,
		TextXAlignment = Enum.TextXAlignment.Center,
	}, toastFrame)
end

local function makeMarker(player)
	local root = new("Frame", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 1, 0),
		Position = UDim2.new(0, 0, 0, 0),
		BorderSizePixel = 0,
		Active = false,
		Visible = false,
	}, markerFolder)
	root.Name = "m_" .. tostring(player.Name)

	local line = new("Frame", {
		BackgroundColor3 = THEME.enemy,
		BackgroundTransparency = 0.25,
		BorderSizePixel = 0,
		Size = UDim2.new(0, 0, 0, 2),
		Position = UDim2.new(0, 0, 0, 0),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Visible = true,
	}, root)
	line.Name = "snapline"
	new("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.85),
			NumberSequenceKeypoint.new(1, 0.05),
		}),
	}, line)

	local box = new("Frame", {
		BackgroundTransparency = 1,
		Size = UDim2.new(0, 40, 0, 70),
		Position = UDim2.new(0, 0, 0, 0),
		BorderSizePixel = 0,
	}, root)
	box.Name = "box"

	local outline = new("Frame", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 1, 0),
		Position = UDim2.new(0, 0, 0, 0),
		BorderSizePixel = 0,
		Visible = false,
	}, box)
	outline.Name = "outline"
	local outlineStroke = addStroke(outline, THEME.enemy, 1.4, 0.15)

	local bars = {}
	local corners = {
		{ 0, 0, 0, 0, 1, 0 },
		{ 0, 0, 0, 0, 0, 1 },
		{ 1, 0, 1, 0, 1, 0 },
		{ 1, 0, 1, 0, 0, 1 },
		{ 0, 1, 0, 1, 1, 0 },
		{ 0, 1, 0, 1, 0, 1 },
		{ 1, 1, 1, 1, 1, 0 },
		{ 1, 1, 1, 1, 0, 1 },
	}
	for index, spec in ipairs(corners) do
		local bar = new("Frame", {
			BackgroundColor3 = THEME.enemy,
			BorderSizePixel = 0,
			AnchorPoint = Vector2.new(spec[1], spec[2]),
			Position = UDim2.new(spec[3], 0, spec[4], 0),
			Size = (spec[5] == 1) and UDim2.new(0, 9, 0, 2) or UDim2.new(0, 2, 0, 9),
		}, box)
		bar.Name = "corner" .. tostring(index)
		bars[index] = bar
	end

	local healthBg = new("Frame", {
		BackgroundColor3 = Color3.fromRGB(20, 22, 28),
		BackgroundTransparency = 0.15,
		Size = UDim2.new(0, 3, 1, 0),
		Position = UDim2.new(0, -6, 0, 0),
		BorderSizePixel = 0,
	}, box)
	healthBg.Name = "healthBg"
	local healthFill = new("Frame", {
		BackgroundColor3 = THEME.green,
		Size = UDim2.new(1, 0, 1, 0),
		Position = UDim2.new(0, 0, 1, 0),
		AnchorPoint = Vector2.new(0, 1),
		BorderSizePixel = 0,
	}, healthBg)
	healthFill.Name = "healthFill"

	local name = new("TextLabel", {
		Text = player.Name,
		BackgroundTransparency = 1,
		Size = UDim2.new(0, 220, 0, 16),
		Position = UDim2.new(0.5, 0, 0, -8),
		AnchorPoint = Vector2.new(0.5, 1),
		Font = Enum.Font.GothamBold,
		TextSize = 12,
		TextColor3 = THEME.text,
		TextStrokeColor3 = Color3.fromRGB(0, 0, 0),
		TextStrokeTransparency = 0.4,
		TextXAlignment = Enum.TextXAlignment.Center,
	}, box)
	name.Name = "name"

	local distance = new("TextLabel", {
		Text = "",
		BackgroundTransparency = 1,
		Size = UDim2.new(0, 120, 0, 14),
		Position = UDim2.new(0.5, 0, 1, 6),
		AnchorPoint = Vector2.new(0.5, 0),
		Font = Enum.Font.Code,
		TextSize = 11,
		TextColor3 = THEME.muted,
		TextStrokeColor3 = Color3.fromRGB(0, 0, 0),
		TextStrokeTransparency = 0.5,
		TextXAlignment = Enum.TextXAlignment.Center,
	}, box)
	distance.Name = "distance"

	local headDot = roundCorner(new("Frame", {
		BackgroundColor3 = THEME.enemy,
		Size = UDim2.new(0, 6, 0, 6),
		Position = UDim2.new(0, 0, 0, 0),
		AnchorPoint = Vector2.new(0.5, 0.5),
		BorderSizePixel = 0,
	}, root), 4)
	headDot.Name = "headdot"

	local marker = {
		root = root,
		line = line,
		box = box,
		outline = outline,
		outlineStroke = outlineStroke,
		bars = bars,
		healthBg = healthBg,
		healthFill = healthFill,
		name = name,
		distance = distance,
		headDot = headDot,
		highlight = nil,
	}
	return marker
end

local function destroyMarker(marker)
	if marker.highlight ~= nil then
		pcall(function() marker.highlight:Destroy() end)
		marker.highlight = nil
	end
	if marker.root ~= nil then
		marker.root:Destroy()
	end
end

local function markerColor(entry)
	if entry.ally then return THEME.ally end
	return THEME.enemy
end

local function updateMarkers(entries, viewport)
	ensureOverlay()
	if markerFolder == nil then return end

	local seen = {}
	local visibleCount = 0
	for _, entry in ipairs(entries) do
		seen[entry.player] = true
		local marker = espPool[entry.player]
		if marker == nil then
			marker = makeMarker(entry.player)
			espPool[entry.player] = marker
		end
		visibleCount = visibleCount + 1

		local color
		if cfg.esp_visible_colors then
			color = entry.visible and THEME.seen or THEME.unseen
		else
			color = markerColor(entry)
		end
		local topX, topY = entry.top.X, entry.top.Y
		local botX, botY = entry.bottom.X, entry.bottom.Y
		local left = math.min(topX, botX)
		local right = math.max(topX, botX)
		local boxTop = math.min(topY, botY)
		local boxBottom = math.max(topY, botY)
		local height = math.max(14, boxBottom - boxTop)
		local width = math.max(8, height * 0.52)
		local centerX = (left + right) * 0.5
		local boxX = centerX - width * 0.5

		marker.root.Visible = true
		marker.root.Position = UDim2.new(0, 0, 0, 0)

		marker.box.Position = UDim2.fromOffset(boxX, boxTop)
		marker.box.Size = UDim2.fromOffset(width, height)

		local showBox = cfg.esp_boxes == true
		local brackets = cfg.esp_style == "Brackets"
		marker.outline.Visible = showBox and not brackets
		marker.outlineStroke.Color = color
		for _, bar in ipairs(marker.bars) do
			bar.Visible = showBox and brackets
			bar.BackgroundColor3 = color
			if bar.Name == "corner1" or bar.Name == "corner3" or bar.Name == "corner5" or bar.Name == "corner7" then
				bar.Size = UDim2.new(0, math.max(5, math.min(14, width * 0.3)), 0, 2)
			else
				bar.Size = UDim2.new(0, 2, 0, math.max(5, math.min(14, height * 0.18)))
			end
		end

		marker.healthBg.Visible = cfg.esp_health == true
		local healthFraction = 1
		if entry.hum ~= nil then
			local hp = tonumber(entry.hum.Health) or 100
			local maxHp = tonumber(entry.hum.MaxHealth) or 100
			if maxHp > 0 then healthFraction = clamp(hp / maxHp, 0.02, 1) end
		end
		marker.healthFill.Size = UDim2.new(1, 0, healthFraction, 0)
		if healthFraction > 0.5 then
			marker.healthFill.BackgroundColor3 = THEME.green
		elseif healthFraction > 0.25 then
			marker.healthFill.BackgroundColor3 = THEME.amber
		else
			marker.healthFill.BackgroundColor3 = THEME.red
		end

		marker.name.Visible = cfg.esp_names == true
		marker.name.Text = entry.player.Name
		marker.name.TextColor3 = color
		marker.distance.Visible = cfg.esp_distance == true
		marker.distance.Text = string.format("%dm", math.floor(entry.dist + 0.5))

		marker.headDot.Visible = cfg.esp_headdot == true
		marker.headDot.BackgroundColor3 = color
		marker.headDot.Position = UDim2.fromOffset(entry.head.X, entry.head.Y)

		local showLine = cfg.esp_lines == true
		marker.line.Visible = showLine
		if showLine then
			local startX, startY, endX, endY
			local origin = cfg.esp_line_origin
			if origin == "Top" then
				startX = viewport.X * 0.5
				startY = 0
				endX = centerX
				endY = boxTop
			elseif origin == "Center" then
				startX = viewport.X * 0.5
				startY = viewport.Y * 0.5
				endX = centerX
				endY = boxTop + height * 0.5
			else
				startX = viewport.X * 0.5
				startY = viewport.Y
				endX = centerX
				endY = boxBottom
			end
			local dx = endX - startX
			local dy = endY - startY
			local length = math.sqrt(dx * dx + dy * dy)
			if length > 1 then
				marker.line.BackgroundColor3 = color
				marker.line.Size = UDim2.new(0, length, 0, 2)
				marker.line.Position = UDim2.fromOffset((startX + endX) * 0.5, (startY + endY) * 0.5)
				marker.line.Rotation = math.deg(math.atan2(dy, dx))
			else
				marker.line.Visible = false
			end
		end

		if cfg.esp_chams then
			pcall(function()
				if marker.highlight == nil or marker.highlight.Parent == nil then
					marker.highlight = Instance.new("Highlight")
					marker.highlight.Name = "outdoor_highlight"
					marker.highlight.Parent = entry.char
				end
				if marker.highlight.Parent ~= entry.char then
					marker.highlight.Parent = entry.char
				end
				marker.highlight.Adornee = entry.char
				marker.highlight.FillColor = color
				marker.highlight.OutlineColor = color
				marker.highlight.FillTransparency = 0.75
				marker.highlight.OutlineTransparency = 0.35
				marker.highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
				marker.highlight.Enabled = true
			end)
		elseif marker.highlight ~= nil then
			pcall(function() marker.highlight.Enabled = false end)
		end
	end

	for player, marker in pairs(espPool) do
		if not seen[player] then
			destroyMarker(marker)
			espPool[player] = nil
		end
	end
	markerCount = visibleCount

	if fovRing ~= nil then
		local showAim = cfg.aim_enabled and cfg.aim_fov_draw and not menuOpen
		local showSilent = cfg.silent_enabled and cfg.silent_fov_draw and not menuOpen
		fovRing.Visible = (showAim or showSilent) and true or false
		if showAim or showSilent then
			local radius = showAim and cfg.aim_fov or cfg.silent_fov
			fovRing.Size = UDim2.fromOffset(radius * 2, radius * 2)
			fovStroke.Color = showAim and THEME.accent or THEME.unseen
		end
	end
end


----------------------------------------------------------------------
-- menu switch
----------------------------------------------------------------------
function setMenu(open)
	menuOpen = open and true or false
	if menuGui ~= nil then
		menuGui.Enabled = menuOpen
	end
	if menuOpen then
		aimKeyDown = false
		silentMouseDown = false
	end
end

function switchTab(key)
	if pages[key] == nil then return end
	currentTab = key
	for pageKey, page in pairs(pages) do
		page.Visible = (pageKey == key)
	end
	for tabKey, tab in pairs(tabButtons) do
		local active = (tabKey == key)
		tab.button.BackgroundTransparency = active and 0 or 1
		tab.button.BackgroundColor3 = THEME.panel
		tab.bar.Visible = active
		tab.text.TextColor3 = active and THEME.text or THEME.muted
	end
	if sframe ~= nil then
		local page = pages[key]
		local height = 304
		local ok, size = pcall(function() return page.Size end)
		if ok and size ~= nil and size.Y ~= nil then
			height = size.Y.Offset
		end
		sframe.CanvasSize = UDim2.new(0, 0, 0, height + 8)
		pcall(function() sframe.CanvasPosition = Vector2.new(0, 0) end)
	end
end

----------------------------------------------------------------------
-- world queries
----------------------------------------------------------------------
local function getCamera()
	local ok, cam = pcall(function() return Workspace.CurrentCamera end)
	if ok and cam ~= nil then return cam end
	return nil
end

local function sameTeam(player)
	if LocalPlayer == nil or player == nil then return false end
	local okMine, mine = pcall(function() return LocalPlayer.Team end)
	local okTheirs, theirs = pcall(function() return player.Team end)
	if not okMine or not okTheirs then return false end
	if mine ~= nil and theirs ~= nil then
		return mine == theirs
	end
	return false
end

local function getCharacter(player)
	if player == nil or player == LocalPlayer then return nil end
	local ok, char = pcall(function() return player.Character end)
	if not ok or char == nil then return nil end
	local okParent, parent = pcall(function() return char.Parent end)
	if not okParent or parent == nil then return nil end
	local okHum, hum = pcall(function() return char:FindFirstChildOfClass("Humanoid") end)
	if not okHum or hum == nil then return nil end
	local okHp, hp = pcall(function() return hum.Health end)
	if not okHp or type(hp) ~= "number" or hp <= 0 then return nil end
	return char, hum
end

local function findPart(char, name)
	local ok, part = pcall(function() return char:FindFirstChild(name) end)
	if ok and part ~= nil and part:IsA("BasePart") then
		return part
	end
	return nil
end

local AIM_PART_ORDER = {
	Head = { "Head", "UpperTorso", "Torso", "HumanoidRootPart" },
	UpperTorso = { "UpperTorso", "Torso", "Head", "HumanoidRootPart" },
	Torso = { "Torso", "UpperTorso", "HumanoidRootPart", "Head" },
	HumanoidRootPart = { "HumanoidRootPart", "Torso", "UpperTorso", "Head" },
}

local function findAimPart(char, mode)
	local order = AIM_PART_ORDER[mode or cfg.aim_part] or AIM_PART_ORDER.Head
	for _, name in ipairs(order) do
		local part = findPart(char, name)
		if part ~= nil then return part end
	end
	return findPart(char, "Head") or findPart(char, "HumanoidRootPart")
end

local function partPosition(part)
	local ok, pos = pcall(function() return part.Position end)
	if ok and pos ~= nil then return pos end
	return nil
end

local function partVelocity(part)
	local ok, vel = pcall(function() return part.AssemblyLinearVelocity end)
	if ok and vel ~= nil then return vel end
	local ok2, vel2 = pcall(function() return part.Velocity end)
	if ok2 and vel2 ~= nil then return vel2 end
	return Vector3.new(0, 0, 0)
end

local function isVisible(camPos, aimPos, targetChar)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignore = { targetChar }
	local localChar = LocalPlayer and LocalPlayer.Character
	if localChar ~= nil then
		table.insert(ignore, localChar)
	end
	params.FilterDescendantsInstances = ignore
	local ok, hit = pcall(function()
		return Workspace:Raycast(camPos, aimPos - camPos, params)
	end)
	if not ok then return true end
	return hit == nil
end

local visCache = {}

local function cachedVisible(player, camPos, targetPos, char)
	local now = os.clock()
	local cached = visCache[player]
	if cached ~= nil and now - cached.time < 0.12 then
		return cached.value
	end
	local value = isVisible(camPos, targetPos, char)
	visCache[player] = { time = now, value = value }
	return value
end

local function project(cam, position)
	local ok, screen, onScreen = pcall(function()
		return cam:WorldToViewportPoint(position)
	end)
	if not ok or screen == nil then return nil end
	if screen.Z == nil or screen.Z <= 0 then return nil end
	return screen, onScreen
end

local function collectESP(cam, camPos, viewport)
	local entries = {}
	for _, player in ipairs(Players:GetPlayers()) do
		local include = (player ~= LocalPlayer)
		if include and cfg.esp_team_check and sameTeam(player) then
			include = false
		end
		if include then
			local char, hum = getCharacter(player)
			if char ~= nil then
				local root = findPart(char, "HumanoidRootPart") or findPart(char, "Torso") or findPart(char, "Head")
				local head = findPart(char, "Head") or root
				if root ~= nil and head ~= nil then
					local rootPos = partPosition(root)
					local headPos = partPosition(head)
					if rootPos ~= nil and headPos ~= nil then
						local distance = (rootPos - camPos).Magnitude
						if distance <= cfg.esp_max_dist then
							local topPos = headPos + Vector3.new(0, 0.6, 0)
							local bottomPos = rootPos - Vector3.new(0, 3.1, 0)
							local topScreen = project(cam, topPos)
							local bottomScreen = project(cam, bottomPos)
							local headScreen = project(cam, headPos)
							if topScreen ~= nil and bottomScreen ~= nil and headScreen ~= nil then
								entries[#entries + 1] = {
									player = player,
									char = char,
									hum = hum,
									top = topScreen,
									bottom = bottomScreen,
									head = headScreen,
									dist = distance,
									ally = sameTeam(player),
									visible = cachedVisible(player, camPos, headPos, char),
								}
							end
						end
					end
				end
			end
		end
	end
	return entries
end

local function pickTarget(cam, camPos, viewport, partMode, fov, maxRange, priority, teamCheck, visibleOnly)
	local centerX = viewport.X * 0.5
	local centerY = viewport.Y * 0.5
	local best = nil
	local bestScore = nil

	for _, player in ipairs(Players:GetPlayers()) do
		local include = (player ~= LocalPlayer)
		if include and teamCheck and sameTeam(player) then
			include = false
		end
		if include then
			local char, hum = getCharacter(player)
			if char ~= nil then
				local part = findAimPart(char, partMode)
				if part ~= nil then
					local pos = partPosition(part)
					if pos ~= nil then
						local screen = project(cam, pos)
						if screen ~= nil then
							local dx = screen.X - centerX
							local dy = screen.Y - centerY
							local screenDist = math.sqrt(dx * dx + dy * dy)
							local worldDist = (pos - camPos).Magnitude
							local inFov = (fov <= 0) or (screenDist <= fov)
							local inRange = worldDist <= (tonumber(maxRange) or 700)
							if inFov and inRange then
								local pass = true
								if visibleOnly then
									pass = isVisible(camPos, pos, char)
								end
								if pass then
									local score
									if priority == "Distance" then
										score = worldDist
									elseif priority == "Low HP" then
										score = tonumber(hum.Health) or 100
									else
										score = screenDist
									end
									if bestScore == nil or score < bestScore then
										best = {
											player = player,
											char = char,
											hum = hum,
											part = part,
											pos = pos,
											screen = screen,
											dist = worldDist,
										}
										bestScore = score
									end
								end
							end
						end
					end
				end
			end
		end
	end
	return best
end

local function selectAimTarget(cam, camPos, viewport)
	return pickTarget(
		cam, camPos, viewport,
		cfg.aim_part, cfg.aim_fov, cfg.aim_max_dist,
		cfg.aim_priority, cfg.aim_team_check, cfg.aim_visible
	)
end

local function selectSilentTarget(cam, camPos, viewport)
	return pickTarget(
		cam, camPos, viewport,
		cfg.silent_part, cfg.silent_fov, cfg.silent_max_dist,
		"FOV", cfg.silent_team_check, cfg.silent_visible
	)
end

----------------------------------------------------------------------
-- fire helper
----------------------------------------------------------------------
local function fireClick()
	local ok = false
	if type(mouse1click) == "function" then
		ok = pcall(mouse1click)
		if ok then return true end
	end
	local functions = {
		function() VirtualUser:ClickButton1(Vector2.new(0, 0)) end,
		function()
			VirtualUser:Button1Down(Vector2.new(0, 0))
			VirtualUser:Button1Up(Vector2.new(0, 0))
		end,
	}
	for _, fn in ipairs(functions) do
		if pcall(fn) then return true end
	end
	return false
end

----------------------------------------------------------------------
-- silent aim
----------------------------------------------------------------------
local silentTargetInfo = nil
local lastSilentTarget = nil
local silentHookAttempted = false
local silentHookReady = false
local silentMouse = nil
local silentSnapRestore = nil
local silentSnapUntil = 0
local silentSnapFrames = 0

local function spoofMouseIndex(oldIndex, self, key)
	if cfg.silent_enabled and silentTargetInfo ~= nil and self == silentMouse then
		if key == "Hit" then
			return CFrame.new(silentTargetInfo.pos)
		elseif key == "Target" then
			return silentTargetInfo.part
		elseif key == "UnitRay" then
			local cam = getCamera()
			if cam ~= nil then
				local origin = cam.CFrame.Position
				local dir = silentTargetInfo.pos - origin
				if dir.Magnitude > 0.001 then
					return Ray.new(origin, dir.Unit)
				end
			end
		end
	end
	if type(oldIndex) == "function" then
		return oldIndex(self, key)
	elseif type(oldIndex) == "table" then
		return oldIndex[key]
	end
	return nil
end

local silentHookError = nil
local silentMethodName = "click snap"

local function setSilentMethod(text, color)
	silentMethodName = text
	if silentMethodLabel ~= nil then
		silentMethodLabel.Text = "Method: " .. tostring(text)
		silentMethodLabel.TextColor3 = color or THEME.muted
	end
end

local function installSilentHook()
	if silentHookAttempted then return silentHookReady end
	silentHookAttempted = true
	silentMouse = nil
	pcall(function() silentMouse = LocalPlayer:GetMouse() end)
	if silentMouse == nil then
		silentHookError = "mouse object missing"
		log("warn", "silent: " .. silentHookError)
		setSilentMethod("click snap - " .. silentHookError, THEME.amber)
		return false
	end

	if type(rawMeta) ~= "function" then
		silentHookError = "executor exposes no raw metatable"
		log("warn", "silent: " .. silentHookError)
		setSilentMethod("click snap - no raw metatable on this executor", THEME.amber)
		return false
	end

	local mt = nil
	local mtOk, mtErr = pcall(function() mt = rawMeta(game) end)
	if not mtOk or mt == nil then
		silentHookError = "getrawmetatable: " .. tostring(mtOk and "returned nil" or mtErr)
		log("warn", "silent: " .. silentHookError)
		setSilentMethod("click snap - raw metatable blocked", THEME.amber)
		return false
	end

	local oldIndex = mt.__index
	local wrapped = function(self, key)
		return spoofMouseIndex(oldIndex, self, key)
	end

	if type(hookMM) == "function" then
		local ok, err = pcall(function()
			hookMM(game, "__index", wrapped)
		end)
		if ok then
			silentHookReady = true
			setSilentMethod("mouse hook - camera stays still", THEME.green)
			log("ok", "silent aim method: mouse hook")
			return true
		end
		silentHookError = "hookmetamethod: " .. tostring(err)
		log("warn", "silent: " .. silentHookError)
	end

	local ok, err = pcall(function()
		if type(setRO) == "function" then pcall(setRO, mt, false) end
		mt.__index = wrapped
		if type(setRO) == "function" then pcall(setRO, mt, true) end
	end)
	local applied = ok and mt.__index == wrapped
	if applied then
		silentHookReady = true
		setSilentMethod("raw mouse hook - camera stays still", THEME.green)
		log("ok", "silent aim method: raw mouse hook")
		return true
	end
	if not ok then
		silentHookError = "raw patch error: " .. tostring(err)
	else
		silentHookError = "raw patch refused (metatable locked)"
	end
	log("warn", "silent: " .. tostring(silentHookError) .. " - using click snap")
	setSilentMethod("click snap - " .. tostring(silentHookError), THEME.amber)
	return false
end

local function silentSnapTarget()
	if silentHookReady or silentTargetInfo == nil then return false end
	local cam = getCamera()
	if cam == nil then return false end
	local pos = silentTargetInfo.pos + partVelocity(silentTargetInfo.part) * (tonumber(cfg.silent_prediction) or 0)
	local origin = cam.CFrame.Position
	local dir = pos - origin
	if dir.Magnitude < 0.01 then return false end
	if silentSnapRestore == nil then
		silentSnapRestore = cam.CFrame
	end
	pcall(function()
		cam.CFrame = CFrame.lookAt(origin, origin + dir.Unit)
	end)
	silentSnapUntil = os.clock() + 0.22
	silentSnapFrames = math.max(1, math.floor(tonumber(cfg.silent_snap_frames) or 1))
	return true
end

----------------------------------------------------------------------
-- frame
----------------------------------------------------------------------
local function aimActive()
	if not cfg.aim_enabled or menuOpen then return false end
	if cfg.aim_mode == "Always" then return true end
	if cfg.aim_mode == "Toggle" then return aimToggled end
	return aimKeyDown
end

local lastMenuStatus = 0

local function updateStatusLabel()
	if statusLabel == nil then return end
	local now = os.clock()
	if now - lastMenuStatus < 0.2 then return end
	lastMenuStatus = now
	local label = string.format("TARGETS %d  |  %s", status.targets, string.upper(status.aim))
	statusLabel.Text = label
	statusLabel.TextColor3 = status.locked ~= nil and THEME.accent or THEME.muted
end

local function step(dt)
	local cam = getCamera()
	if cam == nil then return end

	local viewport = cam.ViewportSize or Vector2.new(1280, 720)
	local camCFrame = cam.CFrame
	local camPos = camCFrame.Position

	if cfg.silent_enabled and not silentHookAttempted then
		installSilentHook()
	end
	silentTargetInfo = nil
	if cfg.silent_enabled then
		silentTargetInfo = selectSilentTarget(cam, camPos, viewport)
	end

	local espEntries = {}
	if cfg.esp_enabled then
		espEntries = collectESP(cam, camPos, viewport)
	else
		espEntries = {}
	end
	updateMarkers(espEntries, viewport)
	status.targets = markerCount

	local target = nil
	if cfg.aim_enabled then
		target = selectAimTarget(cam, camPos, viewport)
	end
	local active = aimActive() and target ~= nil

	if active then
		local aimPoint = target.pos + partVelocity(target.part) * (tonumber(cfg.aim_prediction) or 0)
		local aimVector = aimPoint - camPos
		if aimVector.Magnitude > 0.01 then
			local desired = aimVector.Unit
			local smooth = math.max(1, tonumber(cfg.aim_smooth) or 1)
			local alpha = 1
			if smooth > 1 then
				alpha = 1 - math.exp(-dt * (42 / smooth))
			end
			alpha = clamp(alpha, 0, 1)
			local look = cam.CFrame.LookVector
			local blended = look:Lerp(desired, alpha)
			if blended.Magnitude > 0.0001 then
				blended = blended.Unit
				pcall(function()
					cam.CFrame = CFrame.lookAt(camPos, camPos + blended)
				end)
			end

			if cfg.aim_fire then
				local now = os.clock()
				if now - lastFire > 0.1 then
					local dot = cam.CFrame.LookVector:Dot(desired)
					if dot > 0.997 then
						if fireClick() then lastFire = now end
					end
				end
			end
		end
		status.aim = "lock " .. tostring(target.player.Name)
		status.locked = target.player.Name
	else
		status.locked = nil
		if not cfg.aim_enabled then
			status.aim = "off"
		elseif menuOpen then
			status.aim = "paused"
		elseif target ~= nil then
			status.aim = "ready"
		else
			status.aim = "search"
		end
	end

	if cfg.silent_enabled then
		if silentTargetInfo ~= nil then
			status.aim = "silent " .. tostring(silentTargetInfo.player.Name)
			status.locked = silentTargetInfo.player.Name
			if lastSilentTarget ~= silentTargetInfo.player then
				lastSilentTarget = silentTargetInfo.player
				log("info", "silent target " .. tostring(silentTargetInfo.player.Name))
			end
		else
			status.aim = "silent search"
			status.locked = nil
			lastSilentTarget = nil
		end

		if not silentHookReady then
			if cfg.silent_snap_mode == "Hold" then
				if silentMouseDown and silentTargetInfo ~= nil and not menuOpen then
					silentSnapTarget()
				end
			elseif silentSnapFrames > 0 then
				silentSnapFrames = silentSnapFrames - 1
			end
		end
	end

	if not silentHookReady and silentSnapRestore ~= nil then
		local clickDone = (cfg.silent_snap_mode ~= "Hold") and silentSnapFrames <= 0
		local holdDone = (cfg.silent_snap_mode == "Hold") and not silentMouseDown and os.clock() > silentSnapUntil
		if clickDone or holdDone or not cfg.silent_enabled then
			local restore = silentSnapRestore
			silentSnapRestore = nil
			silentSnapFrames = 0
			pcall(function() cam.CFrame = restore end)
		end
	end

	if toastFrame ~= nil and toastFrame.Visible and os.clock() > toastUntil then
		toastFrame.Visible = false
	end

	updateStatusLabel()
end

local renderConn = nil
renderConn = RunService.RenderStepped:Connect(function(dt)
	local ok, err = pcall(step, dt)
	if not ok then
		frameErrors = frameErrors + 1
		local now = os.clock()
		if frameErrors <= 3 or now - lastFrameErrorLog > 8 then
			lastFrameErrorLog = now
			log("danger", "frame error: " .. tostring(err))
		end
	end
end)


----------------------------------------------------------------------
-- input
----------------------------------------------------------------------
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if input.KeyCode == Enum.KeyCode.RightShift then
		setMenu(not menuOpen)
		return
	end
	if input.KeyCode == Enum.KeyCode.Escape and menuOpen then
		setMenu(false)
		return
	end
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		if gameProcessed then return end
		silentMouseDown = true
		if cfg.silent_enabled and not menuOpen and not silentHookReady then
			if silentTargetInfo == nil then
				local cam = getCamera()
				if cam ~= nil then
					silentTargetInfo = selectSilentTarget(cam, cam.CFrame.Position, cam.ViewportSize or Vector2.new(1280, 720))
				end
			end
			silentSnapTarget()
		end
		return
	end
	if gameProcessed then return end
	if KEYCODES[cfg.aim_key] ~= input.KeyCode then return end
	if cfg.aim_mode == "Toggle" then
		aimToggled = not aimToggled
		log("info", "aim " .. (aimToggled and "on" or "off"))
	elseif cfg.aim_mode == "Hold" then
		aimKeyDown = true
	end
end)

UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		silentMouseDown = false
	end
	if KEYCODES[cfg.aim_key] == input.KeyCode then
		aimKeyDown = false
	end
end)

----------------------------------------------------------------------
-- boot
----------------------------------------------------------------------
local playerGui = getPlayerGui()
if playerGui ~= nil then
	for _, name in ipairs({ "OutdoorEntrenched", "OutdoorEntrenchedOverlay" }) do
		local old = playerGui:FindFirstChild(name)
		if old ~= nil then old:Destroy() end
	end
end

log("ok", "boot v" .. VERSION)
local built = buildMenu()
if built then
	ensureOverlay()
	switchTab("aim")
	setMenu(false)
	log("ok", "loaded v" .. VERSION .. " - RightShift for menu")
	local players = Players:GetPlayers()
	local teams = 0
	for _, player in ipairs(players) do
		local ok, team = pcall(function() return player.Team end)
		if ok and team ~= nil then teams = teams + 1 end
	end
	log("info", string.format("players %d | players with team %d", #players, teams))
	if teams == 0 then
		log("warn", "no teams detected - turn off Ignore teammates if needed")
	end
else
	log("warn", "PlayerGui missing - menu could not attach")
end

api.cfg = cfg
api.get = function(key)
	return cfg[key]
end
api.set = function(key, value)
	return setConfig(key, value, true)
end
api.setMenu = setMenu
api.toggleMenu = function()
	setMenu(not menuOpen)
end
api.stats = function()
	return {
		version = VERSION,
		targets = status.targets,
		markers = markerCount,
		aim = status.aim,
		locked = status.locked,
		menuOpen = menuOpen,
	}
end

api.debug = function()
	return {
		aimKeyDown = aimKeyDown,
		aimToggled = aimToggled,
		menuOpen = menuOpen,
		mode = cfg.aim_mode,
		enabled = cfg.aim_enabled,
		silentEnabled = cfg.silent_enabled,
		silentMouseDown = silentMouseDown,
		silentHook = silentHookReady,
		silentMethod = silentMethodName,
		silentHookError = silentHookError,
		silentTarget = silentTargetInfo ~= nil and silentTargetInfo.player.Name or nil,
	}
end

local env = (getgenv and getgenv()) or _G
if env ~= nil then
	env.OutdoorEntrenched = api
end
