--[[
    RCU Minions v14
    Recolectar + huevo con vigilante + premios + autoclick + Anti-AFK
    + mercado, aventuras, barriles y evolución. No toca "Pick Up".
    v11: plantar minions solo (pestaña Plantar) + diagnóstico de materiales.
    v12: recoger minions puestos (pickUpMinion, con confirmación) + prioridad de tipos.
    v13: diagnósticos: captura de argumentos de "Pick Up" + lista de huevos por precio.
    v14: recoger TODO con reintentos e informe + rotación por todos los huevos.
    Usa los controladores del propio juego (huevo, clic, datos).
    Con "Iniciar solo al entrar" puede ir en la carpeta autoexec de Delta.
]]

-- En autoexec se ejecuta en cualquier juego: salir si no es este
if game.PlaceId ~= 74260430392611 then return end

local CONFIG = {
    separacion = 6,    -- studs entre filas (también hay botón)
    pausaVuelta = 5,   -- segundos de espera entre vueltas
    llegada = 2.5,     -- distancia para dar un punto por alcanzado
    distanciaMax = 120, -- si estás más lejos de la zona, se detiene
    minutosHuevo = 10,  -- tiempo en el huevo entre recolecciones
    vueltasPorCiclo = 1,
}

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local VirtualUser = game:GetService("VirtualUser")
local UserInput = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")

local temprano = not game:IsLoaded()
if temprano then game.Loaded:Wait() end
local jugador = Players.LocalPlayer
local pantallas = jugador:WaitForChild("PlayerGui")
if not pantallas:FindFirstChild("MainUI") then
    temprano = true
    pantallas:WaitForChild("MainUI", 60)
end
if temprano then task.wait(15) end -- deja que el juego termine de arrancar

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
local nombreHuevo = nil
local vigilante = true
local reactivaciones = 0
local premiosJuego, premiosPase = false, false
local autoInicio = false
local ahorro = false
local avisosDiscord = false
local webhook = ""
local inicioScript = os.time()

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
        datos.nombre = nombreHuevo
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
        nombreHuevo = datos.nombre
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
    -- nunca cruzar medio mapa andando: eso lo resuelve el teletransporte
    if plano(raiz.Position, destino) > 300 then return false end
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
-- AVISOS A DISCORD
-------------------------------------------------------------------
local ARCHIVO_WEBHOOK = "rcu_webhook.txt"
local ultimoAviso = 0

local function webhookValido(url)
    return url:match("^https://discord%.com/api/webhooks/") ~= nil
        or url:match("^https://discordapp%.com/api/webhooks/") ~= nil
end

local extraResumen -- lo define la sección ALDEA
local function resumen()
    local s = os.time() - inicioScript
    local extra = extraResumen and extraResumen() or ""
    return string.format("%dh %dm | vueltas %d | vigilante %d",
        math.floor(s / 3600), math.floor(s % 3600 / 60),
        vueltas, reactivaciones) .. extra
end

local function avisar(texto, forzar)
    if not (avisosDiscord or forzar) or not webhookValido(webhook) then
        return
    end
    if not forzar and os.time() - ultimoAviso < 10 then return end
    ultimoAviso = os.time()
    task.spawn(function()
        local ok, err = pcall(function()
            local enviar = request or http_request
                or (syn and syn.request)
            if not enviar then error("el ejecutor no tiene request") end
            local r = enviar({
                Url = webhook,
                Method = "POST",
                Headers = { ["Content-Type"] = "application/json" },
                Body = HttpService:JSONEncode({ content = "[Minions] " .. texto }),
            })
            print("[Minions] Discord respondió " .. tostring(r.StatusCode))
        end)
        if not ok then warn("[Minions] Discord: " .. tostring(err)) end
    end)
end

pcall(function()
    if isfile and isfile(ARCHIVO_WEBHOOK) then
        webhook = readfile(ARCHIVO_WEBHOOK)
    end
end)

-- Resumen cada hora
task.spawn(function()
    local segundos = 0
    while corriendo do
        task.wait(1)
        segundos = segundos + 1
        if segundos >= 3600 then
            segundos = 0
            avisar("Sigo activo: " .. resumen())
        end
    end
end)

-- Aviso si Roblox muestra un error de desconexión
pcall(function()
    local guis = game:GetService("GuiService")
    table.insert(conexiones, guis.ErrorMessageChanged:Connect(function(m)
        if m and m ~= "" then avisar("Error o desconexión: " .. m) end
    end))
end)

-------------------------------------------------------------------
-- MODO AHORRO
-------------------------------------------------------------------
local Lighting = game:GetService("Lighting")
local sombrasOriginales = Lighting.GlobalShadows

local function aplicarAhorro()
    pcall(function()
        Lighting.GlobalShadows = (not ahorro) and sombrasOriginales
    end)
    if setfpscap then pcall(setfpscap, ahorro and 30 or 60) end
end

-------------------------------------------------------------------
-- CONTROLADORES DEL JUEGO Y HUEVO
-------------------------------------------------------------------
local cargados = {}
local function delJuego(nombre)
    if cargados[nombre] then return cargados[nombre] end
    local ok, mod = pcall(function()
        return require(jugador.PlayerScripts.Client.Controllers[nombre])
    end)
    if ok then
        cargados[nombre] = mod
        return mod
    end
    warn("[Minions] " .. nombre .. " no disponible: " .. tostring(mod))
    return nil
end

local function autoAbriendo()
    local E = delJuego("EggController")
    local ok, v = pcall(function() return E:isAutoHatching() end)
    return ok and v == true
end

-- Igual que el botón "Automático". Si ya está abriendo, no hace nada.
local function activarHuevo()
    local E = delJuego("EggController")
    if not E then return false end
    if autoAbriendo() then return true end
    local actual = E:getCurrentEgg()
    if actual == "" then
        warn("[Minions] No estás junto a un huevo")
        return false
    end
    nombreHuevo = actual
    guardarHuevo()
    task.spawn(function() -- openEgg no termina mientras abre
        local ok, err = pcall(function() E:openEgg(2, true) end)
        if not ok then warn("[Minions] openEgg: " .. tostring(err)) end
    end)
    task.wait(2)
    if autoAbriendo() then
        print("[Minions] Auto del huevo activo: " .. actual)
        return true
    end
    warn("[Minions] El juego no activó Automático")
    return false
end

-- Teletransporte a la posición guardada del huevo
local function volverALaZona()
    local _, raiz = personaje()
    if not raiz or not huevo then return false end
    print("[Minions] Volviendo a la aldea")
    avisar("Volviendo a la aldea")
    raiz.Anchored = true
    pcall(function() jugador:RequestStreamAroundAsync(huevo, 5) end)
    pcall(function()
        raiz.CFrame = CFrame.new(huevo + Vector3.new(0, 3, 0))
    end)
    task.wait(2) -- espera a que cargue el suelo
    raiz.Anchored = false
    task.wait(2)
    return cercaDeLaZona()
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
        local parado, espera, fallos = 0, 15, 0
        while sigue(mia) and quedan > 0 do
            estado = string.format("Huevo %d:%02d:%02d",
                math.floor(quedan / 3600),
                math.floor(quedan % 3600 / 60), quedan % 60)
            pintar()
            task.wait(1)
            quedan = quedan - 1
            -- si moriste o te sacaron de la aldea, el ciclo te devuelve
            if not cercaDeLaZona() then break end
            -- VIGILANTE: si lleva "espera" segundos sin abrir, reactiva
            if not vigilante or autoAbriendo() then
                parado, espera, fallos = 0, 15, 0
            else
                parado = parado + 1
                if parado >= espera and sigue(mia) then
                    parado = 0
                    warn("[Minions] Vigilante: no está abriendo")
                    local E = delJuego("EggController")
                    if E and E:getCurrentEgg() == "" then
                        caminarA(huevo, mia)
                        task.wait(1)
                    end
                    if activarHuevo() then
                        reactivaciones = reactivaciones + 1
                        print("[Minions] Vigilante reactivó #" .. reactivaciones)
                        avisar("El vigilante reactivó el huevo")
                    else
                        fallos = fallos + 1
                        -- p. ej. sin clics: no insistir cada 15 s
                        if fallos >= 3 then
                            espera = 300
                            avisar("OJO: no logro reactivar el huevo")
                        end
                    end
                end
            end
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
                    if not huevo then
                        aviso = "Lejos de la zona"
                        warn("[Minions] Estás lejos de la zona; detenido")
                        recolectando = false
                        return
                    end
                    estado = "Volviendo a la aldea"
                    pintar()
                    if not volverALaZona() then
                        warn("[Minions] No pude volver; reintento en 30 s")
                        task.wait(30)
                        return
                    end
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
-- PREMIOS (solo cuando el juego dice que ya están listos)
-------------------------------------------------------------------
local intentos = {}
local function puedeIntentar(clave)
    if intentos[clave] and os.clock() - intentos[clave] < 300 then
        return false
    end
    intentos[clave] = os.clock()
    return true
end

-- Knit devuelve una promesa: espera y muestra lo que contestó el servidor
local function respuesta(r)
    if type(r) == "table" and r.await then
        local res = table.pack(r:await())
        local partes = {}
        for i = 1, res.n do partes[i] = tostring(res[i]) end
        return table.concat(partes, ", ")
    end
    return tostring(r)
end

-- Vuelve a pedir los datos: la copia anterior podría estar vieja
local function datosNuevos()
    return delJuego("DataController"):getData()
end

local function reclamarTiempo()
    local Compartido = ReplicatedStorage.Shared
    local Knit = require(ReplicatedStorage.Packages.Knit)
    local datos = delJuego("DataController"):getData()
    local lista = require(Compartido.List.PlaytimeRewards)
    local reduccion = require(Compartido.Values)
        .playtimeRewardCooldown(jugador, datos)
    for id, premio in pairs(lista) do
        if not (corriendo and premiosJuego) then return end
        if premio.required * (1 - reduccion) - datos.playtimeRewardTimer <= 0
            and not table.find(datos.claimedPlaytimeRewards, id)
            and puedeIntentar("tiempo" .. tostring(id)) then
            local r = respuesta(
                Knit.GetService("RewardService"):claimPlaytimeReward(id))
            task.wait(3)
            local ok = table.find(datosNuevos().claimedPlaytimeRewards, id)
            print("[Minions] Premio de tiempo " .. tostring(id)
                .. (ok and ": reclamado" or ": sin confirmar")
                .. " | servidor: " .. r)
        end
    end
end

local function reclamarPase()
    local Compartido = ReplicatedStorage.Shared
    local Knit = require(ReplicatedStorage.Packages.Knit)
    local datos = delJuego("DataController"):getData()
    local temporada = tostring(require(Compartido.Variables).season)
    local niveles = require(Compartido.List["Season" .. temporada].Tiers)
    local nivel = require(Compartido.Util).seasonUtils.getPassLevel(datos)
    local campo = "season" .. temporada
    local fallidos = 0
    for tier in pairs(niveles) do
        for via = 1, 2 do -- 1 gratis, 2 premium
            if not (corriendo and premiosPase) then return end
            local clave = tostring(via) .. tostring(tier)
            if tier <= nivel and (via == 1 or datos[campo .. "PassPremium"])
                and not datos[campo .. "PassClaimed"][clave]
                and puedeIntentar("pase" .. clave) then
                local r = respuesta(
                    Knit.GetService("SeasonService"):claimTier(tier, via))
                task.wait(3)
                local ok = datosNuevos()[campo .. "PassClaimed"][clave]
                print("[Minions] Pase nivel " .. tostring(tier) .. " vía "
                    .. via .. (ok and ": reclamado" or ": sin confirmar")
                    .. " | servidor: " .. r)
                -- si el servidor no acepta, no insistir con todos
                fallidos = ok and 0 or fallidos + 1
                if fallidos >= 3 then return end
            end
        end
    end
end

task.spawn(function()
    while corriendo do
        if premiosJuego then
            local ok, err = pcall(reclamarTiempo)
            if not ok then warn("[Minions] Premios: " .. tostring(err)) end
        end
        if premiosPase then
            local ok, err = pcall(reclamarPase)
            if not ok then warn("[Minions] Pase: " .. tostring(err)) end
        end
        task.wait(30)
    end
end)

-------------------------------------------------------------------
-- ALDEA: mercado, aventuras, barriles, evolución y edificios
-- Todo pasa por las mismas funciones que usan los menús del juego.
-------------------------------------------------------------------
local vender, aventuras = false, false
local barriles, evolucionar = false, false -- gastan: nunca se guardan
local precioMinimo = 0.5   -- 0 cualquiera, 0.5 medio, 0.75 alto
local guardarMateriales = true
local barrilElegido, limiteBarriles, barrilesAbiertos = 1, 10, 0
local tierMaximo = 2
local monedasGanadas, aventurasReclamadas = 0, 0
local ARCHIVO_AVENTURAS = "rcu_aventuras_" .. tostring(game.PlaceId) .. ".json"
local pendientes = {} -- aventuras reclamadas que falta volver a enviar

local function Knit() return require(ReplicatedStorage.Packages.Knit) end
local function Compartido(...)
    local actual = ReplicatedStorage.Shared
    for _, nombre in ipairs({ ... }) do actual = actual[nombre] end
    return require(actual)
end
local function misDatos() return delJuego("DataController"):getData() end

-- Llama a un servicio del juego (devuelve promesa o valores directos)
local function servicio(nombre, metodo, ...)
    local s = Knit().GetService(nombre)
    local r = table.pack(s[metodo](s, ...))
    if type(r[1]) == "table" and r[1].await then
        local a = table.pack(r[1]:await())
        if not a[1] then return false, tostring(a[2]) end
        return table.unpack(a, 2, a.n)
    end
    return table.unpack(r, 1, r.n)
end

local function cantidad(datos, item)
    local mio = Compartido("Util").itemUtils.getItemFromNameAndClass(
        datos, item:getName(), item:getClass())
    return mio and mio:getAmount() or 0
end

local function clave(item) return item:getClass() .. ":" .. item:getName() end

-- Materiales de edificios sin construir y de la siguiente mejora
local function reservados(datos)
    local lista, edificios = {}, 0
    for id, edificio in pairs(Compartido("List", "Buildings")) do
        if edificio.minionVillage then
            edificios = edificios + 1
            if not datos.buildings[id] then
                for _, item in pairs(edificio.required or {}) do
                    lista[clave(item)] = true
                end
            end
        end
    end
    -- si no se pueden saber los materiales, mejor no vender
    if edificios == 0 then
        error("no encontré los edificios de la aldea; no vendo nada")
    end
    pcall(function()
        for nombre, mejora in pairs(Compartido("List", "Village",
            "VillageUpgrades")) do
            local sig = mejora.upgrades[(datos.villageUpgrades[nombre] or 0) + 1]
            if sig and sig.cost and sig.cost:getName() ~= "villageCoins" then
                lista[clave(sig.cost)] = true
            end
        end
    end)
    return lista
end

-- MERCADO ---------------------------------------------------------
local function venderTodo()
    local datos = misDatos()
    local util = Compartido("Util")
    local ahora = Knit().serverTimeNow
    local guardados = guardarMateriales and reservados(datos) or {}
    local fallos = 0
    for indice, entrada in pairs(Compartido("List", "Village",
        "VillageMarket")) do
        if not (corriendo and vender) then return end
        local item = entrada.item
        local _, posicionPrecio = util.minionVillageUtils
            .getMarketPrice(indice, ahora)
        if not guardados[clave(item)] and posicionPrecio >= precioMinimo
            and cantidad(datos, item) > 0 then
            local ok, extra = servicio("MinionVillageService",
                "sellMarketItem", indice)
            if ok then
                monedasGanadas = monedasGanadas + (tonumber(extra) or 0)
                print("[Minions] Vendido " .. item:getName() .. ": "
                    .. tostring(extra) .. " Village Coins")
                fallos = 0
            else
                warn("[Minions] No se vendió " .. item:getName() .. ": "
                    .. tostring(extra))
                fallos = fallos + 1
                if fallos >= 3 then return end
            end
            task.wait(1.5)
        end
    end
end

-- AVENTURAS -------------------------------------------------------
local function guardarPendientes()
    if not writefile then return end
    pcall(function()
        writefile(ARCHIVO_AVENTURAS, HttpService:JSONEncode(pendientes))
    end)
end

pcall(function()
    if isfile and isfile(ARCHIVO_AVENTURAS) then
        pendientes = HttpService:JSONDecode(readfile(ARCHIVO_AVENTURAS))
    end
end)

local function tiempoRestante(datos, aventura)
    local duraciones = Compartido("List", "PetAdventureDurations")
    local rapidez = Compartido("Util").upgradeUtils
        .getAllUpgradeMultipliers(datos, "adventureSpeed")
    return duraciones[aventura.durationId].duration * (1 - rapidez)
        - (Knit().serverTimeNow - aventura.startedAt)
end

local function atenderAventuras()
    local datos = misDatos()
    local listas = {}
    for id, a in pairs(datos.petAdventures2) do
        if tiempoRestante(datos, a) <= -2 then
            local mascotas = {}
            for k, v in pairs(a.pets) do mascotas[k] = v end
            table.insert(listas,
                { id = id, duracion = a.durationId, mascotas = mascotas })
        end
    end
    for _, a in ipairs(listas) do
        if not (corriendo and aventuras) then return end
        local ok, extra = servicio("PetService", "claimPetAdventure", a.id)
        if ok then
            aventurasReclamadas = aventurasReclamadas + 1
            print("[Minions] Aventura reclamada")
            table.insert(pendientes,
                { duracion = a.duracion, mascotas = a.mascotas, fallos = 0 })
            guardarPendientes()
        else
            warn("[Minions] No se reclamó la aventura: " .. tostring(extra))
        end
        task.wait(3)
    end
    -- reenvía con las mismas mascotas y la misma duración
    for i = #pendientes, 1, -1 do
        if not (corriendo and aventuras) then return end
        local p = pendientes[i]
        local ok, extra = servicio("PetService", "startPetAdventure",
            p.duracion, p.mascotas)
        if ok then
            print("[Minions] Aventura enviada de nuevo")
            table.remove(pendientes, i)
        else
            p.fallos = (p.fallos or 0) + 1
            warn("[Minions] No se pudo enviar la aventura: " .. tostring(extra))
            if p.fallos >= 3 then
                table.remove(pendientes, i)
                avisar("OJO: no pude reenviar una aventura")
            end
        end
        guardarPendientes()
        task.wait(3)
    end
end

-- BARRILES --------------------------------------------------------
local function datosBarril()
    return Compartido("List", "Village", "Barrels")[barrilElegido]
end

local function barrilBloqueado(datos, barril)
    return barril.reqUpgrade ~= nil and Compartido("Util").upgradeUtils
        .getAllUpgradeMultipliers(datos, barril.reqUpgrade) < 1
end

local function monedas(datos)
    local mio = Compartido("Util").itemUtils.getItemFromNameAndClass(
        datos, "villageCoins", "currency")
    return mio and mio:getAmount() or 0
end

local function abrirBarriles()
    local fallos = 0
    while corriendo and barriles do
        local datos = misDatos()
        local barril = datosBarril()
        local motivo
        if barrilesAbiertos >= limiteBarriles then
            motivo = "llegaste al límite de " .. limiteBarriles
        elseif barrilBloqueado(datos, barril) then
            motivo = barril.name .. " está bloqueado"
        elseif monedas(datos) < barril.price then
            motivo = "no alcanzan las Village Coins"
        end
        if not motivo then
            local ok, extra = servicio("MinionVillageService", "openBarrel",
                barrilElegido)
            if ok then
                barrilesAbiertos = barrilesAbiertos + 1
                fallos = 0
            else
                fallos = fallos + 1
                warn("[Minions] Barril: " .. tostring(extra))
                if fallos >= 3 then motivo = "3 errores seguidos" end
            end
        end
        if motivo then
            barriles = false
            print("[Minions] Barriles detenidos: " .. motivo)
        end
        pintar()
        task.wait(3) -- sin prisa, como abrirlos a mano
    end
end

-- EVOLUCIÓN -------------------------------------------------------
local function evolucionarTodo()
    local recetas = Compartido("List", "Village", "MinionEvolutionMachine")
    local fallos = 0
    for tier = 2, tierMaximo do
        for id, receta in pairs(recetas) do
            if not (corriendo and evolucionar) then return end
            if receta.category == "tier" .. tier then
                local datos = misDatos()
                local veces = math.huge
                for _, item in pairs(receta.required) do
                    veces = math.min(veces, math.floor(
                        cantidad(datos, item) / item:getAmount()))
                end
                if veces >= 1 and veces < math.huge then
                    local ok, extra = servicio("MinionVillageService",
                        "evolveMinion", id, veces)
                    if ok then
                        print("[Minions] Evolucionado " .. tostring(id)
                            .. " x" .. veces)
                        fallos = 0
                    else
                        warn("[Minions] Evolución: " .. tostring(extra))
                        fallos = fallos + 1
                        if fallos >= 3 then return end
                    end
                    task.wait(1.5)
                end
            end
        end
    end
end

-- EDIFICIOS -------------------------------------------------------
local function estadoEdificios()
    local datos = misDatos()
    local lista = Compartido("List", "Buildings")
    local hechos, total, disponibles = 0, 0, {}
    for id, e in pairs(lista) do
        if e.minionVillage then
            total = total + 1
            if datos.buildings[id] then
                hechos = hechos + 1
            elseif not e.previousBuilding
                or datos.buildings[e.previousBuilding] then
                local partes, falta = {}, 0
                for _, item in pairs(e.required) do
                    local tengo, pide = cantidad(datos, item), item:getAmount()
                    falta = falta + math.max(0, 1 - tengo / pide)
                    table.insert(partes, string.format("%s %d/%d",
                        item:getName(), math.floor(tengo), math.floor(pide)))
                end
                table.insert(disponibles, { id = id, nombre = e.name,
                    falta = falta, detalle = table.concat(partes, ", ") })
            end
        end
    end
    table.sort(disponibles, function(a, b) return a.falta < b.falta end)
    return hechos, total, disponibles
end

local function informeEdificios()
    local hechos, total, disponibles = estadoEdificios()
    local lineas = { "Edificios: " .. hechos .. "/" .. total }
    pcall(function()
        for _, barril in pairs(Compartido("List", "Village", "Barrels")) do
            if barril.reqUpgrade then
                for _, nivel in pairs(Compartido("List", "Village",
                    "BuildingRewards").normal) do
                    for _, premio in pairs(nivel.rewards) do
                        if premio:getName() == barril.reqUpgrade then
                            table.insert(lineas, barril.name .. " pide "
                                .. nivel.required .. " edificios")
                        end
                    end
                end
            end
        end
    end)
    for _, e in ipairs(disponibles) do
        table.insert(lineas, (e.falta == 0 and "[LISTO] " or "[falta] ")
            .. e.nombre .. ": " .. e.detalle)
    end
    local texto = table.concat(lineas, "\n")
    print("[Minions] " .. texto)
    if setclipboard then pcall(setclipboard, texto) end
    return hechos, total, disponibles
end

-- Abre la ventana del juego para que TÚ confirmes la construcción
local function abrirConstruccion()
    local _, _, disponibles = estadoEdificios()
    local e = disponibles[1]
    if not e then
        warn("[Minions] No hay edificios disponibles")
        return
    end
    local ventanaJuego = jugador.PlayerGui.MainUI.Menus.BuildConfirmFrame
    ventanaJuego:SetAttribute("buildingId", e.id)
    local UI = Knit().GetController("UIController")
    UI:closeAllFrames("BuildConfirmFrame")
    UI:openFrame("BuildConfirmFrame", true)
    print("[Minions] Abierta la construcción de " .. e.nombre)
end

extraResumen = function()
    return string.format(" | vendido %d | aventuras %d",
        math.floor(monedasGanadas), aventurasReclamadas)
end

-------------------------------------------------------------------
-- PLANTAR MINIONS (botón "Place Minion" del juego)
-- MinionVillageService:placeMinion(itemId, x, z) -> ok, mensaje
-- NUNCA recoge minions ya puestos (no se llama a pickUpMinion).
-- Todo gasto/cambio arranca APAGADO y se detiene tras 3 errores.
-------------------------------------------------------------------
local plantar = false      -- automático: nunca se guarda, arranca apagado
local limiteTanda = 50     -- máximo de minions por tanda
local plantados = 0        -- total plantado desde que abrió el script
local resumenPlan = "Sin calcular"
local plantando = false    -- evita dos tandas a la vez
local firmaSinCabida = nil -- si nada cabe y nada cambió, el automático no recalcula
local ERRORES_PLANTAR = 3  -- errores seguidos antes de apagar
local PAUSA_PLANTAR = 0.6  -- segundos entre minion y minion

-- TIPOS QUE QUIERES PLANTAR PRIMERO (antes que el orden por tier).
-- Ejemplo: { "minionWizard1", "minionGardener1" }. Vacío = solo por tier.
local PRIORIDAD_TIPOS = {}

-- Recoger minions ya puestos (pickUpMinion). Nunca automático ni guardado.
local tierRecoger = 1      -- recoge solo minions de este tier o menos
local limiteRecoger = 10   -- máximo por tanda
local confirmaHasta = 0    -- os.clock() hasta el que vale el "toca de nuevo"

local function parcela()
    return CollectionService:GetTagged("MinionVillagePlot")[1]
end

-- "minionMechanic3" -> 3 (mayor número = mayor tier)
local function tierDe(nm)
    return tonumber(tostring(nm):match("(%d+)$")) or 0
end

local function contarPuestos(datos)
    local n = 0
    for _ in pairs(datos.minionVillagePlaced or {}) do n = n + 1 end
    return n
end

-- Capacidad máxima de la aldea (nil si no se pudo calcular)
local function capacidadAldea(datos)
    local ok, v = pcall(function()
        return Compartido("Values", "MinionCapacity")(nil, datos)
    end)
    if ok and tonumber(v) then return tonumber(v) end
    return nil
end

-- Tamaño de un minion en casillas: devuelve ancho, alto (o nil, motivo)
local function tamanoDe(U, nm)
    local ok, a, b = pcall(U.getSize, nm)
    if not ok then return nil, "getSize falló: " .. tostring(a) end
    if type(a) == "number" then
        return a, (type(b) == "number" and b or a)
    end
    return nil, "getSize(" .. tostring(nm) .. ") devolvió " .. typeof(a)
        .. " y no sé leerlo: dime qué devuelve"
end

-- Minions del inventario: { id, nm, n, tier, w, h }, mayor tier primero
local function gruposInventario(datos, U)
    local grupos, total = {}, 0
    for id, it in pairs((datos.inventory or {}).minion or {}) do
        local n = tonumber(it.am) or 1
        if it.nm and n > 0 then
            local w, h = tamanoDe(U, it.nm)
            if not w then return nil, h end
            total = total + n
            table.insert(grupos, { id = id, nm = it.nm, n = n,
                tier = tierDe(it.nm), w = w, h = h })
        end
    end
    local function prioridadDe(nm)
        for i, n in ipairs(PRIORIDAD_TIPOS) do
            if n == nm then return i end
        end
        return math.huge
    end
    table.sort(grupos, function(a, b)
        local pa, pb = prioridadDe(a.nm), prioridadDe(b.nm)
        if pa ~= pb then return pa < pb end
        if a.tier ~= b.tier then return a.tier > b.tier end
        if a.w * a.h ~= b.w * b.h then return a.w * a.h > b.w * b.h end
        return a.nm < b.nm
    end)
    return grupos, total
end

-- Calcula dónde irían TODOS los minions del inventario (filas sin huecos,
-- primero los de mayor tier). Usa canPlace del juego sobre una copia
-- virtual de lo ya colocado: no toca nada del servidor.
local function calcularPlan(datos, grupos)
    local plot = parcela()
    if not plot then return nil, "no encuentro la parcela (MinionVillagePlot)" end
    local U = Compartido("Util").minionVillageUtils
    local GRID = tonumber(U.gridSize) or 80
    local puestos = {}
    for k, v in pairs(datos.minionVillagePlaced or {}) do puestos[k] = v end
    local virtual = setmetatable({ minionVillagePlaced = puestos },
        { __index = datos })
    local cursor, plan, llamadas = {}, {}, 0
    for _, g in ipairs(grupos) do
        local maxX, maxZ = GRID - g.w, GRID - g.h
        -- si algo no cupo antes, no cabe después: el cursor solo avanza
        local c = cursor[g.nm] or { x = 0, z = 0 }
        cursor[g.nm] = c
        for _ = 1, g.n do
            local hallado = false
            while c.z <= maxZ and not hallado do
                while c.x <= maxX do
                    llamadas = llamadas + 1
                    if llamadas % 300 == 0 then task.wait() end -- no congelar
                    local ok, puede = pcall(U.canPlace, virtual, plot,
                        g.nm, c.x, c.z)
                    if not ok then
                        return nil, "canPlace falló: " .. tostring(puede)
                    end
                    if puede then hallado = true break end
                    c.x = c.x + 1
                end
                if not hallado then c.x = 0 c.z = c.z + 1 end
            end
            if not hallado then break end -- este tipo ya no cabe más
            puestos["v" .. (#plan + 1)] = { x = c.x, z = c.z, nm = g.nm }
            table.insert(plan, { id = g.id, nm = g.nm, x = c.x, z = c.z })
        end
    end
    return plan
end

-- Datos rápidos: capacidad, puestos, libres y minions en el inventario
local function situacion()
    local datos = misDatos()
    local U = Compartido("Util").minionVillageUtils
    local grupos, total = gruposInventario(datos, U)
    if not grupos then return nil, total end
    local cap, ya = capacidadAldea(datos), contarPuestos(datos)
    return { datos = datos, grupos = grupos, total = total, cap = cap,
        ya = ya, libres = cap and math.max(cap - ya, 0) or nil }
end

-- "Ver cuántos caben": solo calcula y muestra, no planta nada
local function verPlan()
    local s, err = situacion()
    if not s then
        resumenPlan = "Error: " .. tostring(err)
        warn("[Minions] Plantar: " .. tostring(err))
        return
    end
    resumenPlan = "Calculando..."
    pintar()
    local plan, motivo = calcularPlan(s.datos, s.grupos)
    if not plan then
        resumenPlan = "Error: " .. tostring(motivo)
        warn("[Minions] Plantar: " .. tostring(motivo))
        return
    end
    local usar = math.min(#plan, s.libres or #plan)
    local lineas = {
        string.format("Aldea: %d puestos, capacidad %s, libres %s",
            s.ya, tostring(s.cap or "?"), tostring(s.libres or "?")),
        string.format("Inventario: %d minions. Caben por espacio: %d. "
            .. "Se plantarían (capacidad): %d", s.total, #plan, usar),
    }
    local porTipo = {}
    for i = 1, usar do
        porTipo[plan[i].nm] = (porTipo[plan[i].nm] or 0) + 1
    end
    for _, g in ipairs(s.grupos) do
        table.insert(lineas, string.format("  %s (tier %d, tamaño %dx%d): "
            .. "tengo %d, se plantan %d", g.nm, g.tier, g.w, g.h, g.n,
            porTipo[g.nm] or 0))
    end
    for i = 1, math.min(usar, 5) do
        table.insert(lineas, string.format("  #%d %s en x=%d z=%d",
            i, plan[i].nm, plan[i].x, plan[i].z))
    end
    local texto = table.concat(lineas, "\n")
    print("[Minions] Plan de plantado:\n" .. texto)
    if setclipboard then pcall(setclipboard, texto) end
    resumenPlan = string.format("Caben %d de %d. Cap. libre: %s. Se plantan %d",
        #plan, s.total, tostring(s.libres or "?"), usar)
end

-- Planta de verdad. maximo = tope de la tanda; esAuto = viene del automático
local function plantarTanda(maximo, esAuto)
    if plantando then return end
    plantando = true
    local ok, err = pcall(function()
        local s, motivo = situacion()
        if not s then error(motivo, 0) end
        if s.total == 0 then resumenPlan = "No hay minions en el inventario" return end
        if s.libres and s.libres <= 0 then
            resumenPlan = "Aldea llena (" .. s.ya .. "/" .. tostring(s.cap) .. ")"
            return
        end
        local firma = s.total .. "/" .. s.ya
        if esAuto and firma == firmaSinCabida then return end -- nada cambió
        local plan, m2 = calcularPlan(s.datos, s.grupos)
        if not plan then error(m2, 0) end
        local usar = math.min(#plan, s.libres or #plan, maximo)
        if usar <= 0 then
            firmaSinCabida = firma
            resumenPlan = "No cabe ningún minion más"
            return
        end
        firmaSinCabida = nil
        local hechos, fallos = 0, 0
        for i = 1, usar do
            if not corriendo or (esAuto and not plantar) then break end
            local e = plan[i]
            local okP, okS, extra = pcall(servicio, "MinionVillageService",
                "placeMinion", e.id, e.x, e.z)
            if okP and okS == true then
                hechos, fallos = hechos + 1, 0
                plantados = plantados + 1
                resumenPlan = "Plantando " .. hechos .. "/" .. usar
            else
                fallos = fallos + 1
                local msg = okP and tostring(extra) or tostring(okS)
                warn(string.format("[Minions] placeMinion %s x=%d z=%d: %s",
                    e.nm, e.x, e.z, msg))
                resumenPlan = "Error: " .. msg
                if fallos >= ERRORES_PLANTAR then
                    if esAuto then plantar = false end
                    resumenPlan = "Detenido por " .. fallos
                        .. " errores. Último: " .. msg
                    break
                end
            end
            pintar()
            task.wait(PAUSA_PLANTAR)
        end
        if fallos < ERRORES_PLANTAR then
            resumenPlan = "Tanda lista: " .. hechos .. " plantados"
        end
    end)
    plantando = false
    if not ok then
        resumenPlan = "Error: " .. tostring(err)
        warn("[Minions] Plantar: " .. tostring(err))
        if esAuto then plantar = false end
    end
end

-------------------------------------------------------------------
-- RECOGER MINIONS PUESTOS (botón "Pick Up" del juego)
-- MinionVillageService:pickUpMinion(idColocado) -> ok, mensaje
-- Solo a mano, con confirmación, con límite y tier máximo.
-- Empieza por los de menor tier y, entre iguales, por los más nuevos.
-------------------------------------------------------------------
local function listaRecoger(datos, tierMax)
    local lista = {}
    for id, m in pairs(datos.minionVillagePlaced or {}) do
        local t = tierDe(m.nm)
        if t <= tierMax then
            table.insert(lista, { id = id, nm = m.nm, tier = t,
                since = tonumber(m.since) or 0 })
        end
    end
    table.sort(lista, function(a, b)
        if a.tier ~= b.tier then return a.tier < b.tier end
        if a.since ~= b.since then return a.since > b.since end
        return tostring(a.id) < tostring(b.id)
    end)
    return lista
end

local function recogerTanda(maximo)
    if plantando then return end
    if plantar then
        resumenPlan = "Apaga 'Plantar automático' antes de recoger"
        return
    end
    plantando = true
    local ok, err = pcall(function()
        local datos = misDatos()
        local lista = listaRecoger(datos, tierRecoger)
        local usar = math.min(#lista, maximo)
        if usar <= 0 then
            resumenPlan = "No hay minions de tier " .. tierRecoger .. " o menos"
            return
        end
        local hechos, fallos = 0, 0
        for i = 1, usar do
            if not corriendo then break end
            local e = lista[i]
            local okP, okS, extra = pcall(servicio, "MinionVillageService",
                "pickUpMinion", e.id)
            -- v13: solo cuenta como éxito un true; false/nil = fallo
            if okP and okS == true then
                hechos, fallos = hechos + 1, 0
                resumenPlan = "Recogiendo " .. hechos .. "/" .. usar
            else
                fallos = fallos + 1
                local msg = okP and (tostring(okS) .. ": " .. tostring(extra))
                    or tostring(okS)
                warn(string.format("[Minions] pickUpMinion %s (%s): %s",
                    e.nm, tostring(e.id), msg))
                resumenPlan = "Error: " .. msg
                if fallos >= ERRORES_PLANTAR then
                    resumenPlan = "Detenido por " .. fallos
                        .. " errores. Último: " .. msg
                    break
                end
            end
            pintar()
            task.wait(PAUSA_PLANTAR)
        end
        if fallos < ERRORES_PLANTAR then
            resumenPlan = "Recogidos: " .. hechos
                .. ". Ahora usa 'Plantar una tanda'"
        end
    end)
    plantando = false
    if not ok then
        resumenPlan = "Error: " .. tostring(err)
        warn("[Minions] Recoger: " .. tostring(err))
    end
end

-- Primer toque: avisa cuántos. Segundo toque (8 s): recoge.
local function pedirRecoger()
    if os.clock() < confirmaHasta then
        confirmaHasta = 0
        task.spawn(function() recogerTanda(limiteRecoger) end)
        return
    end
    local lista = listaRecoger(misDatos(), tierRecoger)
    local n = math.min(#lista, limiteRecoger)
    if n <= 0 then
        resumenPlan = "No hay minions de tier " .. tierRecoger .. " o menos"
        return
    end
    confirmaHasta = os.clock() + 8
    resumenPlan = "Se recogerán " .. n .. " (tier <= " .. tierRecoger
        .. "). Toca de nuevo en 8 s para confirmar"
end

-------------------------------------------------------------------
-- DIAGNÓSTICO DE MATERIALES (¿por qué salen en 0?)
-- Compara lo que vende el mercado con lo que piden edificios/mejoras.
-------------------------------------------------------------------
local function diagnosticoMateriales()
    local datos = misDatos()
    local lineas = { "guardarMateriales=" .. tostring(guardarMateriales)
        .. "  vender=" .. tostring(vender) }
    local okR, res = pcall(reservados, datos)
    local guardados = okR and res or {}
    if not okR then
        table.insert(lineas, "reservados() falló: " .. tostring(res))
    end
    local nGuardados = 0
    for _ in pairs(guardados) do nGuardados = nGuardados + 1 end
    table.insert(lineas, "Claves protegidas (edificios + mejoras): " .. nGuardados)
    local enMercado = {}
    for indice, entrada in pairs(Compartido("List", "Village", "VillageMarket")) do
        pcall(function()
            local item = entrada.item
            local k = clave(item)
            enMercado[k] = true
            table.insert(lineas, string.format("[%s] %s  tengo: %s  protegido: %s",
                tostring(indice), k, tostring(cantidad(datos, item)),
                tostring(guardados[k] == true)))
        end)
    end
    for k in pairs(guardados) do
        if not enMercado[k] then
            table.insert(lineas, "Piden los edificios pero NO se vende: " .. k)
        end
    end
    local texto = table.concat(lineas, "\n")
    print("[Minions] Diagnóstico de materiales:\n" .. texto)
    if setclipboard then pcall(setclipboard, texto) end
end

-------------------------------------------------------------------
-- v13: DIAGNÓSTICOS (captura de "Pick Up" + lista de huevos)
-- Solo leen e imprimen: no cambian nada del juego, salvo el wrapper
-- temporal de pickUpMinion durante la captura (se restaura solo).
-- Todo va dentro de la tabla D13 (límite de 200 locals).
-------------------------------------------------------------------
local D13 = { captura = false, buscando = false }

-- Campos que suelen contener el precio / la zona (solo para PRESENTAR)
D13.PRECIO = { "price", "cost", "precio", "click", "require" }
D13.ZONA = { "zone", "area", "world", "island", "location", "region",
    "map", "pos", "cframe", "unlock" }

function D13.corto(s, n)
    s = tostring(s)
    return #s > n and (s:sub(1, n) .. "...") or s
end

-- Pasa cualquier valor a texto tipo JSON sin fallar (Vector3, Instance,
-- funciones, ciclos). prof = niveles máximos de tablas.
function D13.volcar(v, prof, visto)
    prof = prof or 3
    local t = typeof(v)
    if t == "string" then
        return '"' .. (v:gsub('"', "'"):gsub("%c", " ")) .. '"'
    elseif t == "number" or t == "boolean" or t == "nil" then
        return tostring(v)
    elseif t == "Instance" then
        local ok, n = pcall(function() return v:GetFullName() end)
        return "<" .. (ok and n or "Instance") .. ">"
    elseif t ~= "table" then
        return "<" .. t .. ":" .. tostring(v) .. ">"
    end
    visto = visto or {}
    if visto[v] then return "<ciclo>" end
    if prof <= 0 then return "{...}" end
    visto[v] = true
    local partes = {}
    local largo = #v
    local total = 0
    for _ in pairs(v) do total = total + 1 end
    if total == largo then -- lista
        for i = 1, math.min(largo, 40) do
            partes[i] = D13.volcar(v[i], prof - 1, visto)
        end
        if largo > 40 then partes[#partes + 1] = "...(+" .. (largo - 40) .. ")" end
        visto[v] = nil
        return "[" .. table.concat(partes, ",") .. "]"
    end
    local claves = {}
    for k in pairs(v) do claves[#claves + 1] = k end
    table.sort(claves, function(a, b) return tostring(a) < tostring(b) end)
    for i, k in ipairs(claves) do
        if i > 40 then
            partes[#partes + 1] = "...(+" .. (#claves - 40) .. ")"
            break
        end
        partes[#partes + 1] = '"' .. tostring(k) .. '":'
            .. D13.volcar(v[k], prof - 1, visto)
    end
    visto[v] = nil
    return "{" .. table.concat(partes, ",") .. "}"
end

-- Imprime líneas (cediendo de vez en cuando) y copia todo al portapapeles
function D13.salida(lineas)
    local texto = table.concat(lineas, "\n")
    if setclipboard then pcall(setclipboard, texto) end
    for i, s in ipairs(lineas) do
        print("[Minions] " .. s)
        if i % 20 == 0 then task.wait() end
    end
end

-------------------------------------------------------------------
-- TAREA 1b: una entrada COMPLETA de minionVillagePlaced en JSON
-------------------------------------------------------------------
function D13.verPuesto()
    local datos = misDatos()
    local L = {}
    -- claves de los datos que mencionan "minion" (para ver dónde está cada cosa)
    local otras = {}
    for k, v in pairs(datos) do
        if tostring(k):lower():find("minion", 1, true) then
            local n = 0
            if type(v) == "table" then for _ in pairs(v) do n = n + 1 end end
            otras[#otras + 1] = string.format("%s (%s%s)", tostring(k),
                typeof(v), type(v) == "table" and (" x" .. n) or "")
        end
    end
    table.sort(otras)
    L[#L + 1] = "Claves de los datos con 'minion': " .. table.concat(otras, ", ")
    local puestos = datos.minionVillagePlaced
    if type(puestos) ~= "table" then
        L[#L + 1] = "minionVillagePlaced no es tabla: " .. typeof(puestos)
        D13.salida(L)
        return
    end
    -- primera entrada con el mismo orden que usa "recoger"
    local id = (listaRecoger(datos, 99)[1] or {}).id
    if id == nil then id = next(puestos) end
    if id == nil then
        L[#L + 1] = "No hay minions puestos"
        D13.salida(L)
        return
    end
    local entrada = puestos[id]
    L[#L + 1] = string.format("Clave: %s | tipo=%s | largo=%d",
        tostring(id), typeof(id), #tostring(id))
    local ok, js = pcall(function() return HttpService:JSONEncode(entrada) end)
    if ok then
        L[#L + 1] = "Entrada (JSON): " .. js
    else
        L[#L + 1] = "Entrada (volcado propio, JSON falló): "
            .. D13.volcar(entrada, 5)
    end
    D13.salida(L)
    resumenPlan = "Entrada copiada (mira /console)"
end

-------------------------------------------------------------------
-- TAREA 1c: capturar los argumentos del "Pick Up" nativo (ventana de s)
-- 1) Wrapper temporal de MinionVillageService.pickUpMinion (imprime
--    TODOS los argumentos con su tipo y llama al original).
-- 2) Opcional: hook de __namecall solo para InvokeServer/FireServer,
--    máx. 2 registros por remoto. El hook solo ENCOLA; no hace llamadas
--    con ":" dentro (podría estropear getnamecallmethod).
-- Al terminar se restaura todo.
-------------------------------------------------------------------
function D13.capturarPickUp(segundos)
    if D13.captura then return end
    D13.captura = true
    segundos = segundos or 25
    local regs, cola, conteo = {}, {}, {}
    local activo = true
    local svc, previo, wrapperPuesto = nil, nil, false
    local viejo = nil

    local function anotar(texto, marcado)
        regs[#regs + 1] = { texto = texto, marcado = marcado }
        print("[Minions] CAPTURA " .. (marcado and "[!] " or "") .. texto)
    end

    local function describir(a)
        local partes = {}
        for i = 1, a.n do
            local v = a[i]
            partes[i] = string.format("arg%d [%s] %s", i, typeof(v),
                (svc ~= nil and v == svc) and "(el servicio: self)"
                    or D13.corto(D13.volcar(v, 3), 200))
        end
        if a.n == 0 then return "(sin argumentos)" end
        return table.concat(partes, " | ")
    end

    -- procesa lo que dejó el hook (fuera del hook)
    local function vaciarCola()
        while #cola > 0 do
            local c = table.remove(cola, 1)
            pcall(function()
                local texto = string.format("%s:%s(%s)",
                    c.remoto:GetFullName(), c.metodo, describir(c.args))
                local bajo = texto:lower()
                anotar(texto, bajo:find("minion", 1, true) ~= nil
                    or bajo:find("pickup", 1, true) ~= nil)
            end)
        end
    end

    local function limpiar()
        activo = false
        if wrapperPuesto then
            pcall(function() svc.pickUpMinion = previo end) -- nil = vuelve al original
        end
        if viejo then
            local ok, err = pcall(hookmetamethod, game, "__namecall", viejo)
            if not ok then
                warn("[Minions] No pude restaurar el hook (queda pasivo): "
                    .. tostring(err))
            end
        end
    end

    local ok, err = pcall(function()
        -- 1) wrapper de pickUpMinion
        local okW, errW = pcall(function()
            svc = Knit().GetService("MinionVillageService")
            local original = svc.pickUpMinion
            if type(original) ~= "function" then
                error("pickUpMinion es " .. typeof(original))
            end
            previo = rawget(svc, "pickUpMinion")
            svc.pickUpMinion = function(...)
                local a = table.pack(...)
                pcall(function() anotar("pickUpMinion: " .. describir(a), true) end)
                return original(...)
            end
            wrapperPuesto = true
        end)
        print("[Minions] Wrapper pickUpMinion: "
            .. (okW and "puesto" or ("NO puesto: " .. tostring(errW))))

        -- 2) hook de __namecall (solo InvokeServer / FireServer)
        local okH, errH = pcall(function()
            if not (hookmetamethod and getnamecallmethod) then
                error("el ejecutor no tiene hookmetamethod/getnamecallmethod")
            end
            local envolver = newcclosure or function(f) return f end
            viejo = hookmetamethod(game, "__namecall", envolver(function(self, ...)
                if activo then
                    local metodo = getnamecallmethod()
                    if (metodo == "InvokeServer" or metodo == "FireServer")
                        and not (checkcaller and checkcaller()) then
                        local n = (conteo[self] or 0) + 1
                        conteo[self] = n
                        if n <= 2 then
                            cola[#cola + 1] = { remoto = self, metodo = metodo,
                                args = table.pack(...) }
                        end
                    end
                end
                return viejo(self, ...)
            end))
        end)
        print("[Minions] Hook __namecall: "
            .. (okH and "puesto" or ("NO puesto: " .. tostring(errH))))

        -- ventana de captura
        for restante = segundos, 1, -1 do
            if not corriendo then break end
            resumenPlan = "Capturando: quedan " .. restante
                .. " s. Pulsa Pick Up del juego sobre UN minion"
            pintar()
            task.wait(1)
            vaciarCola()
        end
    end)
    limpiar()
    pcall(vaciarCola)
    if not ok then warn("[Minions] Captura: " .. tostring(err)) end

    -- resultado: primero lo marcado (minion / pickup), luego lo demás
    local L, otros = { "CAPTURA Pick Up: " .. #regs .. " registros" }, {}
    for _, r in ipairs(regs) do
        if r.marcado then L[#L + 1] = "[!] " .. r.texto
        else otros[#otros + 1] = "    " .. r.texto end
    end
    if #L == 1 then
        L[#L + 1] = "Nada marcado: el juego no pasó por el wrapper ni por un"
            .. " remoto con 'minion' en el nombre"
    end
    for i = 1, math.min(#otros, 40) do L[#L + 1] = otros[i] end
    D13.salida(L)
    resumenPlan = "Captura lista: " .. #regs .. " registros (copiado)"
    D13.captura = false
end

-------------------------------------------------------------------
-- TAREA 2a: DIAGNÓSTICO DE HUEVOS (solo lee y lista)
-- Lee Shared.List.Pets.Eggs, lista por precio de
-- MAYOR a MENOR y las posiciones de los modelos con tag "Egg".
-------------------------------------------------------------------
function D13.numero(v)
    if type(v) == "number" then return v end
    if type(v) == "string" then return tonumber(v) end
    if type(v) == "table" then
        for _, k in ipairs({ "am", "amount", "value", "Value", "Amount" }) do
            if type(v[k]) == "number" then return v[k] end
        end
    end
    return nil
end

-- Busca registros con un campo tipo "precio" (recursivo, poca profundidad)
function D13.buscarHuevos(tbl, ruta, prof, salida, modulo)
    for k, v in pairs(tbl) do
        if type(v) == "table" then
            local campo
            for _, p in ipairs(D13.PRECIO) do
                for nombre in pairs(v) do
                    if not campo and type(nombre) == "string"
                        and nombre:lower():find(p, 1, true) then
                        campo = nombre
                    end
                end
                if campo then break end
            end
            if campo then
                salida[#salida + 1] = { clave = tostring(k), ruta = ruta,
                    reg = v, campo = campo, modulo = modulo }
            elseif prof > 0 then
                D13.buscarHuevos(v, ruta .. tostring(k) .. "/", prof - 1,
                    salida, modulo)
            end
        end
    end
end

-- Ruta y posición de una instancia (si tiene)
function D13.donde(o)
    local ok, txt = pcall(function()
        local pos
        if o:IsA("Model") then pos = o:GetPivot().Position
        elseif o:IsA("BasePart") then pos = o.Position
        else
            local p = o:FindFirstChildWhichIsA("BasePart", true)
            pos = p and p.Position
        end
        return string.format("%s (%s) pos=%s", o:GetFullName(), o.ClassName,
            pos and string.format("(%.1f, %.1f, %.1f)", pos.X, pos.Y, pos.Z)
                or "?")
    end)
    return ok and txt or ("<error: " .. tostring(txt) .. ">")
end

-- Posición de una instancia (Vector3 o nil)
function D13.posDe(o)
    local ok, p = pcall(function()
        if o:IsA("Model") then return o:GetPivot().Position end
        if o:IsA("BasePart") then return o.Position end
        local b = o:FindFirstChildWhichIsA("BasePart", true)
        return b and b.Position
    end)
    return ok and p or nil
end

-- Aridad de una función (nº de parámetros) si el ejecutor deja verla
function D13.aridad(f)
    local info = debug and debug.info
    if not info then return "?" end
    local ok, n, vararg = pcall(info, f, "a")
    if not ok then return "?" end
    return tostring(n) .. (vararg and "+..." or "")
end

function D13.diagHuevos()
    if D13.buscando then return end
    D13.buscando = true
    local L, filas = {}, {}
    local function add(s) L[#L + 1] = s end
    local ok, err = pcall(function()
        -- 0) EggController: aridad y getters sin argumentos (solo leen)
        local E = delJuego("EggController")
        if E then
            local nombres = { "getCurrentEgg", "getClosestEgg", "getEggModel",
                "getLuckyEggPosition", "getOpenParams", "canStartHatching",
                "teleportToEgg", "openEgg" }
            for _, n in ipairs(nombres) do
                if type(E[n]) == "function" then
                    add(string.format("EggController.%s: params=%s", n,
                        D13.aridad(E[n])))
                end
            end
            for _, n in ipairs({ "getCurrentEgg", "getClosestEgg",
                "getLuckyEggPosition", "getOpenParams", "canStartHatching" }) do
                if type(E[n]) == "function" and D13.aridad(E[n]) == "1" then
                    local okC, r = pcall(E[n], E)
                    add(string.format("PRUEBA %s() -> %s", n, okC
                        and D13.corto(D13.volcar(r, 2), 200)
                        or ("error: " .. tostring(r))))
                end
            end
        end
        local _, raiz = personaje()
        if raiz then
            local p = raiz.Position
            add(string.format("Mi posición: (%.1f, %.1f, %.1f)", p.X, p.Y, p.Z))
        end

        -- 1) lista de huevos del juego: Shared.List.Pets.Eggs
        local mod = require(ReplicatedStorage.Shared.List.Pets.Eggs)
        if type(mod) ~= "table" then
            add("Pets.Eggs devuelve " .. typeof(mod))
            return
        end
        local claves, total = {}, 0
        for k in pairs(mod) do total = total + 1 claves[#claves + 1] = tostring(k) end
        table.sort(claves)
        add("Pets.Eggs: " .. total .. " entradas de primer nivel. Claves: "
            .. D13.corto(table.concat(claves, ", "), 900))
        D13.buscarHuevos(mod, "", 2, filas, "Pets.Eggs")
        if #filas == 0 then
            -- no reconocí campos de precio: enseñar la forma de 3 entradas
            for i = 1, math.min(#claves, 3) do
                add("Forma [" .. claves[i] .. "]: "
                    .. D13.corto(D13.volcar(mod[claves[i]], 3), 700))
            end
        end

        -- 2) ordenar por precio, de MAYOR a MENOR (sin número = al final)
        local precios = {}
        for _, f in ipairs(filas) do
            f.precio = D13.numero(f.reg[f.campo])
            f.nm = f.reg.nm or f.reg.name or f.reg.Name or f.reg.displayName
            precios[f.clave] = f.precio
            precios[f.clave:lower()] = f.precio
        end
        table.sort(filas, function(a, b)
            if (a.precio ~= nil) ~= (b.precio ~= nil) then return a.precio ~= nil end
            if a.precio ~= b.precio then return a.precio > b.precio end
            return a.clave < b.clave
        end)
        local conNumero = 0
        for _, f in ipairs(filas) do if f.precio then conNumero = conNumero + 1 end end
        add(string.format("HUEVOS (mayor precio primero): %d | con precio numérico: %d",
            #filas, conNumero))
        for i, f in ipairs(filas) do
            local extra = {}
            for campo, valor in pairs(f.reg) do
                if type(campo) == "string" then
                    local bajo = campo:lower()
                    for _, z in ipairs(D13.ZONA) do
                        if bajo:find(z, 1, true) then
                            extra[#extra + 1] = campo .. "="
                                .. D13.corto(D13.volcar(valor, 2), 70)
                            break
                        end
                    end
                end
            end
            table.sort(extra)
            add(string.format("%d. id=%s | nm=%s | precio=%s (%s=%s) | zona/pos: %s",
                i, f.clave, tostring(f.nm), tostring(f.precio), f.campo,
                D13.corto(D13.volcar(f.reg[f.campo], 2), 60),
                #extra > 0 and table.concat(extra, "; ") or "(el registro no trae)"))
        end
        if filas[1] then
            add("ENTRADA COMPLETA del primero: "
                .. D13.corto(D13.volcar(filas[1].reg, 4), 1500))
        end

        -- 3) PRUEBA de solo lectura: EggUtils.getEggCost con 3 formas de
        --    argumentos, para los 2 primeros huevos (para ver qué devuelve)
        pcall(function()
            local U = require(ReplicatedStorage.Shared.Util.EggUtils)
            for _, n in ipairs({ "getEggCost", "getBestEgg", "getCurrency" }) do
                if type(U[n]) == "function" then
                    add("EggUtils." .. n .. ": params=" .. D13.aridad(U[n]))
                end
            end
            if type(U.getEggCost) ~= "function" then return end
            local datos = misDatos()
            for i = 1, math.min(#filas, 2) do
                local f = filas[i]
                local formas = {
                    { "(clave)", f.clave }, { "(registro)", f.reg },
                    { "(datos, clave)", datos, f.clave },
                }
                for _, fm in ipairs(formas) do
                    local okC, r = pcall(U.getEggCost, table.unpack(fm, 2))
                    add(string.format("PRUEBA getEggCost%s [%s] -> %s", fm[1],
                        f.clave, okC and D13.corto(D13.volcar(r, 2), 120)
                            or ("error: " .. D13.corto(tostring(r), 100))))
                end
            end
        end)

        -- 4) huevos del mundo (tag "Egg") con precio si coincide el nombre
        local mundo = {}
        for _, o in ipairs(CollectionService:GetTagged("Egg")) do
            local rel = (o:GetFullName():gsub("^Workspace%.Game%.Maps%.", ""))
            local p = D13.posDe(o)
            local attrs = {}
            pcall(function() attrs = o:GetAttributes() end)
            mundo[#mundo + 1] = { nombre = o.Name, rel = rel, pos = p,
                precio = precios[o.Name] or precios[o.Name:lower()],
                attrs = next(attrs) and D13.corto(D13.volcar(attrs, 2), 120) or "-" }
        end
        table.sort(mundo, function(a, b)
            if (a.precio ~= nil) ~= (b.precio ~= nil) then return a.precio ~= nil end
            if a.precio ~= b.precio then return a.precio > b.precio end
            return a.rel < b.rel
        end)
        add("MUNDO: " .. #mundo .. " modelos con tag 'Egg' (precio si el nombre"
            .. " coincide con la lista)")
        for i, m in ipairs(mundo) do
            add(string.format("%d. %s | precio=%s | pos=%s | attrs=%s", i, m.rel,
                tostring(m.precio), m.pos and string.format("(%.1f, %.1f, %.1f)",
                    m.pos.X, m.pos.Y, m.pos.Z) or "?", m.attrs))
        end
        for _, o in ipairs(CollectionService:GetTagged("bestEgg")) do
            add("Tag 'bestEgg': " .. D13.donde(o))
        end
    end)
    if not ok then add("ERROR: " .. tostring(err)) end
    D13.salida(L)
    aviso = "Huevos: " .. #filas .. " (copiado al portapapeles)"
    pintar()
    D13.buscando = false
end

-------------------------------------------------------------------
-- v14: RECOGER TODO + AUTO TODOS LOS HUEVOS
-- Todo dentro de la tabla V14 (el script ya tiene muchos locals).
-------------------------------------------------------------------
local V14 = {
    recogiendo = false, confirma = 0, estadoR = "",
    huevos = false, gen = 0, estadoH = "", segundos = 30,
    puntos = {}, excluidos = {}, abiertos = {},
    ARCHIVO = "rcu_todos_huevos_" .. tostring(game.PlaceId) .. ".json",
}

-- RECOGER TODO ----------------------------------------------------
function V14.puesto(id)
    local p = misDatos().minionVillagePlaced
    return p ~= nil and p[id] ~= nil
end

function V14.recogerTodo()
    if plantando then V14.estadoR = "Hay otra tanda en curso" return end
    plantar = false -- si no, volvería a plantar lo recogido
    plantando, V14.recogiendo = true, true
    local errores, hechos, inicial = {}, 0, 0
    local ok, err = pcall(function()
        inicial = contarPuestos(misDatos())
        local pausa, seguidos = PAUSA_PLANTAR, 0
        for pasada = 1, 5 do
            local lista = listaRecoger(misDatos(), math.huge)
            if #lista == 0 then return end
            local antes = hechos
            for i, e in ipairs(lista) do
                if not (corriendo and V14.recogiendo) then return end
                local okP, okS, extra = pcall(servicio, "MinionVillageService",
                    "pickUpMinion", e.id)
                task.wait(pausa)
                -- éxito: el servidor dice true o el minion ya no está
                if (okP and okS == true) or not V14.puesto(e.id) then
                    hechos, seguidos = hechos + 1, 0
                    pausa = math.max(PAUSA_PLANTAR, pausa - 0.1)
                else
                    seguidos = seguidos + 1
                    pausa = math.min(3, pausa + 0.4) -- por si va muy rápido
                    local msg = okP and (tostring(okS) .. ": " .. tostring(extra))
                        or tostring(okS)
                    errores[msg] = (errores[msg] or 0) + 1
                    if seguidos >= 30 then return end
                end
                V14.estadoR = "P" .. pasada .. " " .. i .. "/" .. #lista
                pintar()
            end
            if hechos == antes then return end -- pasada sin avance
            task.wait(2)
        end
    end)
    plantando, V14.recogiendo = false, false
    local quedan = "?"
    pcall(function() quedan = contarPuestos(misDatos()) end)
    local L = { string.format("RECOGER TODO: habia=%d recogidos=%d quedan=%s",
        inicial, hechos, tostring(quedan)) }
    for msg, n in pairs(errores) do L[#L + 1] = n .. "x " .. msg end
    if not ok then L[#L + 1] = "ERROR: " .. tostring(err) end
    V14.estadoR = "Listo " .. hechos .. ", quedan " .. tostring(quedan)
    resumenPlan = V14.estadoR .. " (informe copiado)"
    D13.salida(L)
    pintar()
end

function V14.tocarRecoger()
    if V14.recogiendo then V14.recogiendo = false return end
    if os.clock() < V14.confirma then
        V14.confirma = 0
        task.spawn(V14.recogerTodo)
    else
        V14.confirma = os.clock() + 8
        task.delay(8.2, pintar)
    end
end

-- TODOS LOS HUEVOS ------------------------------------------------
function V14.guardar()
    if not writefile then return end
    pcall(function()
        writefile(V14.ARCHIVO, HttpService:JSONEncode({
            puntos = V14.puntos, excluidos = V14.excluidos,
            segundos = V14.segundos }))
    end)
end

pcall(function()
    if isfile and isfile(V14.ARCHIVO) then
        local d = HttpService:JSONDecode(readfile(V14.ARCHIVO))
        V14.puntos = d.puntos or {}
        V14.excluidos = d.excluidos or {}
        V14.segundos = tonumber(d.segundos) or 30
    end
end)

-- Solo se ven los huevos cargados: se van memorizando al recorrer el mapa
function V14.escanear()
    for _, o in ipairs(CollectionService:GetTagged("Egg")) do
        local p = D13.posDe(o)
        if p and o:IsDescendantOf(workspace) then
            local k = math.floor(p.X / 4) .. "," .. math.floor(p.Y / 4)
                .. "," .. math.floor(p.Z / 4)
            V14.puntos[k] = { p.X, p.Y, p.Z }
        end
    end
    V14.guardar()
end

function V14.teleport(pos)
    local _, raiz = personaje()
    if not raiz then return false end
    raiz.Anchored = true
    pcall(function() jugador:RequestStreamAroundAsync(pos, 5) end)
    pcall(function() raiz.CFrame = CFrame.new(pos) end)
    task.wait(1.5)
    raiz.Anchored = false
    task.wait(1)
    return true
end

function V14.actual()
    local E = delJuego("EggController")
    local ok, n = pcall(function() return E:getCurrentEgg() end)
    return (ok and type(n) == "string") and n or ""
end

-- Va junto al huevo, probando varios lados hasta que el juego lo detecte
function V14.acercar(p, sigueH)
    for _, d in ipairs({ Vector3.new(0, 3, 6), Vector3.new(0, 3, -6),
        Vector3.new(6, 3, 0), Vector3.new(-6, 3, 0) }) do
        if not sigueH() then return "" end
        if not V14.teleport(p + d) then return "" end
        local n = V14.actual()
        if n ~= "" then return n end
    end
    return ""
end

function V14.cicloHuevos(mia)
    local function sigueH()
        return corriendo and V14.huevos and V14.gen == mia and not recolectando
    end
    local E = delJuego("EggController")
    if not E then V14.huevos = false return end
    local _, raiz = personaje()
    local origen = raiz and raiz.Position
    local vuelta, motivo = 0, nil
    while sigueH() do
        vuelta = vuelta + 1
        V14.escanear()
        local lista = {}
        for _, d in pairs(V14.puntos) do lista[#lista + 1] = aVector(d) end
        if #lista == 0 then motivo = "No veo huevos: acércate a uno" break end
        table.sort(lista, function(a, b)
            if a.X ~= b.X then return a.X < b.X end
            return a.Z < b.Z
        end)
        local visitados, abiertosVuelta = {}, 0
        for i, p in ipairs(lista) do
            if not sigueH() then break end
            V14.estadoH = "V" .. vuelta .. " " .. i .. "/" .. #lista
            pintar()
            -- los huevos suelen estar pegados: volver al punto de inicio
            -- (lejos de huevos) para que se apague el Automático anterior
            if autoAbriendo() and origen then V14.teleport(origen) end
            local t = 0
            while autoAbriendo() and t < 8 do task.wait(1) t = t + 1 end
            if autoAbriendo() then
                motivo = "Auto no se apaga: inicia lejos de huevos o manda diagnóstico"
                break
            end
            local nombre = V14.acercar(p, sigueH)
            if nombre ~= "" and not visitados[nombre]
                and not V14.excluidos[nombre] then
                visitados[nombre] = true
                task.spawn(function() -- openEgg no termina mientras abre
                    local okO, err = pcall(function() E:openEgg(2, true) end)
                    if not okO then warn("[Minions] openEgg: " .. tostring(err)) end
                end)
                task.wait(3)
                if autoAbriendo() then
                    abiertosVuelta = abiertosVuelta + 1
                    V14.abiertos[nombre] = "abre"
                    for s = V14.segundos, 1, -1 do
                        if not (sigueH() and autoAbriendo()) then break end
                        V14.estadoH = nombre .. " " .. s .. "s"
                        pintar()
                        task.wait(1)
                    end
                else
                    V14.abiertos[nombre] = "no abre (clics/zona/otra moneda)"
                end
            end
            V14.escanear() -- al moverse cargan huevos nuevos
        end
        if motivo then break end
        if sigueH() and abiertosVuelta == 0 then
            motivo = "Ningún huevo abrió en la vuelta"
            break
        end
        task.wait(1)
    end
    if V14.gen == mia then
        V14.huevos = false
        -- volver al inicio (alejarse apaga el Automático)
        if origen and corriendo and not recolectando then V14.teleport(origen) end
        V14.estadoH = motivo or "Detenido"
        if motivo then warn("[Minions] Huevos: " .. motivo) end
        pintar()
    end
end

function V14.alternarHuevos()
    if V14.huevos then V14.huevos = false return end
    if recolectando then alternarRecoleccion() end
    V14.huevos = true
    V14.gen = V14.gen + 1
    task.spawn(V14.cicloHuevos, V14.gen)
end

function V14.excluirActual()
    local n = V14.actual()
    if n == "" then V14.estadoH = "Ponte junto a un huevo" return end
    V14.excluidos[n] = (not V14.excluidos[n]) or nil
    V14.guardar()
    V14.estadoH = n .. (V14.excluidos[n] and ": excluido" or ": incluido")
end

-- Solo lee: qué funciones y remotos de huevos existen de verdad
function V14.diagnostico()
    local L = { "DIAGNOSTICO v14" }
    local ok, err = pcall(function()
        local E, vistos, t = delJuego("EggController"), {}, nil
        t = E
        while type(t) == "table" do
            for k, v in pairs(t) do
                if not vistos[k] then
                    vistos[k] = true
                    L[#L + 1] = "EggController." .. tostring(k) .. " "
                        .. (type(v) == "function" and ("fn params=" .. D13.aridad(v))
                            or D13.corto(D13.volcar(v, 2), 100))
                end
            end
            local mt = getmetatable(t)
            t = type(mt) == "table" and mt.__index or nil
        end
        for _, o in ipairs(ReplicatedStorage:GetDescendants()) do
            if o:IsA("RemoteFunction") or o:IsA("RemoteEvent") then
                local ruta = o:GetFullName()
                local bajo = ruta:lower()
                if bajo:find("egg", 1, true) or bajo:find("hatch", 1, true) then
                    L[#L + 1] = o.ClassName .. " " .. ruta
                end
            end
        end
        for n, r in pairs(V14.abiertos) do L[#L + 1] = n .. " -> " .. r end
        local c = 0
        for _ in pairs(V14.puntos) do c = c + 1 end
        L[#L + 1] = "Posiciones de huevos memorizadas: " .. c
    end)
    if not ok then L[#L + 1] = "ERROR: " .. tostring(err) end
    D13.salida(L)
    V14.estadoH = "Diagnóstico copiado"
    pintar()
end

-- Bucles: cada tarea corre sola y un error no detiene las otras
local function cadaTanto(segundos, activa, tarea, nombre)
    task.spawn(function()
        local falta = 0
        while corriendo do
            if not activa() then
                falta = 0 -- al encenderla actúa enseguida
            elseif falta <= 0 then
                local ok, err = pcall(tarea)
                falta = segundos
                if not ok then
                    warn("[Minions] " .. nombre .. ": " .. tostring(err))
                    falta = 60
                end
                pintar()
            end
            task.wait(1)
            falta = falta - 1
        end
    end)
end

cadaTanto(60, function() return vender end, venderTodo, "Mercado")
cadaTanto(30, function() return aventuras end, atenderAventuras, "Aventuras")
cadaTanto(2, function() return barriles end, abrirBarriles, "Barriles")
cadaTanto(60, function() return evolucionar end, evolucionarTodo, "Evolución")
cadaTanto(60, function() return plantar end,
    function() plantarTanda(limiteTanda, true) end, "Plantar")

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
            vigilante = vigilante,
            premiosJuego = premiosJuego,
            premiosPase = premiosPase,
            autoInicio = autoInicio,
            ahorro = ahorro,
            avisosDiscord = avisosDiscord,
            vender = vender,
            aventuras = aventuras,
            precioMinimo = precioMinimo,
            guardarMateriales = guardarMateriales,
            limiteTanda = limiteTanda,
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
        if d.vigilante ~= nil then vigilante = d.vigilante end
        premiosJuego = d.premiosJuego == true
        premiosPase = d.premiosPase == true
        autoInicio = d.autoInicio == true
        ahorro = d.ahorro == true
        avisosDiscord = d.avisosDiscord == true
        if ahorro then aplicarAhorro() end
        vender = d.vender == true
        aventuras = d.aventuras == true
        precioMinimo = tonumber(d.precioMinimo) or precioMinimo
        if d.guardarMateriales ~= nil then
            guardarMateriales = d.guardarMateriales
        end
        limiteTanda = tonumber(d.limiteTanda) or limiteTanda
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
local ANCHO, ALTO = 300, 296 -- 8 pestañas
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

boton(granja, "Diagnóstico de huevos", function()
    task.spawn(D13.diagHuevos)
end)

-- HUEVO
local pHuevo = pagina("Huevo", 2)
boton(pHuevo, function()
    return huevo and "Huevo marcado (tocar: remarcar)" or "Marcar huevo aquí"
end, function()
    local p = posicionActual()
    if p then
        huevo = p
        local E = delJuego("EggController")
        local actual = E and E:getCurrentEgg()
        if actual and actual ~= "" then nombreHuevo = actual end
        guardarHuevo()
    end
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
interruptor(pHuevo, function()
    return "Vigilante (" .. reactivaciones .. ")"
end, function() return vigilante end, function() vigilante = not vigilante end)
boton(pHuevo, "Probar Auto del huevo", function()
    task.spawn(activarHuevo)
end)
interruptor(pHuevo, "TODOS los huevos",
    function() return V14.huevos end, V14.alternarHuevos)
local estadoTodos = fila(pHuevo, "TextLabel")
table.insert(refrescos, function()
    estadoTodos.Text = V14.estadoH ~= "" and V14.estadoH or "Huevos: apagado"
end)
boton(pHuevo, function() return "Seg. por huevo: " .. V14.segundos end, function()
    V14.segundos = siguienteValor({ 10, 30, 60, 180 }, V14.segundos)
    V14.guardar()
end)
boton(pHuevo, "Excluir/incluir este huevo", V14.excluirActual)
boton(pHuevo, "Diagnóstico v14", function() task.spawn(V14.diagnostico) end)
boton(pHuevo, "Borrar huevo y camino", function()
    if recolectando then alternarRecoleccion() end
    camino, huevo, nombreHuevo = {}, nil, nil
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

-- PREMIOS
local pPremios = pagina("Premios", 4)
interruptor(pPremios, "Tiempo jugado", function() return premiosJuego end,
    function() premiosJuego = not premiosJuego end)
interruptor(pPremios, "Pase de season", function() return premiosPase end,
    function() premiosPase = not premiosPase end)

interruptor(pPremios, "Aventuras mascotas",
    function() return aventuras end, function() aventuras = not aventuras end)

-- ALDEA
local pAldea = pagina("Aldea", 5)
local function titulo(texto)
    local t = fila(pAldea, "TextLabel")
    t.Size = UDim2.new(1, -6, 0, 20)
    t.BackgroundTransparency = 1
    t.Font = Enum.Font.GothamBold
    t.Text = texto
end

titulo("Mercado")
interruptor(pAldea, "Vender cosechas", function() return vender end,
    function() vender = not vender end)
boton(pAldea, function()
    local n = precioMinimo >= 0.75 and "alto"
        or (precioMinimo >= 0.5 and "medio o más" or "cualquiera")
    return "Precio: " .. n
end, function()
    precioMinimo = precioMinimo >= 0.75 and 0
        or (precioMinimo >= 0.5 and 0.75 or 0.5)
end)
interruptor(pAldea, "Guardar materiales",
    function() return guardarMateriales end,
    function() guardarMateriales = not guardarMateriales end)

titulo("Barriles (gasta monedas)")
boton(pAldea, function()
    local ok, b = pcall(datosBarril)
    if not ok or not b then return "Barril " .. barrilElegido end
    return tostring(b.name) .. " (" .. tostring(b.price) .. ")"
end, function()
    local total = #Compartido("List", "Village", "Barrels")
    barrilElegido = barrilElegido % total + 1
    barriles = false
end)
boton(pAldea, function() return "Máximo: " .. limiteBarriles end, function()
    limiteBarriles = siguienteValor({ 10, 50, 100, 500 }, limiteBarriles)
    barriles = false
end)
interruptor(pAldea, function()
    return "Abrir (" .. barrilesAbiertos .. ")"
end, function() return barriles end, function()
    barriles = not barriles
    if barriles then barrilesAbiertos = 0 end
end)

titulo("Evolución (gasta minions)")
boton(pAldea, function() return "Hasta: T" .. tierMaximo end, function()
    tierMaximo = tierMaximo >= 4 and 2 or tierMaximo + 1
    evolucionar = false
end)
interruptor(pAldea, "Evolucionar", function() return evolucionar end,
    function() evolucionar = not evolucionar end)

titulo("Golden Barrel")
local cuenta = "Ver qué falta"
boton(pAldea, function() return cuenta end, function()
    local hechos, total = informeEdificios()
    cuenta = "Edificios " .. hechos .. "/" .. total .. " (copiado)"
end)
boton(pAldea, "Abrir construcción", abrirConstruccion)
boton(pAldea, "Diagnóstico materiales", diagnosticoMateriales)

-- PLANTAR
local pPlantar = pagina("Plantar", 8)
local ayuda = fila(pPlantar, "TextLabel")
ayuda.Size = UDim2.new(1, -6, 0, 58)
ayuda.TextSize = 12
table.insert(refrescos, function() ayuda.Text = resumenPlan end)
boton(pPlantar, "1) Ver cuántos caben", function()
    task.spawn(verPlan) -- solo calcula; no planta nada
end)
boton(pPlantar, "2) Probar con 1 minion", function()
    task.spawn(function() plantarTanda(1, false) end)
end)
boton(pPlantar, function() return "Tanda máxima: " .. limiteTanda end, function()
    limiteTanda = siguienteValor({ 10, 50, 100, 500 }, limiteTanda)
end)
boton(pPlantar, "3) Plantar una tanda", function()
    task.spawn(function() plantarTanda(limiteTanda, false) end)
end)
interruptor(pPlantar, "Plantar automático", function() return plantar end,
    function()
        plantar = not plantar
        firmaSinCabida = nil
    end)
boton(pPlantar, function() return "Recoger: tier <= " .. tierRecoger end,
    function()
        tierRecoger = siguienteValor({ 1, 2, 3 }, tierRecoger)
        confirmaHasta = 0
    end)
boton(pPlantar, function()
