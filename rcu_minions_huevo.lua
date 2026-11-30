--[[
    RCU Minions v0.2 - recolectar + huevo automático + Anti-AFK
    No usa remotes, no compra nada y no toca "Pick Up".
    Ciclo: camina en zigzag por la granja -> va al huevo -> pulsa el botón
    "Automático" del juego -> espera X minutos -> repite.
    Sin huevo marcado, solo recolecta.
]]

local CONFIG = {
    separacion = 6,    -- studs entre filas (también hay botón)
    pausaVuelta = 5,   -- segundos de espera entre vueltas
    llegada = 2.5,     -- distancia para dar un punto por alcanzado
    distanciaMax = 120, -- si estás más lejos de la zona, se detiene
    minutosHuevo = 5,   -- tiempo en el huevo entre recolecciones
    vueltasPorCiclo = 1,
    textosAuto = { "automático", "automatico", "auto" },
}

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local VirtualUser = game:GetService("VirtualUser")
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
local botonRecolectar, botonEsquina, botonAFK, botonPaso, botonHuevo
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

-- Busca el texto visible y sube hasta el botón que lo contiene
local function buscarBotonAuto()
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
    if not botonRecolectar then return end
    botonRecolectar.Text = recolectando and estado or "Iniciar: OFF"
    botonRecolectar.BackgroundColor3 = recolectando
        and Color3.fromRGB(40, 130, 70) or Color3.fromRGB(55, 55, 65)
    botonEsquina.Text = #esquinas < 4
        and ("Esquina " .. (#esquinas + 1) .. "/4") or "Esquinas 4/4"
    botonPaso.Text = "Punto paso (" .. #camino .. ")"
    botonHuevo.Text = huevo and "Huevo: marcado" or "Marcar huevo"
    botonAFK.Text = "Anti-AFK " .. (antiAFK and "ON" or "OFF")
        .. " (" .. avisosAFK .. ")"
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
            estado = string.format("Huevo %d:%02d",
                math.floor(quedan / 60), quedan % 60)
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
        warn("[Minions] Faltan esquinas: " .. #esquinas .. "/4")
        return
    end
    recolectando = true
    generacion = generacion + 1
    local mia = generacion
    task.spawn(function()
        while sigue(mia) do
            local ok, err = pcall(function()
                if not cercaDeLaZona() then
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
-- PANEL TÁCTIL
-------------------------------------------------------------------
local gui = Instance.new("ScreenGui")
gui.Name = "RCU_Minions"
gui.ResetOnSpawn = false

local marco = Instance.new("Frame")
marco.Size = UDim2.new(0, 264, 0, 214)
marco.Position = UDim2.new(0.6, 0, 0.14, 0)
marco.BackgroundColor3 = Color3.fromRGB(25, 25, 30)
marco.BorderSizePixel = 0
marco.Parent = gui

local orden = Instance.new("UIGridLayout")
orden.CellSize = UDim2.new(0, 130, 0, 32)
orden.CellPadding = UDim2.new(0, 4, 0, 4)
orden.SortOrder = Enum.SortOrder.LayoutOrder
orden.Parent = marco

local contador = 0
local function boton(texto, alTocar)
    contador = contador + 1
    local b = Instance.new("TextButton")
    b.LayoutOrder = contador
    b.BackgroundColor3 = Color3.fromRGB(55, 55, 65)
    b.TextColor3 = Color3.new(1, 1, 1)
    b.TextSize = 13
    b.Text = texto
    b.Parent = marco
    table.insert(conexiones, b.Activated:Connect(function()
        local ok, err = pcall(alTocar, b)
        if not ok then warn("[Minions] " .. tostring(err)) end
        pintar()
    end))
    return b
end

botonRecolectar = boton("Iniciar", alternarRecoleccion)

botonEsquina = boton("Marcar esquina", function()
    if #esquinas >= 4 then return end
    local _, raiz = personaje()
    if not raiz then return end
    table.insert(esquinas, raiz.Position)
    guardar()
    print("[Minions] Esquina " .. #esquinas .. " marcada")
end)

boton("Borrar esquinas", function()
    if recolectando then alternarRecoleccion() end
    esquinas = {}
    guardar()
end)

local opciones = { 3, 4, 6, 8, 10 }
boton("Separación: " .. CONFIG.separacion, function(b)
    local siguiente = opciones[1]
    for _, v in ipairs(opciones) do
        if v > CONFIG.separacion then siguiente = v break end
    end
    CONFIG.separacion = siguiente
    b.Text = "Separación: " .. siguiente
end)

local function posicionActual()
    local _, raiz = personaje()
    return raiz and raiz.Position
end

botonPaso = boton("Punto paso", function()
    local p = posicionActual()
    if p then
        table.insert(camino, p)
        guardarHuevo()
    end
end)

botonHuevo = boton("Marcar huevo", function()
    local p = posicionActual()
    if p then
        huevo = p
        guardarHuevo()
        print("[Minions] Huevo marcado")
    end
end)

boton("Borrar huevo", function()
    if recolectando then alternarRecoleccion() end
    camino, huevo = {}, nil
    guardarHuevo()
end)

boton("Probar Auto", function()
    task.spawn(function()
        if not activarHuevo() then diagnostico() end
    end)
end)

local tiempos = { 2, 5, 10, 15 }
boton("En huevo: " .. CONFIG.minutosHuevo .. " min", function(b)
    local siguiente = tiempos[1]
    for _, v in ipairs(tiempos) do
        if v > CONFIG.minutosHuevo then siguiente = v break end
    end
    CONFIG.minutosHuevo = siguiente
    b.Text = "En huevo: " .. siguiente .. " min"
end)

botonAFK = boton("Anti-AFK", function()
    antiAFK = not antiAFK
end)

local mini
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

boton("CERRAR", detener)

mini = Instance.new("TextButton")
mini.Size = UDim2.new(0, 70, 0, 28)
mini.Position = UDim2.new(0.6, 0, 0.14, -32)
mini.BackgroundColor3 = Color3.fromRGB(25, 25, 30)
mini.TextColor3 = Color3.new(1, 1, 1)
mini.Text = "Minions"
mini.Parent = gui
table.insert(conexiones, mini.Activated:Connect(function()
    marco.Visible = not marco.Visible
end))

cargar()
cargarHuevo()
pintar()

local okGui = pcall(function()
    gui.Parent = (gethui and gethui()) or jugador:WaitForChild("PlayerGui")
end)
if not okGui then
    gui.Parent = jugador:WaitForChild("PlayerGui")
end

print("[Minions] Cargado. Esquinas guardadas: " .. #esquinas)
