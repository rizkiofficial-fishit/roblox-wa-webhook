--[[
    Fish It - Webhook Notifier v2
    Notif: Anomaly Tear, Boss Kalah (@everyone), Player AFK
    Memakai sinyal asli dari scanner: FLAG_Fishing / PetFishingActive /
    EquippedPetState dan attribute LocationName.

    Bisa di-override dari luar:
        getgenv().FishItConfig = { WEBHOOK_URL = "...", AFK_MINUTES = 10 }
]]

local Players         = game:GetService("Players")
local HttpService     = game:GetService("HttpService")
local TextChatService = game:GetService("TextChatService")
local LocalPlayer     = Players.LocalPlayer

------------------------------------------------------------
-- CONFIG
------------------------------------------------------------
local CFG = {
    WEBHOOK_URL = "ISI_URL_DISCORD_WEBHOOK_DI_SINI",
    BOT_UPDATE  = "BOT FISH UPDATE",
    BOT_AFK     = "AFK NOTIFICATION",
    BRAND       = "RYZEEDEV",
    TZ_OFFSET   = 7 * 3600,            -- WIB

    -- AFK
    AFK_MINUTES    = 10,               -- batas tidak mancing (menit)
    AFK_REPEAT_MIN = 0,                -- 0 = notif sekali per periode idle; isi 30 dst buat ulang
    WATCHLIST      = {},               -- kosong = semua player; isi {"username1","username2"} buat spesifik
    FISHING_HOLD   = 45,               -- detik, FLAG_Fishing cuma true sesaat

    -- Anomaly Tear
    ANOMALY_KEYWORD  = "anomaly",      -- EDIT: potongan nama object tear di workspace
    ANOMALY_COOLDOWN = 30,
    NEAR_RADIUS      = 250,            -- stud, buat "Player Terdekat"
    DEBUG_NEW_OBJECTS = false,         -- true = print object baru di workspace (buat cari nama tear)

    -- Boss
    BOSS_NAMES    = { "Charybdis" },   -- EDIT: tambah boss lain
    BOSS_KEYWORDS = { "defeated", "slain", "killed", "kalah" }, -- EDIT sesuai teks game
    BOSS_WATCH_GUI = true,             -- pantau teks GUI (toast/announcement) selain chat
    BOSS_COOLDOWN  = 60,

    -- Debug
    TEST_ON_START = true,   -- kirim pesan tes ke Discord pas script jalan
    DEBUG         = true,   -- print status ke console tiap 30 detik
    PET_COUNTS    = true,   -- false = pet yang lagi mancing TIDAK dianggap player mancing
}
for k, v in pairs((getgenv and getgenv().FishItConfig) or {}) do CFG[k] = v end

local ISLANDS = {
    { "kohana", Vector3.new(-644, 16, 627) }, { "kohana vulcano", Vector3.new(-512, 18, 155) },
    { "fisherman island", Vector3.new(33, 9, 2816) }, { "coral reefs", Vector3.new(-2795, 9, 2094) },
    { "esoteric grove", Vector3.new(2329, -1151, 1408) }, { "esoteric depths", Vector3.new(3195, -1303, 1457) },
    { "tropical grove", Vector3.new(-2040, 6, 3666) }, { "crater island", Vector3.new(974, 7, 4892) },
    { "sisyphus statue", Vector3.new(-3694, -136, -1040) }, { "treasure room", Vector3.new(-3601, -267, -1558) },
    { "planetary observatory", Vector3.new(385, 3, 2147) }, { "lava basin", Vector3.new(1022, 85, -10244) },
    { "ancient jungle", Vector3.new(1313, 7, -178) }, { "sacred temple", Vector3.new(1485, 7, -546) },
    { "stingray shores", Vector3.new(-2132, 5, -586) }, { "copper canyon", Vector3.new(-4098, 4, 644) },
    { "copper canyon mines", Vector3.new(-4167, -555, 534) }, { "underwater city", Vector3.new(-3184, -637, -10233) },
    { "sewers", Vector3.new(-1417, -1042, -10412) }, { "ancient ruin", Vector3.new(6050, -554, 4444) },
    { "pirate cove", Vector3.new(3330, 4, 3540) }, { "crystal depths", Vector3.new(5670, -903, 15418) },
    { "gloomcamp depths", Vector3.new(5856, -880, 12246) }, { "elemental island", Vector3.new(-665, 4, 5155) },
    { "thorne room", Vector3.new(-1236, -854, 5502) },
}

------------------------------------------------------------
-- UTIL + WEBHOOK (dengan antrean anti rate-limit)
------------------------------------------------------------
local httpRequest = (syn and syn.request) or (http and http.request)
    or http_request or request or (fluxus and fluxus.request)

local function titleCase(s)
    return (string.gsub(s, "(%a)([%w']*)", function(a, b) return string.upper(a) .. b end))
end

local function wibTime()
    return os.date("!%d/%m/%Y %H:%M:%S", os.time() + CFG.TZ_OFFSET) .. " WIB"
end

local function webhookReady()
    if not httpRequest then warn("[FishIt] executor tidak support http request") return false end
    if CFG.WEBHOOK_URL == "" or string.find(CFG.WEBHOOK_URL, "ISI_URL", 1, true) then
        warn("[FishIt] WEBHOOK_URL belum diisi") return false
    end
    return true
end

local queue = {}
local function send(payload)
    if #queue >= 40 then table.remove(queue, 1) end
    queue[#queue + 1] = payload
end

task.spawn(function()
    while true do
        task.wait(1.2)
        local payload = table.remove(queue, 1)
        if payload and webhookReady() then
            local ok, res = pcall(function()
                return httpRequest({
                    Url = CFG.WEBHOOK_URL,
                    Method = "POST",
                    Headers = { ["Content-Type"] = "application/json" },
                    Body = HttpService:JSONEncode(payload),
                })
            end)
            if not ok then
                warn("[FishIt] gagal kirim:", res)
            else
                local code = res and (res.StatusCode or res.status_code)
                if code and (code < 200 or code >= 300) then
                    warn("[FishIt] Discord nolak, status", code, res.Body)
                elseif CFG.DEBUG then
                    print("[FishIt] terkirim, status", code)
                end
            end
        end
    end
end)

local function getBust(userId)
    if not httpRequest then return nil end
    local ok, res = pcall(function()
        return httpRequest({
            Url = ("https://thumbnails.roblox.com/v1/users/avatar-bust?userIds=%d&size=150x150&format=Png"):format(userId),
            Method = "GET",
        })
    end)
    if ok and res and res.Body then
        local ok2, data = pcall(HttpService.JSONDecode, HttpService, res.Body)
        if ok2 and data and data.data and data.data[1] then return data.data[1].imageUrl end
    end
    return nil
end

------------------------------------------------------------
-- LOKASI / MAP
------------------------------------------------------------
local function islandFromCoords(pos)
    local name, dist = "?", math.huge
    for _, i in ipairs(ISLANDS) do
        local d = (pos - i[2]).Magnitude
        if d < dist then name, dist = i[1], d end
    end
    return name
end

-- nama map persis seperti di game: ambil LocationName dari player terdekat
local function mapNameAt(pos)
    local best, bestD = nil, math.huge
    for _, plr in ipairs(Players:GetPlayers()) do
        local loc = plr:GetAttribute("LocationName")
        local hrp = plr.Character and plr.Character:FindFirstChild("HumanoidRootPart")
        if type(loc) == "string" and loc ~= "" and hrp then
            local d = (hrp.Position - pos).Magnitude
            if d < bestD then best, bestD = loc, d end
        end
    end
    if best and bestD <= 600 then return titleCase(best) end
    return titleCase(islandFromCoords(pos))
end

local function nearbyPlayers(pos)
    local names = {}
    for _, plr in ipairs(Players:GetPlayers()) do
        local hrp = plr.Character and plr.Character:FindFirstChild("HumanoidRootPart")
        if hrp and (hrp.Position - pos).Magnitude <= CFG.NEAR_RADIUS then
            names[#names + 1] = plr.Name
        end
    end
    return #names > 0 and table.concat(names, ", ") or "-"
end

------------------------------------------------------------
-- 1) ANOMALY TEAR
------------------------------------------------------------
local function posOf(o)
    if o:IsA("BasePart") then return o.Position end
    if o:IsA("Model") then
        local ok, cf = pcall(o.GetPivot, o)
        if ok then return cf.Position end
    end
    local p = o:FindFirstChildWhichIsA("BasePart", true)
    return p and p.Position or nil
end

local function sendAnomaly(o)
    local pos = posOf(o)
    local coord, map, near = "?", "?", "-"
    if pos then
        coord = ("%.1f, %.1f, %.1f"):format(pos.X, pos.Y, pos.Z)
        map, near = mapNameAt(pos), nearbyPlayers(pos)
    end
    send({
        username = CFG.BOT_UPDATE,
        embeds = {{
            title = "ANOMALY TEAR TERDETEKSI!",
            color = 0x8A2BE2,
            description = table.concat({
                "**Event:** `Anomaly Tear`",
                "**Map:** `" .. map .. "`",
                "**Koordinat:** `" .. coord .. "`",
                "**Player Terdekat:** `" .. near .. "`",
            }, "\n"),
            -- thumbnail = { url = "LINK_GAMBAR_TEAR" },
            footer = { text = "Detected: " .. wibTime() },
        }},
    })
end

local handled = setmetatable({}, { __mode = "k" })
local lastAnomaly = -math.huge

local function ancestorHandled(o)
    local p = o.Parent
    while p and p ~= workspace do
        if handled[p] then return true end
        p = p.Parent
    end
    return false
end

workspace.DescendantAdded:Connect(function(o)
    if CFG.DEBUG_NEW_OBJECTS and (o:IsA("Model") or o:IsA("Folder"))
        and (o.Parent == workspace or (o.Parent and o.Parent.Parent == workspace))
        and not Players:GetPlayerFromCharacter(o) then
        print("[FishIt:new]", o.ClassName, o:GetFullName())
    end

    if not string.find(string.lower(o.Name), string.lower(CFG.ANOMALY_KEYWORD), 1, true) then return end
    if handled[o] or ancestorHandled(o) then return end
    if os.clock() - lastAnomaly < CFG.ANOMALY_COOLDOWN then return end
    handled[o] = true
    lastAnomaly = os.clock()
    task.delay(1, function() pcall(sendAnomaly, o) end) -- tunggu object ke-load
end)

------------------------------------------------------------
-- 2) BOSS KALAH
------------------------------------------------------------
local lastBoss = {}

local function sendBoss(boss)
    if os.clock() - (lastBoss[boss] or -math.huge) < CFG.BOSS_COOLDOWN then return end
    lastBoss[boss] = os.clock()
    send({
        username = CFG.BOT_UPDATE,
        content = ("**KALAHKAN BOSS %s GUYS! LESGOOOO** @everyone"):format(string.upper(boss)),
        allowed_mentions = { parse = { "everyone" } },
    })
end

local function checkBossText(text)
    if type(text) ~= "string" or text == "" then return end
    local low = string.lower(text)
    local hit = false
    for _, kw in ipairs(CFG.BOSS_KEYWORDS) do
        if string.find(low, kw, 1, true) then hit = true break end
    end
    if not hit then return end
    for _, b in ipairs(CFG.BOSS_NAMES) do
        if string.find(low, string.lower(b), 1, true) then sendBoss(b) return end
    end
end

pcall(function()
    TextChatService.MessageReceived:Connect(function(m) checkBossText(m.Text) end)
end)

if CFG.BOSS_WATCH_GUI then
    local function watch(l)
        if not l:IsA("TextLabel") then return end
        checkBossText(l.Text)
        l:GetPropertyChangedSignal("Text"):Connect(function() checkBossText(l.Text) end)
    end
    local pg = LocalPlayer:WaitForChild("PlayerGui")
    for _, d in ipairs(pg:GetDescendants()) do watch(d) end
    pg.DescendantAdded:Connect(watch)
end

-- Kalau game pakai RemoteEvent buat boss, tinggal:
-- game:GetService("ReplicatedStorage").<path>.OnClientEvent:Connect(function(name) sendBoss(name) end)

------------------------------------------------------------
-- 3) PLAYER AFK (sinyal dari scanner)
------------------------------------------------------------
local lastSignal   = {}  -- os.clock terakhir sinyal mancing aktif
local lastFishUnix = {}  -- os.time terakhir mancing (buat timestamp Discord)
local afkSent      = {}  -- os.time notif terakhir

local watch = {}
for _, n in ipairs(CFG.WATCHLIST) do watch[string.lower(n)] = true end
local function watched(plr)
    return next(watch) == nil or watch[string.lower(plr.Name)] == true
end

local function isFishing(plr)
    local now = os.clock()
    local sig = plr:GetAttribute("FLAG_Fishing") == true
    if CFG.PET_COUNTS then
        sig = sig or plr:GetAttribute("PetFishingActive") == true
            or plr:GetAttribute("EquippedPetState") == "Fishing"
    end
    if sig then
        lastSignal[plr] = now
        lastFishUnix[plr] = os.time()
    end
    local t = lastSignal[plr]
    return t ~= nil and (now - t) <= CFG.FISHING_HOLD
end

local function sendAFK(plr, minutes, lastTs)
    local embed = {
        title = "Player AFK",
        color = 0xF1C40F,
        description = table.concat({
            "> Notification by **" .. CFG.BRAND .. "**",
            "",
            "Username: `@" .. plr.Name .. "`",
            "",
            ("**Not fishing in the last %d minutes**"):format(minutes),
            ("• Last Fishing Time: <t:%d:d>, <t:%d:T>"):format(lastTs, lastTs),
        }, "\n"),
    }
    local img = getBust(plr.UserId)
    if img then embed.thumbnail = { url = img } end
    send({ username = CFG.BOT_AFK, embeds = { embed } })
end

task.spawn(function()
    while true do
        for _, plr in ipairs(Players:GetPlayers()) do
            if watched(plr) then
                lastFishUnix[plr] = lastFishUnix[plr] or os.time() -- baseline = pertama kali terlihat
                if isFishing(plr) then
                    afkSent[plr] = nil
                else
                    local last = lastFishUnix[plr]
                    local idleMin = math.floor((os.time() - last) / 60)
                    if idleMin >= CFG.AFK_MINUTES then
                        local sent = afkSent[plr]
                        local again = CFG.AFK_REPEAT_MIN > 0 and sent
                            and (os.time() - sent) >= CFG.AFK_REPEAT_MIN * 60
                        if not sent or again then
                            afkSent[plr] = os.time()
                            pcall(sendAFK, plr, idleMin, last)
                        end
                    end
                end
            end
        end
        task.wait(2) -- harus rapat, FLAG_Fishing cuma true sesaat
    end
end)

Players.PlayerRemoving:Connect(function(plr)
    lastSignal[plr], lastFishUnix[plr], afkSent[plr] = nil, nil, nil
end)

print("[FishIt Webhook v2] aktif | support http:", httpRequest ~= nil, "| webhook valid:", webhookReady())

if CFG.TEST_ON_START then
    send({ username = CFG.BOT_UPDATE, content = "✅ Fish It webhook aktif (" .. wibTime() .. ")" })
end

if CFG.DEBUG then
    task.spawn(function()
        while true do
            task.wait(30)
            for _, plr in ipairs(Players:GetPlayers()) do
                if watched(plr) then
                    local idle = math.floor((os.time() - (lastFishUnix[plr] or os.time())) / 60)
                    print(("[FishIt:AFK] %s | fishing=%s | idle=%d menit"):format(
                        plr.Name, tostring(isFishing(plr)), idle))
                end
            end
        end
    end)
end
