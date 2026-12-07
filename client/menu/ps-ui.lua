Menu = function(title, options)
    local menu = {}
    local picks = Helpers.MenuPicks(true)

    for k, v in pairs(options) do
        local event, args, isServer = picks(v)
        menu[#menu + 1] = {
            id = #menu + 1, -- ps-ui finds the picked row by its id
            header = v.title,
            text = v.description or nil,
            icon = v.icon or false,
            event = event or nil,
            args = args or nil,
            server = isServer,
            disabled = v.disabled or false,
        }
    end

    exports[Config.MenuResource]:CreateMenu(menu)
end

return Menu