--[[
    AFS Fase 0c - Datos del jugador, quests y captura por accion (SOLO LECTURA)
    [OG] Anime Fighting Simulator (BlockZone)
    A) PlayerDataClient.Data y Dictionaries.Quests (require de modulos de datos)
    B) Captura de remotos agrupada por accion, con la respuesta del servidor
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
-- A) DATOS ESTATICOS DEL JUEGO (solo lectura)
-------------------------------------------------------------------
local D = {}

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

-- 1) TrainingZones: TODAS las zonas con todos sus atributos + resumen por stat
function D.zonas(sec)
    local carpeta = S.RS:FindFirstChild("TrainingZones")
    if not carpeta then
        H.add(sec, "(no existe ReplicatedStorage.TrainingZones)")
        return
    end
    local zonas = {}
    for _, z in ipairs(carpeta:GetChildren()) do
        local attrs = z:GetAttributes()
        local claves = {}
        for k in pairs(attrs) do claves[#claves + 1] = k end
        table.sort(claves)
        local partes = {}
        for _, k in ipairs(claves) do partes[#partes + 1] = k .. "=" .. H.valor(attrs[k]) end
        local hijos = {}
        for _, h in ipairs(z:GetChildren()) do
            hijos[#hijos + 1] = h.Name .. "(" .. h.ClassName
                .. (H.es(h, "ValueBase") and ("=" .. H.valor(h.Value)) or "") .. ")"
        end
        H.add(sec, "[" .. z.ClassName .. "] " .. z.Name .. " | " .. table.concat(partes, " ")
            .. (#hijos > 0 and (" | hijos: " .. table.concat(hijos, ", ")) or ""))
        zonas[#zonas + 1] = { nombre = z.Name, attrs = attrs }
    end

    H.add(sec, "-- RESUMEN por Stat (ordenado por Requires)")
    local porStat = {}
    for _, z in ipairs(zonas) do
        local st = tostring(z.attrs.Stat or "?")
        porStat[st] = porStat[st] or {}
        table.insert(porStat[st], z)
    end
    local stats = {}
    for st in pairs(porStat) do stats[#stats + 1] = st end
    table.sort(stats)
    for _, st in ipairs(stats) do
        local lista = porStat[st]
        table.sort(lista, function(a, b)
            return (tonumber(a.attrs.Requires) or 0) < (tonumber(b.attrs.Requires) or 0)
        end)
        H.add(sec, st .. ":")
        for _, z in ipairs(lista) do
            local p = z.attrs.Position
            H.add(sec, "   req=" .. tostring(z.attrs.Requires) .. " x" .. tostring(z.attrs.Multiply)
                .. " " .. z.nombre .. (p and (" @" .. H.valor(p)) or ""))
        end
    end

    -- Objetos de Workspace con el mismo nombre que cada zona
    H.add(sec, "-- Objetos de Workspace con el mismo nombre que la zona (hasta 3 por zona)")
    local buscar = {}
    for _, z in ipairs(zonas) do buscar[z.nombre:lower()] = {} end
    local function nombreMinus(d) return d.Name:lower() end
    for idx, d in ipairs(workspace:GetDescendants()) do
        if idx % 2000 == 0 then task.wait() end
        local ok, nm = pcall(nombreMinus, d)
        if ok and buscar[nm] and #buscar[nm] < 3
            and (H.es(d, "PVInstance") or d.ClassName == "Folder") then
            table.insert(buscar[nm], d)
        end
    end
    local impresos = {}
    for _, z in ipairs(zonas) do
        local k = z.nombre:lower()
        if not impresos[k] then
            impresos[k] = true
            local objs = buscar[k]
            if #objs == 0 then
                H.add(sec, z.nombre .. " -> (sin coincidencia por nombre)")
            else
                for _, o in ipairs(objs) do
                    H.add(sec, z.nombre .. " -> " .. H.ruta(o) .. " | " .. H.posTexto(o)
                        .. " | " .. H.etiquetas(o, false))
                end
            end
        end
    end
end

-- 2) Modulos de DATOS del juego (diccionarios/configs) leidos con require.
-- Solo modulos de datos y los 3 modulos de cliente que el juego ya cargo.
local MODULOS = {
    { "ReplicatedStorage.Dictionaries.Stats", 4, 250 },
    { "ReplicatedStorage.Dictionaries.Quests", 4, 900 },
    { "ReplicatedStorage.Dictionaries.NPCs", 3, 400 },
    { "ReplicatedStorage.Dictionaries.TalkTo", 3, 300 },
    { "ReplicatedStorage.Dictionaries.Classes", 3, 250 },
    { "ReplicatedStorage.RSPackage.Modules.StatsData", 3, 200 },
    { "ReplicatedStorage.RSPackage.Modules.QuestModule", 2, 150 },
    { "ReplicatedStorage.RSPackage.Modules.NPCData", 2, 200 },
    { "ReplicatedStorage.RSPackage.Modules.ClassModule", 2, 150 },
    { "ReplicatedStorage.RSPackage.Modules.InZone", 1, 60 },
    { "ReplicatedStorage.Utilities.Zones", 1, 60 },
    { "ReplicatedStorage.Configs.Places", 3, 120 },
    { "ReplicatedStorage.Configs.Calculations", 2, 120 },
    { "ReplicatedStorage.Constants.Attributes", 2, 120 },
    { "ReplicatedStorage.Constants.Tags", 2, 80 },
    { "ReplicatedStorage.Client.Game.Interface.PlayerDataClient", 2, 150 },
    { "ReplicatedStorage.Client.Game.Interface.QuestClient", 1, 60 },
    { "ReplicatedStorage.Client.Game.Interface.StatModuleClient", 1, 60 },
}

function D.modulos(lista)
    for _, m in ipairs(MODULOS) do
        local sec = H.seccion("MODULO " .. m[1]:gsub("^ReplicatedStorage%.", "RS."), m[3])
        lista[#lista + 1] = sec
        local obj = H.buscar(m[1])
        if not obj then
            H.add(sec, "(no encontrado)")
        elseif not H.es(obj, "ModuleScript") then
            H.add(sec, "(no es ModuleScript: " .. obj.ClassName .. ")")
        else
            local ok, res = H.requerir(obj)
            if not ok then
                H.add(sec, "ERROR al requerir: " .. H.corto(res, 200))
            elseif type(res) == "table" then
                H.volcar(sec, res, m[2], "", {}, 60)
            else
                H.add(sec, "devuelve " .. typeof(res) .. ": " .. H.valor(res))
            end
        end
        task.wait()
    end
end

-- 3) Texto y estado de la GUI de quests y stats (hazlo con una quest activa)
local PANTALLAS_QUEST = {
    "QuestTracker",
    "Main.Category.Frames.Quests",
    "Main.Category.Frames.Stats.Container.PlayerDetails",
}

function D.guiQuests(sec)
    for _, ruta in ipairs(PANTALLAS_QUEST) do
        local obj = pantallas
        for parte in ruta:gmatch("[^%.]+") do
            obj = obj and obj:FindFirstChild(parte)
        end
        if not obj then
            H.add(sec, "## " .. ruta .. " (no existe)")
        else
            H.add(sec, "## " .. ruta .. " (" .. obj.ClassName .. ") visible=" .. tostring(H.visible(obj)))
            local prefijo = H.ruta(obj) .. "."
            local n = 0
            for _, d in ipairs(obj:GetDescendants()) do
                n = n + 1
                if n > 160 then
                    H.add(sec, "   ... mas descendientes sin listar")
                    break
                end
                local r = H.ruta(d)
                if r:sub(1, #prefijo) == prefijo then r = r:sub(#prefijo + 1) end
                local texto = ""
                local c = d.ClassName
                if c == "TextLabel" or c == "TextButton" or c == "TextBox" then
                    texto = " = \"" .. H.corto(d.Text, 80) .. "\""
                end
                H.add(sec, "   " .. (H.visible(d) and "" or "[oculto] ") .. r .. " (" .. c .. ")" .. texto)
            end
        end
    end
end

-- 4) Opcional y lento: busca en memoria tablas con claves Strength y Durability
local function pareceStats(t)
    return rawget(t, "Strength") ~= nil and rawget(t, "Durability") ~= nil
end

function D.gcStats(sec)
    if not getgc then
        H.add(sec, "(este executor no tiene getgc)")
        return
    end
    local ok, lista = pcall(getgc, true)
    if not ok then
        H.add(sec, "getgc fallo: " .. tostring(lista))
        return
    end
    H.add(sec, "Objetos en getgc: " .. #lista)
    local halladas = 0
    for idx, t in ipairs(lista) do
        if idx % 20000 == 0 then task.wait() end
        if type(t) == "table" then
            local okT, es = pcall(pareceStats, t)
            if okT and es then
                halladas = halladas + 1
                if halladas <= 6 then
                    H.add(sec, "-- tabla #" .. halladas)
                    H.volcar(sec, t, 3, "  ", {}, 40)
                end
            end
        end
    end
    H.add(sec, "Tablas con Strength y Durability: " .. halladas)
end

-------------------------------------------------------------------
-- 5) Fase 0c: datos del jugador y quests
-------------------------------------------------------------------
function H.json(v, prof, max)
    local ok, s = pcall(function() return S.Http:JSONEncode(H.plano(v, prof)) end)
    return H.corto(ok and s or tostring(v), max)
end

local PATRONES_DATA = {
    "strength", "durability", "chakra", "sword", "agility", "speed", "slayer", "yen",
    "quest", "stat", "power", "master", "total", "boost", "kill", "tier",
}

-- PlayerDataClient.Data: todas las claves + detalle de las de stats/quests
function D.datosJugador(sec)
    local obj = H.buscar("ReplicatedStorage.Client.Game.Interface.PlayerDataClient")
    if not obj then
        H.add(sec, "(no encontrado)")
        return
    end
    local ok, res = H.requerir(obj)
    if not ok or type(res) ~= "table" then
        H.add(sec, "ERROR: " .. H.corto(res, 200))
        return
    end
    H.add(sec, "-- Claves de primer nivel del modulo")
    for k, v in pairs(res) do H.add(sec, "  " .. tostring(k) .. " : " .. typeof(v)) end
    local data = rawget(res, "Data")
    if type(data) ~= "table" then
        H.add(sec, "(res.Data no es una tabla)")
        return
    end
    H.add(sec, "-- Data: TODAS las claves (nivel 1)")
    H.volcar(sec, data, 0, "  ", {}, 300)
    H.add(sec, "-- Data: detalle de claves de stats / quests / poder")
    local claves = {}
    for k in pairs(data) do claves[#claves + 1] = k end
    table.sort(claves, function(a, b) return tostring(a) < tostring(b) end)
    for _, k in ipairs(claves) do
        local nm = tostring(k):lower()
        for _, p in ipairs(PATRONES_DATA) do
            if nm:find(p, 1, true) then
                local v = rawget(data, k)
                H.add(sec, "## " .. tostring(k))
                if type(v) == "table" then
                    H.volcar(sec, v, 4, "  ", {}, 80)
                else
                    H.add(sec, "  = " .. H.valor(v))
                end
                break
            end
        end
    end
end

-- Dictionaries.Quests: una linea por quest + un ejemplo detallado de cada Type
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
            if type(k) == "number" and type(q) == "table" then ns[#ns + 1] = k end
        end
        table.sort(ns)
        H.add(sLista, "## " .. tostring(npc) .. " (" .. #ns .. " quests)" .. reqTxt)
        for _, n in ipairs(ns) do
            local q = t[n]
            local tp = tostring(rawget(q, "Type"))
            if not ejemplos[tp] then
                ejemplos[tp] = { npc = npc, n = n, q = q }
                orden[#orden + 1] = tp
                cuenta[tp] = 0
            end
            cuenta[tp] = cuenta[tp] + 1
            local nombreNpc = rawget(q, "NPCName")
            H.add(sLista, string.format("%s %s [%s] %s | boss=%s | details=%s | awards=%s%s",
                tostring(npc), tostring(n), tp, tostring(rawget(q, "Title")),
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
        local c1 = type(cls) == "table" and rawget(cls, 1) or nil
        local dq = type(c1) == "table" and rawget(c1, "DailyQuests") or nil
        if type(dq) == "table" then
            H.add(sTipos, "## Daily quests de la clase 1 (Fighter)")
            H.volcar(sTipos, dq, 4, "  ", {}, 40)
        end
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
    Font = Enum.Font.GothamBold, Text = "AFS Fase 0c",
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
-- A) GENERAR DATOS
-------------------------------------------------------------------
CONFIG.duraciones = { 45, 90, 120 }
CONFIG.duracion = 90
E.usarGC = false
E.estadoDump = "Listo. Con tu quest activa, pulsa 'Generar datos'."

local function generarDatos()
    if E.generando then return end
    E.generando = true
    task.spawn(function()
        local ok, err = pcall(function()
            local t0 = os.clock()
            local sJug = H.seccion("PLAYERDATACLIENT.DATA", 700)
            local sQT = H.seccion("QUESTS TIPOS Y DAILY", 500)
            local sQL = H.seccion("QUESTS UNA LINEA POR QUEST", 1200)
            local sGui = H.seccion("GUI QUESTS Y STATS", 400)
            local secs = { sJug, sQT, sQL, sGui }
            local pasos = {
                { "Datos del jugador", function() D.datosJugador(sJug) end, sJug },
                { "Quests", function() D.quests(sQT, sQL) end, sQT },
                { "GUI de quests y stats", function() D.guiQuests(sGui) end, sGui },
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
            E.archivoDump = U.cerrarTrozos("datos2", trozos, "afs_datos2_" .. PID .. ".txt")
            U.listaTrozos("Datos", trozos)
            E.estadoDump = string.format("Listo: %d trozos en %.0f s.", #trozos, os.clock() - t0)
                .. (E.archivoDump and (" Archivo: " .. E.archivoDump) or " Sin writefile.")
        end)
        if not ok then E.estadoDump = "Error: " .. tostring(err) end
        E.generando = false
        pintar()
    end)
end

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
        "Servidor privado: " .. ((game.PrivateServerId ~= "") and "si" or "no"),
        "Fase 0c: datos del jugador, quests y captura por accion.",
    }
    if not (hookmetamethod and getnamecallmethod) then
        L[#L + 1] = "AVISO: sin hookmetamethod, la captura NO funcionara."
    end
    if not (setclipboard or toclipboard) then
        L[#L + 1] = "AVISO: sin setclipboard, los trozos van a la consola."
    end
    return table.concat(L, "\n")
end

-- INFO
local pInfo = pagina("Info", 1)
local infoTxt = bloque(pInfo, 100)
infoTxt.Text = textoInfo()
interruptor(pInfo, "Anti-AFK", function() return E.antiAFK end,
    function() E.antiAFK = not E.antiAFK end)

-- DATOS
local pDump = pagina("Datos", 2)
local dumpTxt = bloque(pDump, 62)
table.insert(refrescos, function() dumpTxt.Text = E.estadoDump end)
boton(pDump, function()
    return E.generando and "Generando..." or "Generar datos"
end, generarDatos)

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

local function detener()
    corriendo = false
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

mostrar("Info")
pintar()

local okGui = pcall(function()
    gui.Parent = (gethui and gethui()) or pantallas
end)
if not okGui then gui.Parent = pantallas end

print("[AFS Fase 0c] cargado. Executor: " .. H.executor() .. " | PlaceId " .. PID)
