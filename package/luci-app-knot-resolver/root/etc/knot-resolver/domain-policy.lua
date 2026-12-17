-- Domain split policy for Knot Resolver 5.7.x.
-- Domestic names use only local DoH forwarders; foreign names use iterative
-- recursion; unknown and ambiguous names fail closed.
local policy = require('policy')
local kres = require('kres')

local RULE_BASE = '/var/lib/knot-resolver/rules'
local domestic_suffix = {}
local foreign_suffix = {}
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
    local f = io.open(path, 'r')
    if not f then return set end
    for line in f:lines() do
        local name = line:match('^%s*(.-)%s*$'):lower()
        if name ~= '' then
            if not name:match('^[a-z0-9][a-z0-9.-]*$') or name:find('..', 1, true) then
                f:close()
                error('invalid domain in active rules: ' .. name)
            end
            for label in name:gmatch('[^.]+') do
                if #label > 63 or label:sub(1, 1) == '-' or label:sub(-1) == '-' then
                    f:close()
                    error('invalid label in active rules: ' .. name)
                end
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
    if not generation or not generation:match('^gen%-[0-9a-f]+$') then
        error('invalid active domain rules generation pointer')
    end
    return RULE_BASE .. '/' .. generation
end

local function load_rules()
    local dir = active_rule_dir()
    if not dir then
        domestic_suffix, foreign_suffix, domestic_exact, foreign_exact = {}, {}, {}, {}
        return true
    end
    local d = load_set(dir .. '/domestic.txt')
    local f = load_set(dir .. '/foreign.txt')
    local de = load_set(dir .. '/domestic_exact.txt')
    local fe = load_set(dir .. '/foreign_exact.txt')
    domestic_suffix, foreign_suffix = d, f
    domestic_exact, foreign_exact = de, fe
    return true
end

local function classify(name)
    -- full: entries are exact-match exceptions and outrank suffix rules.
    local de = domestic_exact[name] == true
    local fe = foreign_exact[name] == true
    if de and fe then return 'conflict' end
    if de then return 'domestic' end
    if fe then return 'foreign' end

    -- Longest matching suffix wins. Same-specificity cross-list conflicts block.
    local candidate = name
    while true do
        local d = domestic_suffix[candidate] == true
        local f = foreign_suffix[candidate] == true
        if d and f then return 'conflict' end
        if d then return 'domestic' end
        if f then return 'foreign' end
        local dot = candidate:find('.', 1, true)
        if not dot then return 'unknown' end
        candidate = candidate:sub(dot + 1)
    end
end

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

-- Called through Knot Resolver's control socket after the pointer file is
-- atomically switched. No policy duplication or process restart is required.
function knot_domain_rules_reload()
    local old_d, old_f = domestic_suffix, foreign_suffix
    local old_de, old_fe = domestic_exact, foreign_exact
    local ok, err = pcall(load_rules)
    if not ok then
        domestic_suffix, foreign_suffix = old_d, old_f
        domestic_exact, foreign_exact = old_de, old_fe
        error(err)
    end
    local function count(t)
        local n = 0
        for _ in pairs(t) do n = n + 1 end
        return n
    end
    return 'domain_rules_reloaded domestic=' ..
        tostring(count(domestic_suffix) + count(domestic_exact)) ..
        ' foreign=' .. tostring(count(foreign_suffix) + count(foreign_exact))
end
