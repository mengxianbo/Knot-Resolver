-- Domain split policy for Knot Resolver 5.7.x.
-- Domestic domains use only the local HTTPS-DNS-Proxy listener. Foreign
-- domains use the normal iterative resolver path. Unknown domains fail closed.
local policy = require('policy')
local kres = require('kres')

local RULE_DIR = '/var/lib/knot-resolver/rules/current'
local domestic = {}
local foreign = {}
local domestic_action = policy.FORWARD('127.0.0.1@5053')

local function load_set(path)
    local set = {}
    local f, err = io.open(path, 'r')
    if not f then error('cannot open domain rule file: ' .. path .. ': ' .. tostring(err)) end
    for line in f:lines() do
        local name = line:match('^%s*(.-)%s*$'):lower()
        if name ~= '' then
            if not name:match('^[a-z0-9][a-z0-9.-]*[a-z0-9]$') or
               name:find('%.%.', 1, true) or name:find('..', 1, true) then
                f:close()
                error('invalid domain in active rules: ' .. name)
            end
            set[name] = true
        end
    end
    f:close()
    return set
end

local function load_rules()
    local d = load_set(RULE_DIR .. '/domestic.txt')
    local f = load_set(RULE_DIR .. '/foreign.txt')
    for name in pairs(d) do
        if f[name] then error('conflicting domestic/foreign rule: ' .. name) end
    end
    if next(d) == nil or next(f) == nil then
        error('domain rule set is empty')
    end
    domestic, foreign = d, f
    return true
end

local function suffix_match(set, name)
    if set[name] then return true end
    local dot = name
    while true do
        local p = dot:find('%.', 1, true)
        if not p then return false end
        dot = dot:sub(p + 1)
        if set[dot] then return true end
    end
end

-- Local and special-use namespaces are left to Knot's built-in RFC 6761 policy.
local function is_local(name)
    return name == 'localhost' or name:sub(-4) == '.lan' or
           name:sub(-11) == '.home.arpa' or name:sub(-6) == '.local' or
           name:sub(-10) == '.in-addr.arpa' or name:sub(-9) == '.ip6.arpa'
end

load_rules()

policy.add(policy.custom_filter(function(state, query)
    local raw = kres.dname2str(query.sname)
    if not raw then return policy.DROP end
    local name = raw:lower():gsub('%.$', '')
    if is_local(name) then return policy.PASS end
    if suffix_match(domestic, name) then return domestic_action end
    if suffix_match(foreign, name) then return policy.PASS end
    return policy.DROP
end))

-- Called through the Knot Resolver control socket after an atomic ruleset swap.
function knot_domain_rules_reload()
    local old_d, old_f = domestic, foreign
    local ok, err = pcall(load_rules)
    if not ok then
        domestic, foreign = old_d, old_f
        error(err)
    end
    return 'domain_rules_reloaded domestic=' .. tostring((function() local n=0 for _ in pairs(domestic) do n=n+1 end return n end)()) ..
           ' foreign=' .. tostring((function() local n=0 for _ in pairs(foreign) do n=n+1 end return n end)())
end
