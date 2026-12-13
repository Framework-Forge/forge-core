-- Capture a world position without taking over the shared developer laser.
return function(ports, text)
    local native, library = ports.native, ports.library
    local cast = library.raycast and library.raycast.FromCamera
    if not cast then return nil, 'devlaser_unavailable' end

    return ports.world(function()
        local active, point, sampledAt, failed = true, nil, nil, false
        local function current() return active and ports.worldActive() end
        native.CreateThread(function()
            while current() do
                local ok, hit, _, coords = pcall(cast, 1000.0, 1, 4)
                if not current() then return end
                if not ok then failed = true; return end
                point = (hit == true or hit == 1) and coords or nil
                sampledAt = native.GetGameTimer()
                native.Wait(0)
            end
        end)

        local function released(control)
            return native.IsControlJustReleased(0, control) or native.IsDisabledControlJustReleased(0, control)
        end

        local ok, result, reason = pcall(function()
            if library.ShowTextUI then library.ShowTextUI(text) end
            while current() and not failed do
                native.Wait(0)
                if not current() or released(177) or released(202) then break end
                native.DisableControlAction(0, 24, true)
                native.DisableControlAction(0, 25, true)
                native.DisableControlAction(0, 38, true)
                native.DisableControlAction(0, 257, true)
                native.DisablePlayerFiring(native.PlayerId(), true)
                if point and native.GetGameTimer() - sampledAt <= 150 then
                    local origin = native.GetEntityCoords(native.PlayerPedId())
                    native.DrawLine(origin.x, origin.y, origin.z, point.x, point.y, point.z, 185, 255, 35, 255)
                    native.DrawSphere(point.x, point.y, point.z, 0.1, 185, 255, 35, 1.0)
                    if released(201) then return point end
                end
            end
            return nil, failed and 'devlaser_unavailable' or 'cancelled'
        end)
        active = false
        if library.HideTextUI then library.HideTextUI() end
        if not ok then error(result, 0) end
        return result, reason
    end)
end
