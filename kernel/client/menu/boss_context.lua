local createCentral = require 'kernel.client.menu.central'

return function(ports, panel)
    local root = panel.root
    local host
    local currentPanel
    local nativeLibrary = ports.library
    local function openPanel()
        local session = host.session()
        local opening = {}
        currentPanel = opening
        local function current()
            return currentPanel == opening and session ~= nil and host.session() == session
        end
        local function canManage()
            local payload, allowed = nativeLibrary.callback.await(panel.read, 10000)
            if panel.statusFirst then payload, allowed = allowed, payload end
            return current() and type(payload) == 'table' and allowed == true, payload
        end
        local allowed, payload = canManage()
        if not allowed then
            host.notify(('Sem permissão administrativa de %s no Forge Core.'):format(panel.label), 'error')
            return
        end
        if panel.onRead then panel.onRead(payload) end
        local menu, shared = {}, {}
        local client = { JobState = ports.client.JobState, Menu = menu }
        local library = setmetatable({}, { __index = nativeLibrary })
        local native = setmetatable({}, { __index = ports.native })
        local function contextId(id) return id == root and root or root .. ':' .. id end
        library.menus = {
            RegisterContext = function(data)
                if not current() then return false end
                local context = {}
                for key, value in pairs(data) do context[key] = value end
                local parent = panel.backToRoot and data.menu == panel.backToRoot and root or data.menu
                context.id = contextId(data.id)
                context.menu = data.id ~= root and parent and parent ~= 'forge_core_main' and contextId(parent) or nil
                return host.registerContext(context)
            end,
            ShowContext = function(id) return current() and host.showContext(contextId(id)) end,
            InputDialog = function(...) if current() then return host.inputDialog(...) end end,
            AlertDialog = function(...) if current() then return host.alertDialog(...) end end,
        }
        library.Notify = function(data)
            if current() then host.notify(data.description or data.title, data.type) end
        end
        library.callback = {
            await = function(name, timeout, ...)
                if not current() then return false, 'no_permission' end
                if panel.recheck and name == panel.recheck and not canManage() then
                    return false, 'no_permission'
                end
                return nativeLibrary.callback.await(name, timeout, ...)
            end,
        }
        local timeout = ports.native.setTimeout or ports.native.SetTimeout
        local function sessionTimeout(ms, fn)
            timeout(ms, function()
                if current() then
                    local ok, problem = pcall(fn)
                    if not ok then
                        print(('[forge-core] %s no Forge Boss: %s'):format(panel.label, tostring(problem)))
                        if current() then host.notify('Falha ao atualizar o menu.', 'error') end
                    end
                end
            end)
        end
        native.setTimeout, native.SetTimeout = sessionTimeout, sessionTimeout
        local bindings = { menu = menu, shared = shared, client = client, library = library, native = native,
            config = ports.config, translate = ports.translate, integrations = ports.integrations,
            world = host.world, worldActive = current }
        function bindings.worldWhile(isActive, start, ...)
            if not current() then return false, 'no_permission' end
            if isActive() then return false, 'editor_busy' end
            return host.world(function(...)
                local ok, reason = start(...)
                if ok then
                    -- The editor starts asynchronously and owns input until it finishes.
                    while current() and isActive() do native.Wait(0) end
                end
                return ok, reason
            end, ...)
        end
        createCentral(bindings)
        panel.attach(bindings)
        menu[panel.open]()
    end

    return function(packet, publish)
        if type(packet) ~= 'table' or GetInvokingResource() ~= 'forge-boss' then
            return { error = 'no_permission' }
        end
        if not host then
            local ok, adapter = pcall(function()
                local env = setmetatable({
                    Bridge = { debug = PRDebug or PRCore.debug },
                }, { __index = _ENV })
                env.pr_lib = { load = function(path) return PRCore.load(path, env) end }
                return PRCore.load('@forge-boss/context_adapter', env)(root, openPanel)
            end)
            if not ok or type(adapter) ~= 'table' then
                print(('[forge-core] Adaptador de %s indisponível: %s'):format(panel.label, tostring(adapter)))
                return { error = 'plugin_unavailable' }
            end
            host = adapter
        end
        local result = host.handle(packet, publish)
        if packet.op == 'close' and result.ok then currentPanel = nil end
        return result
    end
end
