local function parseLua(source, compile)
    local position = 1

    local function fail()
        error(('invalid_definition:%d'):format(position), 0)
    end

    local function longString()
        local first, last, equals = source:find('^%[(=*)%[', position)
        if not first then return nil end
        local close, finish = source:find(']' .. equals .. ']', last + 1, true)
        if not close then fail() end
        position = finish + 1
        return (source:sub(last + 1, close - 1):gsub('^\r?\n', ''))
    end

    local function skip()
        while true do
            local _, last = source:find('^%s*', position)
            position = last + 1
            if source:sub(position, position + 1) ~= '--' then return end
            position = position + 2
            if longString() == nil then position = source:find('[\r\n]', position) or (#source + 1) end
        end
    end

    local function take(symbol)
        skip()
        if source:sub(position, position + #symbol - 1) ~= symbol then return false end
        position = position + #symbol
        return true
    end

    local function expect(symbol)
        if not take(symbol) then fail() end
    end

    local function identifier()
        skip()
        local first, last = source:find('^[%a_][%w_]*', position)
        if not first then return nil end
        position = last + 1
        return source:sub(first, last)
    end

    local value
    local function fields(depth, terminator)
        if depth > 40 then fail() end
        local result, seen, nextIndex = {}, {}, 1
        while true do
            if terminator and take(terminator) then return result end
            skip()
            if not terminator and position > #source then return result end

            local start = position
            local key, field
            if source:sub(position, position) == '[' and not source:find('^%[=*%[', position) then
                expect('[')
                key = value(depth)
                expect(']')
                expect('=')
                field = value(depth)
            else
                key = identifier()
                if key and take('=') then
                    field = value(depth)
                else
                    position = start
                    key, field = nextIndex, value(depth)
                    nextIndex = nextIndex + 1
                end
            end
            if (type(key) ~= 'string' and type(key) ~= 'number') or seen[key] then fail() end
            result[key], seen[key] = field, true
            if not take(',') and not take(';') then
                if terminator then expect(terminator)
                else skip(); if position <= #source then fail() end end
                return result
            end
        end
    end

    function value(depth)
        if depth > 40 then fail() end
        skip()
        local char = source:sub(position, position)
        if char == '{' then
            position = position + 1
            return fields(depth + 1, '}')
        end
        if char == '[' then
            local text = longString()
            if text ~= nil then return text end
            fail()
        end
        if char == "'" or char == '"' then
            local start = position
            position = position + 1
            while position <= #source do
                local current = source:sub(position, position)
                position = position + 1
                if current == char then
                    -- Only this already delimited string literal reaches the Lua lexer.
                    local decode = compile('return ' .. source:sub(start, position - 1), '@inventory_string', 't', {})
                    if not decode then fail() end
                    return decode()
                end
                if current:byte() == 92 then position = position + 1 end
            end
            fail()
        end
        if char == '`' then
            local last = source:find('`', position + 1, true)
            if not last then fail() end
            local hash = source:sub(position + 1, last - 1)
            if not hash:match('^[%w_]+$') then fail() end
            position = last + 1
            return hash
        end
        local start, last = source:find('^[+-]?%d[%w%.]*[eEpP][+-]%d+', position)
        if not start then start, last = source:find('^[+-]?[%d%.][%w%.]*', position) end
        if start then
            local number = tonumber(source:sub(start, last))
            if not number or math.abs(number) == math.huge then fail() end
            position = last + 1
            return number
        end
        local word = identifier()
        if word == 'true' then return true end
        if word == 'false' then return false end
        if word == 'nil' then return nil end
        if word == 'T' then
            expect('(')
            local key = value(depth + 1)
            if type(key) ~= 'string' then fail() end
            expect(')')
            return key
        end
        if word == 'vec3' or word == 'vector3' then
            expect('(')
            local x = value(depth + 1); expect(',')
            local y = value(depth + 1); expect(',')
            local z = value(depth + 1); expect(')')
            if type(x) ~= 'number' or type(y) ~= 'number' or type(z) ~= 'number' then fail() end
            return { x = x, y = y, z = z }
        end
        fail()
    end

    local first = identifier()
    if first ~= 'return' then position = 1 end
    local result = take('{') and fields(1, '}') or fields(1)
    skip()
    if position <= #source then fail() end
    return result
end

return function(snippet, json, compile)
    if type(snippet) ~= 'string' or #snippet > 262144 then return nil, 'invalid_definition_size' end
    snippet = snippet:gsub('^\239\187\191', '')
    if snippet:match('^%s*$') then return nil, 'empty_definition' end
    if json and snippet:match('^%s*[%[{]') then
        local ok, parsed = pcall(json.decode, snippet)
        if ok and type(parsed) == 'table' then return parsed end
    end
    local ok, parsed = pcall(parseLua, snippet, compile)
    if ok then return parsed end
    return nil, parsed
end
