--[[
    AFS Fase 1 v2 - TP a zonas + auto train + auto quest de Boom
    [OG] Anime Fighting Simulator (BlockZone)
    Teletransporta a la mejor zona para el stat elegido, equipa el slot del hotbar y
    entrena; en modo quest lee la quest de Boom y entrena lo que falte.
    Incluye captura de remotos, volcado de quests y diagnostico del hotbar.
    Sin filtro de PlaceId a proposito: sirve tambien en las "dimensiones".
]]

if not game:IsLoaded() then game.Loaded:Wait() end

local entorno = (getgenv and getgenv()) or _G
-- Cierra una copia anterior de este script
if entorno.AFS_Detener then pcall(entorno.AFS_Detener) end

local S = {
    Players = game:GetService("Players"),
    Http = game:GetService("HttpService"),
    RS = game:GetService("ReplicatedStorage"),
    UIS = game:GetService("UserInputService"),
    VU = game:GetService("VirtualUser"),
    Collection = game:GetService("CollectionService"),
    StarterGui = game:GetService("StarterGui"),
    RepFirst = game:GetService("ReplicatedFirst"),
}
local jugador = S.Players.LocalPlayer
local pantallas = jugador:WaitForChild("PlayerGui")
local PID = tostring(game.PlaceId)

local CONFIG = {
    trozo = 14000,      -- caracteres maximos por trozo al copiar
    muestras = 3,       -- muestras DISTINTAS por remoto
    topeLlamadas = 60,  -- pasadas N llamadas de un remoto, solo se cuentan
    duraciones = { 30, 60, 90 },
    duracion = 30,      -- segundos de la ventana de captura
}

local conexiones = {}
local corriendo = true
local refrescos = {} -- funciones que actualizan la interfaz

local E = {
    antiAFK = true,
    generando = false,
    estadoDump = "Listo. Pulsa 'Generar dump'.",
    archivoDump = nil,
    estadoCap = "Listo. Pulsa iniciar y juega durante la ventana.",
    archivoCap = nil,
    hookMsg = nil,
}

local function pintar()
    for _, actualizar in ipairs(refrescos) do pcall(actualizar) end
end

-------------------------------------------------------------------
-- HELPERS
-------------------------------------------------------------------
local H = {}

function H.corto(s, n)
    s = (tostring(s):gsub("[%c]+", " "))
    if #s > n then s = s:sub(1, n) .. "..." end
    return s
end

function H.v3(v)
    return string.format("%.1f,%.1f,%.1f", v.X, v.Y, v.Z)
end

function H.ruta(i)
    local ok, r = pcall(function() return i:GetFullName() end)
    return ok and r or tostring(i)
end

function H.es(i, clase)
    local ok, r = pcall(function() return i:IsA(clase) end)
    return ok and r == true
end

function H.personaje()
    local c = jugador.Character
    if not c then return nil end
    local h = c:FindFirstChildOfClass("Humanoid")
    local r = c:FindFirstChild("HumanoidRootPart")
    if h and r then return h, r end
    return nil
end

-- Posicion y tamano de cualquier cosa que tenga posicion
function H.posicion(i)
    local ok, p, t = pcall(function()
        if i:IsA("BasePart") then return i.Position, i.Size end
        if i:IsA("Model") then return i:GetPivot().Position, i:GetExtentsSize() end
        if i:IsA("Attachment") then return i.WorldPosition, nil end
        return nil, nil
    end)
    if ok then return p, t end
    return nil, nil
end

function H.posTexto(i, miPos)
    local p, t = H.posicion(i)
    if not p then return "pos=?" end
    local s = "pos=(" .. H.v3(p) .. ")"
    if t then s = s .. " tam=(" .. H.v3(t) .. ")" end
    if miPos then s = s .. " aMi=" .. math.floor((p - miPos).Magnitude) end
    return s
end

-- Valor legible de cualquier tipo
function H.valor(v)
    local t = typeof(v)
    if t == "string" then return "\"" .. H.corto(v, 120) .. "\"" end
    if t == "number" or t == "boolean" or t == "nil" then return tostring(v) end
    if t == "Vector3" then return "Vector3(" .. H.v3(v) .. ")" end
    if t == "CFrame" then return "CFrame pos(" .. H.v3(v.Position) .. ")" end
    if t == "Instance" then return "Instance[" .. v.ClassName .. "] " .. H.ruta(v) end
    if t == "buffer" then
        local ok, s = pcall(function()
            local n = buffer.len(v)
            local hex = {}
            for i = 0, math.min(n, 24) - 1 do
                hex[#hex + 1] = string.format("%02x", buffer.readu8(v, i))
            end
            return "buffer(" .. n .. ") " .. table.concat(hex)
        end)
        return ok and s or "buffer"
    end
    if t == "table" then return "table" end
    return t .. ":" .. H.corto(tostring(v), 80)
end

-- Convierte cualquier valor en algo que JSONEncode acepte
function H.plano(v, prof)
    local t = typeof(v)
    if t == "string" then return H.corto(v, 120) end
    if t == "number" then
        if v ~= v or v == math.huge or v == -math.huge then return tostring(v) end
        return v
    end
    if t == "boolean" then return v end
    if t == "table" then
        if prof <= 0 then return "{...}" end
        local n = 0
        for _ in pairs(v) do
            n = n + 1
            if n > 25 then break end
        end
        if n > 0 and n <= 25 and #v == n then
            local a = {}
            for i = 1, n do a[i] = H.plano(v[i], prof - 1) end
            return a
        end
        local d, c = {}, 0
        for k, val in pairs(v) do
            c = c + 1
            if c > 25 then
                d["..."] = "recortado"
                break
            end
            d[H.corto(tostring(k), 40)] = H.plano(val, prof - 1)
        end
        return d
    end
    return H.valor(v)
end

-- Argumentos de una llamada -> texto (tipo + valor; tablas en JSON recortado)
function H.argumentos(args)
    local L = { "n=" .. tostring(args.n) }
    for i = 1, args.n do
        local v = args[i]
        local t = typeof(v)
        local texto
        if t == "table" then
            local ok, json = pcall(function()
                return S.Http:JSONEncode(H.plano(v, 3))
            end)
            texto = H.corto(ok and json or tostring(v), 400)
        else
            texto = H.valor(v)
        end
        L[#L + 1] = "[" .. i .. "] " .. t .. " = " .. texto
    end
    return table.concat(L, "\n")
end

-- Secciones del dump: lineas con tope
function H.seccion(titulo, max)
    return { titulo = titulo, lineas = {}, max = max or 400, truncado = false }
end

function H.add(sec, texto)
    if #sec.lineas >= sec.max then
        sec.truncado = true
        return false
    end
    sec.lineas[#sec.lineas + 1] = texto
    return true
end

-- Atributos y objetos Value hijos, en una linea
function H.etiquetas(i, conTextos)
    local partes = {}
    pcall(function()
        local n = 0
        for k, v in pairs(i:GetAttributes()) do
            n = n + 1
            if n > 8 then break end
            partes[#partes + 1] = "@" .. k .. "=" .. H.valor(v)
        end
        n = 0
        for _, h in ipairs(i:GetChildren()) do
            if H.es(h, "ValueBase") then
                n = n + 1
                if n > 8 then break end
                partes[#partes + 1] = h.Name .. "=" .. H.valor(h.Value)
            end
        end
        if conTextos and #i:GetChildren() <= 400 then
            local t = 0
            for _, d in ipairs(i:GetDescendants()) do
                if d.ClassName == "TextLabel" and d.Text ~= "" then
                    t = t + 1
                    partes[#partes + 1] = "txt:\"" .. H.corto(d.Text, 40) .. "\""
                    if t >= 4 then break end
                end
            end
        end
    end)
    return table.concat(partes, " ")
end

-- Atributos y Values bajo una instancia (baja por Folder/Configuration)
function H.valores(sec, inst, prof, sangria)
    pcall(function()
        for k, v in pairs(inst:GetAttributes()) do
            H.add(sec, sangria .. "@" .. k .. " = " .. H.valor(v))
        end
        for _, h in ipairs(inst:GetChildren()) do
            if H.es(h, "ValueBase") then
                H.add(sec, sangria .. h.Name .. " (" .. h.ClassName .. ") = " .. H.valor(h.Value))
            elseif prof > 0 and (h.ClassName == "Folder" or h.ClassName == "Configuration") then
                H.add(sec, sangria .. h.Name .. "/")
                H.valores(sec, h, prof - 1, sangria .. "  ")
            end
        end
    end)
end

-- Funciones del executor que nos interesan (nombre, existe)
function H.funciones()
    local req = request or http_request or (syn and syn.request) or (http and http.request)
    local lista = {
        { "setclipboard", setclipboard or toclipboard },
        { "writefile", writefile },
        { "readfile", readfile },
        { "isfile", isfile },
        { "hookmetamethod", hookmetamethod },
        { "getnamecallmethod", getnamecallmethod },
        { "newcclosure", newcclosure },
        { "checkcaller", checkcaller },
        { "getcallingscript", getcallingscript },
        { "getgc", getgc },
        { "getconnections", getconnections },
        { "fireproximityprompt", fireproximityprompt },
        { "firetouchinterest", firetouchinterest },
        { "fireclickdetector", fireclickdetector },
        { "request", req },
        { "getgenv", getgenv },
        { "gethui", gethui },
        { "identifyexecutor", identifyexecutor },
    }
    local res = {}
    for i, f in ipairs(lista) do res[i] = { f[1], f[2] ~= nil } end
    return res
end

function H.executor()
    if not identifyexecutor then return "desconocido" end
    local ok, a, b = pcall(identifyexecutor)
    if not ok then return "desconocido" end
    return tostring(a) .. (b and (" " .. tostring(b)) or "")
end

-- Copia al portapapeles; sin setclipboard imprime en consola
function H.copiar(texto)
    local f = setclipboard or toclipboard
    if f then
        local ok = pcall(f, texto)
        if ok then return true end
    end
    for i = 1, #texto, 3500 do
        print(texto:sub(i, i + 3499))
    end
    return false
end

function H.guardar(nombre, texto)
    if not writefile then return false end
    return (pcall(writefile, nombre, texto))
end

-- Parte un texto en trozos por lineas
function H.trocear(titulo, lineas)
    local partes, buf, len = {}, {}, 0
    for _, l in ipairs(lineas) do
        if #l > CONFIG.trozo then l = l:sub(1, CONFIG.trozo) end
        if len + #l + 1 > CONFIG.trozo and #buf > 0 then
            partes[#partes + 1] = buf
            buf, len = {}, 0
        end
        buf[#buf + 1] = l
        len = len + #l + 1
    end
    if #buf > 0 or #partes == 0 then partes[#partes + 1] = buf end
    local res = {}
    for i, p in ipairs(partes) do
        local nombre = #partes > 1 and (titulo .. " " .. i .. "/" .. #partes) or titulo
        res[#res + 1] = {
            titulo = nombre,
            texto = "=== " .. nombre .. " ===\n" .. table.concat(p, "\n"),
        }
    end
    return res
end

function H.visible(d)
    local o = d
    while o and o ~= pantallas do
        local ok, v = pcall(function()
            if o:IsA("GuiObject") then return o.Visible end
            if o:IsA("LayerCollector") then return o.Enabled end
            return true
        end)
        if ok and v == false then return false end
        o = o.Parent
    end
    return true
end

-- Busca una instancia por ruta "ReplicatedStorage.Carpeta.Modulo"
function H.buscar(ruta)
    local obj = game
    for parte in ruta:gmatch("[^%.]+") do
        obj = obj and obj:FindFirstChild(parte)
        if not obj then return nil end
    end
    return obj
end

-- require con tiempo maximo (un modulo que espera algo no nos cuelga)
function H.requerir(mod)
    local resultado, listo = nil, false
    task.spawn(function()
        local ok, r = pcall(require, mod)
        resultado = { ok, r }
        listo = true
    end)
    local t0 = os.clock()
    while not listo and os.clock() - t0 < 8 do task.wait(0.1) end
    if not listo then return false, "tiempo agotado (8 s)" end
    return resultado[1], resultado[2]
end

-- Volcado legible de tablas Lua (diccionarios del juego). Usa rawget.
function H.volcar(sec, v, prof, sangria, visto, maxClaves)
    maxClaves = maxClaves or 60
    visto[v] = true
    local nums, otros = {}, {}
    for k in pairs(v) do
        if type(k) == "number" then nums[#nums + 1] = k else otros[#otros + 1] = k end
    end
    table.sort(nums)
    table.sort(otros, function(a, b) return tostring(a) < tostring(b) end)
    local claves = {}
    for _, k in ipairs(nums) do claves[#claves + 1] = k end
    for _, k in ipairs(otros) do claves[#claves + 1] = k end
    for i, k in ipairs(claves) do
        if #sec.lineas >= sec.max then
            sec.truncado = true
            break
        end
        if i > maxClaves then
            H.add(sec, sangria .. "... +" .. (#claves - maxClaves) .. " claves mas")
            break
        end
        local val = rawget(v, k)
        local t = typeof(val)
        local nombre = tostring(k)
        if t == "table" then
            if visto[val] then
                H.add(sec, sangria .. nombre .. " = <ciclo>")
            elseif prof <= 0 then
                local n = 0
                for _ in pairs(val) do n = n + 1 end
                H.add(sec, sangria .. nombre .. " = {" .. n .. " claves}")
            else
                H.add(sec, sangria .. nombre .. ":")
                H.volcar(sec, val, prof - 1, sangria .. "  ", visto, maxClaves)
            end
        elseif t == "function" then
            H.add(sec, sangria .. nombre .. " = function")
        else
            H.add(sec, sangria .. nombre .. " = " .. H.valor(val))
        end
    end
    visto[v] = nil
end



-------------------------------------------------------------------
-- INTERFAZ (ventana arrastrable con pestanas y burbuja)
-------------------------------------------------------------------
local FONDO = Color3.fromRGB(18, 19, 26)
local PANEL = Color3.fromRGB(30, 32, 43)
local ACENTO = Color3.fromRGB(88, 130, 255)
local VERDE = Color3.fromRGB(46, 170, 96)
local GRIS = Color3.fromRGB(70, 73, 88)
local TEXTO = Color3.fromRGB(238, 240, 248)
local ANCHO, ALTO = 300, 296
local ARCHIVO_UI = "afs_ui_" .. PID .. ".json"

local gui = Instance.new("ScreenGui")
gui.Name = "AFS_Diag"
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
        local d = S.Http:JSONDecode(readfile(ARCHIVO_UI))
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
    Font = Enum.Font.GothamBold, Text = "AF",
    Active = true, Visible = false,
})
redondear(burbuja, 23)

-- Arrastre con el dedo. Si no se movio, cuenta como toque.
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
    conectar(S.UIS.InputChanged, function(i)
        if not entrada then return end
        if i ~= entrada and i.UserInputType ~= Enum.UserInputType.MouseMovement then
            return
        end
        local dx = i.Position.X - inicio.X
        local dy = i.Position.Y - inicio.Y
        if math.abs(dx) + math.abs(dy) > 8 then movido = true end
        if not movido then return end
        local pantalla = gui.AbsoluteSize
        local x = math.clamp(origen.X.Offset + dx, 0, math.max(0, pantalla.X - 60))
        local y = math.clamp(origen.Y.Offset + dy, 0, math.max(0, pantalla.Y - 40))
        objetivo.Position = UDim2.fromOffset(x, y)
        posicion.x, posicion.y = x, y
    end)
    conectar(S.UIS.InputEnded, function(i)
        if not entrada then return end
        if i ~= entrada and i.UserInputType ~= Enum.UserInputType.MouseButton1 then
            return
        end
        entrada = nil
        if movido then
            if writefile then
                pcall(function()
                    writefile(ARCHIVO_UI, S.Http:JSONEncode(posicion))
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
    Font = Enum.Font.GothamBold, Text = "AFS Fase 1",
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
        Size = UDim2.fromOffset(74, 29),
        Position = UDim2.fromOffset(8, 38 + (indice - 1) * 32),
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

local ordenFila = 0
local function fila(padre, clase)
    ordenFila = ordenFila + 1
    local o = crear(clase, padre, {
        Size = UDim2.new(1, -6, 0, 32), LayoutOrder = ordenFila,
        BackgroundColor3 = PANEL, TextColor3 = TEXTO, TextSize = 13,
        Font = Enum.Font.GothamMedium, TextWrapped = true,
    })
    redondear(o, 6)
    return o
end

-- Texto de varias lineas (alto a elegir)
local function bloque(padre, alto)
    local l = fila(padre, "TextLabel")
    l.Size = UDim2.new(1, -6, 0, alto)
    l.TextSize = 12
    l.TextXAlignment = Enum.TextXAlignment.Left
    l.TextYAlignment = Enum.TextYAlignment.Top
    return l
end

local function boton(padre, texto, alTocar)
    local b = fila(padre, "TextButton")
    table.insert(refrescos, function()
        b.Text = type(texto) == "function" and texto() or texto
    end)
    conectar(b.Activated, function()
        local ok, err = pcall(alTocar)
        if not ok then warn("[AFS] " .. tostring(err)) end
        pintar()
    end)
    return b
end

local function interruptor(padre, texto, leer, alternar)
    local b = boton(padre, "  " .. texto, alternar)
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

-- Botones "Copiar i/N" que se rehacen cada vez que hay resultado nuevo
local U = { trozos = {} }

function U.listaTrozos(nombre, trozos)
    for _, b in ipairs(U.trozos[nombre] or {}) do
        pcall(function() b:Destroy() end)
    end
    local nuevos = {}
    for i, t in ipairs(trozos) do
        local b = fila(paginas[nombre], "TextButton")
        b.TextTruncate = Enum.TextTruncate.AtEnd
        b.TextWrapped = false
        local etiqueta = "Copiar " .. i .. "/" .. #trozos .. " - " .. t.titulo
        b.Text = etiqueta
        conectar(b.Activated, function()
            local ok = H.copiar(t.texto)
            b.Text = etiqueta .. (ok and "  [copiado]" or "  [consola]")
        end)
        nuevos[#nuevos + 1] = b
    end
    U.trozos[nombre] = nuevos
end

-- Numera los trozos, los une y los guarda en archivo
function U.cerrarTrozos(etiqueta, trozos, archivo)
    local completo = {}
    for i, t in ipairs(trozos) do
        t.texto = "[AFS " .. PID .. " " .. etiqueta .. " " .. i .. "/" .. #trozos .. "]\n" .. t.texto
        completo[#completo + 1] = t.texto
    end
    local ok = H.guardar(archivo, table.concat(completo, "\n\n"))
    return ok and archivo or nil
end

CONFIG.duraciones = { 45, 90, 120 }
CONFIG.duracion = 90
CONFIG.muestras = 12

-------------------------------------------------------------------
-- B) CAPTURA DE REMOTOS v2
-- Agrupa por remoto Y por "accion" (primer argumento string), porque el
-- juego multiplexa muchas acciones en pocos remotos. Guarda tambien lo que
-- devuelve el servidor en los InvokeServer.
-------------------------------------------------------------------
local C = {
    activo = false, parar = false, cola = {}, conteo = {}, total = 0,
    datos = {}, orden = {}, inicio = 0, duracionReal = 0, marcas = {},
}
entorno.AFS_Cap0b = C

-- Lo llama el hook por cada FireServer/InvokeServer. Sin llamadas con ":"
-- sobre Instances (evita recursion dentro de __namecall).
function C.registrar(self, metodo, ...)
    if checkcaller and checkcaller() then return nil end
    local clase = self.ClassName
    if clase ~= "RemoteEvent" and clase ~= "RemoteFunction"
        and clase ~= "UnreliableRemoteEvent" then
        return nil
    end
    local a1 = (...)
    local clave
    if type(a1) == "string" then clave = a1:sub(1, 40) else clave = "<" .. typeof(a1) .. ">" end

    local porRem = C.conteo[self]
    if not porRem then
        porRem = { total = 0, acc = {} }
        C.conteo[self] = porRem
    end
    porRem.total = porRem.total + 1
    C.total = C.total + 1
    local n = (porRem.acc[clave] or 0) + 1
    porRem.acc[clave] = n
    if n > CONFIG.topeLlamadas then return nil end

    local script = nil
    if getcallingscript then
        local okS, s = pcall(getcallingscript)
        if okS then script = s end
    end
    local item = { self, metodo, table.pack(...), script, os.clock(), clave }
    local q = C.cola
    q[#q + 1] = item
    return item
end

-- El hook se instala una sola vez; fuera de la ventana solo mira un flag
local function instalarHook()
    if entorno.AFS_Hook0b then return true end
    if not (hookmetamethod and getnamecallmethod) then
        return false, "hookmetamethod/getnamecallmethod NO existen en este executor"
    end
    local envolver = newcclosure or function(f) return f end
    local ok, err = pcall(function()
        local viejo
        viejo = hookmetamethod(game, "__namecall", envolver(function(self, ...)
            local cap = entorno.AFS_Cap0b
            if cap and cap.activo then
                local metodo = getnamecallmethod()
                if metodo == "FireServer" or metodo == "InvokeServer" then
                    local okR, item = pcall(cap.registrar, self, metodo, ...)
                    if okR and item and metodo == "InvokeServer" then
                        local res = table.pack(viejo(self, ...))
                        item.res = res
                        return table.unpack(res, 1, res.n)
                    end
                end
            end
            return viejo(self, ...)
        end))
    end)
    if not ok then return false, "No se pudo instalar el hook: " .. tostring(err) end
    entorno.AFS_Hook0b = true
    return true
end

local function guardarMuestra(it)
    local rem, metodo, args, script, t, clave = it[1], it[2], it[3], it[4], it[5], it[6]
    local d = C.datos[rem]
    if not d then
        d = { ruta = H.ruta(rem), clase = rem.ClassName, metodo = metodo, acc = {}, orden = {} }
        C.datos[rem] = d
        C.orden[#C.orden + 1] = rem
    end
    local a = d.acc[clave]
    if not a then
        a = {
            primera = t - C.inicio, muestras = {}, firmas = {},
            script = script and H.ruta(script) or nil,
        }
        d.acc[clave] = a
        d.orden[#d.orden + 1] = clave
    end
    if #a.muestras < CONFIG.muestras then
        local texto = H.argumentos(args)
        if metodo == "InvokeServer" then
            if it.res then
                texto = texto .. "\nret: " .. (H.argumentos(it.res):gsub("\n", " | "))
            else
                texto = texto .. "\nret: (sin respuesta)"
            end
        end
        if not a.firmas[texto] then
            a.firmas[texto] = true
            a.muestras[#a.muestras + 1] = { t = t - C.inicio, texto = texto }
        end
    end
end

-- Convierte lo encolado por el hook en muestras. Un InvokeServer espera
-- hasta 4 s a que llegue su respuesta antes de guardarse.
local function procesarCola()
    local lote = C.cola
    if #lote == 0 then return end
    C.cola = {}
    local pendientes = {}
    for _, it in ipairs(lote) do
        if it[2] == "InvokeServer" and not it.res and os.clock() - it[5] < 4 then
            pendientes[#pendientes + 1] = it
        else
            pcall(guardarMuestra, it)
        end
    end
    for _, it in ipairs(pendientes) do C.cola[#C.cola + 1] = it end
end

local function construirReporte()
    local L = {}
    L[#L + 1] = string.format("PlaceId=%s GameId=%s ventana=%.0fs remotos=%d llamadas=%d",
        PID, tostring(game.GameId), C.duracionReal, #C.orden, C.total)
    L[#L + 1] = "Nota: las llamadas escritas con punto (remote.FireServer(remote, ...)) no pasan por __namecall y no se capturan."
    if #C.marcas > 0 then
        L[#L + 1] = "-- MARCAS (boton Marca)"
        for i, m in ipairs(C.marcas) do
            L[#L + 1] = string.format("Marca %d en +%.1fs", i, m)
        end
    end
    if #C.orden == 0 then L[#L + 1] = "(no se capturo ninguna llamada)" end
    for i, rem in ipairs(C.orden) do
        local d = C.datos[rem]
        local c = C.conteo[rem]
        L[#L + 1] = string.format("#%d [%s] %s | %s | total=%d", i, d.clase, d.ruta, d.metodo,
            c and c.total or 0)
        for _, clave in ipairs(d.orden) do
            local a = d.acc[clave]
            local n = c and c.acc[clave] or 0
            local tasa = n / math.max(1, C.duracionReal)
            L[#L + 1] = string.format("  accion \"%s\" x%d | primera=+%.1fs%s", clave, n, a.primera,
                tasa > 4 and " | ALTA FRECUENCIA" or "")
            if a.script then L[#L + 1] = "     script: " .. a.script end
            for j, m in ipairs(a.muestras) do
                L[#L + 1] = string.format("     muestra %d (+%.1fs):", j, m.t)
                for linea in m.texto:gmatch("[^\n]+") do
                    L[#L + 1] = "        " .. linea
                end
            end
        end
    end
    return L
end

local function iniciarCaptura()
    if C.activo then
        C.parar = true -- segundo toque: detener ya
        return
    end
    local ok, motivo = instalarHook()
    if not ok then
        E.estadoCap = "ERROR: " .. motivo
        return
    end
    C.cola, C.conteo, C.datos, C.orden, C.total, C.marcas = {}, {}, {}, {}, 0, {}
    C.parar = false
    C.inicio = os.clock()
    C.activo = true
    task.spawn(function()
        local dur = CONFIG.duracion
        while corriendo and not C.parar and os.clock() - C.inicio < dur do
            procesarCola()
            E.estadoCap = string.format("CAPTURANDO %d/%d s | %d remotos | %d llamadas | %d marcas\nUsa el boton Marca justo al hacer cada cosa y anota que hiciste en cada marca.",
                os.clock() - C.inicio, dur, #C.orden, C.total, #C.marcas)
            pintar()
            task.wait(0.5)
        end
        C.activo = false
        C.duracionReal = os.clock() - C.inicio
        E.estadoCap = "Esperando respuestas pendientes..."
        pintar()
        task.wait(4.3)
        procesarCola()
        local okR, errR = pcall(function()
            local trozos = H.trocear("CAPTURA DE REMOTOS", construirReporte())
            E.archivoCap = U.cerrarTrozos("captura", trozos, "afs_remotos_" .. PID .. ".txt")
            U.listaTrozos("Captura", trozos)
            E.estadoCap = string.format("Listo: %d remotos, %d llamadas en %.0f s. %s",
                #C.orden, C.total, C.duracionReal,
                E.archivoCap and ("Archivo: " .. E.archivoCap) or "Sin writefile.")
        end)
        if not okR then E.estadoCap = "Error al armar el reporte: " .. tostring(errR) end
        pintar()
    end)
end


-------------------------------------------------------------------
-- FASE 1 (v2): TP A ZONAS + AUTO TRAIN + AUTO QUEST DE BOOM
-- Datos usados (todos vistos en los diagnosticos):
--  * Valor de cada stat:  PlayerDataClient.Data.Stats[stat][1]
--  * Zonas: ReplicatedStorage.TrainingZones (Stat, Requires, Multiply, Position)
--  * Quest de Boom: Data.Quests.Boom = { nQuest, {progreso por stat}, ... } y metas en
--    Dictionaries.Quests.Quests.Boom[nQuest].Details (Goal / Stats)
--  * Equipar = pulsar el slot del hotbar: 1 Strength, 2 Durability, 3 Chakra, 4 Sword
--  * Speed = correr, Agility = saltar (confirmado: movimiento normal)
-------------------------------------------------------------------
local ARCHIVO_CFG = "afs_cfg_" .. PID .. ".json"
local STATS = { "Strength", "Durability", "Chakra", "Sword", "Speed", "Agility" }
local SLOT = { Strength = 1, Durability = 2, Chakra = 3, Sword = 4 }
local METODOS = { "toque", "boton", "tecla", "remoto" }
local VENTANA = 25     -- segundos sin ganancia antes de reintentar / cambiar de zona
local REEVALUAR = 10   -- cada cuantos segundos se busca una zona mejor
local AMPLITUD = 12    -- studs de ida y vuelta al entrenar Speed
local ENTREGA_CADA = 20

local A = {
    activo = false, modoQuest = false, stat = "Strength", zona = nil, zonas = {}, fallidas = {},
    estado = "Apagado.", nota = "", infoQuest = "", sinGanar = 0, espera = 0, base = 0, tBase = 0,
    v0 = nil, t0 = 0, destino = 1, ultimaEval = 0, metodo = 1, equipadoStat = nil,
    equipando = false, ultimaEntrega = 0,
}

pcall(function()
    if isfile and isfile(ARCHIVO_CFG) then
        local d = S.Http:JSONDecode(readfile(ARCHIVO_CFG))
        for _, s in ipairs(STATS) do
            if d.stat == s then A.stat = s end
        end
        if type(d.metodo) == "number" and METODOS[d.metodo] then A.metodo = d.metodo end
    end
end)

local function guardarCfg()
    if not writefile then return end
    pcall(function()
        writefile(ARCHIVO_CFG, S.Http:JSONEncode({ stat = A.stat, metodo = A.metodo }))
    end)
end

local function fmt(n)
    if n < 1000 then return string.format("%.0f", n) end
    local sufijos = { "", "k", "M", "B", "T", "Qa", "Qi" }
    local i = 1
    while n >= 1000 and i < #sufijos do
        n = n / 1000
        i = i + 1
    end
    return string.format("%.2f%s", n, sufijos[i])
end

-- PlayerDataClient ya lo cargo el juego; se lee una vez y se guarda
local pdc = nil
local function datos()
    if not pdc then
        local obj = H.buscar("ReplicatedStorage.Client.Game.Interface.PlayerDataClient")
        if not obj then return nil end
        local ok, res = H.requerir(obj)
        if not ok or type(res) ~= "table" then return nil end
        pdc = res
    end
    local d = rawget(pdc, "Data")
    if type(d) == "table" then return d end
    return nil
end

local function leerStat(nombre)
    local d = datos()
    if not d then return nil end
    local st = rawget(d, "Stats")
    if type(st) ~= "table" then return nil end
    local s = rawget(st, nombre)
    if type(s) ~= "table" then return nil end
    return tonumber(rawget(s, 1))
end

local function leerZonas()
    local zonas = {}
    local carpeta = S.RS:FindFirstChild("TrainingZones")
    if not carpeta then return zonas end
    for _, z in ipairs(carpeta:GetChildren()) do
        local pos = z:GetAttribute("Position")
        local st = z:GetAttribute("Stat")
        if typeof(pos) == "Vector3" and type(st) == "string" then
            zonas[#zonas + 1] = {
                nombre = z.Name, stat = st, pos = pos,
                req = tonumber(z:GetAttribute("Requires")) or math.huge,
                mult = tonumber(z:GetAttribute("Multiply")) or 1,
            }
        end
    end
    return zonas
end

local function tieneZonas(stat)
    for _, z in ipairs(A.zonas) do
        if z.stat == stat then return true end
    end
    return false
end

-- La zona de mayor Multiply cuyo Requires ya cumples (y que no haya fallado)
local function mejorZona(stat, valor)
    local mejor = nil
    for _, z in ipairs(A.zonas) do
        if z.stat == stat and z.req <= valor and not A.fallidas[z.nombre .. "|" .. stat] then
            if not mejor or z.mult > mejor.mult then mejor = z end
        end
    end
    return mejor
end

local function teletransportar(pos)
    local _, r = H.personaje()
    if not r then return false end
    r.CFrame = CFrame.new(pos + Vector3.new(0, 3, 0))
    r.AssemblyLinearVelocity = Vector3.new(0, 0, 0)
    return true
end

-------------------------------------------------------------------
-- EQUIPAR: pulsar el slot del hotbar (1 Strength, 2 Durability, 3 Chakra, 4 Sword)
-------------------------------------------------------------------
local cacheBoton = {}

-- Busca el boton del slot: el TextLabel con el numero, lo mas abajo en pantalla
local function buscarBoton(slot)
    local c = cacheBoton[slot]
    if c and c.Parent then return c end
    local mejor, mejorY = nil, -1
    for _, d in ipairs(pantallas:GetDescendants()) do
        if d.ClassName == "TextLabel" and d.Text == tostring(slot) and H.visible(d) then
            local o = d
            local boton = nil
            while o and o ~= pantallas do
                if H.es(o, "GuiButton") then
                    boton = o
                    break
                end
                o = o.Parent
            end
            local obj = boton or d.Parent
            if obj and H.es(obj, "GuiObject") and obj.AbsolutePosition.Y > mejorY then
                mejor, mejorY = obj, obj.AbsolutePosition.Y
            end
        end
    end
    cacheBoton[slot] = mejor
    return mejor
end

local function igualColor(a, b)
    return math.abs(a.R - b.R) < 0.02 and math.abs(a.G - b.G) < 0.02 and math.abs(a.B - b.B) < 0.02
end

local smc = nil
local function moduloStats()
    if not smc then
        local obj = H.buscar("ReplicatedStorage.Client.Game.Interface.StatModuleClient")
        if obj then
            local ok, res = H.requerir(obj)
            if ok and type(res) == "table" then smc = res end
        end
    end
    return smc
end

-- Colores de un objeto del hotbar (para detectar "seleccionado" y para el diagnostico)
local function coloresDe(o)
    local cols = {}
    if H.es(o, "ImageLabel") or H.es(o, "ImageButton") then cols[#cols + 1] = { "Image", o.ImageColor3 } end
    if H.es(o, "GuiObject") then cols[#cols + 1] = { "Fondo", o.BackgroundColor3 } end
    if H.es(o, "UIStroke") then cols[#cols + 1] = { "Trazo", o.Color } end
    return cols
end

-- true = seleccionado, false = no, nil = no se puede saber
local function seleccionado(btn)
    local m = moduloStats()
    if not m then return nil end
    local sel, def = rawget(m, "SelectedColor"), rawget(m, "DefaultColor")
    if typeof(sel) ~= "Color3" then return nil end
    local halloSel, halloDef = false, false
    local lista = { btn }
    for i, d in ipairs(btn:GetDescendants()) do
        if i > 30 then break end
        lista[#lista + 1] = d
    end
    for _, o in ipairs(lista) do
        for _, par in ipairs(coloresDe(o)) do
            if igualColor(par[2], sel) then
                halloSel = true
            elseif typeof(def) == "Color3" and igualColor(par[2], def) then
                halloDef = true
            end
        end
    end
    if halloSel then return true end
    if halloDef then return false end
    return nil
end

local PULSAR = {}

-- Toque real en pantalla sobre el boton (entrada virtual)
function PULSAR.toque(btn)
    local vim = game:GetService("VirtualInputManager")
    local p = btn.AbsolutePosition + btn.AbsoluteSize / 2
    local x, y = p.X, p.Y
    local sg = btn:FindFirstAncestorOfClass("ScreenGui")
    if sg and not sg.IgnoreGuiInset then
        y = y + game:GetService("GuiService"):GetGuiInset().Y
    end
    vim:SendMouseButtonEvent(x, y, 0, true, game, 1)
    task.wait(0.05)
    vim:SendMouseButtonEvent(x, y, 0, false, game, 1)
end

-- Dispara las conexiones del propio boton (solo UNA senal, la primera que tenga)
function PULSAR.boton(btn)
    if not getconnections then error("sin getconnections") end
    for _, nombre in ipairs({ "Activated", "MouseButton1Click", "MouseButton1Down", "TouchTap" }) do
        local ok, sig = pcall(function() return btn[nombre] end)
        if ok and sig then
            local conns = getconnections(sig)
            if #conns > 0 then
                for _, c in ipairs(conns) do pcall(function() c:Fire() end) end
                return
            end
        end
    end
    error("el boton no tiene conexiones")
end

-- Tecla numerica 1..4
function PULSAR.tecla(_, slot)
    local vim = game:GetService("VirtualInputManager")
    local codigos = { Enum.KeyCode.One, Enum.KeyCode.Two, Enum.KeyCode.Three, Enum.KeyCode.Four }
    vim:SendKeyEvent(true, codigos[slot], false, game)
    task.wait(0.05)
    vim:SendKeyEvent(false, codigos[slot], false, game)
end

-- Mitad servidor (capturado): StatFunction("Stat", nombre)
function PULSAR.remoto(_, _, stat)
    local rem = H.buscar("ReplicatedStorage.RSPackage.Events.StatFunction")
    if rem then rem:InvokeServer("Stat", stat) end
end

local function equipar(stat)
    local slot = SLOT[stat]
    if not slot or A.equipando then return end
    A.equipando = true
    task.spawn(function()
        local ok, err = pcall(function()
            local btn = buscarBoton(slot)
            if not btn then
                A.nota = "No encuentro el boton del slot " .. slot .. " (usa Diagnostico hotbar)."
                return
            end
            if seleccionado(btn) == true then
                A.nota = "Slot " .. slot .. " (" .. stat .. ") ya estaba equipado."
                return
            end
            local metodo = METODOS[A.metodo]
            local okP, errP = pcall(PULSAR[metodo], btn, slot, stat)
            task.wait(1.5)
            local s = seleccionado(btn)
            if s == true then
                A.nota = "Slot " .. slot .. " (" .. stat .. ") equipado con " .. metodo .. "."
                guardarCfg()
            elseif okP then
                A.nota = "Pulse slot " .. slot .. " con " .. metodo .. (s == false and " (no se ve seleccionado)" or " (sin confirmar)") .. "."
            else
                A.nota = "Fallo " .. metodo .. ": " .. H.corto(errP, 80)
                A.metodo = A.metodo % #METODOS + 1
            end
        end)
        if not ok then A.nota = "Error al equipar: " .. H.corto(err, 80) end
        A.equipando = false
    end)
end

-------------------------------------------------------------------
-- QUEST DE BOOM
-------------------------------------------------------------------
local dicBoom = nil
local function diccionarioBoom()
    if not dicBoom then
        local obj = H.buscar("ReplicatedStorage.Dictionaries.Quests")
        local ok, res = H.requerir(obj)
        if ok and type(res) == "table" then
            local Q = rawget(res, "Quests")
            if type(Q) == "table" then dicBoom = rawget(Q, "Boom") end
        end
    end
    return dicBoom
end

-- Devuelve { n, titulo, pendientes = {stats}, resumen } o nil + mensaje
local function estadoQuestBoom()
    local d = datos()
    if not d then return nil, "No leo los datos del jugador." end
    local qs = rawget(d, "Quests")
    local b = type(qs) == "table" and rawget(qs, "Boom") or nil
    if type(b) ~= "table" then return nil, "No tienes quest activa de Boom (habla con Boom)." end
    local n = tonumber(rawget(b, 1))
    local prog = rawget(b, 2)
    local dic = diccionarioBoom()
    if not n or type(prog) ~= "table" or not dic then return nil, "No pude leer la quest de Boom." end
    local def = rawget(dic, tostring(n)) or rawget(dic, n)
    if type(def) ~= "table" then return nil, "La quest " .. n .. " de Boom no esta en el diccionario." end
    local det = rawget(def, "Details")
    local metas = type(det) == "table" and rawget(det, "Goal") or nil
    local stats = type(det) == "table" and rawget(det, "Stats") or nil
    if type(metas) ~= "table" or type(stats) ~= "table" then
        return nil, "La quest " .. n .. " no tiene metas de stats."
    end
    local pendientes, textos = {}, {}
    for i, st in ipairs(stats) do
        local meta = tonumber(metas[i]) or 0
        local act = tonumber(prog[i]) or 0
        textos[#textos + 1] = tostring(st) .. " " .. fmt(act) .. "/" .. fmt(meta)
        if act < meta then pendientes[#pendientes + 1] = st end
    end
    return { n = n, titulo = tostring(rawget(def, "Title")), pendientes = pendientes,
        resumen = table.concat(textos, ", ") }
end

-- Con la quest completa: ir a Boom y usar SU prompt "Talk" (como lo haria el jugador)
local function entregarQuest()
    local ahora = os.clock()
    if ahora - A.ultimaEntrega < ENTREGA_CADA then return end
    A.ultimaEntrega = ahora
    task.spawn(function()
        local ok, err = pcall(function()
            local caja = H.buscar("Workspace.NPCs.Boom.ClickBox")
            if not caja then
                A.nota = "No encuentro Workspace.NPCs.Boom.ClickBox."
                return
            end
            local prompt = nil
            for _, h in ipairs(caja:GetChildren()) do
                if h.ClassName == "ProximityPrompt" then prompt = h end
            end
            teletransportar(caja.Position + Vector3.new(0, 0, 6))
            task.wait(0.8)
            if prompt and fireproximityprompt then
                fireproximityprompt(prompt)
                A.nota = "Hable con Boom (prompt Talk). Si sale dialogo, avanzalo."
            else
                A.nota = "Estoy junto a Boom pero falta el prompt o fireproximityprompt."
            end
            A.zona = nil
        end)
        if not ok then A.nota = "Error al entregar: " .. H.corto(err, 80) end
    end)
end

-------------------------------------------------------------------
-- MOTOR
-------------------------------------------------------------------
local function reiniciarSesion()
    A.zona = nil
    A.fallidas = {}
    A.sinGanar = 0
    A.v0 = nil
    A.ultimaEval = 0
    A.espera = 0
    A.equipadoStat = nil
end

local function paso()
    local h, r = H.personaje()
    if not r then
        A.estado = "Esperando al personaje..."
        return
    end
    local ahora = os.clock()
    if ahora < A.espera then return end

    -- modo quest: el stat sale de lo que le falte a la quest actual de Boom
    if A.modoQuest then
        local q, msg = estadoQuestBoom()
        if not q then
            A.estado = msg
            return
        end
        A.infoQuest = "Quest " .. q.n .. " [" .. q.titulo .. "]: " .. q.resumen
        if #q.pendientes == 0 then
            A.estado = "Quest " .. q.n .. " completa -> yendo a hablar con Boom."
            entregarQuest()
            return
        end
        local objetivo = q.pendientes[1]
        if not (SLOT[objetivo] or objetivo == "Speed" or objetivo == "Agility") then
            A.estado = "La quest pide " .. tostring(objetivo) .. " (no soportado)."
            return
        end
        if objetivo ~= A.stat then
            A.stat = objetivo
            reiniciarSesion()
        end
    end

    local v = leerStat(A.stat)
    if not v then
        A.estado = "No puedo leer " .. A.stat .. " (PlayerDataClient)."
        return
    end
    if #A.zonas == 0 then A.zonas = leerZonas() end
    if not A.v0 then
        A.v0, A.t0 = v, ahora
    end

    -- elegir (o revisar) zona; un stat sin zonas (Sword) se entrena en el sitio
    if not A.zona or ahora - A.ultimaEval >= REEVALUAR then
        A.ultimaEval = ahora
        if not tieneZonas(A.stat) then
            if not A.zona then
                A.zona = { nombre = "(en el sitio)", pos = r.Position, mult = 1, virtual = true }
                A.base, A.tBase = v, ahora
            end
        else
            local mejor = mejorZona(A.stat, v)
            if not mejor then
                A.zona = nil
                A.estado = "Sin zona valida para " .. A.stat .. " (" .. fmt(v) .. "). Mira la pestana Info."
                return
            end
            if mejor ~= A.zona then
                A.zona = mejor
                teletransportar(mejor.pos)
                A.sinGanar = 0
                A.base, A.tBase = v, ahora
                A.espera = ahora + 1.5
                A.estado = "TP a " .. mejor.nombre .. " (x" .. mejor.mult .. ")"
                return
            end
        end
    end

    -- equipar el slot del stat (una vez por stat / reaparicion / reintento)
    if A.equipadoStat ~= A.stat then
        A.equipadoStat = A.stat
        equipar(A.stat)
        A.tBase = ahora + 4
    end

    -- mantenerse en la zona (muerte, empujon, etc.)
    if not A.zona.virtual and (r.Position - A.zona.pos).Magnitude > 60 then
        teletransportar(A.zona.pos)
        A.espera = ahora + 1.5
        return
    end

    -- movimiento normal segun el stat
    if A.stat == "Speed" then
        local c = A.zona.pos
        local objetivo = c + Vector3.new(A.destino * AMPLITUD, 0, 0)
        local dx = r.Position.X - objetivo.X
        local dz = r.Position.Z - objetivo.Z
        if math.sqrt(dx * dx + dz * dz) < 4 then
            A.destino = -A.destino
            objetivo = c + Vector3.new(A.destino * AMPLITUD, 0, 0)
        end
        h:MoveTo(objetivo)
    elseif A.stat == "Agility" then
        h.Jump = true
    end

    -- comprobar que de verdad sube
    if v > A.base then
        A.base, A.tBase, A.sinGanar = v, ahora, 0
    elseif ahora - A.tBase >= VENTANA then
        A.tBase = ahora
        A.sinGanar = A.sinGanar + 1
        if A.sinGanar == 1 then
            -- primer aviso: probar otro metodo de equipar y volver a la zona
            A.metodo = A.metodo % #METODOS + 1
            A.equipadoStat = nil
            if not A.zona.virtual then teletransportar(A.zona.pos) end
        elseif A.zona.virtual then
            A.sinGanar = 1
            A.metodo = A.metodo % #METODOS + 1
            A.equipadoStat = nil
        else
            A.fallidas[A.zona.nombre .. "|" .. A.stat] = true
            A.zona = nil
            A.sinGanar = 0
        end
    end

    local minutos = math.max((ahora - A.t0) / 60, 1 / 60)
    A.estado = string.format("%s %s | %s x%s | +%s/min%s", A.stat, fmt(v), A.zona and A.zona.nombre or "?",
        tostring(A.zona and A.zona.mult or "?"), fmt(math.max(v - A.v0, 0) / minutos),
        A.sinGanar > 0 and " | sin ganancia, reintentando" or "")
end

task.spawn(function()
    while corriendo do
        if A.activo then
            local ok, err = pcall(paso)
            if not ok then A.estado = "Error: " .. H.corto(err, 120) end
            pintar()
        end
        task.wait(0.5)
    end
end)

-- Tras reaparecer, vuelve a elegir zona, teletransportar y equipar
conectar(jugador.CharacterAdded, function()
    A.zona = nil
    A.equipadoStat = nil
    A.espera = os.clock() + 2.5
end)

local function alternarAuto()
    A.activo = not A.activo
    if A.activo then
        reiniciarSesion()
        A.zonas = leerZonas()
        A.t0 = os.clock()
        A.estado = "Iniciando..."
    else
        A.estado = "Apagado."
        A.modoQuest = false
        local h, r = H.personaje()
        if h and r then pcall(function() h:MoveTo(r.Position) end) end
    end
end

local function alternarQuest()
    A.modoQuest = not A.modoQuest
    if A.modoQuest then
        reiniciarSesion()
        if not A.activo then
            A.activo = true
            A.zonas = leerZonas()
            A.t0 = os.clock()
        end
        A.estado = "Auto quest de Boom: leyendo la quest..."
    else
        A.infoQuest = ""
    end
end

local function irAZona()
    local v = leerStat(A.stat)
    if not v then
        A.estado = "No puedo leer " .. A.stat .. " (PlayerDataClient)."
        return
    end
    if #A.zonas == 0 then A.zonas = leerZonas() end
    local z = mejorZona(A.stat, v)
    if not z then
        A.estado = "Sin zona valida para " .. A.stat .. " (" .. fmt(v) .. ")."
        return
    end
    teletransportar(z.pos)
    A.estado = "TP a " .. z.nombre .. " (x" .. z.mult .. ")"
end

-------------------------------------------------------------------
-- DIAGNOSTICO DEL HOTBAR (para ajustar el equipar si no funciona)
-------------------------------------------------------------------
local function diagnosticoHotbar()
    if E.generando then return end
    E.generando = true
    task.spawn(function()
        local ok, err = pcall(function()
            local sec = H.seccion("DIAGNOSTICO HOTBAR", 300)
            local m = moduloStats()
            H.add(sec, "VirtualInputManager: " .. tostring(pcall(function() return game:GetService("VirtualInputManager") end)))
            H.add(sec, "getconnections: " .. tostring(getconnections ~= nil) .. " | fireproximityprompt: " .. tostring(fireproximityprompt ~= nil))
            H.add(sec, "StatModuleClient: " .. (m and "ok" or "no") .. " | SelectedColor=" .. (m and H.valor(rawget(m, "SelectedColor")) or "?")
                .. " | DefaultColor=" .. (m and H.valor(rawget(m, "DefaultColor")) or "?"))
            H.add(sec, "Metodo actual: " .. METODOS[A.metodo])
            for slot = 1, 6 do
                H.add(sec, "## Slot " .. slot)
                local candidatos = {}
                for _, d in ipairs(pantallas:GetDescendants()) do
                    if d.ClassName == "TextLabel" and d.Text == tostring(slot) then
                        candidatos[#candidatos + 1] = d
                    end
                end
                H.add(sec, "  TextLabels con ese numero: " .. #candidatos)
                for i, d in ipairs(candidatos) do
                    if i > 6 then break end
                    H.add(sec, "   - " .. H.ruta(d) .. " | visible=" .. tostring(H.visible(d))
                        .. " | y=" .. math.floor(d.AbsolutePosition.Y))
                end
                cacheBoton[slot] = nil
                local btn = buscarBoton(slot)
                if btn then
                    H.add(sec, "  ELEGIDO: " .. H.ruta(btn) .. " (" .. btn.ClassName .. ")")
                    H.add(sec, "  pos=(" .. math.floor(btn.AbsolutePosition.X) .. "," .. math.floor(btn.AbsolutePosition.Y)
                        .. ") tam=(" .. math.floor(btn.AbsoluteSize.X) .. "," .. math.floor(btn.AbsoluteSize.Y) .. ")")
                    H.add(sec, "  seleccionado = " .. tostring(seleccionado(btn)))
                    for _, nombre in ipairs({ "Activated", "MouseButton1Click", "MouseButton1Down", "TouchTap", "InputBegan" }) do
                        local okS, sig = pcall(function() return btn[nombre] end)
                        local n = "-"
                        if okS and sig and getconnections then
                            local okC, cs = pcall(getconnections, sig)
                            n = okC and tostring(#cs) or "err"
                        end
                        H.add(sec, "  conexiones " .. nombre .. ": " .. n)
                    end
                    local lista = { btn }
                    for i, d in ipairs(btn:GetDescendants()) do
                        if i > 12 then break end
                        lista[#lista + 1] = d
                    end
                    for _, o in ipairs(lista) do
                        for _, par in ipairs(coloresDe(o)) do
                            H.add(sec, "  color " .. o.Name .. "." .. par[1] .. " = " .. H.valor(par[2]))
                        end
                    end
                else
                    H.add(sec, "  (no se encontro boton)")
                end
            end
            local lineas = {}
            for _, l in ipairs(sec.lineas) do lineas[#lineas + 1] = l end
            local trozos = H.trocear(sec.titulo, lineas)
            E.archivoDump = U.cerrarTrozos("hotbar", trozos, "afs_hotbar_" .. PID .. ".txt")
            U.listaTrozos("Train", trozos)
            A.nota = "Diagnostico hotbar listo: botones de copiar al final de la pestana."
        end)
        if not ok then A.nota = "Error en diagnostico: " .. H.corto(err, 100) end
        E.generando = false
        pintar()
    end)
end


-------------------------------------------------------------------
-- VOLCADO DE QUESTS (diagnostico para la Fase 2, solo lectura)
-------------------------------------------------------------------
local D = {}

function H.json(v, prof, max)
    local ok, s = pcall(function() return S.Http:JSONEncode(H.plano(v, prof)) end)
    return H.corto(ok and s or tostring(v), max)
end

-- Estado actual de tus quests (Data.Quests, tracker, pausadas, diarias)
function D.estadoQuests(sec)
    local d = datos()
    if not d then
        H.add(sec, "(no puedo leer PlayerDataClient.Data)")
        return
    end
    for _, k in ipairs({ "Quests", "QuestTracker", "QuestsPause", "DailyQuests" }) do
        H.add(sec, "## " .. k)
        local v = rawget(d, k)
        if type(v) == "table" then
            H.volcar(sec, v, 4, "  ", {}, 80)
        else
            H.add(sec, "  = " .. H.valor(v))
        end
    end
end

-- Dictionaries.Quests: una linea por quest + un ejemplo detallado de cada Type.
-- Las claves de cada quest son TEXTO ("1", "10"...), se ordenan como numero.
function D.quests(sTipos, sLista)
    local obj = H.buscar("ReplicatedStorage.Dictionaries.Quests")
    local ok, res = H.requerir(obj)
    if not ok or type(res) ~= "table" then
        H.add(sTipos, "ERROR: " .. H.corto(res, 200))
        return
    end
    local Q = rawget(res, "Quests")
    if type(Q) ~= "table" then
        H.add(sTipos, "(sin clave Quests)")
        return
    end
    local npcs = {}
    for nombre, t in pairs(Q) do
        if type(t) == "table" then npcs[#npcs + 1] = nombre end
    end
    table.sort(npcs, function(a, b) return tostring(a) < tostring(b) end)

    local ejemplos, cuenta, orden = {}, {}, {}
    H.add(sLista, "-- NPC n [Tipo] Titulo | boss | details | awards | npc")
    for _, npc in ipairs(npcs) do
        local t = Q[npc]
        local reqTxt = ""
        local req = rawget(t, "Requirements")
        if type(req) == "table" then
            local fq = rawget(req, "FinishQuest")
            if type(fq) == "table" then
                reqTxt = " | requiere quest de " .. tostring(fq[1]) .. " #" .. tostring(fq[2])
            end
        end
        local ns = {}
        for k, q in pairs(t) do
            local num = tonumber(k)
            if num and type(q) == "table" then ns[#ns + 1] = { num, k } end
        end
        table.sort(ns, function(a, b) return a[1] < b[1] end)
        H.add(sLista, "## " .. tostring(npc) .. " (" .. #ns .. " quests)" .. reqTxt)
        for _, par in ipairs(ns) do
            local q = t[par[2]]
            local tp = tostring(rawget(q, "Type"))
            if not ejemplos[tp] then
                ejemplos[tp] = { npc = npc, n = par[1], q = q }
                orden[#orden + 1] = tp
                cuenta[tp] = 0
            end
            cuenta[tp] = cuenta[tp] + 1
            local nombreNpc = rawget(q, "NPCName")
            H.add(sLista, string.format("%s %d [%s] %s | boss=%s | details=%s | awards=%s%s",
                tostring(npc), par[1], tp, tostring(rawget(q, "Title")),
                tostring(rawget(q, "Boss")), H.json(rawget(q, "Details"), 4, 200),
                H.json(rawget(q, "Awards"), 3, 120),
                nombreNpc and (" | npc=" .. tostring(nombreNpc)) or ""))
        end
    end

    H.add(sTipos, "-- Tipos de quest y cuantas hay")
    for _, tp in ipairs(orden) do H.add(sTipos, tp .. ": " .. cuenta[tp]) end
    for _, tp in ipairs(orden) do
        local e = ejemplos[tp]
        H.add(sTipos, "## Ejemplo de " .. tp .. " (" .. tostring(e.npc) .. " #" .. tostring(e.n) .. ")")
        H.volcar(sTipos, e.q, 6, "  ", {}, 40)
    end

    local okC, cl = H.requerir(H.buscar("ReplicatedStorage.Dictionaries.Classes"))
    if okC and type(cl) == "table" then
        local cls = rawget(cl, "Classes")
        local c1 = type(cls) == "table" and (rawget(cls, 1) or rawget(cls, "1")) or nil
        local dq = type(c1) == "table" and rawget(c1, "DailyQuests") or nil
        if type(dq) == "table" then
            H.add(sTipos, "## Daily quests de la clase 1 (Fighter)")
            H.volcar(sTipos, dq, 4, "  ", {}, 40)
        end
    end
end

local function generarQuests()
    if E.generando then return end
    E.generando = true
    task.spawn(function()
        local ok, err = pcall(function()
            local t0 = os.clock()
            local sEst = H.seccion("QUESTS DEL JUGADOR", 200)
            local sQT = H.seccion("QUESTS TIPOS Y DAILY", 500)
            local sQL = H.seccion("QUESTS UNA LINEA POR QUEST", 1500)
            E.estadoDump = "Generando quests..."
            pintar()
            task.wait()
            local okE, errE = pcall(D.estadoQuests, sEst)
            if not okE then H.add(sEst, "ERROR: " .. tostring(errE)) end
            local okQ, errQ = pcall(D.quests, sQT, sQL)
            if not okQ then H.add(sQT, "ERROR: " .. tostring(errQ)) end
            local trozos = {}
            for _, sec in ipairs({ sEst, sQT, sQL }) do
                local lineas = {}
                for _, l in ipairs(sec.lineas) do lineas[#lineas + 1] = l end
                if sec.truncado then
                    lineas[#lineas + 1] = "[... cortado: limite de " .. sec.max .. " lineas]"
                end
                for _, t in ipairs(H.trocear(sec.titulo, lineas)) do trozos[#trozos + 1] = t end
            end
            E.archivoDump = U.cerrarTrozos("quests", trozos, "afs_quests_" .. PID .. ".txt")
            U.listaTrozos("Quests", trozos)
            E.estadoDump = string.format("Listo: %d trozos en %.0f s.", #trozos, os.clock() - t0)
                .. (E.archivoDump and (" Archivo: " .. E.archivoDump) or " Sin writefile.")
        end)
        if not ok then E.estadoDump = "Error: " .. tostring(err) end
        E.generando = false
        pintar()
    end)
end


-- Anti-AFK
table.insert(conexiones, jugador.Idled:Connect(function()
    if not E.antiAFK then return end
    pcall(function()
        S.VU:CaptureController()
        S.VU:ClickButton2(Vector2.new())
    end)
end))

-------------------------------------------------------------------
-- PAGINAS
-------------------------------------------------------------------
local function textoInfo()
    local L = {
        "Executor: " .. H.executor(),
        "PlaceId " .. PID .. " | GameId " .. tostring(game.GameId),
        "Fase 1 v2: auto train de los 6 stats + auto quest de Boom.",
        "Equipar = pulsar el slot 1/2/3/4 del hotbar (toque, boton, tecla o remoto).",
    }
    if not (hookmetamethod and getnamecallmethod) then
        L[#L + 1] = "AVISO: sin hookmetamethod, la pestana Captura NO funcionara."
    end
    return table.concat(L, "\n")
end

-- INFO
local pInfo = pagina("Info", 1)
local infoTxt = bloque(pInfo, 112)
infoTxt.Text = textoInfo()
interruptor(pInfo, "Anti-AFK", function() return E.antiAFK end,
    function() E.antiAFK = not E.antiAFK end)

-- TRAIN
local pTrain = pagina("Train", 2)
local trainTxt = bloque(pTrain, 124)
table.insert(refrescos, function()
    local t = A.estado
    if A.modoQuest and A.infoQuest ~= "" then t = t .. "\n" .. A.infoQuest end
    if A.nota ~= "" then t = t .. "\n" .. A.nota end
    trainTxt.Text = t
end)
interruptor(pTrain, "Auto train", function() return A.activo end, alternarAuto)
interruptor(pTrain, "Auto quest (Boom)", function() return A.modoQuest end, alternarQuest)
boton(pTrain, function() return "Stat: " .. A.stat .. " (cambiar)" end, function()
    local idx = 1
    for i, s in ipairs(STATS) do
        if s == A.stat then idx = i end
    end
    A.stat = STATS[idx % #STATS + 1]
    reiniciarSesion()
    A.t0 = os.clock()
    guardarCfg()
end)
boton(pTrain, "TP a la mejor zona", irAZona)
boton(pTrain, "Diagnostico hotbar", diagnosticoHotbar)

-- CAPTURA
local pCap = pagina("Captura", 3)
local capTxt = bloque(pCap, 92)
table.insert(refrescos, function() capTxt.Text = E.estadoCap end)
boton(pCap, function()
    if C.activo then return "Detener ahora" end
    return "Iniciar captura (" .. CONFIG.duracion .. " s)"
end, iniciarCaptura)
boton(pCap, function()
    return C.activo and ("Marca " .. (#C.marcas + 1)) or "Marca (solo durante captura)"
end, function()
    if C.activo then C.marcas[#C.marcas + 1] = os.clock() - C.inicio end
end)
boton(pCap, function() return "Duracion: " .. CONFIG.duracion .. " s (cambiar)" end,
    function()
        if C.activo then return end
        CONFIG.duracion = siguienteValor(CONFIG.duraciones, CONFIG.duracion)
    end)

-- QUESTS (diagnostico)
E.estadoDump = "Pulsa 'Volcar quests' y pega los trozos."
local pQ = pagina("Quests", 4)
local qTxt = bloque(pQ, 62)
table.insert(refrescos, function() qTxt.Text = E.estadoDump end)
boton(pQ, function() return E.generando and "Generando..." or "Volcar quests" end, generarQuests)

local function detener()
    corriendo = false
    A.activo = false
    C.activo = false
    entorno.AFS_Cap0b = nil
    for _, c in ipairs(conexiones) do
        pcall(function() c:Disconnect() end)
    end
    pcall(function() gui:Destroy() end)
    entorno.AFS_Detener = nil
end
entorno.AFS_Detener = detener
boton(pInfo, "Cerrar script", detener)

mostrar("Train")
pintar()

local okGui = pcall(function()
    gui.Parent = (gethui and gethui()) or pantallas
end)
if not okGui then gui.Parent = pantallas end

print("[AFS Fase 1] cargado. Executor: " .. H.executor() .. " | PlaceId " .. PID)
