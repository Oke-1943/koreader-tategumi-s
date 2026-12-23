--[[--
Stand-in for a module that gets loaded the first time it is used.

For features reaching the network: loading them with the application means loading
the HTTP and TLS libraries on every start, while most readers never use them.
]]

return function(name)
    return setmetatable({}, {
        __index = function(_, key) return require(name)[key] end,
        __newindex = function(_, key, value) require(name)[key] = value end,
    })
end
