-- Whole installed renderer/editor; descriptors only, no native DUI on construction.
return function(ports)
    local PR,library,native=assert(ports.config),assert(ports.library),assert(ports.native)
    local world,translate=assert(ports.world),assert(ports.translate)
    local encode=assert(ports.json).encode
    local api={Threads={},Subscriptions={},Events={}}
    local function describeThread(fn)api.Threads[#api.Threads+1]=fn end
    local function subscribe(key,fn)api.Subscriptions[#api.Subscriptions+1]={key=key,handler=fn}end
    local function listen(name,fn)api.Events[#api.Events+1]={name=name,handler=fn,network=false}end
    local vector3=assert(native.vector3)
    local DestroyDui=assert(native.DestroyDui)
    local CreateRuntimeTxd=assert(native.CreateRuntimeTxd)
    local CreateDui=assert(native.CreateDui)
    local GetDuiHandle=assert(native.GetDuiHandle)
    local SendDuiMessage=assert(native.SendDuiMessage)
    local GetGameTimer=assert(native.GetGameTimer)
    local CreateRuntimeTextureFromDuiHandle=assert(native.CreateRuntimeTextureFromDuiHandle)
    local DrawSpritePoly=assert(native.DrawSpritePoly)
    local CreateThread=assert(native.CreateThread)
    local Wait=assert(native.Wait)
    local DisableControlAction=assert(native.DisableControlAction)
    local DisablePlayerFiring=assert(native.DisablePlayerFiring)
    local PlayerId=assert(native.PlayerId)
    local DrawSphere=assert(native.DrawSphere)
    local DrawLine=assert(native.DrawLine)
    local IsControlJustPressed=assert(native.IsControlJustPressed)
    local IsDisabledControlJustPressed=assert(native.IsDisabledControlJustPressed)
    local IsControlPressed=assert(native.IsControlPressed)
    local IsDisabledControlPressed=assert(native.IsDisabledControlPressed)
    local GetEntityCoords=assert(native.GetEntityCoords)
    local PlayerPedId=assert(native.PlayerPedId)
    local GetCurrentResourceName=assert(native.GetCurrentResourceName)
local Billboards = {
    enabled = false,
    renderDistance = PR.Billboards.Defaults.renderDistance,
    entries = {},
    duis = {},
    captureActive = false,
}
local previewKey = 'preview'
local imageModes = { 'original', 'contain', 'cover', 'fill' }
local lime = { 185, 255, 35 }
local cornerEdges = { { 1, 2 }, { 1, 3 }, { 2, 4 }, { 3, 4 } }
local captureControls = { 24, 25, 38, 177, 202 }
local tuneControls = { 20, 24, 25, 38, 44, 51, 52, 73, 172, 173, 174, 175, 177, 201, 202 }

api.Billboards = Billboards

local function t(key, params)
    return translate(key, params)
end

local function vec3(value)
    if type(value) == 'vector3' then return value end
    value = type(value) == 'table' and value or {}
    return vector3(tonumber(value.x or value[1]) or 0.0, tonumber(value.y or value[2]) or 0.0, tonumber(value.z or value[3]) or 0.0)
end

local function serialVector(value)
    value = vec3(value)
    return {
        x = tonumber(('%0.3f'):format(value.x)),
        y = tonumber(('%0.3f'):format(value.y)),
        z = tonumber(('%0.3f'):format(value.z)),
    }
end

local function boolValue(value, fallback)
    if value == nil then return fallback == true end
    if type(value) == 'boolean' then return value end

    local lowered = tostring(value):lower()
    return lowered == 'true' or lowered == '1' or lowered == 'yes' or lowered == 'sim'
end

local function textureNames(id)
    return 'forge_billboard_txd_' .. tostring(id), 'forge_billboard_tex_' .. tostring(id)
end

local function normalFromVertices(topLeft, topRight, bottomLeft)
    local horizontal = topRight - topLeft
    local vertical = bottomLeft - topLeft
    local normal = vector3(
        horizontal.y * vertical.z - horizontal.z * vertical.y,
        horizontal.z * vertical.x - horizontal.x * vertical.z,
        horizontal.x * vertical.y - horizontal.y * vertical.x
    )

    local length = #(normal)
    if length <= 0.001 then return vector3(0.0, 0.0, 0.0) end

    return normal / length
end

local function offsetVertices(vertices, offset)
    local topLeft = vec3(vertices[1])
    local topRight = vec3(vertices[2])
    local bottomLeft = vec3(vertices[3])
    local bottomRight = vec3(vertices[4])
    local normal = normalFromVertices(topLeft, topRight, bottomLeft) * (tonumber(offset) or 0.03)

    return topLeft + normal, topRight + normal, bottomLeft + normal, bottomRight + normal
end

local function destroyDui(id)
    local item = Billboards.duis[id]
    if not item then return end

    if item.dui then DestroyDui(item.dui) end
    Billboards.duis[id] = nil
end

local function imageAspect(billboard)
    local corners = billboard.vertices or {}
    local tl, tr, bl, br = vec3(corners[1]), vec3(corners[2]), vec3(corners[3]), vec3(corners[4])
    local width = #(tr - tl) + #(br - bl)
    local height = #(tl - bl) + #(tr - br)
    if width < 0.001 or height < 0.001 then return 1.0 end
    return width / height
end

local function encodeQuery(value)
    return (value:gsub('[^%w_.~-]', function(char)
        return ('%%%02X'):format(char:byte())
    end))
end

local function updateDuiImage(billboard, texture)
    if not texture.composed then return end
    local image = billboard.image
    local now = GetGameTimer()
    if texture.mode ~= image.mode or texture.zoom ~= image.zoom or texture.panX ~= image.panX
        or texture.vertices ~= billboard.vertices then
        texture.mode, texture.zoom, texture.panX = image.mode, image.zoom, image.panX
        texture.vertices = billboard.vertices
        texture.message = encode({ mode = image.mode, zoom = image.zoom, panX = image.panX, aspect = imageAspect(billboard) })
        texture.retryUntil = now + 1500
        texture.nextMessage = math.min(texture.nextMessage, math.max(now, (texture.lastSend or -40) + 40))
    end
    -- A fresh CEF page can miss a message before its listener starts.
    if texture.message and now >= texture.nextMessage and now <= texture.retryUntil then
        SendDuiMessage(texture.dui, texture.message)
        local delay = texture.sentMessage == texture.message and 250 or 40
        texture.sentMessage, texture.nextMessage = texture.message, now + delay
        texture.lastSend = now
    end
end

local function ensureDui(billboard, id)
    local url = tostring(billboard.url or '')
    local width = math.max(1, math.floor(tonumber(billboard.width) or PR.Billboards.Defaults.width))
    local height = math.max(1, math.floor(tonumber(billboard.height) or PR.Billboards.Defaults.height))
    local current = Billboards.duis[id]
    local composed = billboard.image ~= nil and billboard.image.mode ~= 'original' and url:match('^https?://') ~= nil

    if current and current.url == url and current.width == width and current.height == height and current.composed == composed then
        updateDuiImage(billboard, current)
        return true
    end

    destroyDui(id)

    if url == '' then return false end

    local txdName, textureName = textureNames(id)
    local txd = CreateRuntimeTxd(txdName)
    local page = url
    if composed then
        page = ('https://cfx-nui-%s/html/billboard.html?src=%s&layout=%s'):format(
            GetCurrentResourceName(), encodeQuery(url), encodeQuery(encode({
                mode = billboard.image.mode, zoom = billboard.image.zoom, panX = billboard.image.panX,
                aspect = imageAspect(billboard),
            })))
    end
    local dui = CreateDui(page, width, height)
    if not dui or dui == 0 then return false end
    local handle = GetDuiHandle(dui)
    CreateRuntimeTextureFromDuiHandle(txd, textureName, handle)

    Billboards.duis[id] = {
        dui = dui,
        url = url,
        width = width,
        height = height,
        composed = composed,
        nextMessage = 0,
    }

    return true
end

local function drawBillboard(billboard, id)
    id = id or tonumber(billboard.id)
    if not id then return end
    if not boolValue(billboard.enabled, true) then return end
    if not ensureDui(billboard, id) then return end

    local vertices = type(billboard.vertices) == 'table' and billboard.vertices or {}
    local topLeft, topRight, bottomLeft, bottomRight = offsetVertices(vertices, billboard.offset)
    local txdName, textureName = textureNames(id)

    DrawSpritePoly(
        bottomRight.x, bottomRight.y, bottomRight.z,
        topRight.x, topRight.y, topRight.z,
        topLeft.x, topLeft.y, topLeft.z,
        255, 255, 255, 255,
        txdName, textureName,
        1.0, 1.0, 1.0,
        1.0, 0.0, 1.0,
        0.0, 0.0, 1.0
    )

    DrawSpritePoly(
        topLeft.x, topLeft.y, topLeft.z,
        bottomLeft.x, bottomLeft.y, bottomLeft.z,
        bottomRight.x, bottomRight.y, bottomRight.z,
        255, 255, 255, 255,
        txdName, textureName,
        0.0, 0.0, 1.0,
        0.0, 1.0, 1.0,
        1.0, 1.0, 1.0
    )
end

local function applyPayload(payload)
    payload = type(payload) == 'table' and payload or {}
    local nextEntries = {}
    local seen = {}

    Billboards.enabled = boolValue(payload.enabled, false)
    Billboards.renderDistance = tonumber(payload.renderDistance) or PR.Billboards.Defaults.renderDistance

    for _, billboard in ipairs(type(payload.billboards) == 'table' and payload.billboards or {}) do
        local id = tonumber(billboard.id)
        if id then
            seen[id] = true
            if boolValue(billboard.enabled, true) and Billboards.enabled then
                nextEntries[#nextEntries + 1] = billboard
            else
                destroyDui(id)
            end
        end
    end

    for id in pairs(Billboards.duis) do
        if id ~= previewKey and not seen[id] then destroyDui(id) end
    end

    Billboards.entries = nextEntries
end

function Billboards.applyPayload(payload)
    applyPayload(payload)
end

function Billboards.setBillboardEnabled(id, enabled)
    id = tonumber(id)
    if not id then return end

    for _, billboard in ipairs(Billboards.entries) do
        if tonumber(billboard.id) == id then
            billboard.enabled = enabled == true
            break
        end
    end

    if enabled ~= true then destroyDui(id) end
end

local function setText(text)
    if library and library.ShowTextUI then
        library.ShowTextUI(text, { position = 'right-center' })
    end
end

local function hideText()
    if library and library.HideTextUI then library.HideTextUI() end
end

local function drawGuideLine(a, b)
    DrawLine(a.x, a.y, a.z, b.x, b.y, b.z, lime[1], lime[2], lime[3], 255)
end

local function drawCaptureGuide(corners, pending, playerCoords)
    local function markerAt(index)
        local corner = corners[index]
        return corner and corner.marker or (index == #corners + 1 and pending or nil)
    end
    for _, edge in ipairs(cornerEdges) do
        local a, b = markerAt(edge[1]), markerAt(edge[2])
        if a and b then drawGuideLine(a, b) end
    end
    for _, corner in ipairs(corners) do
        local pos = corner.marker
        local size = math.min(0.23, 0.06 + #(pos - playerCoords) * 0.004)
        DrawSphere(pos.x, pos.y, pos.z, size, lime[1], lime[2], lime[3], 1.0)
    end
    if pending then
        local size = math.min(0.3, 0.085 + #(pending - playerCoords) * 0.005)
        DrawSphere(pending.x, pending.y, pending.z, size, 235, 255, 130, 1.0)
    end
end

function Billboards.captureVertices(isActive)
    if Billboards.captureActive then return false, 'capture_active' end
    local cast = library.raycast and library.raycast.FromCamera
    if not cast then return false, 'raycast_unavailable' end
    Billboards.captureActive = true
    local captured, latest, smoothed = {}, nil, nil
    local active, probeFailed = true, false
    local labels = {
        t('menu.billboards.capture_top_left'),
        t('menu.billboards.capture_top_right'),
        t('menu.billboards.capture_bottom_left'),
        t('menu.billboards.capture_bottom_right'),
    }
    local function capturing()
        return active and Billboards.captureActive and (not isActive or isActive())
    end
    -- PR's shape test can yield while the game resolves the ray. Draw on a separate loop.
    CreateThread(function()
        while capturing() do
            local ok, hit, _, coords = pcall(cast, 1000.0, 1, 4)
            if not capturing() then return end
            if not ok then probeFailed = true; return end
            if hit and coords then
                latest = { point = vec3(coords), at = GetGameTimer(), hit = true }
            elseif latest then
                latest.hit = false
            end
            Wait(0)
        end
    end)

    local lastFrame = GetGameTimer()
    setText(labels[1])
    while capturing() and #captured < #labels and not probeFailed do
        Wait(0)
        if not capturing() then break end
        for _, control in ipairs(captureControls) do DisableControlAction(0, control, true) end
        DisablePlayerFiring(PlayerId(), true)
        if IsDisabledControlJustPressed(0, 177) or IsControlJustPressed(0, 177)
            or IsDisabledControlJustPressed(0, 202) or IsControlJustPressed(0, 202) then break end

        local now = GetGameTimer()
        local elapsed = math.min(50, math.max(0, now - lastFrame))
        lastFrame = now
        local playerCoords = GetEntityCoords(PlayerPedId())
        local pending
        if latest and now - latest.at <= 150 then
            local delta = smoothed and latest.point - smoothed
            if not delta or #delta > 0.75 then
                smoothed = latest.point
            elseif #delta > 0.012 then
                smoothed = smoothed + delta * (1.0 - math.exp(-elapsed / 48))
            end
            local towardsPlayer = playerCoords - smoothed
            pending = #towardsPlayer > 0.001 and smoothed + towardsPlayer / #towardsPlayer * 0.07 or smoothed
            if latest.hit and (IsDisabledControlJustPressed(0, 38) or IsControlJustPressed(0, 38)) then
                captured[#captured + 1] = { coords = smoothed, marker = pending }
                if labels[#captured + 1] then setText(labels[#captured + 1]) end
                pending = nil
            end
        else
            smoothed = nil
        end
        drawCaptureGuide(captured, pending, playerCoords)
    end

    active = false
    Billboards.captureActive = false
    hideText()
    if probeFailed then return false, 'raycast_unavailable' end
    if #captured ~= #labels or (isActive and not isActive()) then return false, 'cancelled' end

    return true, {
        serialVector(captured[1].coords),
        serialVector(captured[2].coords),
        serialVector(captured[3].coords),
        serialVector(captured[4].coords),
    }
end

local function tuneText(data)
    return t('menu.billboards.offset_controls', {
        offset = ('%.3f'):format(data.offset),
        mode = t('menu.billboards.mode_' .. data.image.mode),
        zoom = ('%.0f%%'):format(data.image.zoom * 100),
        pan = ('%+.0f%%'):format(data.image.panX * 100),
    })
end

local function pressed(control)
    return IsControlPressed(0, control) or IsDisabledControlPressed(0, control)
end

local function justPressed(control)
    return IsControlJustPressed(0, control) or IsDisabledControlJustPressed(0, control)
end

local function adjustImage(data, elapsed)
    local image = data.image
    local modeStep = (justPressed(38) and 1 or 0) - (justPressed(44) and 1 or 0)
    local pan = (pressed(175) and 1 or 0) - (pressed(174) and 1 or 0)
    local zoom = (pressed(73) and 1 or 0) - (pressed(20) and 1 or 0)
    if modeStep ~= 0 then
        for index, mode in ipairs(imageModes) do
            if mode == image.mode then
                image.mode = imageModes[(index - 1 + modeStep) % #imageModes + 1]
                break
            end
        end
    end
    if pan ~= 0 or zoom ~= 0 then
        if image.mode == 'original' then image.mode = 'contain' end
        image.panX = math.max(-0.5, math.min(0.5, image.panX + pan * elapsed * 0.5))
        image.zoom = math.max(0.25, math.min(4.0, image.zoom + zoom * elapsed * 0.9))
    end
end

local function fineTune(data, isActive)
    local lastFrame = GetGameTimer()
    while Billboards.captureActive and (not isActive or isActive()) do
        Wait(0)
        if isActive and not isActive() then break end
        for _, control in ipairs(tuneControls) do DisableControlAction(0, control, true) end
        DisablePlayerFiring(PlayerId(), true)

        if justPressed(177) or justPressed(202) then break end
        if justPressed(201) then return true, { offset = data.offset, image = data.image } end

        local now = GetGameTimer()
        local elapsed = math.min(0.05, math.max(0, (now - lastFrame) / 1000))
        lastFrame = now
        local depth = (pressed(172) and 1 or 0) - (pressed(173) and 1 or 0)
        data.offset = math.max(-2.0, math.min(2.0, data.offset + depth * elapsed * 0.15))
        adjustImage(data, elapsed)

        setText(tuneText(data))
        drawBillboard(data, previewKey)
        local corners = { offsetVertices(data.vertices or {}, data.offset) }
        for _, edge in ipairs(cornerEdges) do drawGuideLine(corners[edge[1]], corners[edge[2]]) end
    end
    return false, 'cancelled'
end

function Billboards.fineTuneOffset(billboard, isActive)
    if Billboards.captureActive then return false, 'capture_active' end
    if type(billboard) ~= 'table' then return false, 'invalid_billboard' end
    Billboards.captureActive = true
    Billboards.previewId = tonumber(billboard.id)
    local data = {
        id = billboard.id, enabled = true, url = billboard.url,
        width = billboard.width, height = billboard.height, vertices = billboard.vertices,
        offset = tonumber(billboard.offset) or 0.03,
        image = PR.Billboards.NormalizeImage(billboard.image) or { mode = 'original', zoom = 1.0, panX = 0.0 },
    }
    local ran, ok, result = pcall(fineTune, data, isActive)
    Billboards.captureActive = false
    Billboards.previewId = nil
    destroyDui(previewKey)
    hideText()
    if not ran then error(ok, 0) end
    return ok, result
end

subscribe('billboards', function(value)
    applyPayload(value)
end)

describeThread(function()
    local current = world.peek('billboards')
    applyPayload(type(current) == 'table' and current or {})
    local candidates,anchor,source,distanceLimit={},nil,nil,nil
    while true do
        local wait = 1000

        if Billboards.enabled and #Billboards.entries > 0 then
            local playerCoords = GetEntityCoords(PlayerPedId())
            local renderDistance = tonumber(Billboards.renderDistance) or PR.Billboards.Defaults.renderDistance

            if source~=Billboards.entries or distanceLimit~=renderDistance or not anchor or #(playerCoords-anchor)>=10 then
                candidates={};anchor=playerCoords;source=Billboards.entries;distanceLimit=renderDistance
                for _,billboard in ipairs(source)do
                    local vertices=type(billboard.vertices)=='table'and billboard.vertices or{}
                    local origin=vec3(vertices[1])
                    if billboard.enabled~=false and #(playerCoords-origin)<=renderDistance+10 then
                        candidates[#candidates+1]={billboard=billboard,origin=origin}
                    end
                end
            end
            for _,candidate in ipairs(candidates) do
                if #(playerCoords - candidate.origin) <= renderDistance then
                    wait = 0
                    if tonumber(candidate.billboard.id) ~= Billboards.previewId then
                        drawBillboard(candidate.billboard)
                    end
                end
            end
        end

        Wait(wait)
    end
end)

listen('onResourceStop', function(resourceName)
    if GetCurrentResourceName() ~= resourceName then return end

    for id in pairs(Billboards.duis) do
        destroyDui(id)
    end
end)
    return api
end
