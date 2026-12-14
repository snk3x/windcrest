-----------------------------------
-- Windcrest: Trust "Snake" (the user's FFXIV character), a Galka Paladin tank.
-- Reskins Trust: Rughadjeen (spell 960), keeping his PLD AI: Flash, Sentinel,
-- Chivalry, Divine Emblem, Cures below 75% HP, Raise, Holy Circle vs undead.
-- The spell is still listed as "Rughadjeen" in the menu (the client owns spell names);
-- everything that appears in the world says Snake.
-----------------------------------
require('modules/module_utils')
require('scripts/globals/trust')
-----------------------------------
local m = Module:new('windcrest_trust_snake')

local base = 'rughadjeen'
local name = 'Snake'

local function partySay(master, text)
    if not master then return end
    for _, member in ipairs(master:getParty()) do
        if member:isPC() then
            member:printToPlayer(text, 4, name) -- 4: party chat
        end
    end
end

m:addOverride(string.format('xi.actions.spells.trust.%s.onSpellCast', base), function(caster, target, spell)
    local trust = caster:spawnTrust(spell:getID())

    if caster:getEminenceProgress(932) then
        xi.roe.onRecordTrigger(caster, 932)
    end

    if trust then
        trust:renameEntity(name)
        trust:setLocalVar('MASTER_ID', caster:getID())
    end

    return 0
end)

m:addOverride(string.format('xi.actions.spells.trust.%s.onMobSpawn', base), function(mob)
    super(mob) -- keep Rughadjeen's paladin gambits and mods
    partySay(mob:getMaster(), "Snake here. Stay behind me, I'll hold their attention.")
end)

m:addOverride(string.format('xi.actions.spells.trust.%s.onMobDespawn', base), function(mob)
    partySay(GetPlayerByID(mob:getLocalVar('MASTER_ID')), 'Good hunting. Call me when you need a wall.')
end)

m:addOverride(string.format('xi.actions.spells.trust.%s.onMobDeath', base), function(mob)
    partySay(GetPlayerByID(mob:getLocalVar('MASTER_ID')), "I'm down... don't let them get you too.")
end)

return m
