-- Whole installed config, local only.
return function()
    local PR={Billboards={}}

PR.Billboards.Storage = {
    file = 'data/billboards.json',
}

PR.Billboards.Defaults = {
    enabled = true,
    renderDistance = 120.0,
    editDistance = 10.0,
    width = 1920,
    height = 1080,
    url = 'https://i.imgur.com/5ZQZ5Qp.jpeg',
}

PR.Billboards.Callbacks = {
    getAll = 'forge-core:server:billboards:getAll',
    getAdmin = 'forge-core:server:billboards:getAdmin',
    createGroup = 'forge-core:server:billboards:createGroup',
    renameGroup = 'forge-core:server:billboards:renameGroup',
    deleteGroup = 'forge-core:server:billboards:deleteGroup',
    createBillboard = 'forge-core:server:billboards:createBillboard',
    updateBillboard = 'forge-core:server:billboards:updateBillboard',
    deleteBillboard = 'forge-core:server:billboards:deleteBillboard',
}

local imageModes = { cover = true, contain = true, fill = true }

local function boundedNumber(value, fallback, minimum, maximum)
    value = tonumber(value)
    if not value or value ~= value then return fallback end
    return math.max(minimum, math.min(maximum, value))
end

function PR.Billboards.NormalizeImage(image)
    if type(image) ~= 'table' or not imageModes[image.mode] then return end
    return {
        mode = image.mode,
        zoom = boundedNumber(image.zoom, 1.0, 0.25, 4.0),
        panX = boundedNumber(image.panX, 0.0, -0.5, 0.5),
    }
end
    return PR.Billboards
end
