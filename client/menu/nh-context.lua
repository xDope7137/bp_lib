Menu = function(title, options)
    local menu = {}
    local picks = Helpers.MenuPicks(true)

    menu[#menu + 1] = {
        header = title,
        disabled = true
    }

    for k, v in pairs(options) do
        local event, args, isServer = picks(v)
        menu[#menu + 1] = {
            header = v.title,
            icon = v.icon or false,
            context = v.description or nil,
            disabled = v.disabled or false,
            server = isServer or nil,
            hidden = v.hidden or false,
            event = event or nil,
            args = args or nil,
        }
    end 

    exports[Config.MenuResource]:ContextMenu(menu)
end

return Menu