local scopes = {
    sentence = 'prison', release = 'prison',
    whitelist = 'whitelist',
    vipGrant = 'vip', vipRevoke = 'vip',
    slot = 'slots',
}
local sectionNames = { 'prison', 'whitelist', 'vip', 'slots' }
local units = { minutes = true, hours = true, days = true }
local clocks = { real = true, game = true }

local function integer(value, maximum)
    return type(value) == 'number' and value % 1 == 0 and value >= 1 and value <= maximum
end

return function(ports)
    local services, lookup = ports.services, ports.lookup
    local integration = ports.managementIntegration
    local authorize = integration.getBossPermissions
    local date = ports.clock.date
    local getPlayerName = ports.native.GetPlayerName

    local function matchesCharacter(target, citizenid)
        local player = lookup.GetPlayer(target)
        return player and player.PlayerData and player.PlayerData.citizenid == citizenid
    end

    local function restrictedVip(config, full)
        if full then return false end
        return type(config) ~= 'table' or type(config.principal) ~= 'string'
            or not integration.isAdministrativeVipPrincipal
            or integration.isAdministrativeVipPrincipal(config.principal)
    end

    local function read(source, target, citizenid, permissions, full)
        local result = {}
        if permissions.prison == true then result.prison = services.PrisonService.status(target) end
        if permissions.whitelist == true then
            local ok, record = services.WhitelistService.getPlayerRecord(0, citizenid)
            if ok then result.whitelist = record else result.whitelistError = record end
        end
        if permissions.vip == true then
            local active = services.VipService.get(target)
            result.vip = active and {
                tier = active.tier, label = active.config.label or active.tier,
                expiresAtFormatted = date('%d/%m/%Y %H:%M', active.expiresAt),
                restricted = restrictedVip(active.config, full),
            } or { tier = 'standard', label = 'Standard', expiresAtFormatted = 'Sem VIP' }
            local tiers = {}
            for _, tier in ipairs(services.VipService.getTiers()) do
                if not restrictedVip(tier, full) then
                    tiers[#tiers + 1] = { id = tier.id, label = tier.label }
                end
            end
            result.tiers = tiers
        end
        if permissions.slots == true then
            local ok, slots = services.CharacterSlotService.getPlayer(target)
            if ok then
                result.slots = {
                    maxSlots = slots.maxSlots, unlockedCount = slots.unlockedCount,
                    unlocked = slots.unlocked, blocked = slots.blocked, occupied = slots.occupied,
                    settings = { requireItem = slots.settings.requireItem },
                }
            else
                result.slotError = slots
            end
        end
        if not matchesCharacter(target, citizenid) then return false, 'invalid_target' end
        local current, stillFull = authorize(source)
        if not current or (full and not stillFull) then return false, 'no_permission' end
        local sections = {}
        for _, scope in ipairs(sectionNames) do
            if permissions[scope] == true and current[scope] == true then sections[scope] = true end
        end
        if not next(sections) then return false, 'no_permission' end
        if not sections.prison then result.prison = nil end
        if not sections.whitelist then result.whitelist, result.whitelistError = nil, nil end
        if not sections.vip then result.vip, result.tiers = nil, nil end
        if not sections.slots then result.slots, result.slotError = nil, nil end
        result.sections = sections
        return true, result
    end

    local function changePrison(source, target, payload)
        local prison = services.PrisonService.status(target)
        if not prison or not prison.enabled then return false, 'prison_unavailable' end
        if not matchesCharacter(target, payload.id) then return false, 'invalid_target' end
        local permissions = authorize(source)
        if not permissions or permissions.prison ~= true then return false, 'no_permission' end
        -- The established service accepts authorized server operations as actor 0.
        if payload.operation == 'release' then
            if not prison.jailed then return false, 'prison_unavailable' end
            return services.PrisonService.release(0, target)
        end
        if not integer(payload.amount, tonumber(prison.maxAmount) or 9999)
            or not units[payload.unit] or not clocks[payload.clock] then return false, 'invalid_input' end
        return services.PrisonService.setSentence(0, target, { amount = payload.amount, unit = payload.unit, clock = payload.clock })
    end

    local function changeVip(target, payload, full)
        local vip = services.VipService
        local active = vip.get(target)
        if active and restrictedVip(active.config, full) then return false, 'vip_restricted' end
        if payload.operation == 'vipRevoke' then return vip.revoke(0, target) end
        if type(payload.tier) ~= 'string' or not integer(payload.days, 36500) then return false, 'invalid_input' end
        for _, tier in ipairs(vip.getTiers()) do
            if tier.id == payload.tier then
                if restrictedVip(tier, full) then return false, 'vip_restricted' end
                return vip.grant(0, target, tier.id, payload.days)
            end
        end
        return false, 'invalid_input'
    end

    local function apply(source, target, scope, payload, full)
        if scope == 'prison' then return changePrison(source, target, payload) end
        if scope == 'whitelist' then
            return services.WhitelistService.setManagedApproval(source, payload.id, payload.enabled, authorize)
        end
        if scope == 'vip' then return changeVip(target, payload, full) end
        if not integer(payload.slot, 128) or type(payload.unlocked) ~= 'boolean' then return false, 'invalid_input' end
        return services.CharacterSlotService.setPlayerSlot(target, payload.slot, payload.unlocked)
    end

    return function(source, payload)
        if type(payload) ~= 'table' or not integer(payload.source, 65535) or type(payload.id) ~= 'string' then
            return false, 'invalid_target'
        end
        local operation, target = payload.operation, payload.source
        local scope = scopes[operation]
        if operation ~= 'read' and not scope then return false, 'invalid_input' end
        local permissions, full
        if authorize then permissions, full = authorize(source) end
        if not permissions or not next(permissions) or (scope and permissions[scope] ~= true) then return false, 'no_permission' end
        if not matchesCharacter(target, payload.id) then return false, 'invalid_target' end
        if operation == 'read' then return read(source, target, payload.id, permissions, full) end
        local actor = getPlayerName(source) or ('Admin #%d'):format(source)
        local ok, reason = apply(source, target, scope, payload, full)
        if ok ~= true then return false, type(reason) == 'string' and reason or 'operation_refused' end
        local called, recorded = pcall(integration.recordBossAction, payload.id, actor, operation, payload)
        if called and recorded == true then return true end
        ports.print(('[forge-core] Gestão do personagem: histórico indisponível (%s, operador %d, personagem %s)'):format(operation, source, payload.id))
        return true, { warning = 'records_storage' }
    end
end
