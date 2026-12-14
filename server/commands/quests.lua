-----------------------------------
-- func: !quests [all]
-- desc: Windcrest quest guide. Lists the missions and quests this character can
--       start or continue right now, and which NPC to see, using the same section
--       checks the server runs when you talk to an NPC. Read by the questguide addon.
-- Line format: [Quest] <name> > <verb> <npc> in <zone> {K|S|zoneId|npcId|x|y|z}
--   K = M (mission) or Q (quest); S = A (available) or P (in progress)
-----------------------------------
---@type TCommand
local commandObj = {}

commandObj.cmdprops =
{
    permission = 0,
    parameters = 's'
}

local areaNames =
{
    sandoria = "San d'Oria", bastok = 'Bastok', windurst = 'Windurst', zilart = 'Zilart',
    cop = 'Promathia', toau = 'Aht Urhgan', wotg = 'Altana', soa = 'Adoulin', rov = 'Rhapsodies',
    acp = 'Crystalline Prophecy', amk = 'Moogle Kupo', asa = 'Shantotto', rotz = 'Zilart',
}

local cityGroups =
{
    { 230, 231, 232, 233 }, { 234, 235, 236, 237 }, { 238, 239, 240, 241, 242 },
    { 243, 244, 245, 246 }, { 256, 257 }, { 50, 53, 48 },
}

local zoneOnlyKeys =
{
    onZoneIn = true, onZoneOut = true, afterZoneIn = true, onEventFinish = true,
    onEventUpdate = true, onTriggerAreaEnter = true, onTriggerAreaLeave = true,
    onFishingCheck = true, onFurniturePlaced = true, onFurnitureRemoved = true,
}

local titleCache = {}

local function headerTitle(path)
    if titleCache[path] ~= nil then
        return titleCache[path] or nil
    end
    local title = false
    local f = io.open(path .. '.lua', 'r')
    if f then
        for _ = 1, 4 do
            local line = f:read('*l')
            if not line then break end
            local t = line:match('^%-%-%s+(.-)%s*$')
            if t and t ~= '' and not t:match('^%-+$') then
                title = t
                break
            end
        end
        f:close()
    end
    titleCache[path] = title
    return title or nil
end

-- Minimum level before a story/quest area is worth suggesting
local minLevelByFolder =
{
    abyssea = 75, cop = 30, zilart = 40, rotz = 40, toau = 45, ahtUrhgan = 45,
    wotg = 30, crystalWar = 30, soa = 50, adoulin = 30, acp = 30, asa = 30, amk = 10,
}

local function folderOf(container)
    return (container.filename or ''):match('scripts/%a+/([%w_]+)/') or ''
end

local function prettyName(container)
    local path = container.filename or ''
    local folder, file = path:match('scripts/%a+/([%w_]+)/([%w_]+)$')
    file = file or path
    local title = headerTitle(path)
    if title then
        if container.missionId and folder and areaNames[folder] and not title:find(areaNames[folder], 1, true) then
            return areaNames[folder] .. ': ' .. title
        end
        return (title:gsub('_', ' '))
    end
    file = file:gsub('^(%d+)_(%d+)_', '%1-%2 '):gsub('^%u+_%u+_%d+_', ''):gsub('_', ' ')
    if container.missionId and folder and areaNames[folder] then
        return areaNames[folder] .. ' ' .. file
    end
    return file
end

local function prettyZone(zoneId)
    local name = InteractionGlobal.zones[zoneId] or tostring(zoneId)
    return (name:gsub('_', ' '):gsub('dOria', "d'Oria"):gsub('Jeuno ', 'Jeuno'))
end

local function sameCity(a, b)
    if a == b then return true end
    for _, group in ipairs(cityGroups) do
        local hasA, hasB = false, false
        for _, z in ipairs(group) do
            if z == a then hasA = true end
            if z == b then hasB = true end
        end
        if hasA and hasB then return true end
    end
    return false
end

-- First NPC/mob target of an active section, preferring the player's zone.
local function sectionTarget(section, playerZone)
    local best
    for zoneId, second in pairs(section) do
        if zoneId ~= 'check' and type(second) == 'table' then
            for key, handlers in pairs(second) do
                if not zoneOnlyKeys[key] and type(key) == 'string' then
                    local verb = 'talk to'
                    if type(handlers) == 'table' then
                        if handlers.onMobDeath and not handlers.onTrigger then
                            verb = 'defeat'
                        elseif handlers.onTrade and not handlers.onTrigger then
                            verb = 'trade with'
                        end
                    end
                    local cand = { zone = zoneId, name = key, verb = verb }
                    if zoneId == playerZone then
                        return cand
                    end
                    best = best or cand
                end
            end
            if not best and (second.onZoneIn or second.afterZoneIn) then
                best = { zone = zoneId, name = nil, verb = 'go to' }
            end
        end
    end
    return best
end

local function locate(target)
    if not target.name then
        return 0, 0, 0, 0
    end
    local zone = GetZone(target.zone)
    if zone then
        local ok, ents = pcall(function() return zone:queryEntitiesByName(target.name) end)
        if ok and ents and ents[1] then
            local e = ents[1]
            return e:getID(), math.floor(e:getXPos()), math.floor(e:getYPos()), math.floor(e:getZPos())
        end
    end
    return 0, 0, 0, 0
end

commandObj.onTrigger = function(player, arg)
    local showAll   = arg == 'all'
    local myZone    = player:getZoneID()
    local varCache  = interactionUtil.makeTableCache(function(name) return player:getVar(name) end)
    local contCache = interactionUtil.makeContainerVarCache(player)
    local buckets   = { {}, {}, {}, {}, {} } -- missions, in progress, here, this city, elsewhere

    for _, path in ipairs(GetContainerFilenamesList()) do
        local container = package.loaded[path]
        local relevant = type(container) == 'table' and (container.questId or container.missionId) and container.sections
        if relevant then
            container.filename = container.filename or path
            local minLvl = minLevelByFolder[folderOf(container)]
            if minLvl and player:getMainLvl() < minLvl then
                relevant = false
            elseif container.missionId and player:getCurrentMission(container.areaId) ~= container.missionId then
                relevant = false
            end
        end
        if relevant then
            local args = container.getCheckArgs and container:getCheckArgs(player) or {}
            args[#args + 1] = contCache[container]
            args[#args + 1] = varCache
            for _, section in ipairs(container.sections) do
                local ok, active = true, true
                if section.check then
                    ok, active = pcall(section.check, player, unpack(args))
                end
                if ok and active then
                    local target = sectionTarget(section, myZone)
                    if target then
                        local inProgress
                        if container.missionId then
                            inProgress = true
                        else
                            inProgress = player:getQuestStatus(container.areaId, container.questId) == xi.questStatus.QUEST_ACCEPTED
                        end
                        local b
                        if container.missionId then b = 1
                        elseif inProgress then b = 2
                        elseif target.zone == myZone then b = 3
                        elseif sameCity(target.zone, myZone) then b = 4
                        else b = 5 end
                        table.insert(buckets[b], { c = container, t = target, p = inProgress })
                    end
                    break
                end
            end
        end
    end

    local nation = player:getNation()
    local nationLog = ({ [0] = xi.mission.log_id.SANDORIA, [1] = xi.mission.log_id.BASTOK, [2] = xi.mission.log_id.WINDURST })[nation]
    local guard = ({
        [0] = { 230, 'Ambrotien', "Southern San d'Oria" },
        [1] = { 234, 'Rashid', 'Bastok Mines' },
        [2] = { 241, 'Rakoh_Buuma', 'Windurst Woods' },
    })[nation]
    if nationLog and guard and player:getCurrentMission(nationLog) == xi.mission.id.nation.NONE then
        local id, x, y, z = locate({ zone = guard[1], name = guard[2] })
        local who = id > 0 and (guard[2]:gsub('_IM$', ', I.M.'):gsub('_', ' ')) or 'a gate guard'
        player:printToPlayer(string.format('[Quest] Next nation mission (Rank %d) > talk to %s in %s {M|A|%d|%d|%d|%d|%d}',
            player:getRank(nation), who, guard[3], guard[1], id, x, y, z), xi.msg.channel.SYSTEM_3)
    end

    local caps  = showAll and { 20, 30, 40, 40, 60 } or { 4, 8, 8, 6, 3 }
    local shown, total = 0, 0
    for b, list in ipairs(buckets) do
        total = total + #list
        for i, item in ipairs(list) do
            if i > caps[b] then break end
            local id, x, y, z = locate(item.t)
            local where
            if item.t.name then
                where = string.format('%s %s in %s', item.t.verb, (item.t.name:gsub('_', ' ')), prettyZone(item.t.zone))
            else
                where = 'go to ' .. prettyZone(item.t.zone)
            end
            player:printToPlayer(string.format('[Quest] %s > %s {%s|%s|%d|%d|%d|%d|%d}',
                prettyName(item.c), where,
                item.c.missionId and 'M' or 'Q', item.p and 'P' or 'A',
                item.t.zone, id, x, y, z), xi.msg.channel.SYSTEM_3)
            shown = shown + 1
        end
    end
    player:printToPlayer(string.format('[Quest] %d shown of %d {END|%d|%d}', shown, total, shown, total), xi.msg.channel.SYSTEM_3)
end

return commandObj
