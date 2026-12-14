--[[
* questguide - Windcrest FFXIV-style quest guide.
*
* Asks the server (!quests) which missions and quests this character can start or
* continue right now, then shows them in a tracker with the NPC to see, the distance
* and an arrow pointing the way. Needs the Windcrest server's !quests command.
*
* Commands:
*   /qg            show or hide the quest list
*   /qg refresh    ask the server again
*   /qg all        list everything (not just the closest few)
*   /qg line       turn the line to the quest NPC on or off
*   /qg line target   turn a line to your current target on or off
*   /qg travel     turn auto-travel and the Go buttons on or off (off by default)
*   /qg go         auto-travel to the tracked quest's NPC (and talk to them)
*   /qg stop       stop auto-travel (moving yourself also stops it)
*   /qg talk       turn talking to the NPC on arrival on or off
--]]

addon.name    = 'questguide';
addon.author  = 'Windcrest';
addon.version = '1.0';
addon.desc    = 'FFXIV-style quest tracker for the Windcrest server.';

require('common');
local imgui = require('imgui');
local ffi   = require('ffi');
local d3d8  = require('d3d8');

-----------------------------------
-- World -> screen, using the game's own camera matrices
-----------------------------------
local cam = { ok = false };

local function captureCamera()
    local dev = d3d8.get_device();
    if dev == nil then cam.ok = false; return; end
    local r1, view = dev:GetTransform(ffi.C.D3DTS_VIEW);
    local r2, proj = dev:GetTransform(ffi.C.D3DTS_PROJECTION);
    local r3, vp   = dev:GetViewport();
    if view == nil or proj == nil or vp == nil then cam.ok = false; return; end
    cam.view, cam.proj = view, proj;
    cam.vx, cam.vy, cam.vw, cam.vh = vp.X, vp.Y, vp.Width, vp.Height;
    cam.ok = true;
end

local function mul(v, m)
    return
        v[1] * m._11 + v[2] * m._21 + v[3] * m._31 + v[4] * m._41,
        v[1] * m._12 + v[2] * m._22 + v[3] * m._32 + v[4] * m._42,
        v[1] * m._13 + v[2] * m._23 + v[3] * m._33 + v[4] * m._43,
        v[1] * m._14 + v[2] * m._24 + v[3] * m._34 + v[4] * m._44;
end

-- Game position (X east-west, Y north-south, Z height) -> screen x, y or nil if behind the camera.
local function worldToScreen(x, y, z)
    if not cam.ok then return nil; end
    local a, b, c, d = mul({ x, z, y, 1 }, cam.view);
    a, b, c, d = mul({ a, b, c, d }, cam.proj);
    if d <= 0.1 then return nil; end
    local nx, ny = a / d, b / d;
    return cam.vx + (nx + 1) * 0.5 * cam.vw, cam.vy + (1 - ny) * 0.5 * cam.vh;
end

local qg = {
    entries    = {},      -- shown list
    pending    = nil,     -- list being received
    total      = 0,
    showList   = { true },
    tracked    = nil,     -- key of the tracked entry
    nextAsk    = 0,       -- os.clock() time to send !quests (0 = nothing queued)
    lastAsk    = -100,
    showAll    = false,
    zone       = 0,
    questLine  = true,    -- line + marker to the tracked quest NPC
    targetLine = false,   -- line to the current target (/qg line target)
    autoTravel = false,   -- Go buttons / auto-travel (/qg travel on); needs the server's !route
    autoTalk   = true,    -- start the conversation when auto-travel arrives (/qg talk)
};

local targetNpc; -- defined below

local colors = {
    story    = { 1.00, 0.82, 0.35, 1.0 },
    progress = { 0.55, 0.90, 0.55, 1.0 },
    avail    = { 0.85, 0.85, 0.90, 1.0 },
    dim      = { 0.65, 0.65, 0.70, 1.0 },
    arrow    = { 1.00, 0.82, 0.35, 1.0 },
};

-----------------------------------
-- Helpers
-----------------------------------
local function currentZone()
    return AshitaCore:GetMemoryManager():GetParty():GetMemberZone(0);
end

local function askSoon(delay)
    local at = os.clock() + (delay or 0);
    -- never ask more than once every 8 seconds
    if at < qg.lastAsk + 8 then
        at = qg.lastAsk + 8;
    end
    if qg.nextAsk == 0 or at < qg.nextAsk then
        qg.nextAsk = at;
    end
end

local function entryKey(e)
    return e.name .. '|' .. e.where;
end

-- Player position as (east-west, north-south) and facing, from the client.
local function playerPos()
    local p = GetPlayerEntity();
    if p == nil then return nil; end
    local pos = p.Movement.LocalPosition;
    return pos.X, pos.Y, pos.Yaw;
end

-- Target position: the live entity if the client has it, else the server's coordinates.
local function targetPos(e)
    if e.npcId > 0 then
        local idx = bit.band(e.npcId, 0xFFF);
        local ent = GetEntity(idx);
        if ent ~= nil and ent.ServerId == e.npcId then
            return ent.Movement.LocalPosition.X, ent.Movement.LocalPosition.Y, idx;
        end
    end
    -- server sends x, y(height), z: the client's horizontal pair is X / Y
    return e.x, e.z, nil;
end

-- Distance in yalms and angle relative to where the character faces (0 = ahead).
local function guide(e)
    if e.zone ~= qg.zone or (e.npcId == 0 and e.x == 0 and e.z == 0) then
        return nil;
    end
    local px, py, yaw = playerPos();
    if px == nil then return nil; end
    local tx, ty = targetPos(e);
    local dx, dy = tx - px, ty - py;
    local dist = math.sqrt(dx * dx + dy * dy);
    local rel = math.atan2(dy, dx) - yaw;
    return dist, rel;
end

local function relWord(rel)
    local deg = (math.deg(rel) + 540) % 360 - 180; -- -180..180, positive = left
    local a = math.abs(deg);
    if a <= 25 then return 'ahead'; end
    if a >= 155 then return 'behind'; end
    local side = deg > 0 and 'left' or 'right';
    if a < 70 then return 'ahead-' .. side; end
    if a > 110 then return 'behind-' .. side; end
    return side;
end

-- Arrow pointing the way: up = straight ahead.
local function drawArrow(cx, cy, size, rel)
    local dl = imgui.GetWindowDrawList();
    local a = -rel; -- screen y grows downward
    local function pt(r, ang)
        return { cx + r * math.sin(ang + a) * -1, cy - r * math.cos(ang + a) };
    end
    local tip   = pt(size, 0);
    local left  = pt(size * 0.75, math.rad(140));
    local right = pt(size * 0.75, math.rad(-140));
    local notch = pt(size * 0.25, math.pi);
    local col = imgui.GetColorU32(colors.arrow);
    dl:AddTriangleFilled(tip, left, notch, col);
    dl:AddTriangleFilled(tip, notch, right, col);
end

-- Line on the ground from the character to a point, plus a marker over it.
local function drawGroundLine(tx, ty, tz, color, marker)
    local p = GetPlayerEntity();
    if p == nil or not cam.ok then return; end
    local l = p.Movement.LocalPosition;
    local dx, dy = tx - l.X, ty - l.Y;
    local dist = math.sqrt(dx * dx + dy * dy);
    if dist < 1.5 then return; end

    local dl = imgui.GetBackgroundDrawList();
    local steps = math.max(8, math.min(48, math.floor(dist)));
    local prevx, prevy;
    for i = 1, steps do
        local f = i / steps;
        local sx, sy = worldToScreen(l.X + dx * f, l.Y + dy * f, l.Z + (tz - l.Z) * f);
        if sx and prevx then
            -- fade in near the character so it doesn't cover them
            local alpha = math.min(1, f * 4) * color[4];
            dl:AddLine({ prevx, prevy }, { sx, sy }, imgui.GetColorU32({ color[1], color[2], color[3], alpha }), 4);
        end
        prevx, prevy = sx, sy;
    end

    if marker then
        -- FFXIV-style "!" over the NPC's head (smaller Z is higher up in FFXI)
        local mx, my = worldToScreen(tx, ty, tz - 2.6);
        if mx then
            local col = imgui.GetColorU32(color);
            dl:AddCircleFilled({ mx, my }, 13, imgui.GetColorU32({ 0.1, 0.08, 0.02, 0.85 }), 20);
            dl:AddCircle({ mx, my }, 13, col, 20, 2);
            dl:AddRectFilled({ mx - 2, my - 8 }, { mx + 2, my + 3 }, col);
            dl:AddRectFilled({ mx - 2, my + 5 }, { mx + 2, my + 8 }, col);
        end
    end
end

local function screenSize()
    local ok, w, h = pcall(function()
        local io = imgui.GetIO();
        return io.DisplaySize.x, io.DisplaySize.y;
    end);
    if ok and w and w > 0 and h and h > 0 then
        return w, h;
    end
    return 1920, 1080;
end

local function trackedEntry()
    for _, e in ipairs(qg.entries) do
        if entryKey(e) == qg.tracked then return e; end
    end
    return nil;
end

-----------------------------------
-- Auto-travel (Questionable-style): walk the server's navmesh route to the
-- tracked quest NPC, then target them and start the conversation.
-----------------------------------
local travel = nil; -- { entry, points = { {x,y,z}... }, idx, phase, ... }
local routeIn = nil; -- route points being received

local function autoFollow()
    return AshitaCore:GetMemoryManager():GetAutoFollow();
end

local function stopRunning()
    local af = autoFollow();
    af:SetIsAutoRunning(0);
    af:SetFollowDeltaX(0);
    af:SetFollowDeltaY(0);
end

local function stopTravel(reason)
    if travel then
        stopRunning();
        if reason then print('[questguide] ' .. reason); end
    end
    travel = nil;
end

-- Live position of an entry's NPC as game coords (X, Y horizontal, Z height).
local function entryWorldPos(e)
    if e.npcId > 0 then
        local idx = bit.band(e.npcId, 0xFFF);
        local ent = GetEntity(idx);
        if ent ~= nil and ent.ServerId == e.npcId then
            local l = ent.Movement.LocalPosition;
            return l.X, l.Y, l.Z;
        end
    end
    return e.x, e.z, e.y;
end

local function requestRoute()
    local x, y, z = entryWorldPos(travel.entry);
    travel.phase = 'routing';
    travel.askedAt = os.clock();
    routeIn = {};
    -- !route takes server order: x, height, z
    AshitaCore:GetChatManager():QueueCommand(1, ('/say !route %.1f %.1f %.1f'):fmt(x, z, y));
end

local function startTravel(e)
    if e == nil then return; end
    if not qg.autoTravel then
        print('[questguide] Auto-travel is off. Type /qg travel on to turn it on.');
        return;
    end
    if e.zone ~= qg.zone then
        print(('[questguide] %s is in another area (%s). Go there first; Home Point crystals can warp you.'):fmt(e.name, e.where:match(' in (.+)$') or 'another zone'));
        return;
    end
    if e.npcId == 0 and e.x == 0 and e.z == 0 then
        print('[questguide] This step has no NPC to walk to.');
        return;
    end
    travel = { entry = e, points = {}, idx = 1, retries = 0 };
    qg.tracked = entryKey(e);
    requestRoute();
end

local function sendTalk(npcId)
    local idx = bit.band(npcId, 0xFFF);
    local p = { 0x1A, 0x0E, 0x00, 0x00,
        bit.band(npcId, 0xFF), bit.band(bit.rshift(npcId, 8), 0xFF), bit.band(bit.rshift(npcId, 16), 0xFF), bit.band(bit.rshift(npcId, 24), 0xFF),
        bit.band(idx, 0xFF), bit.band(bit.rshift(idx, 8), 0xFF),
        0x00, 0x00 }; -- action 0 = talk
    for _ = 1, 16 do p[#p + 1] = 0x00; end
    AshitaCore:GetPacketManager():AddOutgoingPacket(0x1A, p);
end

local function arrive()
    local e = travel.entry;
    stopRunning();
    if targetNpc(e) and qg.autoTalk and e.npcId > 0 then
        travel.phase = 'talk';
        travel.talkAt = os.clock() + 0.6;
    else
        stopTravel(('Arrived at %s.'):fmt(e.where:match('to (.-) in ') or 'the destination'));
    end
end

local function updateTravel()
    if travel == nil then return; end
    local p = GetPlayerEntity();
    if p == nil then stopTravel(); return; end

    -- Anything else going on (fighting, a cutscene, resting...) cancels the trip.
    if p.Status ~= 0 and p.Status ~= 5 then
        stopTravel('Auto-travel stopped.');
        return;
    end

    local now = os.clock();
    local l = p.Movement.LocalPosition;

    if travel.phase == 'routing' then
        if now - travel.askedAt > 6 then
            stopTravel('No answer from the server for a route.');
        end
        return;
    end

    if travel.phase == 'talk' then
        if now >= travel.talkAt then
            sendTalk(travel.entry.npcId);
            stopTravel();
        end
        return;
    end

    -- phase 'walk'
    local af = autoFollow();
    if travel.running and af:GetIsAutoRunning() == 0 then
        -- the player pressed a movement key: hand control back
        stopTravel('Auto-travel cancelled.');
        return;
    end

    -- Close enough to the NPC itself?
    local nx, ny = entryWorldPos(travel.entry);
    local ndx, ndy = nx - l.X, ny - l.Y;
    if math.sqrt(ndx * ndx + ndy * ndy) < 3.0 then
        arrive();
        return;
    end

    local wp = travel.points[travel.idx];
    if wp == nil then
        -- route ran out but we're not there: head straight for the NPC
        wp = { nx, ny };
    end
    local dx, dy = wp[1] - l.X, wp[2] - l.Y;
    local d = math.sqrt(dx * dx + dy * dy);
    if d < 1.2 and travel.points[travel.idx] then
        travel.idx = travel.idx + 1;
        return;
    end

    af:SetFollowDeltaX(dx / d);
    af:SetFollowDeltaY(dy / d);
    af:SetFollowDeltaZ(0);
    af:SetIsAutoRunning(1);
    travel.running = true;

    -- Stuck? Re-route a few times, then give up.
    if travel.checkAt == nil or now >= travel.checkAt then
        if travel.lastX and math.abs(l.X - travel.lastX) + math.abs(l.Y - travel.lastY) < 0.8 then
            travel.retries = travel.retries + 1;
            if travel.retries > 3 then
                stopTravel('Stuck - walk a few steps yourself and press Go again.');
                return;
            end
            stopRunning();
            travel.running = false;
            requestRoute();
            return;
        end
        travel.lastX, travel.lastY = l.X, l.Y;
        travel.checkAt = now + 1.5;
    end
end

local function onRouteLine(msg)
    if routeIn == nil then return; end
    local pts = msg:match('{R|(.-)}');
    if pts then
        for x, y, z in pts:gmatch('(%-?[%d.]+),(%-?[%d.]+),(%-?[%d.]+)') do
            -- server x, height, z -> game X, Y (north-south), Z (height)
            routeIn[#routeIn + 1] = { tonumber(x), tonumber(z), tonumber(y) };
        end
        return;
    end
    local n = msg:match('{RE|(%d+)}');
    if n and travel and travel.phase == 'routing' then
        travel.points = routeIn;
        travel.idx = 1;
        travel.phase = 'walk';
        travel.checkAt = nil;
        travel.lastX = nil;
        routeIn = nil;
    end
end

local function drawLines()
    captureCamera();
    if not cam.ok then return; end

    -- Quest line: to the tracked quest's NPC, when it's in this zone
    local t = trackedEntry();
    if qg.questLine and t and t.zone == qg.zone and not (t.npcId == 0 and t.x == 0 and t.z == 0) then
        local tx, ty = targetPos(t);
        local tz = t.y;
        local idx = t.npcId > 0 and bit.band(t.npcId, 0xFFF) or nil;
        local ent = idx and GetEntity(idx) or nil;
        if ent ~= nil and ent.ServerId == t.npcId then
            tz = ent.Movement.LocalPosition.Z;
        end
        drawGroundLine(tx, ty, tz, colors.arrow, true);
    end

    -- Target line: to whatever you have targeted (off by default)
    if qg.targetLine then
        local tidx = AshitaCore:GetMemoryManager():GetTarget():GetTargetIndex(0);
        local me = AshitaCore:GetMemoryManager():GetParty():GetMemberTargetIndex(0);
        local ent = tidx and tidx > 0 and tidx ~= me and GetEntity(tidx) or nil;
        if ent ~= nil then
            local l = ent.Movement.LocalPosition;
            drawGroundLine(l.X, l.Y, l.Z, { 0.55, 0.80, 1.0, 0.9 }, false);
        end
    end
end

targetNpc = function (e)
    if e.npcId == 0 then return false; end
    local idx = bit.band(e.npcId, 0xFFF);
    local ent = GetEntity(idx);
    if ent == nil or ent.ServerId ~= e.npcId then
        return false;
    end
    AshitaCore:GetMemoryManager():GetTarget():SetTarget(idx, false);
    return true;
end

-----------------------------------
-- Receiving the server's list
-----------------------------------
ashita.events.register('text_in', 'questguide_text_in', function (e)
    local msg = e.message;
    if msg == nil then return; end

    if msg:find('[Route]', 1, true) then
        onRouteLine(msg);
        e.blocked = true;
        return;
    end

    if msg:find('!quests', 1, true) or msg:find('!route', 1, true) then
        e.blocked = true;
        return;
    end

    if not msg:find('[Quest]', 1, true) then
        return;
    end

    local done, shown, total = msg:match('{END|(%d+)|(%d+)}');
    if done then
        qg.entries = qg.pending or {};
        qg.total = tonumber(total) or #qg.entries;
        qg.pending = nil;
        -- keep the tracked quest if it is still there, else track the first one
        local found = false;
        for _, en in ipairs(qg.entries) do
            if entryKey(en) == qg.tracked then found = true; break; end
        end
        if not found then
            qg.tracked = qg.entries[1] and entryKey(qg.entries[1]) or nil;
        end
        e.blocked = true;
        return;
    end

    local name, where, kind, state, zone, npc, x, y, z =
        msg:match('%[Quest%] (.-) > (.-) {(%u)|(%u)|(%-?%d+)|(%-?%d+)|(%-?%d+)|(%-?%d+)|(%-?%d+)}');
    if name then
        qg.pending = qg.pending or {};
        table.insert(qg.pending, {
            name = name, where = where,
            story = kind == 'M', inProgress = state == 'P',
            zone = tonumber(zone), npcId = tonumber(npc),
            x = tonumber(x), y = tonumber(y), z = tonumber(z),
        });
        e.blocked = true;
    end
end);

-- Re-check after zoning and whenever the quest/mission log changes.
ashita.events.register('packet_in', 'questguide_packet_in', function (e)
    if e.id == 0x000A then
        stopTravel();
        askSoon(6);
    elseif e.id == 0x0056 then
        askSoon(3);
    end
end);

-----------------------------------
-- Stretched game window support
-- When the game window is resized, the game stretches its 1920x1080 picture to
-- fit, but Ashita hands ImGui the unscaled mouse position, so clicks miss.
-- Here clicks are rescaled and matched to our own controls by hand.
-----------------------------------
pcall(ffi.cdef, [[
    void* __stdcall FindWindowA(const char* cls, const char* name);
    int   __stdcall GetClientRect(void* hwnd, void* rect);
]]);
local clientBuf = ffi.new('int32_t[4]');
local gameHwnd = nil;

local function stretch()
    local ok, sx, sy = pcall(function()
        if gameHwnd == nil or gameHwnd == ffi.NULL then
            gameHwnd = ffi.C.FindWindowA('FFXiClass', nil);
        end
        if gameHwnd == nil or gameHwnd == ffi.NULL then return 1, 1; end
        ffi.C.GetClientRect(gameHwnd, ffi.cast('void*', clientBuf));
        local cw, ch = clientBuf[2] - clientBuf[0], clientBuf[3] - clientBuf[1];
        if cw <= 0 or ch <= 0 then return 1, 1; end
        local sw, sh = screenSize();
        return sw / cw, sh / ch;
    end);
    if not ok then return 1, 1; end
    return sx, sy;
end

local input = { click = nil, wheel = 0, rects = {}, newRects = {} };

-- Call right after drawing a control: true if a rescaled click landed on it.
local function clickedItem()
    if input.click == nil then return false; end
    local x1, y1 = imgui.GetItemRectMin();
    local x2, y2 = imgui.GetItemRectMax();
    local cx, cy = input.click[1], input.click[2];
    if cx >= x1 and cx <= x2 and cy >= y1 and cy <= y2 then
        input.click = nil;
        return true;
    end
    return false;
end

-- Call inside a window: remembers where it is, so clicks there are kept from the game.
local function noteWindow()
    local x, y = imgui.GetWindowPos();
    local w, h = imgui.GetWindowSize();
    input.newRects[#input.newRects + 1] = { x, y, x + w, y + h };
    return x, y, w, h;
end

local function pointInRects(x, y)
    for _, r in ipairs(input.rects) do
        if x >= r[1] and x <= r[3] and y >= r[2] and y <= r[4] then return true; end
    end
    return false;
end

ashita.events.register('mouse', 'questguide_mouse', function (e)
    if e.message ~= 513 and e.message ~= 514 and e.message ~= 522 then return; end
    local sx, sy = stretch();
    if math.abs(sx - 1) < 0.01 and math.abs(sy - 1) < 0.01 then return; end -- not stretched: ImGui works normally
    local x, y = e.x * sx, e.y * sy;
    if not pointInRects(x, y) then return; end
    if e.message == 513 then
        input.click = { x, y };
    elseif e.message == 522 then
        local d = tonumber(e.delta) or 0;
        input.wheel = input.wheel + (d > 0 and 1 or (d < 0 and -1 or 0));
    end
    e.blocked = true;
end);

-----------------------------------
-- Drawing
-----------------------------------
local function drawEntry(e, i)
    local key = entryKey(e);
    local col = e.story and colors.story or (e.inProgress and colors.progress or colors.avail);
    imgui.PushID(i);
    imgui.PushStyleColor(ImGuiCol_Text, col);
    if imgui.Selectable(e.name, qg.tracked == key) or clickedItem() then
        qg.tracked = key;
    end
    imgui.PopStyleColor();
    imgui.Indent(12);
    imgui.TextColored(colors.dim, e.where);
    local dist, rel = guide(e);
    if dist then
        imgui.TextColored(colors.dim, ('%d yalms, %s'):fmt(math.floor(dist + 0.5), relWord(rel)));
        imgui.SameLine();
        if qg.autoTravel and (imgui.SmallButton('Go') or clickedItem()) then
            startTravel(e);
        end
        if e.npcId > 0 then
            imgui.SameLine();
            if imgui.SmallButton('Target') or clickedItem() then
                if not targetNpc(e) then
                    print('[questguide] Too far away to target yet; follow the arrow.');
                end
            end
        end
    end
    imgui.Unindent(12);
    imgui.PopID();
end

local function drawSection(title, filter, defaultOpen)
    local list = {};
    for i, e in ipairs(qg.entries) do
        if filter(e) then list[#list + 1] = { e, i }; end
    end
    if #list == 0 then return; end
    qg.open = qg.open or {};
    if qg.open[title] == nil then qg.open[title] = defaultOpen; end
    imgui.SetNextItemOpen(qg.open[title], ImGuiCond_Always);
    local open = imgui.CollapsingHeader(('%s (%d)###%s'):fmt(title, #list, title));
    if clickedItem() then open = not open; end
    qg.open[title] = open;
    if open then
        for _, it in ipairs(list) do
            drawEntry(it[1], it[2]);
        end
    end
end

local function drawTrackedHud()
    local t;
    for _, e in ipairs(qg.entries) do
        if entryKey(e) == qg.tracked then t = e; break; end
    end
    if t == nil then return; end

    local sw = screenSize();
    imgui.SetNextWindowPos({ (sw - 400) / 2, 168 }, ImGuiCond_FirstUseEver);
    imgui.SetNextWindowBgAlpha(0.55);
    local flags = bit.bor(ImGuiWindowFlags_NoTitleBar, ImGuiWindowFlags_AlwaysAutoResize,
        ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoNav, ImGuiWindowFlags_NoSavedSettings);
    if imgui.Begin('questguide_hud', true, flags) then
        noteWindow();
        local dist, rel = guide(t);
        if dist then
            local x, y = imgui.GetCursorScreenPos();
            drawArrow(x + 14, y + 16, 13, rel);
            imgui.Dummy({ 30, 32 });
            imgui.SameLine();
        end
        imgui.BeginGroup();
        imgui.TextColored(t.story and colors.story or (t.inProgress and colors.progress or colors.avail), t.name);
        imgui.SameLine();
        if travel then
            if imgui.SmallButton('Stop') or clickedItem() then stopTravel('Auto-travel stopped.'); end
        elseif qg.autoTravel and t.zone == qg.zone then
            if imgui.SmallButton('Go') or clickedItem() then startTravel(t); end
        end
        if dist then
            imgui.Text(('%s  -  %d yalms'):fmt(t.where, math.floor(dist + 0.5)));
        else
            imgui.Text(t.where);
        end
        imgui.EndGroup();
    end
    imgui.End();
end

ashita.events.register('d3d_present', 'questguide_present', function ()
    if GetPlayerEntity() == nil then return; end
    qg.zone = currentZone();

    if qg.nextAsk ~= 0 and os.clock() >= qg.nextAsk then
        qg.nextAsk = 0;
        qg.lastAsk = os.clock();
        qg.pending = nil;
        AshitaCore:GetChatManager():QueueCommand(1, qg.showAll and '/say !quests all' or '/say !quests');
    end

    input.rects, input.newRects = input.newRects, {};
    updateTravel();
    drawLines();
    drawTrackedHud();

    if not qg.showList[1] then input.click = nil; return; end
    local sw, sh = screenSize();
    imgui.SetNextWindowPos({ sw - 520, sh - 420 }, ImGuiCond_FirstUseEver);
    imgui.SetNextWindowSize({ 380, 300 }, ImGuiCond_FirstUseEver);
    imgui.SetNextWindowBgAlpha(0.80);
    local opened = imgui.Begin('Quest Guide###questguide', qg.showList, ImGuiWindowFlags_NoFocusOnAppearing);
    if opened then
        noteWindow();
        if input.wheel ~= 0 then
            imgui.SetScrollY(math.max(0, imgui.GetScrollY() - input.wheel * 40));
            input.wheel = 0;
        end
        if #qg.entries == 0 then
            imgui.TextColored(colors.dim, 'Asking the server for your quests...');
        else
            drawSection('Story', function (e) return e.story; end, true);
            drawSection('In progress', function (e) return not e.story and e.inProgress; end, true);
            drawSection('Available here', function (e) return not e.story and not e.inProgress and e.zone == qg.zone; end, true);
            drawSection('Available nearby', function (e) return not e.story and not e.inProgress and e.zone ~= qg.zone; end, false);
        end
        imgui.Separator();
        if imgui.SmallButton('Refresh') or clickedItem() then askSoon(0); end
        imgui.SameLine();
        if imgui.SmallButton(qg.showAll and 'Show fewer' or 'Show all') or clickedItem() then
            qg.showAll = not qg.showAll;
            askSoon(0);
        end
        imgui.SameLine();
        imgui.TextColored(colors.dim, ('%d of %d'):fmt(#qg.entries, qg.total));
    end
    imgui.End();
    input.click = nil;
end);

ashita.events.register('command', 'questguide_command', function (e)
    local args = e.command:args();
    if #args == 0 or (args[1] ~= '/qg' and args[1] ~= '/questguide') then
        return;
    end
    e.blocked = true;
    if args[2] == 'refresh' then
        askSoon(0);
    elseif args[2] == 'debug' then
        local p = GetPlayerEntity();
        local t = GetEntity(AshitaCore:GetMemoryManager():GetTarget():GetTargetIndex(0));
        if p then
            local l = p.Movement.LocalPosition;
            print(('[questguide] me X=%.1f Y=%.1f Z=%.1f yaw=%.2f zone=%d'):fmt(l.X, l.Y, l.Z, l.Yaw, currentZone()));
            captureCamera();
            local sx, sy = worldToScreen(l.X, l.Y, l.Z);
            print(('[questguide] camera ok=%s viewport=%sx%s me on screen at %s, %s'):fmt(tostring(cam.ok),
                tostring(cam.vw), tostring(cam.vh), tostring(sx and math.floor(sx)), tostring(sy and math.floor(sy))));
        end
        if t then
            local l = t.Movement.LocalPosition;
            print(('[questguide] target %s id=%d X=%.1f Y=%.1f Z=%.1f'):fmt(t.Name, t.ServerId, l.X, l.Y, l.Z));
        end
    elseif args[2] == 'travel' then
        if args[3] == 'on' then qg.autoTravel = true;
        elseif args[3] == 'off' then qg.autoTravel = false; stopTravel();
        else qg.autoTravel = not qg.autoTravel; if not qg.autoTravel then stopTravel(); end end
        print('[questguide] Auto-travel (Go buttons): ' .. (qg.autoTravel and 'on' or 'off'));
    elseif args[2] == 'go' then
        startTravel(trackedEntry());
    elseif args[2] == 'stop' then
        stopTravel('Auto-travel stopped.');
    elseif args[2] == 'talk' then
        qg.autoTalk = not qg.autoTalk;
        print('[questguide] Talk to the NPC on arrival: ' .. (qg.autoTalk and 'on' or 'off'));
    elseif args[2] == 'line' then
        if args[3] == 'target' then
            qg.targetLine = not qg.targetLine;
            print('[questguide] Line to your target: ' .. (qg.targetLine and 'on' or 'off'));
        else
            qg.questLine = not qg.questLine;
            print('[questguide] Line to the quest NPC: ' .. (qg.questLine and 'on' or 'off'));
        end
    elseif args[2] == 'all' then
        qg.showAll = true;
        qg.showList[1] = true;
        askSoon(0);
    else
        qg.showList[1] = not qg.showList[1];
    end
end);

ashita.events.register('load', 'questguide_load', function ()
    askSoon(2);
end);
