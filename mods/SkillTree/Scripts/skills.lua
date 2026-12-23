-- SkillTree / skills.lua - the tree: branches, skills, prices, points and their state.
--
-- Two groups, never mixed on the page:
--   crew : the bonus applies to every player (values the host's game decides and sends to all)
--   host : the bonus applies to the host only (values each player's own game computes)
-- Skills of a branch are unlocked in order. A skill costs 1 point + U.Credits by rank.
-- Points: 1 per successful mission (v0.3), MAX_POINTS at most: you pick a specialisation.
--
-- Prices: inside the game's own upgrades (1 000 - 14 500 U.Credits), like AlliedDefense's
-- turret upgrades (3 500 - 6 000), a rank costing more than the one before.
-- Every text is a pair { English, French }.

MAX_POINTS = 8
PRICES = { 2000, 4000, 7000, 10000 }   -- by rank in the branch

GROUPS = {
    crew = { name = { "Crew", "Équipage" } },
    host = { name = { "Host", "Hôte" },
             note = { "These bonuses apply to the game's host only.",
                      "Ces bonus ne s'appliquent qu'à l'hôte de la partie." } },
}

BRANCHES = {
    { key = "survival", group = "crew", name = { "Survival", "Survie" }, skills = {
        { key = "hp1", label = { "Max HP +10", "PV max +10" },
          text = { "Every crew member has 10 more health points.",
                   "Chaque membre d'équipage a 10 points de vie de plus." } },
        { key = "armor1", label = { "Damage taken -5%", "Dégâts reçus -5 %" },
          text = { "The crew takes 5% less damage from every source.",
                   "L'équipage subit 5 % de dégâts en moins, quelle qu'en soit la source." } },
        { key = "hp2", label = { "Max HP +10", "PV max +10" },
          text = { "10 more health points again (+20 in all).",
                   "Encore 10 points de vie de plus (+20 au total)." } },
        { key = "armor2", label = { "Damage taken -5%", "Dégâts reçus -5 %" },
          text = { "5% less damage again (-10% in all).",
                   "Encore 5 % de dégâts en moins (-10 % au total)." } },
    } },
    -- v0.7.0: Combat keeps the damage (applied by the host's game for every shot of the crew,
    -- proven in v0.6.4); spread and max ammo moved to the Host's Weapons branch (each shooter's
    -- own game aims and keeps his magazine). Keys unchanged: saves stay valid.
    { key = "combat", group = "crew", name = { "Combat", "Combat" }, skills = {
        { key = "damage1", label = { "Damage +5%", "Dégâts +5 %" },
          text = { "The crew's weapons deal 5% more damage.",
                   "Les armes de l'équipage infligent 5 % de dégâts en plus." } },
        { key = "damage2", label = { "Damage +5%", "Dégâts +5 %" },
          text = { "5% more damage again (+10% in all).",
                   "Encore 5 % de dégâts en plus (+10 % au total)." } },
    } },
    -- v0.5.11: Host group. Each player's own game moves his character and rewrites its speed on
    -- every sprint: the host's mod can only speed up the host (measured in v0.5.8).
    { key = "mobility", group = "host", name = { "Mobility", "Mobilité" }, skills = {
        { key = "speed1", label = { "Speed +4%", "Vitesse +4 %" },
          text = { "The host walks and sprints 4% faster.",
                   "L'hôte marche et sprinte 4 % plus vite." } },
        { key = "speed2", label = { "Speed +4%", "Vitesse +4 %" },
          text = { "4% faster again (+8% in all).",
                   "Encore 4 % plus vite (+8 % au total)." } },
    } },
    { key = "weapons", group = "host", name = { "Weapons", "Armes" }, skills = {
        { key = "spread1", label = { "Spread -10%", "Dispersion -10 %" },
          text = { "The host's weapons spread 10% less: tighter groups.",
                   "Les armes de l'hôte dispersent 10 % de moins : des tirs plus groupés." } },
        { key = "ammo1", label = { "Max ammo +15%", "Munitions max +15 %" },
          text = { "The host's magazines and ammo reserve hold 15% more.",
                   "Les chargeurs et la réserve de munitions de l'hôte contiennent 15 % de plus." } },
    } },
    { key = "stamina", group = "host", name = { "Stamina", "Endurance" }, skills = {
        { key = "regen1", label = { "Recovery +15%", "Récupération +15 %" },
          text = { "The host's stamina comes back 15% faster.",
                   "L'endurance de l'hôte se recharge 15 % plus vite." } },
        { key = "drain1", label = { "Use -10%", "Consommation -10 %" },
          text = { "Sprinting uses 10% less of the host's stamina.",
                   "Le sprint consomme 10 % d'endurance de moins chez l'hôte." } },
        { key = "slide1", label = { "Slide +10%", "Glissade +10 %" },
          text = { "The host slides 10% faster and further.",
                   "L'hôte glisse 10 % plus vite et plus loin." } },
    } },
}

-- key -> { skill, branch, rank }
SKILL_BY_KEY = {}
for _, b in ipairs(BRANCHES) do
    for i, s in ipairs(b.skills) do SKILL_BY_KEY[s.key] = { skill = s, branch = b, rank = i } end
end

---------------------------------------------------------------------------
-- State: earned points and unlocked skills (progress.lua loads / saves skills.txt)
---------------------------------------------------------------------------
SK = { earned = 0, owned = {} }

-- points available in all: earned (+ testPoints of config.lua, for tests), MAX_POINTS at most
function totalPoints()
    return math.min(SK.earned + math.max(0, tonumber(cfg.testPoints) or 0), MAX_POINTS)
end

function pointsLeft()
    local used = 0
    for _ in pairs(SK.owned) do used = used + 1 end
    return math.max(0, totalPoints() - used), used
end

-- "owned" | "available" (next in its branch, a point left) | "next" (next in its branch, no
-- point left) | "locked" (an earlier skill of the branch is missing)
function skillState(key)
    if SK.owned[key] then return "owned" end
    local e = SKILL_BY_KEY[key]
    if not e then return "locked" end
    for i = 1, e.rank - 1 do
        if not SK.owned[e.branch.skills[i].key] then return "locked" end
    end
    return pointsLeft() > 0 and "available" or "next"
end

function skillPrice(key)
    local e = SKILL_BY_KEY[key]
    return e and PRICES[e.rank] or 0
end

function fmtCredits(n)
    local s = tostring(math.floor(n))
    local out = s:reverse():gsub("(%d%d%d)", "%1 "):reverse():gsub("^ ", "")
    return out
end
