Menu = function(title, options)
    local resource = GetInvokingResource() or GetCurrentResourceName()
    local menu = {}

    ESX.UI.Menu.CloseAll()

    for k,v in pairs(options) do 
        menu[#menu + 1] = {
            isServer = v.isServer,
            label = v.title,
            event = v.event,
            args = v.args,
            value = k,
        }
    end

	ESX.UI.Menu.Open('default', resource, 'bp_lib', {
		title = title,
		align = 'right',
		elements = menu
	}, function(data, element)
        for k,v in pairs(menu) do
            if data.current.value == v.value then 
                local option = options[v.value]
                local onSelect = not option.disabled and option.onSelect
                if not onSelect and not v.event then return end
                element.close()
                if onSelect then onSelect(v.args) end
                if not v.event then return end
                if v.isServer then 
                    TriggerServerEvent(v.event, v.args)
                else 
                    TriggerEvent(v.event, v.args)
                end
            end  
        end
    end, function(data, element)
		element.close()
	end)
end 

return Menu