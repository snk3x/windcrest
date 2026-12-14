-----------------------------------
-- Windcrest: every character knows the 5 Trusts of the standard party
-- (used by Ashita/scripts/party.txt). Granted on login, not just on creation, so
-- existing characters get them too. addSpell with silentLog: one summary line instead of 5 "learns a new spell".
-----------------------------------
require('modules/module_utils')
-----------------------------------
local m = Module:new('windcrest_trust_starter')

local starterTrusts =
{
    xi.magic.spell.RUGHADJEEN,     -- 960, renamed "Snake" by windcrest_trust_snake
    xi.magic.spell.MIHLI_ALIAPOH,  -- 909, WHM healer
    xi.magic.spell.KORU_MORU,      -- 952, RDM support
    xi.magic.spell.AYAME,          -- 900, SAM damage
    xi.magic.spell.AJIDO_MARUJIDO, -- 904, BLM nuker
}

m:addOverride('xi.player.onGameIn', function(player, firstLogin, zoning)
    super(player, firstLogin, zoning)

    if zoning then
        return
    end

    local added = 0
    for _, spellId in ipairs(starterTrusts) do
        if not player:hasSpell(spellId) then
            player:addSpell(spellId, { silentLog = true })
            added = added + 1
        end
    end

    if added > 0 then
        player:printToPlayer(string.format('Windcrest: you learned %d Trust spell(s). Outside town, type /exec party.txt to call your party.', added), xi.msg.channel.SYSTEM_3)
    end
end)

return m
