-----------------------------------
-- Windcrest: allow a full party of Trusts (5) without the RoV key items.
-- Retail gates the 4th and 5th Trust behind Rhapsody in White / Crimson, but on this
-- server each of those key items also adds +30% EXP, which we don't want to hand out.
-- So canCast sees a caster that "has" those two key items for this check only;
-- every other rule (party of 6 max, no enmity, leader only, zones...) is unchanged.
-----------------------------------
require('modules/module_utils')
require('scripts/globals/trust')
-----------------------------------
local m = Module:new('windcrest_trust_party')

local fakeKeyItems =
{
    [xi.keyItem.RHAPSODY_IN_WHITE]   = true,
    [xi.keyItem.RHAPSODY_IN_CRIMSON] = true,
}

local function proxyFor(caster)
    local proxy = {}
    proxy.hasKeyItem = function(_, ki)
        if fakeKeyItems[ki] then
            return true
        end
        return caster:hasKeyItem(ki)
    end
    return setmetatable(proxy, {
        __index = function(t, key)
            local f = function(_, ...) return caster[key](caster, ...) end
            rawset(t, key, f)
            return f
        end,
    })
end

m:addOverride('xi.trust.canCast', function(caster, spell, notAllowedTrustIds)
    return super(proxyFor(caster), spell, notAllowedTrustIds)
end)

return m
