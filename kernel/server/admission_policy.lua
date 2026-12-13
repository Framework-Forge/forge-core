local policy = {}
local steamModes = { optional = true, required = true, forbidden = true }
local accessModes = { public = true, maintenance = true, development = true }

function policy.normalize(input)
    input = type(input) == 'table' and input or {}
    return {
        steam = steamModes[input.steam] and input.steam or 'optional',
        discord = input.discord == true,
        cfx = input.cfx == true,
        steamOrDiscord = input.steamOrDiscord == true,
        access = accessModes[input.access] and input.access or 'public',
        queue = input.queue ~= false,
    }
end

function policy.validate(input)
    if type(input) ~= 'table' or not steamModes[input.steam] or not accessModes[input.access] then
        return nil, 'Selecione um modo de acesso e uma regra de Steam válidos.'
    end
    for _, name in ipairs({ 'discord', 'cfx', 'steamOrDiscord', 'queue' }) do
        if type(input[name]) ~= 'boolean' then return nil, 'As opções de acesso estão incompletas.' end
    end
    if input.steamOrDiscord and (input.steam ~= 'optional' or input.discord) then
        return nil, 'Para exigir Steam ou Discord, deixe Steam como opcional e desmarque a exigência de Discord.'
    end
    return policy.normalize(input)
end

function policy.check(settings, source, identifier, isAceAllowed)
    if settings.access == 'maintenance' and not isAceAllowed(source, 'forge-core.admin')
        and not isAceAllowed(source, 'forge-core.connection.maintenance') then
        return 'A cidade está em manutenção. Tente novamente mais tarde.'
    end
    if settings.access == 'development' and not isAceAllowed(source, 'forge-core.admin')
        and not isAceAllowed(source, 'forge-core.connection.developer') then
        return 'A cidade está em homologação. Seu acesso precisa ser autorizado pela equipe.'
    end

    local function present(kind, pattern)
        local value = identifier(source, kind)
        return type(value) == 'string' and value:match(pattern) ~= nil
    end
    local steam = (settings.steam ~= 'optional' or settings.steamOrDiscord) and present('steam', '^steam:%x+$')
    if settings.steam == 'required' and not steam then return 'Conecte a Steam antes de entrar na cidade.' end
    if settings.steam == 'forbidden' and steam then return 'Esta cidade exige uma sessão do FiveM sem Steam.' end
    local discord = (settings.discord or settings.steamOrDiscord) and present('discord', '^discord:%d+$')
    if settings.discord and not discord then return 'Conecte o Discord antes de entrar na cidade.' end
    if settings.steamOrDiscord and not steam and not discord then
        return 'Conecte a Steam ou o Discord antes de entrar na cidade.'
    end
    if settings.cfx and not present('fivem', '^fivem:%d+$') then
        return 'Entre na sua conta Cfx.re no FiveM antes de conectar à cidade.'
    end
end

return policy
