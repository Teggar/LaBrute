--[[
	📜 CATALOGUE DES BRUTES — ModuleScript dans ReplicatedStorage, nommé "ArenaCatalog"
	Partagé par le serveur (tirages, combats) et le client (dojo).

	AJOUTER UNE ARME PLUS TARD :
	  1. ajoutez une entrée dans WEAPONS ci-dessous (+ sa forme dans DISPLAY_WEAPONS)
	  2. dans ArenaCombat : ses poses, sa liste d'attaques et son modèle d'arme
	     (table WEAPON_KITS)
	Le tirage choisit au hasard parmi toutes les armes de WEAPONS.
]]

local Catalog = {}

Catalog.MAX_BRUTES = 3 -- nombre maximum de brutes par joueur
Catalog.XP_WIN, Catalog.XP_LOSS = 3, 1 -- expérience gagnée après un combat
function Catalog.xpToNext(level) return 3 + 2 * level end -- XP pour passer au niveau suivant

-- Caractéristiques (toutes commencent à 2, + 2 points au hasard)
Catalog.STATS = {
	{ id = "force",     label = "Force",     icon = "💪", desc = "+5 % de dégâts par point" },
	{ id = "agilite",   label = "Agilité",   icon = "🌀", desc = "pare et esquive plus souvent" },
	{ id = "rapidite",  label = "Rapidité",  icon = "⚡", desc = "attaque plus souvent" },
	{ id = "endurance", label = "Endurance", icon = "❤", desc = "+5 PV par point" },
}

-- Pouvoirs (chacun ne s'obtient qu'une fois)
Catalog.POWERS = {
	{ id = "ironSkin",   label = "Peau de fer",    desc = "Reçoit 15 % de dégâts en moins" },
	{ id = "critical",   label = "Coup critique",  desc = "20 % de chances de frapper à 160 %" },
	{ id = "vampire",    label = "Vampirisme",     desc = "Récupère 30 % des dégâts infligés" },
	{ id = "secondWind", label = "Second souffle", desc = "Une fois par combat, regagne 25 PV sous 30 % de vie" },
	{ id = "riposte",    label = "Riposte",        desc = "Contre-attaque bien plus souvent" },
	{ id = "intimidate", label = "Intimidation",   desc = "L'adversaire fait 10 % de dégâts en moins" },
}

-- Chances du bonus tiré à chaque niveau (une catégorie épuisée est retirée)
Catalog.BONUS_WEIGHTS = { weapon = 20, power = 30, stat = 50 }

-- Armes disponibles (clé = identifiant interne utilisé partout)
-- dmg = multiplicateur de dégâts de l'arme ; innate = ne se gagne pas en montant
-- de niveau (les mains nues : arme de départ possible, et repli quand on est désarmé)
Catalog.WEAPONS = {
	sword   = { label = "Épée",       title = "L'Épéiste",   order = 1, dmg = 1.00, desc = "Équilibrée" },
	spear   = { label = "Lance",      title = "Le Lancier",  order = 2, dmg = 1.00, desc = "Longue portée" },
	axe     = { label = "Hache",      title = "Le Bûcheron", order = 3, dmg = 1.15, desc = "Coups puissants" },
	hammer  = { label = "Marteau",    title = "Le Cogneur",  order = 4, dmg = 1.30, desc = "Lent mais dévastateur" },
	daggers = { label = "Dagues",     title = "L'Assassin",  order = 5, dmg = 0.85, desc = "Rafales rapides" },
	staff   = { label = "Bâton",      title = "Le Moine",    order = 6, dmg = 0.90, desc = "Tournoiements et balayages" },
	fists   = { label = "Mains nues", title = "Le Bagarreur", order = 7, dmg = 0.80, desc = "Poings et pieds", innate = true },
}

-- Raretés : chance en %, total = 100. hp / dmg = multiplicateurs en combat.
Catalog.RARITIES = {
	{ id = "common",    label = "Commun",     chance = 60, color = { 190, 190, 190 }, hp = 1.00, dmg = 1.00 },
	{ id = "rare",      label = "Rare",       chance = 28, color = { 80, 160, 255 },  hp = 1.08, dmg = 1.05 },
	{ id = "epic",      label = "Épique",     chance = 10, color = { 185, 95, 255 },  hp = 1.16, dmg = 1.10 },
	{ id = "legendary", label = "Légendaire", chance = 2,  color = { 255, 195, 60 },  hp = 1.25, dmg = 1.15 },
}

local SKINS = { { 255, 220, 190 }, { 234, 184, 146 }, { 198, 140, 105 }, { 160, 110, 80 }, { 110, 75, 55 }, { 80, 55, 40 } }
local OUTFITS = {
	{ 35, 55, 110 }, { 110, 25, 25 }, { 30, 90, 60 }, { 90, 40, 110 }, { 130, 95, 40 },
	{ 40, 40, 48 }, { 150, 60, 20 }, { 20, 100, 110 }, { 200, 200, 205 },
}
local NAME_START = { "Al", "Var", "Kor", "Bru", "Zen", "Tor", "Ka", "Ri", "Mo", "Gal", "Dra", "Su", "Ho", "Ren", "Yo", "Ba", "Thal", "Is" }
local NAME_MID = { "", "", "a", "o", "i", "ar", "en", "ik" }
local NAME_END = { "dric", "ga", "kan", "tus", "rok", "mir", "zo", "ra", "dan", "shi", "gor", "lin", "mar", "vek" }

function Catalog.color(t) return Color3.fromRGB(t[1], t[2], t[3]) end

function Catalog.rarity(id)
	for _, r in ipairs(Catalog.RARITIES) do
		if r.id == id then return r end
	end
	return Catalog.RARITIES[1]
end

local function find(list, id)
	for _, v in ipairs(list) do if v.id == id then return v end end
end
function Catalog.stat(id) return find(Catalog.STATS, id) end
function Catalog.power(id) return find(Catalog.POWERS, id) end

function Catalog.weaponIds()
	local ids = {}
	for id in pairs(Catalog.WEAPONS) do table.insert(ids, id) end
	table.sort(ids, function(a, b) return Catalog.WEAPONS[a].order < Catalog.WEAPONS[b].order end)
	return ids
end

-- Texte des chances, affiché avant chaque tirage
function Catalog.oddsText()
	local parts = {}
	for _, r in ipairs(Catalog.RARITIES) do table.insert(parts, ("%s %d%%"):format(r.label, r.chance)) end
	return table.concat(parts, "  ·  ")
end

local function pick(rng, list) return list[rng:NextInteger(1, #list)] end

function Catalog.randomName(rng)
	return string.upper(pick(rng, NAME_START) .. pick(rng, NAME_MID) .. pick(rng, NAME_END))
end

-- Tire le bonus d'un nouveau niveau (arme, pouvoir ou caractéristique) et l'applique
function Catalog.rollBonus(b, rng)
	local missingW, missingP = {}, {}
	for _, id in ipairs(Catalog.weaponIds()) do
		if not table.find(b.weapons, id) and not Catalog.WEAPONS[id].innate then table.insert(missingW, id) end
	end
	for _, p in ipairs(Catalog.POWERS) do
		if not table.find(b.powers, p.id) then table.insert(missingP, p.id) end
	end
	local W = Catalog.BONUS_WEIGHTS
	local ww = #missingW > 0 and W.weapon or 0
	local wp = #missingP > 0 and W.power or 0
	local r = rng:NextNumber() * (ww + wp + W.stat)
	local entry = { level = b.level }
	if r < ww then
		entry.kind, entry.id = "weapon", pick(rng, missingW)
		table.insert(b.weapons, entry.id)
	elseif r < ww + wp then
		entry.kind, entry.id = "power", pick(rng, missingP)
		table.insert(b.powers, entry.id)
	else
		local s = pick(rng, Catalog.STATS)
		entry.kind, entry.id, entry.amount = "stat", s.id, rng:NextNumber() < 0.2 and 2 or 1
		b.stats[s.id] += entry.amount
	end
	table.insert(b.history, entry)
	return entry
end

-- Ajoute de l'XP ; renvoie la liste des bonus gagnés (un par niveau passé)
function Catalog.addXP(b, amount, rng)
	b.xp += amount
	local ups = {}
	while b.xp >= Catalog.xpToNext(b.level) do
		b.xp -= Catalog.xpToNext(b.level)
		b.level += 1
		table.insert(ups, Catalog.rollBonus(b, rng))
	end
	return ups
end

function Catalog.bonusText(e)
	if e.kind == "weapon" then
		local w = Catalog.WEAPONS[e.id]
		return "Nouvelle arme : " .. (w and w.label or e.id)
	elseif e.kind == "power" then
		local p = Catalog.power(e.id)
		return "Pouvoir : " .. (p and p.label or e.id)
	else
		local s = Catalog.stat(e.id)
		return ("+%d %s"):format(e.amount or 1, s and s.label or e.id)
	end
end

function Catalog.bonusDesc(e)
	if e.kind == "weapon" then return "Elle changera d'arme pendant les combats" end
	local d = e.kind == "power" and Catalog.power(e.id) or Catalog.stat(e.id)
	return d and d.desc or ""
end

-- Valeurs utilisées en combat
function Catalog.derived(b)
	local rar = Catalog.rarity(b.rarity)
	local s = b.stats
	return {
		maxHP = math.floor((90 + 5 * s.endurance) * rar.hp + 0.5),
		dmgMul = rar.dmg * (1 + 0.05 * (s.force - 2)),
		evade = math.max(0.3, 1 + 0.08 * (s.agilite - 2)),
		speed = math.max(0.3, 1 + 0.1 * (s.rapidite - 2)),
	}
end

-- Tire une nouvelle brute (level > 1 : adversaire déjà entraîné). rng = Random.new()
function Catalog.newBrute(rng, level)
	local roll, rarity = rng:NextNumber() * 100, Catalog.RARITIES[1]
	for _, r in ipairs(Catalog.RARITIES) do
		roll -= r.chance
		if roll <= 0 then rarity = r break end
	end
	local weapon = pick(rng, Catalog.weaponIds())
	local b = {
		id = game:GetService("HttpService"):GenerateGUID(false),
		name = Catalog.randomName(rng),
		weapon = weapon, weapons = { weapon }, powers = {}, history = {},
		stats = {},
		level = 1, xp = 0,
		rarity = rarity.id,
		skin = pick(rng, SKINS),
		outfit = pick(rng, OUTFITS),
		height = math.floor((0.95 + rng:NextNumber() * 0.15) * 100) / 100,
		wins = 0, losses = 0,
	}
	for _, s in ipairs(Catalog.STATS) do b.stats[s.id] = 2 end
	for _ = 1, 2 do local s = pick(rng, Catalog.STATS); b.stats[s.id] += 1 end
	for _ = 2, level or 1 do
		b.level += 1
		Catalog.rollBonus(b, rng)
	end
	return b
end

-- Vérifie / répare une brute chargée depuis la sauvegarde
function Catalog.sanitize(b)
	if type(b) ~= "table" or type(b.id) ~= "string" then return nil end
	-- armes (les anciennes brutes n'avaient qu'un champ "weapon")
	local weapons = {}
	for _, w in ipairs(type(b.weapons) == "table" and b.weapons or { b.weapon }) do
		if Catalog.WEAPONS[w] and not table.find(weapons, w) then table.insert(weapons, w) end
	end
	if #weapons == 0 then return nil end -- arme retirée du jeu
	b.weapons, b.weapon = weapons, weapons[1]
	local powers = {}
	for _, p in ipairs(type(b.powers) == "table" and b.powers or {}) do
		if Catalog.power(p) and not table.find(powers, p) then table.insert(powers, p) end
	end
	b.powers = powers
	local stats = type(b.stats) == "table" and b.stats or {}
	b.stats = {}
	for _, s in ipairs(Catalog.STATS) do b.stats[s.id] = tonumber(stats[s.id]) or 2 end
	b.level = math.max(1, math.floor(tonumber(b.level) or 1))
	b.xp = math.max(0, tonumber(b.xp) or 0)
	local hist = {}
	for _, e in ipairs(type(b.history) == "table" and b.history or {}) do
		if type(e) == "table" and type(e.kind) == "string" then table.insert(hist, e) end
	end
	b.history = hist
	b.rarity = Catalog.rarity(b.rarity).id
	b.name = type(b.name) == "string" and b.name or "BRUTE"
	b.skin = type(b.skin) == "table" and b.skin or SKINS[2]
	b.outfit = type(b.outfit) == "table" and b.outfit or OUTFITS[1]
	b.height = tonumber(b.height) or 1
	b.wins, b.losses = tonumber(b.wins) or 0, tonumber(b.losses) or 0
	return b
end

-------------------------------------------------------------------------------
-- Affichage au dojo (client) : pose de garde et arme décorative
-------------------------------------------------------------------------------
local function R(x, y, z) return CFrame.fromEulerAnglesYXZ(math.rad(x or 0), math.rad(y or 0), math.rad(z or 0)) end
local function P(px, py, pz, x, y, z) return CFrame.new(px, py, pz) * R(x, y, z) end

local LEGS = { RH = R(-12, 0, 6), RK = R(-18), RA = R(12), LH = R(22, 0, -6), LK = R(-28), LA = R(6) }
local function with(base, extra)
	local t = {}
	for k, v in pairs(base) do t[k] = v end
	for k, v in pairs(extra) do t[k] = v end
	return t
end

Catalog.DISPLAY_POSES = {
	sword = with(LEGS, { Root = P(0, -0.25, 0, 0, -20, 0), Waist = R(-4, 15, 0), Neck = R(0, 5, 0),
		RS = R(45, 25, 10), RE = R(45), RW = R(-15), LS = R(25, -10, -15), LE = R(55) }),
	spear = with(LEGS, { Root = P(0, -0.35, 0, 0, -30, 0), Waist = R(-6, 20, 0), Neck = R(0, 12, 0),
		RS = R(15, 15, 15), RE = R(75), RW = R(-88), LS = R(65, -30, 0), LE = R(25) }),
	fists = with(LEGS, { Root = P(0, -0.3, 0, 0, -25, 0), Waist = R(-6, 15, 0), Neck = R(5, 10, 0),
		RS = R(40, 20, 10), RE = R(110), RW = R(), LS = R(55, -20, -10), LE = R(105), LW = R() }),
}
Catalog.DISPLAY_POSES.axe = Catalog.DISPLAY_POSES.sword
Catalog.DISPLAY_POSES.daggers = Catalog.DISPLAY_POSES.sword
Catalog.DISPLAY_POSES.hammer = Catalog.DISPLAY_POSES.spear
Catalog.DISPLAY_POSES.staff = Catalog.DISPLAY_POSES.spear

-- Formes des armes : { nom, taille, décalage, couleur ("steel" / "accent" / RGB), main ("L" = gauche) }
-- décalage : un nombre (le long de l'arme) ou un Vector3 (axe Z = le long de l'arme)
Catalog.DISPLAY_WEAPONS = {
	sword = {
		{ "Handle", Vector3.new(0.24, 0.24, 1.1), 0.05, { 60, 35, 25 } },
		{ "Guard", Vector3.new(1.4, 0.22, 0.28), -0.55, { 215, 170, 70 } },
		{ "Blade", Vector3.new(0.38, 0.1, 4.4), -2.9, "steel" },
		{ "Glow", Vector3.new(0.1, 0.12, 4.0), -2.8, "accent" },
	},
	spear = {
		{ "Shaft", Vector3.new(0.2, 0.2, 9), -2.2, { 45, 30, 22 } },
		{ "Collar", Vector3.new(0.32, 0.32, 0.35), -6.6, { 215, 170, 70 } },
		{ "Head", Vector3.new(0.08, 0.55, 1.5), -7.5, "steel" },
		{ "Glow", Vector3.new(0.1, 0.12, 1.7), -7.7, "accent" },
	},
	axe = {
		{ "Handle", Vector3.new(0.24, 0.24, 3.6), -1.1, { 70, 45, 28 } },
		{ "Socket", Vector3.new(0.34, 0.5, 0.6), -2.75, { 215, 170, 70 } },
		{ "Head", Vector3.new(0.12, 1.5, 1.1), Vector3.new(0, -0.65, -2.75), "steel" }, -- fer du côté opposé au poignet
		{ "Glow", Vector3.new(0.14, 0.12, 1.15), Vector3.new(0, -1.42, -2.75), "accent" },
	},
	hammer = {
		{ "Shaft", Vector3.new(0.24, 0.24, 5.2), -1.4, { 45, 30, 22 } },
		{ "Head", Vector3.new(0.95, 2.0, 1.25), -4.3, { 120, 120, 130 } },
		{ "Band", Vector3.new(1.0, 0.25, 1.3), -4.3, { 215, 170, 70 } },
		{ "Glow", Vector3.new(1.02, 0.12, 0.25), -4.3, "accent" },
	},
	daggers = {
		{ "Handle", Vector3.new(0.2, 0.2, 0.7), 0.15, { 60, 35, 25 } },
		{ "Guard", Vector3.new(0.7, 0.16, 0.18), -0.25, { 215, 170, 70 } },
		{ "Blade", Vector3.new(0.28, 0.08, 1.6), -1.1, "steel" },
		{ "Glow", Vector3.new(0.08, 0.1, 1.4), -1.05, "accent" },
		{ "Handle", Vector3.new(0.2, 0.2, 0.7), 0.15, { 60, 35, 25 }, "L" },
		{ "Guard", Vector3.new(0.7, 0.16, 0.18), -0.25, { 215, 170, 70 }, "L" },
		{ "Blade", Vector3.new(0.28, 0.08, 1.6), -1.1, "steel", "L" },
		{ "Glow", Vector3.new(0.08, 0.1, 1.4), -1.05, "accent", "L" },
	},
	staff = {
		{ "Shaft", Vector3.new(0.22, 0.22, 8), -1.6, { 120, 80, 45 } },
		{ "Cap", Vector3.new(0.32, 0.32, 0.5), -5.4, { 215, 170, 70 } },
		{ "Cap", Vector3.new(0.32, 0.32, 0.5), 2.2, { 215, 170, 70 } },
		{ "Glow", Vector3.new(0.26, 0.26, 0.3), -5.0, "accent" },
	},
	fists = {}, -- bandages construits à la taille des mains (voir ArenaCombat / dojo)
}

-- CFrame d'une forme par rapport à la prise en main
function Catalog.shapeCFrame(s)
	return typeof(s[3]) == "Vector3" and CFrame.new(s[3]) or CFrame.new(0, 0, s[3])
end

-- ARÈNES : une est tirée au hasard à chaque combat (décors dans ArenaCombat).
-- light = éclairage de l'arène (appliqué par chaque joueur, le dojo garde le sien)
Catalog.ARENAS = {
	{ id = "embers", label = "Arène des Braises", icon = "🔥", light = {
		clock = 18.3, bright = 2.2, ambient = { 70, 50, 60 }, outdoor = { 125, 95, 95 },
		atmo = { density = 0.38, offset = 0.2, color = { 255, 175, 125 }, decay = { 120, 70, 90 }, glare = 0.4, haze = 1.8 },
		tint = { 255, 240, 228 }, sat = 0.15, contrast = 0.14 } },
	{ id = "lagoon", label = "Lagon englouti", icon = "🌊", light = {
		clock = 13, bright = 2.4, ambient = { 60, 95, 115 }, outdoor = { 95, 140, 165 },
		atmo = { density = 0.42, offset = 0.1, color = { 120, 200, 230 }, decay = { 40, 95, 135 }, glare = 0, haze = 2.2 },
		tint = { 215, 240, 255 }, sat = 0.12, contrast = 0.1 } },
	{ id = "mountain", label = "Sommet enneigé", icon = "🏔", light = {
		clock = 15.5, bright = 2.8, ambient = { 110, 115, 135 }, outdoor = { 150, 160, 185 },
		atmo = { density = 0.36, offset = 0.15, color = { 220, 230, 245 }, decay = { 150, 170, 205 }, glare = 0.2, haze = 2.4 },
		tint = { 235, 242, 255 }, sat = -0.05, contrast = 0.12 } },
	{ id = "desert", label = "Canyon du désert", icon = "🏜", light = {
		clock = 16.6, bright = 3, ambient = { 110, 80, 60 }, outdoor = { 170, 130, 95 },
		atmo = { density = 0.3, offset = 0.2, color = { 255, 210, 160 }, decay = { 190, 120, 80 }, glare = 0.5, haze = 1.5 },
		tint = { 255, 240, 220 }, sat = 0.2, contrast = 0.15 } },
}

function Catalog.arena(id)
	for _, a in ipairs(Catalog.ARENAS) do
		if a.id == id then return a end
	end
end

-- éclairage du dojo : celui des Braises, presque sans brume
Catalog.DOJO_LIGHT = table.clone(Catalog.ARENAS[1].light)
Catalog.DOJO_LIGHT.atmo = table.clone(Catalog.ARENAS[1].light.atmo)
Catalog.DOJO_LIGHT.atmo.density = 0.05

function Catalog.applyLight(Lighting, L)
	local c = Catalog.color
	Lighting.ClockTime, Lighting.Brightness = L.clock, L.bright
	Lighting.Ambient, Lighting.OutdoorAmbient = c(L.ambient), c(L.outdoor)
	local atmo = Lighting:FindFirstChildOfClass("Atmosphere")
	if atmo then
		local a = L.atmo
		atmo.Density, atmo.Offset, atmo.Glare, atmo.Haze = a.density, a.offset, a.glare, a.haze
		atmo.Color, atmo.Decay = c(a.color), c(a.decay)
	end
	local cc = Lighting:FindFirstChild("Arena_CC")
	if cc then cc.TintColor, cc.Saturation, cc.Contrast = c(L.tint), L.sat, L.contrast end
end

return Catalog
