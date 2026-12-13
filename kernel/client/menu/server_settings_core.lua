-- Extend the same controller; AFK33 remains the only AFK editor.
local createMenu=require 'kernel.client.menu.server_settings'
local createBossContext=require 'kernel.client.menu.boss_context'
local createAfk=require 'kernel.client.menu.afk'
local createWhitelist=require 'kernel.client.menu.whitelist'
local createDensity=require 'kernel.client.menu.density'
local createVinewood=require 'kernel.client.menu.vinewood'
return function(state,ports)
    local work,admin,access=assert(state.WorkMenus),assert(state.AdministrationMenus),assert(state.AccessClientCore)
    local client=assert(ports.client)
    assert(work.State==state and admin.State==state and access.State==state,'canonical state required')
    assert(client==work.Client and client==access.Client and client.Menu==work.Menu and work.Menu==admin.Menu
        and work.Shared==admin.Shared and access.Shared==work.Shared,'canonical controller/shared required')
    assert(access.Session.Session==client.ForgeSession and type(work.Menu.openAfkSettingsEditor)=='function','canonical access33 required')
    assert(state.ServerSettingsMenus==nil,'server settings menu already attached')
    for _,name in ipairs({'openServerSettingsMenu','openDatabaseBackupMenu','openPasswordSettingsEditor','openAdmissionSettingsEditor'})do
        assert(work.Menu[name]==nil,'server settings method already attached: '..name)
    end
    local config=assert(ports.config)
    assert(config.Password and config.DatabaseBackup and config.Afk==access.Config.Afk,'canonical settings config required')
    local api=createMenu({menu=work.Menu,shared=work.Shared,config=config,library=ports.library,native=ports.native,
        panelIntegration=ports.panelIntegration})
    api.State,api.Client,api.Access,api.Config=state,client,access,config
    local bossPorts={client=client,config=config,library=ports.library,native=ports.native,translate=ports.translate}
    local function attachSettings(hosted)
        hosted.panelIntegration=ports.panelIntegration
        createMenu(hosted)
    end
    api.Exports={
        ForgeBossCityAccessContext=createBossContext(bossPorts,{
            root='forge_core_server_settings',label='Acesso à cidade',open='openServerSettingsMenu',
            read=config.Afk.Callbacks.getSettings,statusFirst=true,
            attach=function(hosted)
                attachSettings(hosted)
                createAfk(hosted)
                createWhitelist(hosted)
                local menu,shared=hosted.menu,hosted.shared
                local function edit(route, editor, failure)
                    local ok, settings=shared.awaitServer(route)
                    if ok and type(settings)=='table' then editor(settings)
                    else shared.notifyFailure(failure, settings) end
                end
                function menu.openServerSettingsMenu()
                    shared.showContext({id='forge_core_server_settings',title='Acesso à cidade',options={
                        {title=shared.t('menu.afk.title'),icon='clock',onSelect=function()
                            edit(config.Afk.Callbacks.getSettings,menu.openAfkSettingsEditor,'notify.afk.load_failed')
                        end},
                        {title=shared.t('menu.password.title'),icon='key-fill',onSelect=function()
                            edit(config.Password.Callbacks.getSettings,menu.openPasswordSettingsEditor,'notify.password.load_failed')
                        end},
                        {title='Regras de conexão',icon='shield-lock',onSelect=menu.openAdmissionSettingsEditor},
                        {title=shared.t('menu.whitelist.title'),icon='person-lock',arrow=true,onSelect=menu.openWhitelistMenu},
                    }})
                end
            end,
        }),
        ForgeBossDatabaseBackupContext=createBossContext(bossPorts,{
            root='forge_core_database_backups',label='Backups do banco',open='openDatabaseBackupMenu',
            read=config.DatabaseBackup.Callbacks.getHistory,statusFirst=true,
            attach=function(hosted)
                hosted.backupStandalone=true
                attachSettings(hosted)
            end,
        }),
        ForgeBossDensityContext=createBossContext(bossPorts,{
            root='forge_core_density',label='Densidade de tráfego e pedestres',open='openDensityMenu',
            read=config.Density.Callbacks.getSettings,statusFirst=true,attach=createDensity,
        }),
        ForgeBossVinewoodContext=createBossContext(bossPorts,{
            root='forge_core_vinewood',label='Placa Vinewood',open='openVinewoodMenu',
            read=config.Vinewood.Callbacks.getSettings,statusFirst=true,
            attach=function(hosted)
                hosted.hosted=true
                createVinewood(hosted)
            end,
        }),
    }
    state.ServerSettingsMenus=api
    return api
end
