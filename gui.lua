

-- QUANTUM ONYX UI
-- Roblox Studio / StarterGui / LocalScript

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local Theme = {
    Background = Color3.fromRGB(14, 11, 26),
    Panel = Color3.fromRGB(23, 18, 43),
    Card = Color3.fromRGB(31, 24, 56),
    Accent = Color3.fromRGB(139, 92, 246),
    Pink = Color3.fromRGB(217, 70, 239),
    Text = Color3.fromRGB(248, 250, 252),
    Muted = Color3.fromRGB(161, 161, 170),
    Stroke = Color3.fromRGB(59, 45, 107),
    Green = Color3.fromRGB(34, 197, 94)
}

local function create(class, props, parent)
    local obj = Instance.new(class)
    for k, v in pairs(props or {}) do
        obj[k] = v
    end
    obj.Parent = parent
    return obj
end

local function corner(obj, radius)
    create("UICorner", {
        CornerRadius = UDim.new(0, radius or 10)
    }, obj)
end

local function stroke(obj)
    create("UIStroke", {
        Color = Theme.Stroke,
        Transparency = 0.35,
        Thickness = 1
    }, obj)
end

local function tween(obj, props, duration)
    TweenService:Create(
        obj,
        TweenInfo.new(duration or 0.2, Enum.EasingStyle.Quart,
        Enum.EasingDirection.Out),
        props
    ):Play()
end

-- GUI ROOT

local gui = create("ScreenGui", {
    Name = "QuantumOnyx",
    ResetOnSpawn = false,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling
}, playerGui)

-- RESPONSIVE SCALE

local scale = create("UIScale", {
    Scale = 1
}, gui)

local camera = workspace.CurrentCamera

local function updateScale()
    local viewport = camera.ViewportSize
    scale.Scale = math.clamp(
        math.min(viewport.X / 1050, viewport.Y / 720),
        0.62, 1
    )
end

updateScale()
camera:GetPropertyChangedSignal("ViewportSize"):Connect(updateScale)

-- MAIN WINDOW

local main = create("Frame", {
    Name = "MainWindow",
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.fromScale(0.5, 0.5),
    Size = UDim2.fromOffset(850, 560),
    BackgroundColor3 = Theme.Background,
    BorderSizePixel = 0
}, gui)

corner(main, 16)
stroke(main)

create("UISizeConstraint", {
    MinSize = Vector2.new(480, 350),
    MaxSize = Vector2.new(1050, 700)
}, main)

-- DRAG SYSTEM

local dragging = false
local dragStart
local startPosition

main.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1
    or input.UserInputType == Enum.UserInputType.Touch then
        dragging = true
        dragStart = input.Position
        startPosition = main.Position
    end
end)

UserInputService.InputChanged:Connect(function(input)
    if dragging and (
        input.UserInputType == Enum.UserInputType.MouseMovement
        or input.UserInputType == Enum.UserInputType.Touch
    ) then
        local delta = input.Position - dragStart
        main.Position = UDim2.new(
            startPosition.X.Scale,
            startPosition.X.Offset + delta.X,
            startPosition.Y.Scale,
            startPosition.Y.Offset + delta.Y
        )
    end
end)

UserInputService.InputEnded:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1
    or input.UserInputType == Enum.UserInputType.Touch then
        dragging = false
    end
end)

-- HEADER

local header = create("Frame", {
    Size = UDim2.new(1, 0, 0, 58),
    BackgroundColor3 = Theme.Panel,
    BorderSizePixel = 0
}, main)

corner(header, 16)

create("TextLabel", {
    Position = UDim2.fromOffset(18, 7),
    Size = UDim2.new(0, 240, 0, 25),
    BackgroundTransparency = 1,
    Text = "QUANTUM ONYX",
    TextColor3 = Theme.Text,
    TextSize = 20,
    Font = Enum.Font.GothamBold,
    TextXAlignment = Enum.TextXAlignment.Left
}, header)

create("TextLabel", {
    Position = UDim2.fromOffset(19, 32),
    Size = UDim2.new(0, 240, 0, 16),
    BackgroundTransparency = 1,
    Text = "NEXT GENERATION INTERFACE",
    TextColor3 = Theme.Muted,
    TextSize = 9,
    Font = Enum.Font.GothamMedium,
    TextXAlignment = Enum.TextXAlignment.Left
}, header)

local minimize = create("TextButton", {
    AnchorPoint = Vector2.new(1, 0.5),
    Position = UDim2.new(1, -48, 0.5, 0),
    Size = UDim2.fromOffset(30, 30),
    BackgroundColor3 = Theme.Card,
    Text = "—",
    TextColor3 = Theme.Text,
    TextSize = 17,
    Font = Enum.Font.GothamBold
}, header)
corner(minimize, 8)

local close = create("TextButton", {
    AnchorPoint = Vector2.new(1, 0.5),
    Position = UDim2.new(1, -10, 0.5, 0),
    Size = UDim2.fromOffset(30, 30),
    BackgroundColor3 = Color3.fromRGB(100, 35, 65),
    Text = "×",
    TextColor3 = Theme.Text,
    TextSize = 20,
    Font = Enum.Font.GothamBold
}, header)
corner(close, 8)

-- FLOATING MINIMIZED PILL

local pill = create("TextButton", {
    Visible = false,
    AnchorPoint = Vector2.new(0.5, 0),
    Position = UDim2.fromScale(0.5, 0.08),
    Size = UDim2.fromOffset(210, 42),
    BackgroundColor3 = Theme.Panel,
    Text = "◆  QUANTUM ONYX   +",
    TextColor3 = Theme.Text,
    TextSize = 12,
    Font = Enum.Font.GothamBold
}, gui)

corner(pill, 22)
stroke(pill)

minimize.MouseButton1Click:Connect(function()
    main.Visible = false
    pill.Visible = true
end)

pill.MouseButton1Click:Connect(function()
    pill.Visible = false
    main.Visible = true
end)

close.MouseButton1Click:Connect(function()
    gui:Destroy()
end)

-- TABS

local tabBar = create("Frame", {
    Position = UDim2.fromOffset(10, 65),
    Size = UDim2.new(1, -20, 0, 43),
    BackgroundTransparency = 1
}, main)

local tabs = {
    "Home", "Farm", "Player", "Dungeon", "Misc"
}

local tabButtons = {}
local currentTab = "Home"

local content = create("ScrollingFrame", {
    Position = UDim2.fromOffset(12, 116),
    Size = UDim2.new(1, -24, 1, -128),
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    ScrollBarThickness = 3,
    ScrollBarImageColor3 = Theme.Accent,
    AutomaticCanvasSize = Enum.AutomaticSize.Y,
    CanvasSize = UDim2.new(0, 0, 0, 0)
}, main)

local grid = create("UIGridLayout", {
    CellSize = UDim2.new(0.5, -7, 0, 165),
    CellPadding = UDim2.fromOffset(12, 12),
    SortOrder = Enum.SortOrder.LayoutOrder
}, content)

local function updateGrid()
    local width = content.AbsoluteSize.X
    grid.CellSize = width < 550
        and UDim2.new(1, -5, 0, 165)
        or UDim2.new(0.5, -7, 0, 165)
end

content:GetPropertyChangedSignal("AbsoluteSize"):Connect(updateGrid)
updateGrid()

-- TOAST NOTIFICATIONS

local toastContainer = create("Frame", {
    AnchorPoint = Vector2.new(1, 0),
    Position = UDim2.new(1, -15, 0, 15),
    Size = UDim2.fromOffset(260, 200),
    BackgroundTransparency = 1
}, gui)

create("UIListLayout", {
    Padding = UDim.new(0, 8),
    HorizontalAlignment = Enum.HorizontalAlignment.Right
}, toastContainer)

local function notify(title, message)
    local toast = create("Frame", {
        Size = UDim2.fromOffset(250, 65),
        BackgroundColor3 = Theme.Panel,
        BackgroundTransparency = 0.05
    }, toastContainer)

    corner(toast, 10)
    stroke(toast)

    create("TextLabel", {
        Position = UDim2.fromOffset(12, 8),
        Size = UDim2.new(1, -20, 0, 20),
        BackgroundTransparency = 1,
        Text = title,
        TextColor3 = Theme.Accent,
        TextSize = 13,
        Font = Enum.Font.GothamBold,
        TextXAlignment = Enum.TextXAlignment.Left
    }, toast)

    create("TextLabel", {
        Position = UDim2.fromOffset(12, 30),
        Size = UDim2.new(1, -20, 0, 25),
        BackgroundTransparency = 1,
        Text = message,
        TextColor3 = Theme.Muted,
        TextSize = 11,
        Font = Enum.Font.Gotham,
        TextXAlignment = Enum.TextXAlignment.Left
    }, toast)

    toast.BackgroundTransparency = 1
    toast.Position = UDim2.fromOffset(30, 0)

    tween(toast, {
        BackgroundTransparency = 0.05,
        Position = UDim2.fromOffset(0, 0)
    })

    task.delay(3, function()
        if toast.Parent then
            tween(toast, {
                BackgroundTransparency = 1
            })
            task.wait(0.25)
            toast:Destroy()
        end
    end)
end

-- CARD BUILDER

local function createCard(title, description)
    local card = create("Frame", {
        BackgroundColor3 = Theme.Panel,
        BorderSizePixel = 0
    }, content)

    corner(card, 12)
    stroke(card)

    create("TextLabel", {
        Position = UDim2.fromOffset(13, 10),
        Size = UDim2.new(1, -26, 0, 22),
        BackgroundTransparency = 1,
        Text = title,
        TextColor3 = Theme.Text,
        TextSize = 13,
        Font = Enum.Font.GothamBold,
        TextXAlignment = Enum.TextXAlignment.Left
    }, card)

    create("TextLabel", {
        Position = UDim2.fromOffset(13, 34),
        Size = UDim2.new(1, -26, 0, 20),
        BackgroundTransparency = 1,
        Text = description,
        TextColor3 = Theme.Muted,
        TextSize = 10,
        Font = Enum.Font.Gotham,
        TextXAlignment = Enum.TextXAlignment.Left
    }, card)

    return card
end

-- TOGGLE COMPONENT

local function addToggle(parent, title, description, default, callback)
    local row = create("Frame", {
        Position = UDim2.fromOffset(10, 62),
        Size = UDim2.new(1, -20, 0, 38),
        BackgroundColor3 = Theme.Card
    }, parent)

    corner(row, 8)

    create("TextLabel", {
        Position = UDim2.fromOffset(9, 2),
        Size = UDim2.new(1, -65, 0, 18),
        BackgroundTransparency = 1,
        Text = title,
        TextColor3 = Theme.Text,
        TextSize = 11,
        Font = Enum.Font.GothamMedium,
        TextXAlignment = Enum.TextXAlignment.Left
    }, row)

    create("TextLabel", {
        Position = UDim2.fromOffset(9, 19),
        Size = UDim2.new(1, -65, 0, 14),
        BackgroundTransparency = 1,
        Text = description,
        TextColor3 = Theme.Muted,
        TextSize = 8,
        Font = Enum.Font.Gotham,
        TextXAlignment = Enum.TextXAlignment.Left
    }, row)

    local enabled = default

    local switch = create("TextButton", {
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -8, 0.5, 0),
        Size = UDim2.fromOffset(37, 20),
        BackgroundColor3 = enabled and Theme.Accent
            or Color3.fromRGB(65, 60, 80),
        Text = "",
        AutoButtonColor = false
    }, row)

    corner(switch, 15)

    local knob = create("Frame", {
        Position = enabled
            and UDim2.new(1, -17, 0.5, -7)
            or UDim2.new(0, 3, 0.5, -7),
        Size = UDim2.fromOffset(14, 14),
        BackgroundColor3 = Theme.Text
    }, switch)

    corner(knob, 20)

    switch.MouseButton1Click:Connect(function()
        enabled = not enabled

        tween(switch, {
            BackgroundColor3 = enabled and Theme.Accent
                or Color3.fromRGB(65, 60, 80)
        })

        tween(knob, {
            Position = enabled
                and UDim2.new(1, -17, 0.5, -7)
                or UDim2.new(0, 3, 0.5, -7)
        })

        if callback then callback(enabled) end
    end)
end

-- SLIDER COMPONENT

local function addSlider(parent, title, minimum, maximum, initial, callback)
    local area = create("Frame", {
        Position = UDim2.fromOffset(10, 62),
        Size = UDim2.new(1, -20, 0, 65),
        BackgroundColor3 = Theme.Card
    }, parent)

    corner(area, 8)

    local value = initial

    local label = create("TextLabel", {
        Position = UDim2.fromOffset(9, 5),
        Size = UDim2.new(1, -18, 0, 20),
        BackgroundTransparency = 1,
        Text = title .. " : " .. value,
        TextColor3 = Theme.Text,
        TextSize = 11,
        Font = Enum.Font.GothamMedium,
        TextXAlignment = Enum.TextXAlignment.Left
    }, area)

    local bar = create("Frame", {
        Position = UDim2.new(0, 10, 0, 37),
        Size = UDim2.new(1, -20, 0, 7),
        BackgroundColor3 = Color3.fromRGB(55, 45, 75)
    }, area)

    corner(bar, 10)

    local fill = create("Frame", {
        Size = UDim2.new(
            (value - minimum) / (maximum - minimum), 0, 1, 0
        ),
        BackgroundColor3 = Theme.Accent
    }, bar)

    corner(fill, 10)

    local button = create("TextButton", {
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Text = ""
    }, bar)

    local function setValue(x)
        local ratio = math.clamp(
            (x - bar.AbsolutePosition.X) / bar.AbsoluteSize.X,
            0, 1
        )

        value = math.floor(
            minimum + (maximum - minimum) * ratio
        )

        fill.Size = UDim2.new(ratio, 0, 1, 0)
        label.Text = title .. " : " .. value

        if callback then callback(value) end
    end

    button.MouseButton1Down:Connect(function()
        setValue(UserInputService:GetMouseLocation().X)
    end)

    UserInputService.InputChanged:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseMovement
        and UserInputService:IsMouseButtonPressed(
            Enum.UserInputType.MouseButton1
        ) then
            setValue(input.Position.X)
        end
    end)
end

-- DROPDOWN COMPONENT

local function addDropdown(parent, title, options, callback)
    local button = create("TextButton", {
        Position = UDim2.fromOffset(10, 62),
        Size = UDim2.new(1, -20, 0, 35),
        BackgroundColor3 = Theme.Card,
        Text = title .. "  ▼",
        TextColor3 = Theme.Text,
        TextSize = 11,
        Font = Enum.Font.GothamMedium
    }, parent)

    corner(button, 8)

    local expanded = false
    local optionList

    button.MouseButton1Click:Connect(function()
        if expanded then
            optionList:Destroy()
            expanded = false
            return
        end

        expanded = true

        optionList = create("Frame", {
            Position = UDim2.fromOffset(10, 101),
            Size = UDim2.new(1, -20, 0,
                math.min(#options * 30, 120)),
            BackgroundColor3 = Theme.Card,
            ZIndex = 5
        }, parent)

        corner(optionList, 8)

        local layout = create("UIListLayout", {
            Padding = UDim.new(0, 2)
        }, optionList)

        for _, option in ipairs(options) do
            local item = create("TextButton", {
                Size = UDim2.new(1, 0, 0, 28),
                BackgroundTransparency = 1,
                Text = option,
                TextColor3 = Theme.Text,
                TextSize = 11,
                Font = Enum.Font.Gotham,
                ZIndex = 6
            }, optionList)

            item.MouseButton1Click:Connect(function()
                button.Text = title .. " : " .. option
                optionList:Destroy()
                expanded = false
                if callback then callback(option) end
            end)
        end
    end)
end

-- TEXT INPUT COMPONENT

local function addInput(parent, placeholder, callback)
    local box = create("TextBox", {
        Position = UDim2.fromOffset(10, 62),
        Size = UDim2.new(1, -20, 0, 36),
        BackgroundColor3 = Theme.Card,
        Text = "",
        PlaceholderText = placeholder,
        PlaceholderColor3 = Theme.Muted,
        TextColor3 = Theme.Text,
        TextSize = 11,
        Font = Enum.Font.Gotham,
        ClearTextOnFocus = false
    }, parent)

    corner(box, 8)

    box.FocusLost:Connect(function(enterPressed)
        if enterPressed and callback then
            callback(box.Text)
        end
    end)
end

-- BUTTON COMPONENT

local function addButton(parent, title, callback)
    local button = create("TextButton", {
        Position = UDim2.fromOffset(10, 62),
        Size = UDim2.new(1, -20, 0, 36),
        BackgroundColor3 = Theme.Accent,
        Text = title,
        TextColor3 = Theme.Text,
        TextSize = 11,
        Font = Enum.Font.GothamBold
    }, parent)

    corner(button, 8)

    button.MouseButton1Click:Connect(function()
        if callback then callback() end
    end)
end

-- TAB CONTENT

local function clearContent()
    for _, child in ipairs(content:GetChildren()) do
        if child:IsA("Frame") then
            child:Destroy()
        end
    end
end

local function buildTab(tab)
    clearContent()

    if tab == "Home" then
        local info = createCard(
            "SYSTEM OVERVIEW",
            "Live dashboard information"
        )

        create("TextLabel", {
            Position = UDim2.fromOffset(12, 65),
            Size = UDim2.new(1, -24, 0, 65),
            BackgroundTransparency = 1,
            Text = "QUANTUM ONYX\nWelcome back, " .. player.DisplayName,
            TextColor3 = Theme.Text,
            TextSize = 17,
            Font = Enum.Font.GothamBold,
            TextWrapped = true,
            TextXAlignment = Enum.TextXAlignment.Left
        }, info)

        local settings = createCard(
            "QUICK SETTINGS",
            "Interface preferences"
        )

        addToggle(settings, "Performance Mode",
            "Example interface setting", false, function(v)
                notify("Settings", "Performance: " .. tostring(v))
            end)

        local community = createCard(
            "COMMUNITY",
            "Project information"
        )

        addButton(community, "COPY USERNAME", function()
            notify("Profile", player.Name)
        end)

    elseif tab == "Farm" then
        local farm = createCard(
            "GENERAL SETTINGS",
            "Example controls"
        )

        addToggle(farm, "Enable Feature",
            "Demonstration toggle", false, function(v)
                notify("Farm", "Toggle: " .. tostring(v))
            end)

        local options = createCard(
            "CONFIGURATION",
            "Adjust your preferences"
        )

        addSlider(options, "Intensity", 1, 100, 50, function(v)
            -- Connect your own game setting here.
        end)

        local selector = createCard(
            "SELECTOR",
            "Choose an option"
        )

        addDropdown(selector, "Mode",
            {"Mode A", "Mode B", "Mode C"}, function(v)
                notify("Selected", v)
            end)

    elseif tab == "Player" then
        local playerCard = createCard(
            "PLAYER SETTINGS",
            "Character configuration"
        )

        addToggle(playerCard, "Example Option",
            "Customize your experience", false)

        local speed = createCard(
            "CUSTOMIZATION",
            "Adjust a sample value"
        )

        addSlider(speed, "Value", 0, 100, 25)

    elseif tab == "Dungeon" then
        local dungeon = createCard(
            "DUNGEON SETTINGS",
            "Demo configuration"
        )

        addDropdown(dungeon, "Difficulty",
            {"Easy", "Normal", "Hard"})

        local actions = createCard(
            "ACTIONS",
            "Example action panel"
        )

        addButton(actions, "RUN DEMO", function()
            notify("Dungeon", "Demo action executed")
        end)

    elseif tab == "Misc" then
        local misc = createCard(
            "MISCELLANEOUS",
            "Additional preferences"
        )

        addInput(misc, "Enter text...", function(value)
            notify("Input received", value)
        end)

        local notifications = createCard(
            "NOTIFICATIONS",
            "Test the notification system"
        )

        addButton(notifications, "TEST NOTIFICATION", function()
            notify("Quantum Onyx", "Everything is working!")
        end)
    end
end

-- CREATE NAVIGATION

for i, name in ipairs(tabs) do
    local button = create("TextButton", {
        Position = UDim2.fromOffset((i-1) * 115, 3),
        Size = UDim2.fromOffset(108, 35),
        BackgroundColor3 = name == currentTab
            and Theme.Accent or Theme.Panel,
        Text = name,
        TextColor3 = Theme.Text,
        TextSize = 11,
        Font = Enum.Font.GothamBold
    }, tabBar)

    corner(button, 8)
    tabButtons[name] = button

    button.MouseButton1Click:Connect(function()
        currentTab = name

        for tabName, tabButton in pairs(tabButtons) do
            tween(tabButton, {
                BackgroundColor3 = tabName == name
                    and Theme.Accent or Theme.Panel
            })
        end

        buildTab(name)
    end)
end

buildTab("Home")

notify("Quantum Onyx", "Interface successfully loaded.")
