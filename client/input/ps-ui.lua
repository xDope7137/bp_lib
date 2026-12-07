Input = function(header, options)
    local input = {}

    for _, v in pairs(options) do
        input[#input + 1] = {
            text = v.title or v.label,
            placeholder = v.name,
            type = v.type == 'input' and 'text' or v.type,
            isRequired = v.isRequired or false,
            default = v.default,
            options = v.options or nil,
        }
    end

    local result = exports[Config.InputResource]:Input({
        title = header or "Input value",
        inputs = input
    })

    if not result then return end

    local values = {}
    for k, v in ipairs(options) do
        if v.name then values[v.name] = result[k] end
    end
    if values.amount == nil then values.amount = result[1] end

    return values
end 

return Input