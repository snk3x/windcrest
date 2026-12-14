-----------------------------------
-- Windcrest: skip the Seekers of Adoulin announcement cutscene for new characters.
-- Rumors from the West (SoA M1-1) plays an optional CS once per starting city
-- (N. San d'Oria 878, Bastok Markets 22, Windurst Woods 839) until bits 0-2 of the
-- SoA mission status are set. New characters get those bits set at creation.
-- SoA itself is untouched: players start it any time from the Tales' Beginning book.
-----------------------------------
require('modules/module_utils')
-----------------------------------
local m = Module:new('windcrest_skip_soa_intro')

m:addOverride('xi.player.charCreate', function(player)
    super(player)

    local status = player:getMissionStatus(xi.mission.log_id.SOA)
    for bitIndex = 0, 2 do
        status = utils.mask.setBit(status, bitIndex, true)
    end

    player:setMissionStatus(xi.mission.log_id.SOA, status)
end)

return m
