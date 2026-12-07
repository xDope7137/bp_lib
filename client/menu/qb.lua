Menu = function(title, options)
    local menu = {}
    local picks = Helpers.MenuPicks(false)

    menu[#menu + 1] = {
        header = title,
        isMenuHeader = true
    }

    for k, v in pairs(options) do
        local event, args, isServer = picks(v)
        menu[#menu + 1] = {
            header = v.title,
            txt = v.description or nil,
            icon = v.icon or false,
            disabled = v.disabled or false,
            hidden = v.hidden or false,
            params = {
                isServer = isServer or nil,
                event = event or nil,
                args = args or nil
            }
        }
    end 

    exports[Config.MenuResource]:openMenu(menu)
end

return Menu