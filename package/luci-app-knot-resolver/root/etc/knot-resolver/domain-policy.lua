-- Domain split policy for Knot Resolver 5.7.x.
-- Domestic domains use only the local HTTPS-DNS-Proxy listener. Foreign
-- domains use the normal iterative resolver path. Unknown domains fail closed.
local policy = require('policy')
local kres = require('kres')

local RULE_BASE = '/var/lib/knot-resolver/rules'
local domestic = {}
local foreign = {}
local domestic_exact = {}
local foreign_exact = {}
local domestic_targets = {'127.0.0.1@5053'}
local secondary_ready = io.open('/var/run/knot-resolver/doh-secondary.ready', 'r')
if secondary_ready then
    secondary_ready:close()
    table.insert(domestic_targets, '127.0.0.1@5054')
end
local domestic_action = policy.FORWARD(domestic_targets)

local function load_set(path)
    local set = {}
    local f, err = io.open(path, 'r')
    if not f then return set end
    for line in f:lines() do
        local name = line:match('^%s*(.-)%s*$'):lower()
        if name ~= '' then
            if not name:match('^[a-z0-9][a-z0-9.-]*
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

local function active_rule_dir()
    local f = io.open(RULE_BASE .. '/current', 'r')
    if not f then return nil end
    local generation = f:read('*l')
    f:close()
    if not generation or not generation:match('^gen%-[0-9a-f]+    local d = load_set(RULE_DIR .. '/domestic.txt')
    local f = load_set(RULE_DIR .. '/foreign.txt')
    local de = load_set(RULE_DIR .. '/domestic_exact.txt')
    local fe = load_set(RULE_DIR .. '/foreign_exact.txt')
    -- Overlapping upstream feeds are expected. Classification below uses the
    -- most-specific suffix; an identical most-specific match is blocked.
    -- Empty sets are safe on first boot: unknown names remain fail-closed.
    domestic, foreign = d, f
    domestic_exact, foreign_exact = de, fe
    return true
end

local function classify(name)
    -- Upstream full: entries are exact-match exceptions and outrank suffix rules.
    local de = domestic_exact[name] == true
    local fe = foreign_exact[name] == true
    if de and fe then return 'conflict' end
    if de then return 'domestic' end
    if fe then return 'foreign' end

    local candidate = name
    while true do
        local is_domestic = domestic[candidate] == true
        local is_foreign = foreign[candidate] == true
        if is_domestic and is_foreign then return 'conflict' end
        if is_domestic then return 'domestic' end
        if is_foreign then return 'foreign' end
        local p = candidate:find('.', 1, true)
        if not p then return 'unknown' end
        candidate = candidate:sub(p + 1)
    end
end
-- Local and special-use namespaces are left to Knot's built-in RFC 6761 policy.
local function is_local(name)
    return name == 'localhost' or name:sub(-4) == '.lan' or
           name:sub(-10) == '.home.arpa' or name:sub(-6) == '.local' or
           name:sub(-13) == '.in-addr.arpa' or name:sub(-9) == '.ip6.arpa'
end

load_rules()

policy.add(policy.custom_filter(function(state, query)
    local raw = kres.dname2str(query.sname)
    if not raw then return policy.DROP end
    local name = raw:lower():gsub('%.$', '')
    if is_local(name) then return policy.PASS end
    local class = classify(name)
    if class == 'domestic' then return domestic_action end
    if class == 'foreign' then return policy.PASS end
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
) or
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
    -- Overlapping upstream feeds are expected. Classification below uses the
    -- most-specific suffix; an identical most-specific match is blocked.
    -- Empty sets are safe on first boot: unknown names remain fail-closed.
    domestic, foreign = d, f
    return true
end

local function classify(name)
    local candidate = name
    while true do
        local is_domestic = domestic[candidate] == true
        local is_foreign = foreign[candidate] == true
        if is_domestic and is_foreign then return 'conflict' end
        if is_domestic then return 'domestic' end
        if is_foreign then return 'foreign' end
        local p = candidate:find('.', 1, true)
        if not p then return 'unknown' end
        candidate = candidate:sub(p + 1)
    end
end
-- Local and special-use namespaces are left to Knot's built-in RFC 6761 policy.
local function is_local(name)
    return name == 'localhost' or name:sub(-4) == '.lan' or
           name:sub(-10) == '.home.arpa' or name:sub(-6) == '.local' or
           name:sub(-13) == '.in-addr.arpa' or name:sub(-9) == '.ip6.arpa'
end

load_rules()

policy.add(policy.custom_filter(function(state, query)
    local raw = kres.dname2str(query.sname)
    if not raw then return policy.DROP end
    local name = raw:lower():gsub('%.$', '')
    if is_local(name) then return policy.PASS end
    local class = classify(name)
    if class == 'domestic' then return domestic_action end
    if class == 'foreign' then return policy.PASS end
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
) then
        error('invalid active domain rules generation pointer')
    end
    return RULE_BASE .. '/' .. generation
end

local function load_rules()
    local dir = active_rule_dir()
    if not dir then
        domestic, foreign, domestic_exact, foreign_exact = {}, {}, {}, {}
        return true
    end
    local d = load_set(dir .. '/domestic.txt')
    local f = load_set(dir .. '/foreign.txt')
    local de = load_set(dir .. '/domestic_exact.txt')
    local fe = load_set(dir .. '/foreign_exact.txt')
    -- Overlapping upstream feeds are expected. Classification below uses the
    -- most-specific suffix; an identical most-specific match is blocked.
    -- Empty sets are safe on first boot: unknown names remain fail-closed.
    domestic, foreign = d, f
    domestic_exact, foreign_exact = de, fe
    return true
end

local function classify(name)
    -- Upstream full: entries are exact-match exceptions and outrank suffix rules.
    local de = domestic_exact[name] == true
    local fe = foreign_exact[name] == true
    if de and fe then return 'conflict' end
    if de then return 'domestic' end
    if fe then return 'foreign' end

    local candidate = name
    while true do
        local is_domestic = domestic[candidate] == true
        local is_foreign = foreign[candidate] == true
        if is_domestic and is_foreign then return 'conflict' end
        if is_domestic then return 'domestic' end
        if is_foreign then return 'foreign' end
        local p = candidate:find('.', 1, true)
        if not p then return 'unknown' end
        candidate = candidate:sub(p + 1)
    end
end
-- Local and special-use namespaces are left to Knot's built-in RFC 6761 policy.
local function is_local(name)
    return name == 'localhost' or name:sub(-4) == '.lan' or
           name:sub(-10) == '.home.arpa' or name:sub(-6) == '.local' or
           name:sub(-13) == '.in-addr.arpa' or name:sub(-9) == '.ip6.arpa'
end

load_rules()

policy.add(policy.custom_filter(function(state, query)
    local raw = kres.dname2str(query.sname)
    if not raw then return policy.DROP end
    local name = raw:lower():gsub('%.$', '')
    if is_local(name) then return policy.PASS end
    local class = classify(name)
    if class == 'domestic' then return domestic_action end
    if class == 'foreign' then return policy.PASS end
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
) or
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
    -- Overlapping upstream feeds are expected. Classification below uses the
    -- most-specific suffix; an identical most-specific match is blocked.
    -- Empty sets are safe on first boot: unknown names remain fail-closed.
    domestic, foreign = d, f
    return true
end

local function classify(name)
    local candidate = name
    while true do
        local is_domestic = domestic[candidate] == true
        local is_foreign = foreign[candidate] == true
        if is_domestic and is_foreign then return 'conflict' end
        if is_domestic then return 'domestic' end
        if is_foreign then return 'foreign' end
        local p = candidate:find('.', 1, true)
        if not p then return 'unknown' end
        candidate = candidate:sub(p + 1)
    end
end
-- Local and special-use namespaces are left to Knot's built-in RFC 6761 policy.
local function is_local(name)
    return name == 'localhost' or name:sub(-4) == '.lan' or
           name:sub(-10) == '.home.arpa' or name:sub(-6) == '.local' or
           name:sub(-13) == '.in-addr.arpa' or name:sub(-9) == '.ip6.arpa'
end

load_rules()

policy.add(policy.custom_filter(function(state, query)
    local raw = kres.dname2str(query.sname)
    if not raw then return policy.DROP end
    local name = raw:lower():gsub('%.$', '')
    if is_local(name) then return policy.PASS end
    local class = classify(name)
    if class == 'domestic' then return domestic_action end
    if class == 'foreign' then return policy.PASS end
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
