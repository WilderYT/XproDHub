--[[
    RCU Minions v0.6 - recolectar + huevo automático + Anti-AFK
    No dispara remotes por su cuenta, no compra y no toca "Pick Up".
    El autoclick usa las funciones del ClickController del propio juego.
    Ciclo: camina en zigzag por la granja -> va al huevo -> pulsa el botón
    "Automático" del juego -> espera X minutos -> repite.
    Sin huevo marcado, solo recolecta.
]]

local CONFIG = {
    separacion = 6,    -- studs entre filas (también hay botón)
    pausaVuelta = 5,   -- segundos de espera entre vueltas
    llegada = 2.5,     -- distancia para dar un punto por alcanzado
    distanciaMax = 120, -- si estás más lejos de la zona, se detiene
    minutosHuevo = 10,  -- tiempo en el huevo entre recolecciones
    vueltasPorCiclo = 1,
    textosAuto = { "automático", "automatico", "auto" },
}

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local VirtualUser = game:GetService("VirtualUser")
local UserInput = game:GetService("UserInputService")
local jugador = Players.LocalPlayer

local entorno = (getgenv and getgenv()) or _G
-- Cierra la base anterior o una copia previa de este script
if entorno.RCU_Detener then pcall(entorno.RCU_Detener) end

local corriendo = true
local recolectando = false
local generacion = 0
local antiAFK = true
local avisosAFK = 0
local vueltas = 0
local esquinas = {}
local conexiones = {}
local ARCHIVO = "rcu_minions_" .. tostring(game.PlaceId) .. ".json"
local refrescos = {} -- funciones que actualizan la interfaz
local aviso = "Detenido"
local camino = {} -- puntos de paso desde la granja hasta el huevo
local huevo = nil
local estado = "OFF"
local ARCHIVO_HUEVO = "rcu_huevo_" .. tostring(game.PlaceId) .. ".json"

-------------------------------------------------------------------
-- GUARDAR / CARGAR ESQUINAS
-------------------------------------------------------------------
local function guardar()
    if not writefile then return end
    pcall(function()
        local datos = {}
        for i, p in ipairs(esquinas) do datos[i] = { p.X, p.Y, p.Z } end
        writefile(ARCHIVO, HttpService:JSONEncode(datos))
    end)
end

local function cargar()
    if not (readfile and isfile) then return end
    pcall(function()
        if not isfile(ARCHIVO) then return end
        for i, d in ipairs(HttpService:JSONDecode(readfile(ARCHIVO))) do
            esquinas[i] = Vector3.new(d[1], d[2], d[3])
        end
    end)
end

local function aLista(p) return { p.X, p.Y, p.Z } end
local function aVector(d) return Vector3.new(d[1], d[2], d[3]) end

local function guardarHuevo()
    if not writefile then return end
    pcall(function()
        local datos = { camino = {} }
        for i, p in ipairs(camino) do datos.camino[i] = aLista(p) end
        if huevo then datos.huevo = aLista(huevo) end
        writefile(ARCHIVO_HUEVO, HttpService:JSONEncode(datos))
    end)
end

local function cargarHuevo()
    if not (readfile and isfile) then return end
    pcall(function()
        if not isfile(ARCHIVO_HUEVO) then return end
        local datos = HttpService:JSONDecode(readfile(ARCHIVO_HUEVO))
        for i, d in ipairs(datos.camino or {}) do camino[i] = aVector(d) end
        if datos.huevo then huevo = aVector(datos.huevo) end
    end)
end

-------------------------------------------------------------------
-- PERSONAJE Y RUTA
-------------------------------------------------------------------
local function personaje()
    local c = jugador.Character
    if not c then return nil end
    local h = c:FindFirstChildOfClass("Humanoid")
    local r = c:FindFirstChild("HumanoidRootPart")
    if h and r and h.Health > 0 then return h, r end
    return nil
end

-- distancia ignorando la altura
local function plano(a, b)
    local x, z = a.X - b.X, a.Z - b.Z
    return math.sqrt(x * x + z * z)
end

local function crearRuta()
    local p1, p2, p3, p4 = esquinas[1], esquinas[2], esquinas[3], esquinas[4]
    local largo = math.max(plano(p1, p4), plano(p2, p3))
    local filas = math.max(1, math.ceil(largo / CONFIG.separacion))
    local ruta = {}
    for i = 0, filas do
        local t = i / filas
        local a = p1:Lerp(p4, t)
        local b = p2:Lerp(p3, t)
        if i % 2 == 1 then a, b = b, a end -- zigzag
        table.insert(ruta, a)
        table.insert(ruta, b)
    end
    return ruta
end

local function cercaDeLaZona()
    local _, raiz = personaje()
    if not raiz then return false end
    local centro = (esquinas[1] + esquinas[2] + esquinas[3] + esquinas[4]) / 4
    local radio = 0
    for _, p in ipairs(esquinas) do
        radio = math.max(radio, plano(centro, p))
    end
    if plano(raiz.Position, centro) <= radio + CONFIG.distanciaMax then
        return true
    end
    -- también vale estar en el huevo o en el camino
    if huevo and plano(raiz.Position, huevo) <= CONFIG.distanciaMax then
        return true
    end
    for _, p in ipairs(camino) do
        if plano(raiz.Position, p) <= CONFIG.distanciaMax then return true end
    end
    return false
end

local function sigue(mia)
    return corriendo and recolectando and generacion == mia
end

local function caminarA(destino, mia)
    local humanoide, raiz = personaje()
    if not humanoide then task.wait(1) return false end
    local limite = plano(raiz.Position, destino)
        / math.max(humanoide.WalkSpeed, 8) + 4
    local total, quieto = 0, 0
    local anterior = raiz.Position
    while sigue(mia) and total < limite do
        if plano(raiz.Position, destino) <= CONFIG.llegada then
            return true
        end
        humanoide:MoveTo(destino)
        task.wait(0.2)
        total = total + 0.2
        -- si casi no avanza, salta para salir del atasco
        if plano(raiz.Position, anterior) < 0.3 then
            quieto = quieto + 0.2
        else
            quieto = 0
        end
        anterior = raiz.Position
        if quieto >= 1 then
            humanoide.Jump = true
            quieto = 0
        end
    end
    return plano(raiz.Position, destino) <= CONFIG.llegada * 2
end

local function frenar()
    pcall(function()
        local humanoide, raiz = personaje()
        if humanoide then humanoide:MoveTo(raiz.Position) end
    end)
end

-------------------------------------------------------------------
-- BOTÓN "AUTOMÁTICO" DEL HUEVO
-------------------------------------------------------------------
local function visible(objeto)
    local actual = objeto
    while actual do
        if actual:IsA("GuiObject") and not actual.Visible then return false end
        if actual:IsA("LayerCollector") then return actual.Enabled end
        actual = actual.Parent
    end
    return false
end

local function esTextoAuto(texto)
    local t = texto:gsub("<[^>]->", ""):gsub("^%s+", ""):gsub("%s+$", "")
    t = t:lower():gsub("Á", "á")
    for _, valido in ipairs(CONFIG.textosAuto) do
        if t == valido then return true end
    end
    return false
end

-- Primero la ruta real del juego; si cambia, busca por el texto visible
local RUTA_AUTO = { "MainUI", "Menus", "EggDisplayFrame", "Main",
    "Buttons", "Auto", "Click" }

local function buscarBotonAuto()
    local actualRuta = jugador.PlayerGui
    for _, nombre in ipairs(RUTA_AUTO) do
        actualRuta = actualRuta and actualRuta:FindFirstChild(nombre)
    end
    if actualRuta and actualRuta:IsA("GuiButton") and visible(actualRuta) then
        return actualRuta
    end
    for _, obj in ipairs(jugador.PlayerGui:GetDescendants()) do
        if (obj:IsA("TextLabel") or obj:IsA("TextButton"))
            and esTextoAuto(obj.Text) and visible(obj) then
            local actual = obj
            for _ = 1, 3 do
                if not actual or actual:IsA("LayerCollector") then break end
                if actual:IsA("GuiButton") then return actual end
                local hijo = actual:FindFirstChildWhichIsA("GuiButton")
                if hijo then return hijo end
                actual = actual.Parent
            end
        end
    end
    return nil
end

local function conectado(senal)
    local ok, lista = pcall(getconnections, senal)
    return ok and #lista > 0
end

-- Pulsa UNA sola vez (pulsar dos veces lo volvería a apagar)
local function pulsar(b)
    if firesignal and getconnections then
        for _, nombre in ipairs({ "Activated", "MouseButton1Click" }) do
            if conectado(b[nombre]) then
                firesignal(b[nombre])
                return nombre
            end
        end
        if conectado(b.MouseButton1Down) or conectado(b.MouseButton1Up) then
            firesignal(b.MouseButton1Down)
            task.wait(0.1)
            firesignal(b.MouseButton1Up)
            return "MouseButton1Down/Up"
        end
    end
    -- alternativa: toque simulado en el centro del botón
    local entrada = game:GetService("VirtualInputManager")
    local centro = b.AbsolutePosition + b.AbsoluteSize / 2
    local capa = b:FindFirstAncestorOfClass("ScreenGui")
    local y = centro.Y
    if capa and not capa.IgnoreGuiInset then
        y = y + game:GetService("GuiService"):GetGuiInset().Y
    end
    entrada:SendMouseButtonEvent(centro.X, y, 0, true, game, 0)
    task.wait(0.1)
    entrada:SendMouseButtonEvent(centro.X, y, 0, false, game, 0)
    return "toque simulado"
end

-- Si no encuentra el botón, copia los textos visibles para depurar
local function diagnostico()
    local lineas = {}
    for _, obj in ipairs(jugador.PlayerGui:GetDescendants()) do
        if (obj:IsA("TextLabel") or obj:IsA("TextButton"))
            and obj.Text ~= "" and visible(obj) then
            table.insert(lineas, obj:GetFullName() .. " = " .. obj.Text)
        end
    end
    local salida = table.concat(lineas, "\n")
    if writefile then pcall(writefile, "rcu_textos.txt", salida) end
    if setclipboard then pcall(setclipboard, salida) end
    warn("[Minions] Textos copiados: " .. #lineas)
end

local function activarHuevo()
    local b = buscarBotonAuto()
    if not b then
        warn("[Minions] No encontré el botón Automático")
        return false
    end
    local ok, metodo = pcall(pulsar, b)
    if ok then
        print("[Minions] Auto pulsado con " .. metodo .. ": " .. b:GetFullName())
    else
        warn("[Minions] Error al pulsar: " .. tostring(metodo))
    end
    return ok
end

-------------------------------------------------------------------
-- CICLO
-------------------------------------------------------------------
local function pintar()
    for _, actualizar in ipairs(refrescos) do pcall(actualizar) end
end

local function recolectar(mia)
    for _ = 1, CONFIG.vueltasPorCiclo do
        estado = "Recogiendo (" .. vueltas .. ")"
        pintar()
        for _, punto in ipairs(crearRuta()) do
            if not sigue(mia) then return end
            caminarA(punto, mia)
        end
        if not sigue(mia) then return end
        vueltas = vueltas + 1
        print("[Minions] Vuelta " .. vueltas .. " terminada")
    end
end

local function turnoHuevo(mia)
    estado = "Yendo al huevo"
    pintar()
    for _, punto in ipairs(camino) do
        if not sigue(mia) then return end
        caminarA(punto, mia)
    end
    if not sigue(mia) then return end
    if not caminarA(huevo, mia) then
        warn("[Minions] No llegué al huevo; añade puntos de paso")
    else
        task.wait(2) -- deja que aparezca el panel del huevo
        for _ = 1, 3 do
            if not sigue(mia) then return end
            if activarHuevo() then break end
            task.wait(2)
        end
        local quedan = CONFIG.minutosHuevo * 60
        while sigue(mia) and quedan > 0 do
            estado = string.format("Huevo %d:%02d:%02d",
                math.floor(quedan / 3600),
                math.floor(quedan % 3600 / 60), quedan % 60)
            pintar()
            task.wait(1)
            quedan = quedan - 1
        end
    end
    -- regresa por el mismo camino
    for i = #camino, 1, -1 do
        if not sigue(mia) then return end
        caminarA(camino[i], mia)
    end
end

local function alternarRecoleccion()
    if recolectando then
        recolectando = false
        frenar()
        return
    end
    if #esquinas < 4 then
        aviso = "Faltan esquinas: " .. #esquinas .. "/4"
        warn("[Minions] " .. aviso)
        return
    end
    recolectando = true
    estado, aviso = "Empezando", "Detenido"
    generacion = generacion + 1
    local mia = generacion
    task.spawn(function()
        while sigue(mia) do
            local ok, err = pcall(function()
                if not cercaDeLaZona() then
                    aviso = "Lejos de la zona"
                    warn("[Minions] Estás lejos de la zona; detenido")
                    recolectando = false
                    return
                end
                recolectar(mia)
                if huevo and sigue(mia) then turnoHuevo(mia) end
            end)
            if not ok then warn("[Minions] " .. tostring(err)) end
            pintar()
            task.wait(huevo and 1 or CONFIG.pausaVuelta)
        end
        pintar()
    end)
end

-------------------------------------------------------------------
-- ANTI-AFK
-------------------------------------------------------------------
local function pulsoAFK(motivo)
    if not antiAFK then return end
    local ok, err = pcall(function()
        VirtualUser:CaptureController()
        VirtualUser:ClickButton2(Vector2.new())
    end)
    if ok then
        print("[Minions] Anti-AFK (" .. motivo .. ") " .. os.date("%H:%M:%S"))
    else
        warn("[Minions] Anti-AFK falló: " .. tostring(err))
    end
end

-- Principal: Roblox avisa cuando detecta inactividad
table.insert(conexiones, jugador.Idled:Connect(function()
    if antiAFK then avisosAFK = avisosAFK + 1 end
    pulsoAFK("inactividad")
    pintar()
end))

-- Respaldo: un pulso cada 5 minutos
task.spawn(function()
    local segundos = 0
    while corriendo do
        task.wait(1)
        segundos = segundos + 1
        if segundos >= 300 then
            segundos = 0
            pulsoAFK("respaldo")
        end
    end
end)

-------------------------------------------------------------------
-- AUTOCLICK (sin tocar la pantalla)
-------------------------------------------------------------------
local autoclick = false
local clicsPorSegundo = 0
local genClic = 0
local controlador = nil

local function obtenerControlador()
    if controlador then return controlador end
    local ok, resultado = pcall(function()
        local mod = require(jugador.PlayerScripts.Client.Controllers.ClickController)
        mod:canClick() -- falla si el juego no lo ha inicializado
        return mod
    end)
    if ok then
        controlador = resultado
    else
        warn("[Minions] ClickController no disponible: " .. tostring(resultado))
    end
    return controlador
end

local function alternarAutoclick()
    if autoclick then
        autoclick = false
        clicsPorSegundo = 0
        return
    end
    local c = obtenerControlador()
    if not c then return end
    autoclick = true
    genClic = genClic + 1
    local mia = genClic
    task.spawn(function()
        local hechos, inicio, total = 0, os.clock(), 0
        while corriendo and autoclick and genClic == mia do
            local ok, err = pcall(function()
                -- canClick respeta el límite de velocidad del juego
                if c:canClick() then
                    c:setLastClickType(1)
                    c:setDebounce()
                    c:doClick()
                    hechos = hechos + 1
                end
            end)
            if not ok then
                warn("[Minions] Autoclick detenido: " .. tostring(err))
                autoclick = false
            end
            task.wait()
            if os.clock() - inicio >= 1 then
                clicsPorSegundo = math.floor(hechos / (os.clock() - inicio) + 0.5)
                total = total + 1
                if total == 3 then
                    print("[Minions] Autoclick: " .. clicsPorSegundo .. " clics/s")
                end
                hechos, inicio = 0, os.clock()
                pintar()
            end
        end
        pintar()
    end)
end

-- El Auto Clicker propio del juego (el juego comprueba si lo tienes)
local function autoDelJuegoEncendido()
    if not controlador then return false end
    local ok, v = pcall(function() return controlador:getAutoClicker() end)
    return ok and v == true
end

local function alternarAutoDelJuego()
    local c = obtenerControlador()
    if c then c:setAutoClicker(not c:getAutoClicker()) end
end

-------------------------------------------------------------------
-- GUARDAR / CARGAR AJUSTES
-------------------------------------------------------------------
local ARCHIVO_AJUSTES = "rcu_ajustes_" .. tostring(game.PlaceId) .. ".json"

local function guardarAjustes()
    if not writefile then return end
    pcall(function()
        writefile(ARCHIVO_AJUSTES, HttpService:JSONEncode({
            separacion = CONFIG.separacion,
            minutosHuevo = CONFIG.minutosHuevo,
            autoclick = autoclick,
            antiAFK = antiAFK,
        }))
    end)
end

local function cargarAjustes()
    if not (readfile and isfile) then return end
    pcall(function()
        if not isfile(ARCHIVO_AJUSTES) then return end
        local d = HttpService:JSONDecode(readfile(ARCHIVO_AJUSTES))
        CONFIG.separacion = tonumber(d.separacion) or CONFIG.separacion
        CONFIG.minutosHuevo = tonumber(d.minutosHuevo) or CONFIG.minutosHuevo
        if d.antiAFK ~= nil then antiAFK = d.antiAFK end
        if d.autoclick and not autoclick then alternarAutoclick() end
    end)
end

-------------------------------------------------------------------
-- INTERFAZ (ventana arrastrable con pestañas)
-------------------------------------------------------------------
local FONDO = Color3.fromRGB(18, 19, 26)
local PANEL = Color3.fromRGB(30, 32, 43)
local ACENTO = Color3.fromRGB(88, 130, 255)
local VERDE = Color3.fromRGB(46, 170, 96)
local GRIS = Color3.fromRGB(70, 73, 88)
local TEXTO = Color3.fromRGB(238, 240, 248)
local ANCHO, ALTO = 300, 226
local ARCHIVO_UI = "rcu_ui_" .. tostring(game.PlaceId) .. ".json"

local gui = Instance.new("ScreenGui")
gui.Name = "RCU_Minions"
gui.ResetOnSpawn = false
gui.DisplayOrder = 50

local function crear(clase, padre, props)
    local o = Instance.new(clase)
    for k, v in pairs(props) do o[k] = v end
    o.Parent = padre
    return o
end

local function redondear(o, r)
    crear("UICorner", o, { CornerRadius = UDim.new(0, r or 8) })
end

local function conectar(senal, f)
    table.insert(conexiones, senal:Connect(f))
end

local posicion = { x = 220, y = 60 }
pcall(function()
    if isfile and isfile(ARCHIVO_UI) then
        local d = HttpService:JSONDecode(readfile(ARCHIVO_UI))
        posicion.x, posicion.y = d.x, d.y
    end
end)

local ventana = crear("Frame", gui, {
    Size = UDim2.fromOffset(ANCHO, ALTO),
    Position = UDim2.fromOffset(posicion.x, posicion.y),
    BackgroundColor3 = FONDO, BorderSizePixel = 0, Active = true,
})
redondear(ventana, 10)

local burbuja = crear("TextLabel", gui, {
    Size = UDim2.fromOffset(46, 46),
    Position = UDim2.fromOffset(posicion.x, posicion.y),
    BackgroundColor3 = ACENTO, TextColor3 = TEXTO, TextSize = 16,
    Font = Enum.Font.GothamBold, Text = "MH",
    Active = true, Visible = false,
})
redondear(burbuja, 23)

-- Arrastre con el dedo. Si no se movió, cuenta como toque.
local function arrastrable(asa, objetivo, alTocar)
    local entrada, inicio, origen, movido
    conectar(asa.InputBegan, function(i)
        if entrada then return end
        if i.UserInputType == Enum.UserInputType.Touch
            or i.UserInputType == Enum.UserInputType.MouseButton1 then
            entrada, inicio, origen = i, i.Position, objetivo.Position
            movido = false
        end
    end)
    conectar(UserInput.InputChanged, function(i)
        if not entrada then return end
        if i ~= entrada
            and i.UserInputType ~= Enum.UserInputType.MouseMovement then
            return
        end
        local dx = i.Position.X - inicio.X
        local dy = i.Position.Y - inicio.Y
        if math.abs(dx) + math.abs(dy) > 8 then movido = true end
        if not movido then return end
        local pantalla = gui.AbsoluteSize
        local x = math.clamp(origen.X.Offset + dx, 0,
            math.max(0, pantalla.X - 60))
        local y = math.clamp(origen.Y.Offset + dy, 0,
            math.max(0, pantalla.Y - 40))
        objetivo.Position = UDim2.fromOffset(x, y)
        posicion.x, posicion.y = x, y
    end)
    conectar(UserInput.InputEnded, function(i)
        if not entrada then return end
        if i ~= entrada
            and i.UserInputType ~= Enum.UserInputType.MouseButton1 then
            return
        end
        entrada = nil
        if movido then
            if writefile then
                pcall(function()
                    writefile(ARCHIVO_UI, HttpService:JSONEncode(posicion))
                end)
            end
        elseif alTocar then
            alTocar()
        end
    end)
end

local barra = crear("TextLabel", ventana, {
    Size = UDim2.new(1, -40, 0, 34), Position = UDim2.fromOffset(12, 0),
    BackgroundTransparency = 1, TextColor3 = TEXTO, TextSize = 15,
    Font = Enum.Font.GothamBold, Text = "Minions Hub",
    TextXAlignment = Enum.TextXAlignment.Left, Active = true,
})
local cerrarVista = crear("TextButton", ventana, {
    Size = UDim2.fromOffset(32, 28), Position = UDim2.new(1, -36, 0, 3),
    BackgroundColor3 = PANEL, TextColor3 = TEXTO, TextSize = 18,
    Font = Enum.Font.GothamBold, Text = "-",
})
redondear(cerrarVista, 6)

conectar(cerrarVista.Activated, function()
    ventana.Visible = false
    burbuja.Position = UDim2.fromOffset(posicion.x, posicion.y)
    burbuja.Visible = true
end)
arrastrable(barra, ventana)
arrastrable(burbuja, burbuja, function()
    burbuja.Visible = false
    ventana.Position = UDim2.fromOffset(posicion.x, posicion.y)
    ventana.Visible = true
end)

local paginas, pestanas = {}, {}
local function mostrar(nombre)
    for n, p in pairs(paginas) do
        p.Visible = (n == nombre)
        pestanas[n].BackgroundColor3 = (n == nombre) and ACENTO or PANEL
    end
end

local function pagina(nombre, indice)
    local t = crear("TextButton", ventana, {
        Size = UDim2.fromOffset(74, 32),
        Position = UDim2.fromOffset(8, 38 + (indice - 1) * 36),
        BackgroundColor3 = PANEL, TextColor3 = TEXTO, TextSize = 13,
        Font = Enum.Font.GothamMedium, Text = nombre,
    })
    redondear(t, 6)
    local p = crear("ScrollingFrame", ventana, {
        Size = UDim2.new(1, -96, 1, -46),
        Position = UDim2.fromOffset(88, 38),
        BackgroundTransparency = 1, BorderSizePixel = 0,
        ScrollBarThickness = 3, CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y, Visible = false,
    })
    crear("UIListLayout", p, {
        Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder,
    })
    paginas[nombre], pestanas[nombre] = p, t
    conectar(t.Activated, function() mostrar(nombre) end)
    return p
end

local orden = 0
local function fila(padre, clase)
    orden = orden + 1
    local o = crear(clase, padre, {
        Size = UDim2.new(1, -6, 0, 32), LayoutOrder = orden,
        BackgroundColor3 = PANEL, TextColor3 = TEXTO, TextSize = 13,
        Font = Enum.Font.GothamMedium, TextWrapped = true,
    })
    redondear(o, 6)
    return o
end

local function boton(padre, texto, alTocar)
    local b = fila(padre, "TextButton")
    local function actualizar()
        b.Text = type(texto) == "function" and texto() or texto
    end
    table.insert(refrescos, actualizar)
    conectar(b.Activated, function()
        local ok, err = pcall(alTocar)
        if not ok then warn("[Minions] " .. tostring(err)) end
        if corriendo then guardarAjustes() end
        pintar()
    end)
    return b
end

local function interruptor(padre, texto, leer, alternar)
    local b = boton(padre, function()
        local t = type(texto) == "function" and texto() or texto
        return "  " .. t
    end, alternar)
    b.TextXAlignment = Enum.TextXAlignment.Left
    local pista = crear("Frame", b, {
        Size = UDim2.fromOffset(34, 18), Position = UDim2.new(1, -42, 0.5, -9),
        BackgroundColor3 = GRIS, BorderSizePixel = 0,
    })
    redondear(pista, 9)
    local punto = crear("Frame", pista, {
        Size = UDim2.fromOffset(14, 14), Position = UDim2.fromOffset(2, 2),
        BackgroundColor3 = TEXTO, BorderSizePixel = 0,
    })
    redondear(punto, 7)
    table.insert(refrescos, function()
        pista.BackgroundColor3 = leer() and VERDE or GRIS
        punto.Position = UDim2.fromOffset(leer() and 18 or 2, 2)
    end)
end

local function siguienteValor(lista, actual)
    for _, v in ipairs(lista) do
        if v > actual then return v end
    end
    return lista[1]
end

local function posicionActual()
    local _, raiz = personaje()
    return raiz and raiz.Position
end

-- GRANJA
local granja = pagina("Granja", 1)
local info = fila(granja, "TextLabel")
table.insert(refrescos, function()
    info.Text = recolectando and estado or aviso
end)
interruptor(granja, "Iniciar ciclo",
    function() return recolectando end, alternarRecoleccion)
boton(granja, function()
    return #esquinas < 4 and ("Marcar esquina " .. (#esquinas + 1) .. "/4")
        or "Esquinas listas 4/4"
end, function()
    if #esquinas >= 4 then return end
    local p = posicionActual()
    if p then
        table.insert(esquinas, p)
        guardar()
        aviso = "Esquinas " .. #esquinas .. "/4"
    end
end)
boton(granja, function() return "Separación: " .. CONFIG.separacion end,
    function()
        CONFIG.separacion = siguienteValor({ 3, 4, 6, 8, 10 },
            CONFIG.separacion)
    end)
boton(granja, "Borrar esquinas", function()
    if recolectando then alternarRecoleccion() end
    esquinas = {}
    guardar()
    aviso = "Esquinas borradas"
end)

-- HUEVO
local pHuevo = pagina("Huevo", 2)
boton(pHuevo, function()
    return huevo and "Huevo marcado (tocar: remarcar)" or "Marcar huevo aquí"
end, function()
    local p = posicionActual()
    if p then huevo = p guardarHuevo() end
end)
boton(pHuevo, function() return "Punto de paso (" .. #camino .. ")" end,
    function()
        local p = posicionActual()
        if p then table.insert(camino, p) guardarHuevo() end
    end)
boton(pHuevo, function()
    local m = CONFIG.minutosHuevo
    return "Tiempo en huevo: "
        .. (m >= 60 and (m / 60 .. " h") or (m .. " min"))
end, function()
    CONFIG.minutosHuevo = siguienteValor({ 10, 30, 60, 120, 180 },
        CONFIG.minutosHuevo)
end)
boton(pHuevo, "Probar botón Automático", function()
    task.spawn(function()
        if not activarHuevo() then diagnostico() end
    end)
end)
boton(pHuevo, "Borrar huevo y camino", function()
    if recolectando then alternarRecoleccion() end
    camino, huevo = {}, nil
    guardarHuevo()
end)

-- CLIC
local pClic = pagina("Clic", 3)
interruptor(pClic, function()
    return autoclick and ("Autoclick (" .. clicsPorSegundo .. "/s)")
        or "Autoclick extra"
end, function() return autoclick end, alternarAutoclick)
interruptor(pClic, "Auto del juego", autoDelJuegoEncendido,
    alternarAutoDelJuego)

-- AJUSTES
local ajustes = pagina("Ajustes", 4)
interruptor(ajustes, function() return "Anti-AFK (" .. avisosAFK .. ")" end,
    function() return antiAFK end, function() antiAFK = not antiAFK end)

local function detener()
    corriendo = false
    if recolectando then
        recolectando = false
        frenar()
    end
    for _, c in ipairs(conexiones) do
        pcall(function() c:Disconnect() end)
    end
    pcall(function() gui:Destroy() end)
    entorno.RCU_Detener = nil
end
entorno.RCU_Detener = detener
boton(ajustes, "Cerrar script", detener)

cargar()
cargarHuevo()
obtenerControlador()
cargarAjustes()
mostrar("Granja")
pintar()

local okGui = pcall(function()
    gui.Parent = (gethui and gethui()) or jugador:WaitForChild("PlayerGui")
end)
if not okGui then
    gui.Parent = jugador:WaitForChild("PlayerGui")
end

print("[Minions] v0.6 cargado. Esquinas guardadas: " .. #esquinas)
