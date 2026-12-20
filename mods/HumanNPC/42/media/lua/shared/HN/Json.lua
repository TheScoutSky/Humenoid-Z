-- Small bounded JSON codec. Never evaluates Lua or model-generated source.
local J = {}
J.null = {}
local escapes = {['"']='\\"', ['\\']='\\\\', ['\b']='\\b', ['\f']='\\f', ['\n']='\\n', ['\r']='\\r', ['\t']='\\t'}
local function quote(s)
    return '"' .. s:gsub('[%z\1-\31\\"]', function(c)
        return escapes[c] or string.format('\\u%04x', c:byte())
    end) .. '"'
end
function J.encode(value, depth)
    depth = (depth or 0) + 1
    assert(depth <= 16, 'JSON depth')
    local t = type(value)
    if value == J.null or t == 'nil' then return 'null' end
    if t == 'boolean' then return tostring(value) end
    if t == 'number' then
        assert(value == value and math.abs(value) < math.huge, 'JSON number')
        return tostring(value)
    end
    if t == 'string' then return quote(value) end
    assert(t == 'table', 'JSON type')
    local out, count, array = {}, 0, true
    for k in pairs(value) do
        count = count + 1
        if type(k) ~= 'number' or k < 1 or k ~= math.floor(k) then array = false end
    end
    if count ~= #value then array = false end
    if array then
        for i=1,#value do out[i] = J.encode(value[i], depth) end
        return '[' .. table.concat(out, ',') .. ']'
    end
    for k,v in pairs(value) do
        assert(type(k) == 'string', 'JSON key')
        out[#out+1] = quote(k) .. ':' .. J.encode(v, depth)
    end
    table.sort(out)
    return '{' .. table.concat(out, ',') .. '}'
end
function J.decode(s)
    assert(type(s) == 'string' and #s <= 65536, 'JSON size')
    local i = 1
    local function ws() while s:sub(i,i):match('%s') do i=i+1 end end
    local function str()
        assert(s:sub(i,i) == '"', 'JSON string'); i=i+1
        local out = {}
        while i <= #s do
            local c = s:sub(i,i); i=i+1
            if c == '"' then return table.concat(out) end
            if c == '\\' then
                local e=s:sub(i,i); i=i+1
                local map={['"']='"',['\\']='\\',['/']='/',b='\b',f='\f',n='\n',r='\r',t='\t'}
                if e == 'u' then
                    local hex=s:sub(i,i+3); assert(hex:match('^%x%x%x%x$'), 'JSON unicode'); i=i+4
                    local n=tonumber(hex,16)
                    if n >= 0xd800 and n <= 0xdbff then
                        assert(s:sub(i,i+1)=='\\u', 'JSON surrogate'); i=i+2
                        local h=s:sub(i,i+3); assert(h:match('^%x%x%x%x$'), 'JSON surrogate'); i=i+4
                        local low=tonumber(h,16); assert(low>=0xdc00 and low<=0xdfff, 'JSON surrogate')
                        n=0x10000+(n-0xd800)*1024+low-0xdc00
                    else assert(n<0xdc00 or n>0xdfff, 'JSON surrogate') end
                    if n<128 then c=string.char(n)
                    elseif n<2048 then c=string.char(192+math.floor(n/64),128+n%64)
                    elseif n<65536 then c=string.char(224+math.floor(n/4096),128+math.floor(n/64)%64,128+n%64)
                    else c=string.char(240+math.floor(n/262144),128+math.floor(n/4096)%64,128+math.floor(n/64)%64,128+n%64) end
                else c=assert(map[e], 'JSON escape') end
            else assert(c:byte()>=32, 'JSON control') end
            out[#out+1]=c
        end
        error('JSON unterminated string')
    end
    local parse
    parse=function(depth)
        assert(depth<=16, 'JSON depth'); ws()
        local c=s:sub(i,i)
        if c=='"' then return str() end
        if c=='{' or c=='[' then
            i=i+1; ws(); local result, seen = {}, {}
            local close=c=='{' and '}' or ']'
            if s:sub(i,i)==close then i=i+1; return result end
            while true do
                ws(); local key=#result+1
                if c=='{' then key=str(); assert(not seen[key], 'JSON duplicate key'); seen[key]=true; ws(); assert(s:sub(i,i)==':','JSON colon'); i=i+1 end
                result[key]=parse(depth+1); ws()
                local sep=s:sub(i,i); i=i+1
                if sep==close then return result end
                assert(sep==',', 'JSON separator')
            end
        end
        for token,value in pairs({['true']=true,['false']=false,['null']=J.null}) do
            if s:sub(i,i+#token-1)==token then i=i+#token; return value end
        end
        local token=s:sub(i):match('^-?%d+%.?%d*[eE]?[+-]?%d*')
        assert(token, 'JSON value')
        -- Reject the non-JSON forms that Lua's tonumber would otherwise accept.
        assert(not token:match('^-?0%d') and not token:match('%.([^%d])') and not token:match('%.$') and not token:match('[eE][+-]?$'), 'JSON number')
        local n=tonumber(token); assert(n and n==n and math.abs(n)<math.huge, 'JSON number')
        i=i+#token; return n
    end
    local result=parse(1); ws(); assert(i>#s, 'JSON trailing data'); return result
end
return J
