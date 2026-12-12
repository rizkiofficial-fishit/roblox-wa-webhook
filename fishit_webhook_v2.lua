--[[
    Fish It - Webhook Notifier v4 (2 webhook terpisah)
    CORE IT UPD -> Anomaly Tear + Boss Kalah (@everyone)  -> Webhook UPD
    CORE IT AFK -> Player AFK                              -> Webhook AFK

    CARA PAKAI:
    1. Jalankan script. Menu muncul di kiri atas.
    2. Isi URL webhook UPD dan URL webhook AFK (server Discord boleh beda),
       tekan "Simpan" di masing-masing kolom.
    3. Tekan "Tes" di tiap kolom -> pesan tes harus masuk ke server yang sesuai.
    4. Pengaturan tersimpan otomatis ke FishItWebhook.json (kalau executor support writefile),
       jadi besok tinggal execute lagi tanpa isi ulang.
       (URL lama dari v3 otomatis dipindah ke kolom UPD.)

    Tombol: "-" = minimize (notif tetap jalan), "X" = matikan semua.
    Opsional: getgenv().FishItConfig = { AFK_MINUTES = 10, BOSS_NAMES = {"Charybdis"},
              WEBHOOK_UPD = "...", WEBHOOK_AFK = "...",
              LOGO_URL = "https://link-gambar-publik.png" }  -- logo di author + footer embed
]]

local Players          = game:GetService("Players")
local HttpService      = game:GetService("HttpService")
local TextChatService  = game:GetService("TextChatService")
local UserInputService = game:GetService("UserInputService")
local LocalPlayer      = Players.LocalPlayer
local IS_MOBILE        = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled

------------------------------------------------------------
-- SINGLE INSTANCE (execute ulang = matikan yang lama)
------------------------------------------------------------
local G = (getgenv and getgenv()) or _G
if G.FishItWebhookStop then pcall(G.FishItWebhookStop) end

local running = true
local conns = {}
local gui
local function track(c) conns[#conns + 1] = c return c end
G.FishItWebhookStop = function()
    running = false
    for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
    if gui then pcall(function() gui:Destroy() end) end
end

------------------------------------------------------------
-- CONFIG
------------------------------------------------------------
local CFG = {
    WEBHOOK_UPD = "",                  -- server notif Anomaly + Boss
    WEBHOOK_AFK = "",                  -- server notif AFK
    BOT_UPDATE  = "CORE IT UPD",
    BOT_AFK     = "CORE IT AFK",
    BRAND       = "RYZEEDEV",
    LOGO_URL    = "",                  -- opsional: URL gambar publik (logo) buat author + footer embed
    TZ_OFFSET   = 7 * 3600,            -- WIB

    -- Toggle (bisa diubah dari menu)
    ENABLE_AFK     = true,
    ENABLE_ANOMALY = true,
    ENABLE_BOSS    = true,
    ENABLE_JOINLEAVE = true,           -- notif player masuk / keluar server (ke webhook UPD)
    PET_COUNTS     = true,             -- false = pet yang mancing TIDAK dianggap player mancing
    DEBUG          = false,            -- print status ke console

    -- AFK
    AFK_MINUTES    = 10,
    AFK_REPEAT_MIN = 0,                -- 0 = sekali per periode idle; isi 30 dst buat ulang
    AFK_RED_MIN    = 30,               -- idle segini menit atau lebih -> embed AFK jadi merah
    WATCHLIST      = {},               -- kosong = semua player; isi {"username1"} buat spesifik
    FISHING_HOLD   = 45,

    -- Anomaly Tear
    ANOMALY_KEYWORD   = "anomaly",     -- potongan nama object tear di workspace (boleh string atau tabel: {"anomaly","tear"})
    ANOMALY_POS_KEYWORDS   = { "lightningbolt" }, -- object efek tear di workspace (hasil probe: Workspace.CosmeticFolder.LightningBolt) -> dipakai buat ambil KOORDINAT
    ANOMALY_WATCH_TEXT     = true,     -- deteksi juga lewat teks pengumuman (chat/GUI), tetap jalan walau object tear tidak ke-load
    ANOMALY_TEXT_KEYWORDS  = { "anomaly" },
    ANOMALY_OBJECT_TRIGGER = false,    -- true = object "anomaly" di workspace ikut memicu notif (rawan salah: dekorasi map ikut kena). Default false: object cuma buat ambil koordinat
    ANOMALY_POLL_SEC       = 2,        -- seberapa sering cek pengumuman di layar (detik)
    ANOMALY_PROBE          = false,    -- mode cari lokasi: tiap ada pengumuman tear, kirim laporan debug (objek baru + remote event) ke webhook UPD. Nyalakan dari menu ("Probe lokasi")
    ANOMALY_COOLDOWN  = 30,
    NEAR_RADIUS       = 250,
    DEBUG_NEW_OBJECTS = false,         -- true = print object baru di workspace (cari nama tear)

    -- Boss
    BOSS_NAMES     = { "Charybdis" },
    BOSS_KEYWORDS  = { "defeated", "slain", "killed", "kalah" },
    BOSS_WATCH_GUI = true,
    BOSS_COOLDOWN  = 60,
}

-- simpan/muat pengaturan menu
local SAVE_FILE = "FishItWebhook.json"
local SAVED = { "WEBHOOK_UPD", "WEBHOOK_AFK", "AFK_MINUTES", "ENABLE_AFK", "ENABLE_ANOMALY", "ENABLE_BOSS", "ENABLE_JOINLEAVE", "PET_COUNTS", "DEBUG" }

local function saveSettings()
    pcall(function()
        if writefile then
            local t = {}
            for _, k in ipairs(SAVED) do t[k] = CFG[k] end
            writefile(SAVE_FILE, HttpService:JSONEncode(t))
        end
    end)
end

pcall(function()
    if isfile and readfile and isfile(SAVE_FILE) then
        local t = HttpService:JSONDecode(readfile(SAVE_FILE))
        for _, k in ipairs(SAVED) do
            if t[k] ~= nil then CFG[k] = t[k] end
        end
        -- migrasi dari v3 (cuma 1 URL) -> pindah ke UPD
        if t.WEBHOOK_URL and (t.WEBHOOK_UPD == nil or t.WEBHOOK_UPD == "") then
            CFG.WEBHOOK_UPD = t.WEBHOOK_URL
        end
    end
end)

for k, v in pairs(G.FishItConfig or {}) do CFG[k] = v end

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
    { "cloudstone temple", Vector3.new(205, 672, -5610) }, -- area tear (diperkirakan dari 2 laporan probe + label di layar)
}

------------------------------------------------------------
-- UTIL + WEBHOOK
------------------------------------------------------------
local httpRequest = (syn and syn.request) or (http and http.request)
    or http_request or request or (fluxus and fluxus.request)

-- kind: "UPD" atau "AFK"
local KEYS = { UPD = "WEBHOOK_UPD", AFK = "WEBHOOK_AFK" }
local statusHooks = {}
local function setStatus(kind, text, good)
    local h = statusHooks[kind]
    if h then h(text, good) end
end

local function trim(s) return (tostring(s or ""):match("^%s*(.-)%s*$")) end

local function titleCase(s)
    return (string.gsub(s, "(%a)([%w']*)", function(a, b) return string.upper(a) .. b end))
end

local function wibTime()
    return os.date("!%d/%m/%Y %H:%M:%S", os.time() + CFG.TZ_OFFSET) .. " WIB"
end

-- helper tampilan embed
local function isoNow()
    return os.date("!%Y-%m-%dT%H:%M:%SZ")
end

local function serverInfo()
    return ("%d/%d"):format(#Players:GetPlayers(), Players.MaxPlayers)
end

local function joinLink()
    return ("[Klik untuk join server](https://www.roblox.com/games/start?placeId=%d&gameInstanceId=%s)")
        :format(game.PlaceId, game.JobId)
end

local function hasLogo()
    return type(CFG.LOGO_URL) == "string" and CFG.LOGO_URL ~= ""
end

local function authorBlock()
    local a = { name = CFG.BRAND .. " • Fish It Tracker" }
    if hasLogo() then a.icon_url = CFG.LOGO_URL end
    return a
end

local function footerBlock(label)
    local f = { text = label .. " • " .. wibTime() }
    if hasLogo() then f.icon_url = CFG.LOGO_URL end
    return f
end

local function validUrl(u)
    return type(u) == "string"
        and u:match("^https://[%w%.]*discord%a*%.com/api/webhooks/%d+/[%w_%-]+") ~= nil
end

local function mask(u)
    local id, tok = tostring(u):match("/webhooks/(%d+)/([%w_%-]+)")
    if not id then return "(belum diisi)" end
    return ".../webhooks/" .. id .. "/" .. tok:sub(1, 4) .. "****"
end

-- kirim 1 payload ke webhook jenis `kind`, return ok, info
local function postNow(kind, payload)
    local url = CFG[KEYS[kind]]
    if not httpRequest then return false, "Executor tidak support http request" end
    if not validUrl(url) then return false, "URL webhook " .. kind .. " belum diisi / tidak valid" end
    local ok, res = pcall(function()
        return httpRequest({
            Url = url,
            Method = "POST",
            Headers = { ["Content-Type"] = "application/json" },
            Body = HttpService:JSONEncode(payload),
        })
    end)
    if not ok then return false, tostring(res) end
    local code = res and (res.StatusCode or res.status_code)
    if code and code >= 200 and code < 300 then return true, code end
    return false, "Discord nolak, status " .. tostring(code) .. " " .. tostring(res and res.Body or ""):sub(1, 80)
end

-- antrean anti rate-limit (tiap webhook punya antrean sendiri)
local queues = { UPD = {}, AFK = {} }
local function send(kind, payload)
    if not running then return end
    local q = queues[kind]
    if #q >= 40 then table.remove(q, 1) end
    q[#q + 1] = payload
end

for kind in pairs(queues) do
    task.spawn(function()
        while running do
            task.wait(1.2)
            local payload = table.remove(queues[kind], 1)
            if payload then
                local ok, info = postNow(kind, payload)
                if ok then
                    setStatus(kind, "Terkirim (" .. tostring(info) .. ") " .. os.date("%H:%M:%S"), true)
                    if CFG.DEBUG then print("[FishIt]", kind, "terkirim, status", info) end
                else
                    setStatus(kind, tostring(info), false)
                    warn("[FishIt]", kind, info)
                end
            end
        end
    end)
end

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
    return name, dist
end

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
    local iname, idist = islandFromCoords(pos)
    if idist > 1500 then return "Area tidak dikenal" end
    return titleCase(iname)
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
-- 1) ANOMALY TEAR  -> webhook UPD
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

-- titik DASAR object (x, y paling bawah, z)
local function basePosOf(o)
    if o:IsA("Model") then
        local cf, size = o:GetBoundingBox()
        return Vector3.new(cf.X, cf.Y - size.Y / 2, cf.Z)
    elseif o:IsA("BasePart") then
        return Vector3.new(o.Position.X, o.Position.Y - o.Size.Y / 2, o.Position.Z)
    end
    return posOf(o)
end

local function sendAnomaly(pos)
    local fields, description
    if pos then
        local coord = ("%.1f, %.1f, %.1f"):format(pos.X, pos.Y, pos.Z)
        local map, near = mapNameAt(pos), nearbyPlayers(pos)
        if #near > 900 then near = near:sub(1, 900) .. "..." end
        fields = {
            { name = "📍 Map",             value = "`" .. map .. "`",   inline = true },
            { name = "👥 Server",          value = "`" .. serverInfo() .. "`", inline = true },
            { name = "🧭 Koordinat (perkiraan)",       value = "`" .. coord .. "`", inline = false },
            { name = "🎣 Player Terdekat", value = "```" .. near .. "```", inline = false },
            { name = "🔗 Join",            value = joinLink(),          inline = false },
        }
    else
        description = "Pengumuman game: Anomaly Tear terbuka di suatu tempat di dunia.\nLokasi belum bisa dideteksi (tear di luar jangkauan pemantau)."
        fields = {
            { name = "👥 Server", value = "`" .. serverInfo() .. "`", inline = true },
            { name = "🔗 Join",   value = joinLink(),                 inline = true },
        }
    end
    send("UPD", {
        username = CFG.BOT_UPDATE,
        embeds = {{
            author = authorBlock(),
            title = "🌀 Anomaly Tear muncul!",
            color = 0x8A2BE2,
            description = description,
            fields = fields,
            footer = footerBlock("CORE IT UPD"),
            timestamp = isoNow(),
        }},
    })
end

local handled = setmetatable({}, { __mode = "k" })
local lastAnomaly = -math.huge
local cands = {} -- object "anomaly" yang baru muncul di workspace: { o = object, t = waktu }

local function kwList(v)
    if type(v) == "string" then return { string.lower(v) } end
    local t = {}
    for _, x in ipairs(v or {}) do t[#t + 1] = string.lower(tostring(x)) end
    return t
end

local function nameMatches(name, list)
    local low = string.lower(name)
    for _, kw in ipairs(kwList(list)) do
        if kw ~= "" and string.find(low, kw, 1, true) then return true end
    end
    return false
end

-- ====== PROBE (debug lokasi tear) ======
local probeLog = {} -- { t, kind = "obj"/"remote", name, text }
local function probeAdd(kind, name, text)
    probeLog[#probeLog + 1] = { t = os.clock(), kind = kind, name = name, text = text }
    if #probeLog > 300 then table.remove(probeLog, 1) end
end

local function brief(v, depth)
    local tv = typeof(v)
    if tv == "table" then
        if (depth or 0) >= 1 then return "{...}" end
        local parts, c = {}, 0
        for k, x in pairs(v) do
            c = c + 1
            if c > 8 then parts[#parts + 1] = "..." break end
            parts[#parts + 1] = tostring(k) .. "=" .. brief(x, 1)
        end
        return "{" .. table.concat(parts, ", ") .. "}"
    elseif tv == "Instance" then
        return v:GetFullName()
    elseif tv == "Vector3" or tv == "CFrame" then
        return tv .. "(" .. tostring(v) .. ")"
    end
    return tostring(v):sub(1, 80)
end

local function probeObject(o)
    if not (o:IsA("Model") or o:IsA("BasePart") or o:IsA("Folder")) then return end
    local p, depth = o.Parent, 1
    while p and p ~= workspace do depth = depth + 1 p = p.Parent end
    if depth > 3 then return end
    local m = o:FindFirstAncestorOfClass("Model")
    if Players:GetPlayerFromCharacter(o) or (m and Players:GetPlayerFromCharacter(m)) then return end
    local pos = posOf(o)
    probeAdd("obj", o.Name, o.ClassName .. " " .. o:GetFullName()
        .. (pos and (" @ " .. ("%.0f, %.0f, %.0f"):format(pos.X, pos.Y, pos.Z)) or ""))
end

-- deskripsi ringkas satu instance (kelas, nama, posisi, nilai, attribute)
local function describe(o)
    local parts = { o.ClassName .. " " .. o.Name }
    local pos
    pcall(function()
        if o:IsA("Attachment") then pos = o.WorldPosition
        elseif o:IsA("BasePart") or o:IsA("Model") then pos = posOf(o) end
    end)
    if pos then parts[#parts + 1] = ("@ %.0f, %.0f, %.0f"):format(pos.X, pos.Y, pos.Z) end
    if o:IsA("ValueBase") then parts[#parts + 1] = "= " .. brief(o.Value) end
    local kids = #o:GetChildren()
    if kids > 0 then parts[#parts + 1] = "(" .. kids .. " anak)" end
    local n = 0
    for k, v in pairs(o:GetAttributes()) do
        n = n + 1
        if n > 4 then break end
        parts[#parts + 1] = "[" .. tostring(k) .. "=" .. brief(v) .. "]"
    end
    return table.concat(parts, " ")
end

-- folder tear milik game: kalau ada isi baru pas pengumuman, itu kandidat posisi utama
local folderCands = {}
task.spawn(function()
    for _, fname in ipairs({ "AnomalyTears", "AnomalyTearOpenings" }) do
        local f = workspace:WaitForChild(fname, 20)
        if f then
            track(f.DescendantAdded:Connect(function(o)
                if not running then return end
                folderCands[#folderCands + 1] = { o = o, t = os.clock() }
                if #folderCands > 40 then table.remove(folderCands, 1) end
                if CFG.ANOMALY_PROBE then
                    pcall(function() probeAdd("obj", o.Name, "TEARFOLDER " .. o:GetFullName() .. " | " .. describe(o)) end)
                end
            end))
        end
    end
end)

-- pasang pendengar ke semua RemoteEvent (cuma merekam kalau ANOMALY_PROBE nyala)
local probeRate = {}
task.spawn(function()
    while running do
        task.wait(10)
        probeRate = {}
    end
end)

task.spawn(function()
    local ok, list = pcall(function() return game:GetService("ReplicatedStorage"):GetDescendants() end)
    if not ok then return end
    for _, r in ipairs(list) do
        if r:IsA("RemoteEvent") then
            pcall(function()
                track(r.OnClientEvent:Connect(function(...)
                    if not CFG.ANOMALY_PROBE then return end
                    local c = (probeRate[r] or 0) + 1
                    probeRate[r] = c
                    if c > 12 then return end -- maks 12 rekaman per remote per 10 detik
                    local args, parts = table.pack(...), {}
                    for i = 1, args.n do parts[#parts + 1] = brief(args[i]) end
                    probeAdd("remote", r.Name, r.Name .. "(" .. table.concat(parts, ", "):sub(1, 220) .. ")")
                end))
            end)
        end
    end
end)

local function shownGui(g, pg)
    local p = g
    while p and p ~= pg do
        if p:IsA("GuiObject") and not p.Visible then return false end
        if p:IsA("LayerCollector") and p.Enabled == false then return false end
        p = p.Parent
    end
    return p == pg
end

-- perubahan attribute di workspace / ReplicatedStorage (game kadang nyimpen info event di sini)
pcall(function()
    for _, inst in ipairs({ workspace, game:GetService("ReplicatedStorage") }) do
        track(inst.AttributeChanged:Connect(function(name)
            if not CFG.ANOMALY_PROBE then return end
            local c = (probeRate[name] or 0) + 1
            probeRate[name] = c
            if c > 12 then return end
            probeAdd("attr", name, "ATTR " .. inst.Name .. "." .. name .. " = " .. brief(inst:GetAttribute(name)))
        end))
    end
end)

local function sendProbeReport(t0)
    local lines = {}
    local function add(x) lines[#lines + 1] = x end
    local KW = { "anomal", "tear", "rift" }
    local function hasKw(low)
        for _, k in ipairs(KW) do if string.find(low, k, 1, true) then return true end end
        return false
    end

    add("== FOLDER TEAR (isi sekarang) ==")
    do
        local ws = workspace:FindFirstChild("WorldSetup")
        local list = {
            { "Workspace.AnomalyTears", workspace:FindFirstChild("AnomalyTears") },
            { "Workspace.AnomalyTearOpenings", workspace:FindFirstChild("AnomalyTearOpenings") },
            { "WorldSetup.AnomalyTearLocations", ws and ws:FindFirstChild("AnomalyTearLocations") },
        }
        for _, e in ipairs(list) do
            local f = e[2]
            if not f then
                add(e[1] .. ": (tidak ada di client)")
            else
                add(e[1] .. " -> " .. describe(f))
                for i, k in ipairs(f:GetChildren()) do
                    if i > 10 then add("   ...") break end
                    add("   " .. describe(k))
                end
            end
        end
    end

    add("== OBJEK BARU di workspace (sekitar pengumuman) ==")
    local seen, n = {}, 0
    for _, e in ipairs(probeLog) do
        if e.kind == "obj" and e.t >= t0 - 6 and not seen[e.text] and n < 15 then
            seen[e.text] = true n = n + 1 add(e.text)
        end
    end
    if n == 0 then add("(tidak ada)") end

    add("== REMOTE EVENT (sekitar pengumuman) ==")
    local rn, seenName = 0, {}
    for pass = 1, 2 do
        for _, e in ipairs(probeLog) do
            if e.kind == "remote" and e.t >= t0 - 6 and rn < 15 then
                local hit = hasKw(string.lower(e.text))
                if pass == 1 and hit then
                    rn = rn + 1 add("* " .. e.text)
                elseif pass == 2 and not hit and not seenName[e.name] then
                    seenName[e.name] = true rn = rn + 1 add(e.text)
                end
            end
        end
    end
    if rn == 0 then add("(tidak ada)") end

    add("== ATTRIBUTE BERUBAH (sekitar pengumuman) ==")
    local an = 0
    for _, e in ipairs(probeLog) do
        if e.kind == "attr" and e.t >= t0 - 6 and an < 10 then an = an + 1 add(e.text) end
    end
    if an == 0 then add("(tidak ada)") end

    add("== ATTRIBUTE SAAT INI (workspace / ReplicatedStorage) ==")
    local cn = 0
    for _, inst in ipairs({ workspace, game:GetService("ReplicatedStorage") }) do
        for k, v in pairs(inst:GetAttributes()) do
            if cn < 10 then cn = cn + 1 add(inst.Name .. "." .. tostring(k) .. " = " .. brief(v)) end
        end
    end
    if cn == 0 then add("(tidak ada)") end

    add("== TEKS DI LAYAR SAAT INI ==")
    local pg = LocalPlayer:FindFirstChild("PlayerGui")
    local tn, seenTxt, it = 0, {}, 0
    if pg then
        for _, d in ipairs(pg:GetDescendants()) do
            it = it + 1
            if it % 1500 == 0 then task.wait() end
            if tn >= 12 or not running then break end
            if d:IsA("TextLabel") or d:IsA("TextButton") then
                local txt = (d.Text:gsub("<[^>]+>", ""))
                txt = (txt:gsub("%s+", " "))
                if #txt > 2 and not seenTxt[txt] and d.TextTransparency < 0.99 and shownGui(d, pg) then
                    seenTxt[txt] = true
                    tn = tn + 1
                    add(txt:sub(1, 90))
                end
            end
        end
    end
    if tn == 0 then add("(tidak ada)") end

    add("== OBJEK DI MAP dengan nama anomal/tear/rift ==")
    local en, iter = 0, 0
    for _, d in ipairs(workspace:GetDescendants()) do
        if en >= 10 or iter > 80000 or not running then break end
        iter = iter + 1
        if iter % 1500 == 0 then task.wait() end -- nyicil, biar tidak bikin lag/macet
        if (d:IsA("Model") or d:IsA("BasePart") or d:IsA("Folder")) and hasKw(string.lower(d.Name)) then
            local m = d:FindFirstAncestorOfClass("Model")
            if not (Players:GetPlayerFromCharacter(d) or (m and Players:GetPlayerFromCharacter(m))) then
                local pos = posOf(d)
                en = en + 1
                add(d.ClassName .. " " .. d:GetFullName()
                    .. (pos and (" @ " .. ("%.0f, %.0f, %.0f"):format(pos.X, pos.Y, pos.Z)) or ""))
            end
        end
    end
    if en == 0 then add("(tidak ada)") end

    local text = table.concat(lines, "\n")
    text = (text:gsub("```", "~~~"))
    text = (text:gsub("[^\n\32-\126]", "?")) -- buang karakter non-ASCII / byte rusak
    text = text:sub(1, 3500)
    send("UPD", {
        username = CFG.BOT_UPDATE,
        embeds = {{
            title = "🔬 Probe anomaly (debug)",
            color = 0x95A5A6,
            description = "```\n" .. text .. "\n```",
            footer = footerBlock("PROBE"),
        }},
    })
end

-- Dipanggil kalau ada PENGUMUMAN tear (atau object, kalau ANOMALY_OBJECT_TRIGGER = true).
-- Koordinat cuma dipakai kalau ada object tear yang muncul di sekitar waktu pengumuman.
local function triggerAnomaly()
    if os.clock() - lastAnomaly < CFG.ANOMALY_COOLDOWN then
        if CFG.DEBUG then print("[FishIt:anomaly] dilewati (cooldown)") end
        return
    end
    local t0 = os.clock()
    lastAnomaly = t0
    task.delay(3, function() -- tunggu sebentar biar object tear sempat ke-load
        if not running then return end
        -- kumpulkan object efek tear yang muncul sekitar pengumuman, ambil titik tengahnya
        local pts = {}
        for i = #cands, 1, -1 do
            local c = cands[i]
            if c.o.Parent and c.t >= t0 - 6 then
                local okp, bp = pcall(basePosOf, c.o)
                if okp and bp and (math.abs(bp.X) > 1 or math.abs(bp.Z) > 1) then pts[#pts + 1] = bp end
            end
        end
        local pos
        for i = #folderCands, 1, -1 do
            local c = folderCands[i]
            if c.o.Parent and c.t >= t0 - 8 then
                local okp, fp = pcall(function()
                    if c.o:IsA("Attachment") then return c.o.WorldPosition end
                    if c.o:IsA("Vector3Value") then return c.o.Value end
                    return basePosOf(c.o)
                end)
                if okp and fp and (math.abs(fp.X) > 1 or math.abs(fp.Z) > 1) then pos = fp break end
            end
        end
        if not pos and #pts > 0 then
            -- pilih kelompok titik (radius 200 stud) yang anggotanya paling banyak
            local best, bestN = pts[1], 0
            for _, a in ipairs(pts) do
                local cnt = 0
                for _, b in ipairs(pts) do
                    local dx, dz = a.X - b.X, a.Z - b.Z
                    if math.sqrt(dx * dx + dz * dz) <= 200 then cnt = cnt + 1 end
                end
                if cnt > bestN then best, bestN = a, cnt end
            end
            local sx, sz, n, miny = 0, 0, 0, math.huge
            for _, bp in ipairs(pts) do
                local dx, dz = bp.X - best.X, bp.Z - best.Z
                if math.sqrt(dx * dx + dz * dz) <= 200 then -- cuma yang satu kelompok
                    sx, sz, n = sx + bp.X, sz + bp.Z, n + 1
                    if bp.Y < miny then miny = bp.Y end
                end
            end
            pos = Vector3.new(sx / n, miny, sz / n)
        end
        if CFG.DEBUG then print("[FishIt:anomaly] kirim notif | posisi:", pos and tostring(pos) or "tidak ada") end
        local ok, err = pcall(sendAnomaly, pos)
        if not ok then
            warn("[FishIt] error kirim anomaly:", err)
            setStatus("UPD", "Error anomaly: " .. tostring(err), false)
        end
        -- laporan probe belakangan, di thread sendiri, supaya tidak pernah menahan notif utama
        if CFG.ANOMALY_PROBE then
            task.spawn(function()
                local ok2, err2 = pcall(sendProbeReport, t0)
                if not ok2 then
                    warn("[FishIt] error probe:", err2)
                    setStatus("UPD", "Probe error: " .. tostring(err2), false)
                    send("UPD", {
                        username = CFG.BOT_UPDATE,
                        content = ("Probe error: " .. tostring(err2)):gsub("[^\n\32-\126]", "?"):sub(1, 500),
                    })
                end
            end)
        end
    end)
end

local function ancestorHandled(o)
    local p = o.Parent
    while p and p ~= workspace do
        if handled[p] then return true end
        p = p.Parent
    end
    return false
end

track(workspace.DescendantAdded:Connect(function(o)
    if not running then return end
    if CFG.ANOMALY_PROBE then pcall(probeObject, o) end
    if CFG.DEBUG_NEW_OBJECTS and (o:IsA("Model") or o:IsA("Folder"))
        and (o.Parent == workspace or (o.Parent and o.Parent.Parent == workspace))
        and not Players:GetPlayerFromCharacter(o) then
        print("[FishIt:new]", o.ClassName, o:GetFullName())
    end

    if not CFG.ENABLE_ANOMALY then return end
    local isTrigger = CFG.ANOMALY_OBJECT_TRIGGER and nameMatches(o.Name, CFG.ANOMALY_KEYWORD)
    local isPos = nameMatches(o.Name, CFG.ANOMALY_POS_KEYWORDS)
    if not (isTrigger or isPos) then return end
    if handled[o] or ancestorHandled(o) then return end
    handled[o] = true
    if isPos then
        cands[#cands + 1] = { o = o, t = os.clock() }
        if #cands > 40 then table.remove(cands, 1) end
    end
    if CFG.DEBUG then print("[FishIt:anomaly] object cocok (dicatat):", o:GetFullName()) end
    if isTrigger then triggerAnomaly() end
end))

------------------------------------------------------------
-- 2) BOSS KALAH  -> webhook UPD
------------------------------------------------------------
local lastBoss = {}

local function sendBoss(boss)
    if os.clock() - (lastBoss[boss] or -math.huge) < CFG.BOSS_COOLDOWN then return end
    lastBoss[boss] = os.clock()
    send("UPD", {
        username = CFG.BOT_UPDATE,
        content = ("**KALAHKAN BOSS %s GUYS! LESGOOOO** @everyone"):format(string.upper(boss)),
        allowed_mentions = { parse = { "everyone" } },
        embeds = {{
            author = authorBlock(),
            title = "🏆 Boss " .. boss .. " dikalahkan!",
            color = 0xF1A60F,
            fields = {
                { name = "💀 Boss",   value = "`" .. boss .. "`",         inline = true },
                { name = "👥 Server", value = "`" .. serverInfo() .. "`", inline = true },
                { name = "🔗 Join",   value = joinLink(),                 inline = false },
            },
            footer = footerBlock("CORE IT UPD"),
            timestamp = isoNow(),
        }},
    })
end

local function checkBossText(text)
    if not running or not CFG.ENABLE_BOSS then return end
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

local startClock = os.clock()

local function plainText(s)
    return (tostring(s or ""):gsub("<[^>]+>", "")) -- buang tag rich text
end

local function hasAnomalyKw(low)
    for _, kw in ipairs(kwList(CFG.ANOMALY_TEXT_KEYWORDS)) do
        if kw ~= "" and string.find(low, kw, 1, true) then return true end
    end
    return false
end

-- chat: cuma pesan SISTEM (bukan chat player, biar orang ngetik "anomaly" tidak memicu notif)
pcall(function()
    track(TextChatService.MessageReceived:Connect(function(m)
        checkBossText(m.Text)
        if running and CFG.ENABLE_ANOMALY and CFG.ANOMALY_WATCH_TEXT
            and not m.TextSource and os.clock() - startClock > 5
            and hasAnomalyKw(string.lower(plainText(m.Text))) then
            if CFG.DEBUG then print("[FishIt:anomaly] chat sistem cocok:", m.Text) end
            triggerAnomaly()
        end
    end))
end)

if CFG.BOSS_WATCH_GUI then
    task.spawn(function()
        local pg = LocalPlayer:WaitForChild("PlayerGui")
        local function watchLabel(l)
            if not l:IsA("TextLabel") then return end
            checkBossText(l.Text)
            l:GetPropertyChangedSignal("Text"):Connect(function() checkBossText(l.Text) end)
        end
        for _, d in ipairs(pg:GetDescendants()) do watchLabel(d) end
        track(pg.DescendantAdded:Connect(watchLabel))
    end)
end

-- Pengumuman tear di layar (contoh: "A new Anomaly Tear has opened somewhere in the world...").
-- Dicek berkala: notif dikirim saat ada teks berkeyword yang BARU TAMPIL / berubah isi,
-- jadi tetap kena walau game cuma menampilkan/menyembunyikan label yang sama.
-- Teks yang sudah ada waktu script dijalankan diabaikan.
task.spawn(function()
    local pg = LocalPlayer:WaitForChild("PlayerGui")

    local function shown(g)
        local p = g
        while p and p ~= pg do
            if p:IsA("GuiObject") and not p.Visible then return false end
            if p:IsA("LayerCollector") and p.Enabled == false then return false end
            p = p.Parent
        end
        return p == pg
    end

    local active = {}      -- label -> teks (angka diganti #) yang sedang tampil
    local firstScan = true

    while running do
        if CFG.ENABLE_ANOMALY and CFG.ANOMALY_WATCH_TEXT then
            local now, fired = {}, false
            for _, d in ipairs(pg:GetDescendants()) do
                if d:IsA("TextLabel") or d:IsA("TextButton") then
                    local low = string.lower(plainText(d.Text))
                    if low ~= "" and hasAnomalyKw(low) and d.TextTransparency < 0.99 and shown(d) then
                        local norm = (low:gsub("%d+", "#"))
                        now[d] = norm
                        if active[d] ~= norm and not firstScan then
                            fired = true
                            if CFG.DEBUG then print("[FishIt:anomaly] teks layar cocok:", d:GetFullName(), "|", d.Text) end
                        end
                    end
                end
            end
            active, firstScan = now, false
            if fired then triggerAnomaly() end
        end
        task.wait(math.max(0.5, tonumber(CFG.ANOMALY_POLL_SEC) or 2))
    end
end)

-- Kalau game pakai RemoteEvent buat boss:
-- game:GetService("ReplicatedStorage").<path>.OnClientEvent:Connect(function(name) sendBoss(name) end)

------------------------------------------------------------
-- 3) PLAYER AFK  -> webhook AFK
------------------------------------------------------------
local lastSignal   = {}
local lastFishUnix = {}
local afkSent      = {}

local watchSet = {}
for _, n in ipairs(CFG.WATCHLIST) do watchSet[string.lower(n)] = true end
local function watched(plr)
    return next(watchSet) == nil or watchSet[string.lower(plr.Name)] == true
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
    local img = getBust(plr.UserId)
    local author = { name = "@" .. plr.Name }
    if img then author.icon_url = img end
    local embed = {
        author = author,
        title = "💤 Player AFK",
        color = minutes >= CFG.AFK_RED_MIN and 0xE74C3C or 0xF1C40F,
        fields = {
            { name = "⏱️ Idle",             value = ("`%d menit`"):format(minutes), inline = true },
            { name = "🎣 Terakhir Mancing", value = ("<t:%d:R>"):format(lastTs),    inline = true },
        },
        footer = footerBlock("Notification by " .. CFG.BRAND),
        timestamp = isoNow(),
    }
    if img then embed.thumbnail = { url = img } end
    send("AFK", { username = CFG.BOT_AFK, embeds = { embed } })
end

task.spawn(function()
    while running do
        for _, plr in ipairs(Players:GetPlayers()) do
            if watched(plr) then
                lastFishUnix[plr] = lastFishUnix[plr] or os.time()
                if isFishing(plr) then
                    afkSent[plr] = nil
                elseif CFG.ENABLE_AFK then
                    local last = lastFishUnix[plr]
                    local idleMin = math.floor((os.time() - last) / 60)
                    if idleMin >= CFG.AFK_MINUTES then
                        local sent = afkSent[plr]
                        local again = CFG.AFK_REPEAT_MIN > 0 and sent
                            and (os.time() - sent) >= CFG.AFK_REPEAT_MIN * 60
                        if not sent or again then
                            afkSent[plr] = os.time()
                            task.spawn(function() pcall(sendAFK, plr, idleMin, last) end)
                        end
                    end
                end
            end
        end
        task.wait(2) -- harus rapat, FLAG_Fishing cuma true sesaat
    end
end)

track(Players.PlayerRemoving:Connect(function(plr)
    lastSignal[plr], lastFishUnix[plr], afkSent[plr] = nil, nil, nil
end))

task.spawn(function()
    while running do
        task.wait(30)
        if CFG.DEBUG then
            for _, plr in ipairs(Players:GetPlayers()) do
                if watched(plr) then
                    local idle = math.floor((os.time() - (lastFishUnix[plr] or os.time())) / 60)
                    print(("[FishIt:AFK] %s | fishing=%s | idle=%d menit"):format(
                        plr.Name, tostring(isFishing(plr)), idle))
                end
            end
        end
    end
end)

------------------------------------------------------------
-- 4) PLAYER MASUK / KELUAR  -> webhook UPD
------------------------------------------------------------
local joinedAt = {} -- plr -> { t = waktu masuk, known = true kalau masuknya kelihatan oleh script }
for _, plr in ipairs(Players:GetPlayers()) do
    joinedAt[plr] = { t = os.time(), known = false }
end

local function fmtDur(sec)
    sec = math.max(0, math.floor(sec))
    local h, m = math.floor(sec / 3600), math.floor((sec % 3600) / 60)
    if h > 0 then return ("%d jam %d menit"):format(h, m) end
    if m > 0 then return ("%d menit"):format(m) end
    return ("%d detik"):format(sec)
end

local function sendJoinLeave(joined, userId, name, display, count, dur)
    local img = getBust(userId)
    local profile = "https://www.roblox.com/users/" .. tostring(userId) .. "/profile"
    local author = { name = "@" .. name, url = profile }
    if img then author.icon_url = img end

    local fields = {
        { name = "👤 Username",     value = "`" .. name .. "`",    inline = true },
        { name = "🏷️ Display Name", value = "`" .. display .. "`", inline = true },
        { name = "👥 Server",       value = ("`%d/%d`"):format(count, Players.MaxPlayers), inline = true },
    }
    if dur then
        fields[#fields + 1] = { name = "⏱️ Durasi di server", value = "`" .. dur .. "`", inline = true }
    end
    fields[#fields + 1] = { name = "🔗 Profil", value = ("[Buka profil Roblox](%s)"):format(profile), inline = false }

    local embed = {
        author = author,
        title = joined and "🟢 Player masuk server" or "🔴 Player keluar server",
        color = joined and 0x2ECC71 or 0xE74C3C,
        fields = fields,
        footer = footerBlock("CORE IT UPD"),
        timestamp = isoNow(),
    }
    if img then embed.thumbnail = { url = img } end
    send("UPD", { username = CFG.BOT_UPDATE, embeds = { embed } })
end

track(Players.PlayerAdded:Connect(function(plr)
    joinedAt[plr] = { t = os.time(), known = true }
    if not running or not CFG.ENABLE_JOINLEAVE or plr == LocalPlayer then return end
    local name, display, uid, count = plr.Name, plr.DisplayName, plr.UserId, #Players:GetPlayers()
    task.spawn(function() pcall(sendJoinLeave, true, uid, name, display, count, nil) end)
end))

track(Players.PlayerRemoving:Connect(function(plr)
    local j = joinedAt[plr]
    joinedAt[plr] = nil
    if not running or not CFG.ENABLE_JOINLEAVE or plr == LocalPlayer then return end
    local name, display, uid = plr.Name, plr.DisplayName, plr.UserId
    local count = math.max(#Players:GetPlayers() - 1, 0)
    local dur = j and (fmtDur(os.time() - j.t) .. (j.known and "" or " (sejak script jalan)")) or nil
    task.spawn(function() pcall(sendJoinLeave, false, uid, name, display, count, dur) end)
end))

------------------------------------------------------------
-- MENU (GUI)
------------------------------------------------------------
local function mk(class, props, parent)
    local o = Instance.new(class)
    for k, v in pairs(props) do o[k] = v end
    o.Parent = parent
    return o
end
local function corner(o, r) Instance.new("UICorner", o).CornerRadius = UDim.new(0, r or 6) end

local guiParent
pcall(function() guiParent = (gethui and gethui()) or game:GetService("CoreGui") end)
if not guiParent then guiParent = LocalPlayer:WaitForChild("PlayerGui") end

local oldGui = guiParent:FindFirstChild("FishItWebhookMenu")
if oldGui then oldGui:Destroy() end

local WHITE = Color3.new(1, 1, 1)
local BOX   = Color3.fromRGB(35, 35, 48)
local ON    = Color3.fromRGB(50, 140, 80)
local OFF   = Color3.fromRGB(110, 60, 60)
local CYAN  = Color3.fromRGB(150, 220, 255)

gui = mk("ScreenGui", { Name = "FishItWebhookMenu", ResetOnSpawn = false }, guiParent)

local fullSize = UDim2.new(0, IS_MOBILE and 300 or 330, 0, IS_MOBILE and 300 or 360)
local frame = mk("Frame", {
    Size = fullSize, Position = UDim2.new(0, 10, 0, 10),
    BackgroundColor3 = Color3.fromRGB(20, 20, 28), BackgroundTransparency = 0.1,
    BorderSizePixel = 0, Active = true, Draggable = true,
}, gui)
corner(frame, 8)

mk("TextLabel", {
    Size = UDim2.new(1, -80, 0, 26), Position = UDim2.new(0, 10, 0, 4),
    BackgroundTransparency = 1, Font = Enum.Font.GothamBold, TextSize = 14,
    TextColor3 = WHITE, TextXAlignment = Enum.TextXAlignment.Left,
    Text = "Fish It Webhook",
}, frame)

local closeBtn = mk("TextButton", {
    Size = UDim2.new(0, 24, 0, 24), Position = UDim2.new(1, -30, 0, 5),
    BackgroundColor3 = Color3.fromRGB(180, 50, 50), Text = "X", TextColor3 = WHITE,
    Font = Enum.Font.GothamBold, TextSize = 12,
}, frame)
corner(closeBtn)

local minBtn = mk("TextButton", {
    Size = UDim2.new(0, 24, 0, 24), Position = UDim2.new(1, -60, 0, 5),
    BackgroundColor3 = Color3.fromRGB(90, 90, 105), Text = "-", TextColor3 = WHITE,
    Font = Enum.Font.GothamBold, TextSize = 14,
}, frame)
corner(minBtn)

local content = mk("ScrollingFrame", {
    Size = UDim2.new(1, 0, 1, -34), Position = UDim2.new(0, 0, 0, 34),
    BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 4,
    CanvasSize = UDim2.new(0, 0, 0, 416),
}, frame)

-- bagian webhook: label + kolom URL + Simpan/Tes + status
local function makeHookSection(y, kind, title, botKey)
    local key = KEYS[kind]

    mk("TextLabel", {
        Size = UDim2.new(1, -20, 0, 16), Position = UDim2.new(0, 10, 0, y),
        BackgroundTransparency = 1, Font = Enum.Font.GothamBold, TextSize = 11,
        TextColor3 = CYAN, TextXAlignment = Enum.TextXAlignment.Left,
        Text = title,
    }, content)

    local urlBox = mk("TextBox", {
        Size = UDim2.new(1, -20, 0, 26), Position = UDim2.new(0, 10, 0, y + 18),
        BackgroundColor3 = BOX, TextColor3 = WHITE, Font = Enum.Font.Gotham, TextSize = 11,
        PlaceholderColor3 = Color3.fromRGB(140, 140, 150), ClearTextOnFocus = false,
        TextXAlignment = Enum.TextXAlignment.Left, Text = "",
        PlaceholderText = "Tempel URL webhook di sini",
    }, content)
    corner(urlBox)

    local saveBtn = mk("TextButton", {
        Size = UDim2.new(0.5, -14, 0, 26), Position = UDim2.new(0, 10, 0, y + 48),
        BackgroundColor3 = ON, Text = "Simpan", TextColor3 = WHITE,
        Font = Enum.Font.GothamBold, TextSize = 12,
    }, content)
    corner(saveBtn)

    local testBtn = mk("TextButton", {
        Size = UDim2.new(0.5, -14, 0, 26), Position = UDim2.new(0.5, 4, 0, y + 48),
        BackgroundColor3 = Color3.fromRGB(70, 90, 160), Text = "Tes", TextColor3 = WHITE,
        Font = Enum.Font.GothamBold, TextSize = 12,
    }, content)
    corner(testBtn)

    local statusLabel = mk("TextLabel", {
        Size = UDim2.new(1, -20, 0, 30), Position = UDim2.new(0, 10, 0, y + 78),
        BackgroundColor3 = BOX, Font = Enum.Font.Gotham, TextSize = 10, TextWrapped = true,
        TextColor3 = Color3.fromRGB(200, 200, 210), TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center, Text = "",
    }, content)
    corner(statusLabel)
    mk("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, statusLabel)

    statusHooks[kind] = function(text, good)
        statusLabel.Text = text
        statusLabel.TextColor3 = good and Color3.fromRGB(120, 220, 140) or Color3.fromRGB(240, 120, 120)
    end

    local function refreshUi()
        if validUrl(CFG[key]) then
            urlBox.PlaceholderText = "Tersimpan: " .. mask(CFG[key])
            statusLabel.Text = "Webhook " .. kind .. " tersimpan. Tekan Tes buat cek."
            statusLabel.TextColor3 = CYAN
        else
            urlBox.PlaceholderText = "Tempel URL webhook di sini"
            statusLabel.Text = "Belum ada webhook " .. kind .. ". Tempel URL lalu tekan Simpan."
            statusLabel.TextColor3 = Color3.fromRGB(240, 190, 100)
        end
    end
    refreshUi()

    local function applyUrlFromBox()
        local u = trim(urlBox.Text)
        if u == "" then return true end
        if not validUrl(u) then
            setStatus(kind, "URL tidak valid. Harus berbentuk https://discord.com/api/webhooks/ID/TOKEN", false)
            return false
        end
        CFG[key] = u
        urlBox.Text = ""
        saveSettings()
        refreshUi()
        return true
    end

    saveBtn.MouseButton1Click:Connect(function()
        if trim(urlBox.Text) == "" then
            setStatus(kind, "Kolom URL kosong.", false)
            return
        end
        if applyUrlFromBox() then setStatus(kind, "Tersimpan. Tekan Tes buat cek.", true) end
    end)

    local testing = false
    testBtn.MouseButton1Click:Connect(function()
        if testing then return end
        testing = true
        task.spawn(function()
            if applyUrlFromBox() then
                setStatus(kind, "Mengirim tes...", true)
                local ok, info = postNow(kind, {
                    username = CFG[botKey],
                    content = "Tes webhook " .. kind .. " Fish It berhasil (" .. wibTime() .. ")",
                })
                if ok then
                    setStatus(kind, "Tes berhasil (" .. tostring(info) .. "). Cek channel Discord-nya.", true)
                else
                    setStatus(kind, tostring(info), false)
                end
            end
            testing = false
        end)
    end)
end

makeHookSection(0,   "UPD", "Webhook CORE IT UPD (Anomaly + Boss)", "BOT_UPDATE")
makeHookSection(116, "AFK", "Webhook CORE IT AFK (Player AFK)",     "BOT_AFK")

-- toggle
local function makeToggle(x, y, label, key)
    local b = mk("TextButton", {
        Size = UDim2.new(0.5, -14, 0, 26),
        Position = (x == 0) and UDim2.new(0, 10, 0, y) or UDim2.new(0.5, 4, 0, y),
        TextColor3 = WHITE, Font = Enum.Font.GothamBold, TextSize = 11,
    }, content)
    corner(b)
    local function refresh()
        b.Text = label .. ": " .. (CFG[key] and "ON" or "OFF")
        b.BackgroundColor3 = CFG[key] and ON or OFF
    end
    b.MouseButton1Click:Connect(function()
        CFG[key] = not CFG[key]
        refresh()
        saveSettings()
    end)
    refresh()
end

makeToggle(0, 238, "AFK", "ENABLE_AFK")
makeToggle(1, 238, "Anomaly", "ENABLE_ANOMALY")
makeToggle(0, 270, "Boss", "ENABLE_BOSS")
makeToggle(1, 270, "Pet=mancing", "PET_COUNTS")
makeToggle(0, 302, "Log console", "DEBUG")
makeToggle(0, 334, "Probe lokasi", "ANOMALY_PROBE")
makeToggle(0, 366, "Join/Leave", "ENABLE_JOINLEAVE")

-- tombol tes: kirim laporan probe sekarang juga (buat ngecek jalurnya tanpa nunggu tear)
local probeTestBtn = mk("TextButton", {
    Size = UDim2.new(0.5, -14, 0, 26), Position = UDim2.new(0.5, 4, 0, 334),
    BackgroundColor3 = Color3.fromRGB(70, 90, 160), Text = "Tes probe sekarang",
    TextColor3 = WHITE, Font = Enum.Font.GothamBold, TextSize = 11,
}, content)
corner(probeTestBtn)
probeTestBtn.MouseButton1Click:Connect(function()
    task.spawn(function()
        setStatus("UPD", "Menyusun laporan probe...", true)
        local ok, err = pcall(sendProbeReport, os.clock())
        if ok then
            setStatus("UPD", "Laporan probe diantrekan, tunggu beberapa detik di Discord.", true)
        else
            setStatus("UPD", "Probe error: " .. tostring(err), false)
        end
    end)
end)

-- AFK menit
local afkRow = mk("Frame", {
    Size = UDim2.new(0.5, -14, 0, 26), Position = UDim2.new(0.5, 4, 0, 302),
    BackgroundTransparency = 1,
}, content)
mk("TextLabel", {
    Size = UDim2.new(0.62, 0, 1, 0), BackgroundTransparency = 1, Font = Enum.Font.Gotham,
    TextSize = 12, TextColor3 = WHITE, TextXAlignment = Enum.TextXAlignment.Left,
    Text = "AFK (menit)",
}, afkRow)
local afkBox = mk("TextBox", {
    Size = UDim2.new(0.38, 0, 1, 0), Position = UDim2.new(0.62, 0, 0, 0),
    BackgroundColor3 = BOX, TextColor3 = WHITE, Font = Enum.Font.Gotham, TextSize = 12,
    ClearTextOnFocus = false, Text = tostring(CFG.AFK_MINUTES),
}, afkRow)
corner(afkBox)
afkBox.FocusLost:Connect(function()
    local n = tonumber(afkBox.Text)
    if n then
        CFG.AFK_MINUTES = math.clamp(math.floor(n), 1, 600)
        saveSettings()
    end
    afkBox.Text = tostring(CFG.AFK_MINUTES)
end)

-- minimize / close
local minimized = false
minBtn.MouseButton1Click:Connect(function()
    minimized = not minimized
    content.Visible = not minimized
    frame.Size = minimized and UDim2.new(0, 200, 0, 34) or fullSize
    minBtn.Text = minimized and "+" or "-"
end)

closeBtn.MouseButton1Click:Connect(function()
    G.FishItWebhookStop()
end)

print("[FishIt Webhook v4] aktif | support http:", httpRequest ~= nil,
    "| UPD valid:", validUrl(CFG.WEBHOOK_UPD), "| AFK valid:", validUrl(CFG.WEBHOOK_AFK))
