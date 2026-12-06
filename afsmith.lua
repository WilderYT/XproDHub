--[[
    AFS Fase 0 - Diagnostico (SOLO LECTURA)
    [OG] Anime Fighting Simulator (BlockZone)
    A) Dump del juego  -> portapapeles por trozos + archivo
    B) Captura de remotos (FireServer/InvokeServer) durante una ventana
    No dispara ningun remoto ni modifica nada del juego.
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

-------------------------------------------------------------------
-- A) DUMP DEL JUEGO
-------------------------------------------------------------------
local D = {}

local CLASES_REMOTOS = {
    RemoteEvent = true, RemoteFunction = true, UnreliableRemoteEvent = true,
    BindableEvent = true, BindableFunction = true,
}

-- Palabras clave del Workspace (las pedidas + algunas extra)
local CLAVES = {
    "train", "area", "zone", "dummy", "gym", "boss", "npc", "quest", "kurama",
    "spawn", "teleport", "dimension", "portal", "tree", "book", "chest", "pod",
    "statue", "champion", "island", "grounds", "arena", "mission", "dojo",
    "shrine", "fruit",
}

local function clave(nombreMinus)
    for _, k in ipairs(CLAVES) do
        if nombreMinus:find(k, 1, true) then return k end
    end
    return nil
end

function D.entorno(sec)
    H.add(sec, "PlaceId = " .. tostring(game.PlaceId))
    H.add(sec, "GameId = " .. tostring(game.GameId))
    H.add(sec, "JobId = " .. tostring(game.JobId))
    H.add(sec, "Servidor privado = " .. ((game.PrivateServerId ~= "") and "si" or "no"))
    H.add(sec, "Jugador = " .. jugador.Name .. " (UserId " .. jugador.UserId .. ")")
    H.add(sec, "Executor = " .. H.executor())
    H.add(sec, "Fecha = " .. os.date("%Y-%m-%d %H:%M:%S"))
    local h, r = H.personaje()
    if h then
        H.add(sec, "Personaje: vida " .. math.floor(h.Health) .. "/" .. math.floor(h.MaxHealth)
            .. " pos=(" .. H.v3(r.Position) .. ")")
    else
        H.add(sec, "Personaje: no disponible")
    end
    H.add(sec, "-- Funciones del executor")
    for _, f in ipairs(H.funciones()) do
        H.add(sec, string.format("%-20s %s", f[1], f[2] and "SI" or "no"))
    end
end

function D.remotos(sec)
    local raices = {
        { "ReplicatedStorage", S.RS, 1500 },
        { "Workspace", workspace, 300 },
        { "Player", jugador, 300 },
        { "StarterGui", S.StarterGui, 150 },
        { "ReplicatedFirst", S.RepFirst, 100 },
    }
    for _, r in ipairs(raices) do
        local ok, lista = pcall(function() return r[2]:GetDescendants() end)
        if ok then
            H.add(sec, "-- " .. r[1] .. " (" .. #lista .. " descendientes)")
            local n, total = 0, 0
            for idx, d in ipairs(lista) do
                if idx % 3000 == 0 then task.wait() end
                local okC, clase = pcall(function() return d.ClassName end)
                if okC and CLASES_REMOTOS[clase] then
                    total = total + 1
                    if n < r[3] then
                        n = n + 1
                        H.add(sec, "[" .. clase .. "] " .. H.ruta(d))
                    end
                end
            end
            if total > n then
                H.add(sec, "... " .. (total - n) .. " mas sin listar en " .. r[1])
            end
            H.add(sec, "Total en " .. r[1] .. ": " .. total)
        end
    end
end

local MARCAS = {
    knit = "Knit", bridgenet = "BridgeNet", bridgenet2 = "BridgeNet2",
    net = "Net", red = "Red", comm = "Comm", warp = "Warp", bytenet = "ByteNet",
    zap = "Zap", blink = "Blink", packages = "Packages (Wally)",
    remotes = "carpeta Remotes", events = "carpeta Events", network = "Network",
}
local CLAVES_MODULO = {
    "stat", "train", "quest", "boss", "zone", "area", "config", "data", "remote",
    "npc", "enemy", "mob", "shop", "class", "power", "fruit", "stand", "dimension",
    "level", "reward", "mission", "controller", "service",
}

function D.framework(sec)
    local detectado = {}
    H.add(sec, "-- Marcas de framework (por nombre)")
    local n = 0
    for _, raiz in ipairs({ S.RS, S.RepFirst }) do
        for idx, d in ipairs(raiz:GetDescendants()) do
            if idx % 3000 == 0 then task.wait() end
            local nombre = d.Name:lower()
            local marca = MARCAS[nombre] or (nombre:find("knit", 1, true) and "Knit") or nil
            if marca then
                detectado[marca] = true
                n = n + 1
                if n <= 80 then H.add(sec, marca .. ": " .. H.ruta(d) .. " (" .. d.ClassName .. ")") end
            end
            if d.ClassName == "Folder" and d.Name == "Services" then
                H.add(sec, "Carpeta Services: " .. H.ruta(d))
                for i, s in ipairs(d:GetChildren()) do
                    if i > 80 then break end
                    H.add(sec, "   servicio: " .. s.Name .. " (" .. s.ClassName .. ")")
                end
            end
        end
    end
    local nombres = {}
    for m in pairs(detectado) do nombres[#nombres + 1] = m end
    table.sort(nombres)
    H.add(sec, "Frameworks/indicios detectados: " .. (#nombres > 0 and table.concat(nombres, ", ") or "ninguno"))

    H.add(sec, "-- ModuleScripts de ReplicatedStorage")
    local total, rel = 0, 0
    for idx, d in ipairs(S.RS:GetDescendants()) do
        if idx % 3000 == 0 then task.wait() end
        if d.ClassName == "ModuleScript" then
            total = total + 1
            local nm = d.Name:lower()
            for _, k in ipairs(CLAVES_MODULO) do
                if nm:find(k, 1, true) then
                    rel = rel + 1
                    if rel <= 250 then H.add(sec, "[" .. k .. "] " .. H.ruta(d)) end
                    break
                end
            end
        end
    end
    H.add(sec, "ModuleScripts totales: " .. total .. " | con nombre relevante: " .. rel)

    H.add(sec, "-- Scripts del cliente (PlayerScripts)")
    local ps = jugador:FindFirstChild("PlayerScripts")
    if ps then
        local c = 0
        for _, d in ipairs(ps:GetDescendants()) do
            if H.es(d, "LuaSourceContainer") then
                c = c + 1
                if c <= 120 then H.add(sec, "[" .. d.ClassName .. "] " .. H.ruta(d)) end
            end
        end
        H.add(sec, "Scripts en PlayerScripts: " .. c)
    else
        H.add(sec, "(sin PlayerScripts)")
    end
end

function D.arbol(sec, inst, prof, sangria)
    local hijos = inst:GetChildren()
    for i, h in ipairs(hijos) do
        if i > 60 then
            H.add(sec, sangria .. "... +" .. (#hijos - 60) .. " mas")
            return
        end
        local extra = ""
        if prof <= 1 then
            local nh = #h:GetChildren()
            if nh > 0 then extra = " [" .. nh .. " hijos]" end
        end
        if not H.add(sec, sangria .. h.Name .. " (" .. h.ClassName .. ")" .. extra) then return end
        if prof > 1 then D.arbol(sec, h, prof - 1, sangria .. "  ") end
    end
end

local PATRONES_DATOS = { "data", "stat", "player", "profile", "info", "user", "config", "setting" }

function D.jugador(sec)
    H.add(sec, "-- leaderstats")
    local ls = jugador:FindFirstChild("leaderstats")
    if ls then H.valores(sec, ls, 1, "  ") else H.add(sec, "  (no hay leaderstats)") end

    H.add(sec, "-- Atributos y Values colgando del Player")
    H.valores(sec, jugador, 3, "  ")

    H.add(sec, "-- Personaje")
    local c = jugador.Character
    if c then
        H.valores(sec, c, 1, "  ")
        local h = c:FindFirstChildOfClass("Humanoid")
        if h then
            H.add(sec, "  Humanoid: vida " .. math.floor(h.Health) .. "/" .. math.floor(h.MaxHealth)
                .. " vel=" .. h.WalkSpeed .. " salto="
                .. (h.UseJumpPower and h.JumpPower or h.JumpHeight))
        end
    else
        H.add(sec, "  (sin personaje)")
    end

    H.add(sec, "-- Carpetas de datos en ReplicatedStorage")
    local n = 0
    for idx, d in ipairs(S.RS:GetDescendants()) do
        if idx % 3000 == 0 then task.wait() end
        if d.ClassName == "Folder" or d.ClassName == "Configuration" then
            local nm = d.Name:lower()
            local coincide = d.Name == jugador.Name or d.Name == tostring(jugador.UserId)
            if not coincide then
                for _, p in ipairs(PATRONES_DATOS) do
                    if nm:find(p, 1, true) then coincide = true break end
                end
            end
            if coincide and n < 14 then
                n = n + 1
                H.add(sec, "[" .. H.ruta(d) .. "]")
                H.valores(sec, d, 2, "  ")
            end
        end
    end
end

-- Una sola pasada por Workspace llena 4 secciones
function D.workspace(sN, sC, sP, sM)
    local hijos = workspace:GetChildren()
    H.add(sN, "Hijos de Workspace: " .. #hijos)
    for i, h in ipairs(hijos) do
        if i > 200 then
            H.add(sN, "... +" .. (#hijos - 200) .. " mas")
            break
        end
        local extra = ""
        if H.es(h, "Model") or H.es(h, "BasePart") then extra = "  " .. H.posTexto(h) end
        H.add(sN, h.Name .. " (" .. h.ClassName .. ") hijos=" .. #h:GetChildren() .. extra)
    end
    pcall(function()
        local tags = S.Collection:GetAllTags()
        H.add(sN, "-- Tags de CollectionService: " .. #tags)
        for i, tag in ipairs(tags) do
            if i > 80 then break end
            H.add(sN, tag .. " x" .. #S.Collection:GetTagged(tag))
        end
    end)

    local _, raiz = H.personaje()
    local miPos = raiz and raiz.Position
    local lista = workspace:GetDescendants()
    H.add(sN, "Descendientes de Workspace: " .. #lista)

    local porNombre, repetidos = {}, {}
    local nProm, nClick = 0, 0
    local mobs, mobsRep = {}, {}

    local function paso(d)
        local clase = d.ClassName
        if clase == "ProximityPrompt" then
            nProm = nProm + 1
            if nProm <= 300 then
                local padre = d.Parent
                H.add(sP, "[PP] Accion=\"" .. H.corto(d.ActionText, 40) .. "\" Objeto=\""
                    .. H.corto(d.ObjectText, 40) .. "\" hold=" .. tostring(d.HoldDuration)
                    .. " dist=" .. tostring(d.MaxActivationDistance)
                    .. " activo=" .. tostring(d.Enabled)
                    .. " | " .. H.ruta(padre) .. " | " .. H.posTexto(padre, miPos))
            end
        elseif clase == "ClickDetector" then
            nClick = nClick + 1
            if nClick <= 200 then
                local padre = d.Parent
                H.add(sP, "[CD] dist=" .. tostring(d.MaxActivationDistance)
                    .. " | " .. H.ruta(padre) .. " | " .. H.posTexto(padre, miPos))
            end
        elseif clase == "Humanoid" then
            local m = d.Parent
            if m and not S.Players:GetPlayerFromCharacter(m) then
                local c = (mobs[m.Name] or 0) + 1
                mobs[m.Name] = c
                if c <= 8 then
                    H.add(sM, m.Name .. " | vida " .. math.floor(d.Health) .. "/" .. math.floor(d.MaxHealth)
                        .. " | vel " .. tostring(d.WalkSpeed) .. " | " .. H.ruta(m)
                        .. " | " .. H.posTexto(m, miPos) .. " | " .. H.etiquetas(m, false))
                elseif c == 9 then
                    mobsRep[#mobsRep + 1] = m.Name
                end
            end
        elseif H.es(d, "PVInstance") or clase == "Folder" or clase == "Configuration" then
            local k = clave(d.Name:lower())
            if k then
                local c = (porNombre[d.Name] or 0) + 1
                porNombre[d.Name] = c
                if c <= 6 then
                    H.add(sC, "[" .. clase .. "][" .. k .. "] " .. H.ruta(d) .. " | " .. H.posTexto(d, miPos)
                        .. " | " .. H.etiquetas(d, true))
                elseif c == 7 then
                    repetidos[#repetidos + 1] = d.Name
                end
            end
        end
    end

    for idx, d in ipairs(lista) do
        if idx % 1500 == 0 then task.wait() end
        pcall(paso, d)
    end

    if #repetidos > 0 then
        H.add(sC, "-- Nombres repetidos (solo se listan los 6 primeros de cada uno)")
        for _, nombre in ipairs(repetidos) do
            H.add(sC, "\"" .. nombre .. "\" x" .. porNombre[nombre])
        end
    end
    H.add(sP, "ProximityPrompts: " .. nProm .. " | ClickDetectors: " .. nClick)
    if #mobsRep > 0 then
        H.add(sM, "-- Nombres repetidos (solo se listan los 8 primeros de cada uno)")
        for _, nombre in ipairs(mobsRep) do
            H.add(sM, "\"" .. nombre .. "\" x" .. mobs[nombre])
        end
    end
end

local CLAVES_GUI = {
    "stat", "quest", "mission", "power", "level", "train", "boss", "zone", "area",
    "hud", "main", "menu", "data", "class", "dimension",
}

function D.gui(sec)
    local guis = {}
    for _, g in ipairs(pantallas:GetChildren()) do
        if g.Name ~= "AFS_Diag" and H.es(g, "LayerCollector") then guis[#guis + 1] = g end
    end
    H.add(sec, "ScreenGuis en PlayerGui: " .. #guis)
    local prioritarias, resto = {}, {}
    for _, g in ipairs(guis) do
        local nm = g.Name:lower()
        local esClave = false
        for _, k in ipairs(CLAVES_GUI) do
            if nm:find(k, 1, true) then esClave = true break end
        end
        H.add(sec, g.Name .. " | " .. g.ClassName .. " | activa=" .. tostring(g.Enabled)
            .. " | descendientes=" .. #g:GetDescendants())
        table.insert(esClave and prioritarias or resto, g)
    end
    local prefijo = H.ruta(pantallas) .. "."
    -- primero las de nombre clave, luego el resto
    local orden = {}
    for _, g in ipairs(prioritarias) do orden[#orden + 1] = g end
    for _, g in ipairs(resto) do orden[#orden + 1] = g end
    H.add(sec, "-- Textos por pantalla (se marca [oculto] si no se ve)")
    for _, g in ipairs(orden) do
        H.add(sec, "## " .. g.Name .. (g.Enabled and "" or " [pantalla desactivada]"))
        local n = 0
        for _, d in ipairs(g:GetDescendants()) do
            local c = d.ClassName
            if c == "TextLabel" or c == "TextButton" or c == "TextBox" then
                local t = d.Text
                if t ~= "" then
                    n = n + 1
                    if n > 80 then
                        H.add(sec, "   ... mas textos sin listar")
                        break
                    end
                    local r = H.ruta(d)
                    if r:sub(1, #prefijo) == prefijo then r = r:sub(#prefijo + 1) end
                    H.add(sec, "   " .. (H.visible(d) and "" or "[oculto] ") .. r .. " = \"" .. H.corto(t, 80) .. "\"")
                end
            end
        end
        task.wait()
    end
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
    Font = Enum.Font.GothamBold, Text = "AFS Fase 0",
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

-------------------------------------------------------------------
-- A) GENERAR EL DUMP
-------------------------------------------------------------------
local function generarDump()
    if E.generando then return end
    E.generando = true
    task.spawn(function()
        local ok, err = pcall(function()
            local t0 = os.clock()
            local sEnt = H.seccion("ENTORNO", 80)
            local sRem = H.seccion("REMOTOS Y BINDABLES", 2600)
            local sFw = H.seccion("FRAMEWORK Y MODULOS", 700)
            local sRS = H.seccion("ARBOL ReplicatedStorage (prof. 4)", 800)
            local sJug = H.seccion("DATOS DEL JUGADOR", 500)
            local sW1 = H.seccion("WORKSPACE PRIMER NIVEL Y TAGS", 250)
            local sW2 = H.seccion("WORKSPACE OBJETOS CLAVE", 650)
            local sW3 = H.seccion("PROMPTS Y CLICKDETECTORS", 550)
            local sW4 = H.seccion("MOBS BOSSES NPC (Humanoid)", 450)
            local sGui = H.seccion("PLAYERGUI", 900)
            local secs = { sEnt, sRem, sFw, sRS, sJug, sW1, sW2, sW3, sW4, sGui }
            local pasos = {
                { "Entorno", function() D.entorno(sEnt) end, sEnt },
                { "Remotos", function() D.remotos(sRem) end, sRem },
                { "Framework y modulos", function() D.framework(sFw) end, sFw },
                { "Arbol de ReplicatedStorage", function() D.arbol(sRS, S.RS, 4, "") end, sRS },
                { "Datos del jugador", function() D.jugador(sJug) end, sJug },
                { "Workspace (tarda)", function() D.workspace(sW1, sW2, sW3, sW4) end, sW1 },
                { "PlayerGui", function() D.gui(sGui) end, sGui },
            }
            for i, p in ipairs(pasos) do
                if not corriendo then return end
                E.estadoDump = "Generando " .. i .. "/" .. #pasos .. ": " .. p[1]
                pintar()
                task.wait()
                local okP, errP = pcall(p[2])
                if not okP then H.add(p[3], "ERROR en esta seccion: " .. tostring(errP)) end
            end

            local trozos = {}
            for _, sec in ipairs(secs) do
                local lineas = {}
                for _, l in ipairs(sec.lineas) do lineas[#lineas + 1] = l end
                if sec.truncado then
                    lineas[#lineas + 1] = "[... cortado: limite de " .. sec.max .. " lineas]"
                end
                for _, t in ipairs(H.trocear(sec.titulo, lineas)) do
                    trozos[#trozos + 1] = t
                end
            end
            E.archivoDump = U.cerrarTrozos("dump", trozos, "afs_dump_" .. PID .. ".txt")
            U.listaTrozos("Dump", trozos)
            E.estadoDump = string.format("Listo: %d trozos en %.0f s.", #trozos, os.clock() - t0)
                .. (E.archivoDump and (" Archivo: " .. E.archivoDump) or " Sin writefile.")
        end)
        if not ok then E.estadoDump = "Error: " .. tostring(err) end
        E.generando = false
        pintar()
    end)
end

-------------------------------------------------------------------
-- B) CAPTURA DE REMOTOS (hook de __namecall, solo FireServer/InvokeServer)
-------------------------------------------------------------------
local C = {
    activo = false, parar = false, cola = {}, conteo = {}, total = 0,
    datos = {}, orden = {}, inicio = 0, duracionReal = 0,
}
entorno.AFS_Captura = C

-- El hook se instala una sola vez; fuera de la ventana solo comprueba un flag
local function instalarHook()
    if entorno.AFS_HookInstalado then return true end
    if not (hookmetamethod and getnamecallmethod) then
        return false, "hookmetamethod/getnamecallmethod NO existen en este executor"
    end
    local envolver = newcclosure or function(f) return f end
    local ok, err = pcall(function()
        local viejo
        viejo = hookmetamethod(game, "__namecall", envolver(function(self, ...)
            local cap = entorno.AFS_Captura
            if cap and cap.activo then
                local metodo = getnamecallmethod()
                if metodo == "FireServer" or metodo == "InvokeServer" then
                    pcall(function(...)
                        if checkcaller and checkcaller() then return end
                        local clase = self.ClassName
                        if clase ~= "RemoteEvent" and clase ~= "RemoteFunction"
                            and clase ~= "UnreliableRemoteEvent" then
                            return
                        end
                        local n = (cap.conteo[self] or 0) + 1
                        cap.conteo[self] = n
                        cap.total = cap.total + 1
                        if n <= CONFIG.topeLlamadas then
                            local script = nil
                            if getcallingscript then
                                local okS, s = pcall(getcallingscript)
                                if okS then script = s end
                            end
                            local q = cap.cola
                            q[#q + 1] = { self, metodo, table.pack(...), script, os.clock() }
                        end
                    end, ...)
                end
            end
            return viejo(self, ...)
        end))
    end)
    if not ok then return false, "No se pudo instalar el hook: " .. tostring(err) end
    entorno.AFS_HookInstalado = true
    return true
end

-- Convierte lo encolado por el hook en muestras (fuera del hook, sin prisa)
local function procesarCola()
    local lote = C.cola
    if #lote == 0 then return end
    C.cola = {}
    for _, it in ipairs(lote) do
        pcall(function()
            local rem, metodo, args, script, t = it[1], it[2], it[3], it[4], it[5]
            local d = C.datos[rem]
            if not d then
                d = {
                    ruta = H.ruta(rem), clase = rem.ClassName, metodo = metodo,
                    primera = t - C.inicio, muestras = {}, firmas = {},
                    script = script and H.ruta(script) or nil,
                }
                C.datos[rem] = d
                C.orden[#C.orden + 1] = rem
            end
            if #d.muestras < CONFIG.muestras then
                local texto = H.argumentos(args)
                if not d.firmas[texto] then
                    d.firmas[texto] = true
                    d.muestras[#d.muestras + 1] = { t = t - C.inicio, texto = texto }
                end
            end
        end)
    end
end

local function construirReporte()
    local L = {}
    L[#L + 1] = string.format("PlaceId=%s GameId=%s ventana=%.0fs remotos=%d llamadas=%d",
        PID, tostring(game.GameId), C.duracionReal, #C.orden, C.total)
    L[#L + 1] = "Nota: las llamadas escritas con punto (remote.FireServer(remote, ...)) no pasan por __namecall y no se capturan."
    if #C.orden == 0 then
        L[#L + 1] = "(no se capturo ninguna llamada)"
    end
    for i, rem in ipairs(C.orden) do
        local d = C.datos[rem]
        local n = C.conteo[rem] or 0
        local tasa = n / math.max(1, C.duracionReal)
        L[#L + 1] = string.format("#%d [%s] %s | %s | llamadas=%d | primera=+%.1fs%s",
            i, d.clase, d.ruta, d.metodo, n, d.primera,
            tasa > 4 and " | ALTA FRECUENCIA (probable spam/ping)" or "")
        if d.script then L[#L + 1] = "   script: " .. d.script end
        for j, m in ipairs(d.muestras) do
            L[#L + 1] = string.format("   muestra %d (+%.1fs):", j, m.t)
            for linea in m.texto:gmatch("[^\n]+") do
                L[#L + 1] = "     " .. linea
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
        E.hookMsg = motivo
        E.estadoCap = "ERROR: " .. motivo
        return
    end
    E.hookMsg = nil
    C.cola, C.conteo, C.datos, C.orden, C.total = {}, {}, {}, {}, 0
    C.parar = false
    C.inicio = os.clock()
    C.activo = true
    task.spawn(function()
        local dur = CONFIG.duracion
        while corriendo and not C.parar and os.clock() - C.inicio < dur do
            procesarCola()
            E.estadoCap = string.format("CAPTURANDO %d/%d s | %d remotos | %d llamadas\nJuega ahora: entrena, acepta quest, entra a una zona, golpea un boss.",
                os.clock() - C.inicio, dur, #C.orden, C.total)
            pintar()
            task.wait(0.5)
        end
        C.activo = false
        C.duracionReal = os.clock() - C.inicio
        task.wait(0.6)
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

-- Anti-AFK (por si el dump o la captura se dejan corriendo)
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
        "Servidor privado: " .. ((game.PrivateServerId ~= "") and "si" or "no"),
    }
    local fs = H.funciones()
    local par = {}
    for i, f in ipairs(fs) do
        par[#par + 1] = f[1] .. ": " .. (f[2] and "SI" or "no")
        if #par == 2 or i == #fs then
            L[#L + 1] = table.concat(par, "   ")
            par = {}
        end
    end
    if not (hookmetamethod and getnamecallmethod) then
        L[#L + 1] = "AVISO: sin hookmetamethod/getnamecallmethod, la captura de remotos NO funcionara."
    end
    if not (setclipboard or toclipboard) then
        L[#L + 1] = "AVISO: sin setclipboard, los trozos se imprimen en consola (/console)."
    end
    if not writefile then
        L[#L + 1] = "AVISO: sin writefile, no se guardan archivos."
    end
    return table.concat(L, "\n")
end

-- INFO
local pInfo = pagina("Info", 1)
local infoTxt = bloque(pInfo, 190)
infoTxt.Text = textoInfo()
interruptor(pInfo, "Anti-AFK", function() return E.antiAFK end,
    function() E.antiAFK = not E.antiAFK end)

-- DUMP
local pDump = pagina("Dump", 2)
local dumpTxt = bloque(pDump, 62)
table.insert(refrescos, function() dumpTxt.Text = E.estadoDump end)
boton(pDump, function()
    return E.generando and "Generando..." or "Generar dump"
end, generarDump)

-- CAPTURA
local pCap = pagina("Captura", 3)
local capTxt = bloque(pCap, 92)
table.insert(refrescos, function() capTxt.Text = E.estadoCap end)
boton(pCap, function()
    if C.activo then return "Detener ahora" end
    return "Iniciar captura (" .. CONFIG.duracion .. " s)"
end, iniciarCaptura)
boton(pCap, function() return "Duracion: " .. CONFIG.duracion .. " s (tocar para cambiar)" end,
    function()
        if C.activo then return end
        CONFIG.duracion = siguienteValor(CONFIG.duraciones, CONFIG.duracion)
    end)

local function detener()
    corriendo = false
    C.activo = false
    entorno.AFS_Captura = nil
    for _, c in ipairs(conexiones) do
        pcall(function() c:Disconnect() end)
    end
    pcall(function() gui:Destroy() end)
    entorno.AFS_Detener = nil
end
entorno.AFS_Detener = detener
boton(pInfo, "Cerrar script", detener)

mostrar("Info")
pintar()

local okGui = pcall(function()
    gui.Parent = (gethui and gethui()) or pantallas
end)
if not okGui then gui.Parent = pantallas end

print("[AFS Fase 0] cargado. Executor: " .. H.executor() .. " | PlaceId " .. PID)
