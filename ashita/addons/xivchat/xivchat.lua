addon.name    = 'xivchat';
addon.author  = 'local';
addon.version = '1.0';
addon.desc    = 'FFXIV-style chat window (bottom-left, tabs) that replaces the full-width FFXI log.';

require('common');
local imgui    = require('imgui');
local settings = require('settings');
local encoding = require('encoding');

local defaults = T{
    hide_native = true,     -- stop lines from showing in the stock log
    x = 12, y = -1,         -- y = -1 means "dock to bottom"
    w = 640, h = 230,
    bg_alpha = 0.45,
    font_scale = 1.0,
    max_lines = 400,
    locked = false,
};
local s = settings.load(defaults);

local lines = T{};          -- { text=, color=, cat= }
local tabs  = { 'All', 'Chat', 'Battle', 'System' };
local stick = { true, true, true, true };

-- Chat modes (low byte of the message mode).
local chatColors = {
    [0]={1,1,1,1}, [9]={1,1,1,1},                         -- say
    [1]={1,0.72,0.45,1}, [10]={1,0.72,0.45,1},            -- shout
    [11]={1,0.85,0.55,1}, [26]={1,0.85,0.55,1},           -- yell
    [3]={1,0.6,0.95,1}, [12]={1,0.6,0.95,1},              -- tell
    [4]={0.45,0.85,1,1}, [13]={0.45,0.85,1,1},            -- party
    [5]={0.6,1,0.6,1}, [14]={0.6,1,0.6,1},                -- linkshell
    [214]={0.55,0.95,0.8,1}, [217]={0.55,0.95,0.8,1},     -- linkshell 2
    [211]={0.9,0.9,0.5,1}, [212]={0.9,0.9,0.5,1},         -- unity
    [7]={0.8,0.8,0.8,1}, [15]={0.8,0.8,0.8,1},            -- emote
    [150]={0.95,0.95,0.85,1}, [151]={0.95,0.95,0.85,1},   -- npc
};

local function category(mode)
    if chatColors[mode] then return 'Chat'; end
    if (mode >= 19 and mode <= 44) or (mode >= 50 and mode <= 111) or mode == 114 or mode == 122 then
        return 'Battle';
    end
    return 'System';
end

local function colorFor(mode, cat)
    if chatColors[mode] then return chatColors[mode]; end
    if cat == 'Battle' then return {0.78,0.78,0.82,1}; end
    if mode == 123 then return {1,0.45,0.45,1}; end      -- errors
    return {1,0.92,0.6,1};                               -- system / echo
end

local function clean(msg)
    msg = AshitaCore:GetChatManager():ParseAutoTranslate(msg, true);
    msg = msg:gsub('\x1E.', ''):gsub('\x1F.', ''):gsub('\x7F\x31', ''):gsub('\x7F.', '');
    msg = msg:gsub('[\r\n]+', ' ');
    return encoding:ShiftJIS_To_UTF8(msg, true) or msg;
end

ashita.events.register('text_in', 'xivchat_text_in', function (e)
    if e.blocked then return; end
    local mode = bit.band(e.mode_modified, 0xFF);
    local ok, text = pcall(clean, e.message_modified);
    if ok and text ~= nil and text:gsub('%s', '') ~= '' then
        local cat = category(mode);
        lines:append({ text = text, color = colorFor(mode, cat), cat = cat });
        if #lines > s.max_lines then lines:remove(1); end
    end
    if s.hide_native then e.blocked = true; end
end);

ashita.events.register('d3d_present', 'xivchat_present', function ()
    local io = imgui.GetIO();
    local y = s.y;
    if y < 0 then y = io.DisplaySize.y - s.h - 70; end
    imgui.SetNextWindowPos({ s.x, y }, ImGuiCond_FirstUseEver);
    imgui.SetNextWindowSize({ s.w, s.h }, ImGuiCond_FirstUseEver);
    imgui.SetNextWindowBgAlpha(s.bg_alpha);
    local flags = bit.bor(ImGuiWindowFlags_NoTitleBar, ImGuiWindowFlags_NoCollapse, ImGuiWindowFlags_NoFocusOnAppearing, ImGuiWindowFlags_NoSavedSettings);
    if s.locked then flags = bit.bor(flags, ImGuiWindowFlags_NoMove, ImGuiWindowFlags_NoResize); end
    if imgui.Begin('xivchat##window', true, flags) then
        if imgui.BeginTabBar('##xivchat_tabs') then
            for i, name in ipairs(tabs) do
                if imgui.BeginTabItem(name, nil) then
                    imgui.BeginChild('##log' .. name, { 0, 0 }, ImGuiChildFlags_None);
                    imgui.PushTextWrapPos(0);
                    for _, l in ipairs(lines) do
                        if name == 'All' or l.cat == name then
                            imgui.TextColored(l.color, l.text);
                        end
                    end
                    imgui.PopTextWrapPos();
                    if stick[i] then imgui.SetScrollHereY(1.0); end
                    stick[i] = imgui.GetScrollY() >= imgui.GetScrollMaxY() - 4;
                    imgui.EndChild();
                    imgui.EndTabItem();
                end
            end
            imgui.EndTabBar();
        end
        -- remember where the user put it
        local px, py = imgui.GetWindowPos();
        local sx, sy = imgui.GetWindowSize();
        if px ~= nil and (math.abs(px - s.x) > 1 or math.abs(py - y) > 1 or math.abs(sx - s.w) > 1 or math.abs(sy - s.h) > 1) then
            s.x, s.y, s.w, s.h = px, py, sx, sy;
            settings.save();
        end
    end
    imgui.End();
end);

ashita.events.register('command', 'xivchat_command', function (e)
    local args = e.command:args();
    if #args == 0 or args[1]:lower() ~= '/xivchat' then return; end
    e.blocked = true;
    local sub = (args[2] or ''):lower();
    if sub == 'native' then
        s.hide_native = not s.hide_native;
        print('[xivchat] stock chat log ' .. (s.hide_native and 'hidden' or 'shown'));
    elseif sub == 'lock' then
        s.locked = not s.locked; print('[xivchat] ' .. (s.locked and 'locked' or 'unlocked'));
    elseif sub == 'alpha' and tonumber(args[3]) then
        s.bg_alpha = tonumber(args[3]);
    elseif sub == 'scale' and tonumber(args[3]) then
        s.font_scale = tonumber(args[3]);
    elseif sub == 'clear' then
        lines = T{};
    else
        print('[xivchat] /xivchat native | lock | alpha <0-1> | scale <n> | clear');
        return;
    end
    settings.save();
end);
