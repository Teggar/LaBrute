--[[
	⚔️  ARÈNE DE COMBAT ÉPIQUE — Épée vs Lance
	------------------------------------------------------------
	INSTALLATION :
	  1. Dans Roblox Studio : ServerScriptService > Insert Object > Script
	  2. Collez TOUT ce fichier dedans.
	  3. ReplicatedStorage : ModuleScript "ArenaCatalog" (ArenaCatalog.module.lua)
	     StarterPlayer > StarterPlayerScripts : LocalScripts CameraCinematique,
	     ArenaPoses et ArenaDojo (le dojo d'accueil et le tirage des brutes).
	  4. Lancez :  "Run" (F8)  -> vue la plus fluide, caméra libre de Studio
	               "Play" (F5) -> HUD + caméra cinématique (touche C)

	Tout est généré au lancement : arène, éclairage, 2 PNJ R15, armes,
	effets (étincelles, traînées, ondes de choc, ralenti final), HUD.

	Les animations sont PROCÉDURALES : chaque pose est une table
	{ Joint = R(x, y, z) } en degrés. Modifiez les tables SW / SP / GEN
	plus bas pour tester vos propres poses.
	Les rigs R15 récents utilisent des AnimationConstraint (plus de Motor6D) :
	le serveur envoie les poses et le LocalScript ArenaPoses les applique
	(StarterPlayer > StarterPlayerScripts). Sans lui, les PNJ restent raides.
]]

-------------------------------------------------------------------------------
-- CONFIG
-------------------------------------------------------------------------------
local CONFIG = {
	ArenaRadius    = 32,
	FloorY         = 3,      -- hauteur du sol de l'arène
	MaxHP          = 100,
	DamageMin      = 9,
	DamageMax      = 16,
	GameSpeed      = 1,      -- 0.5 = tout au ralenti (pratique pour étudier les poses)
	RestartDelay   = 7,      -- secondes avant un nouveau combat
	CounterChance  = 0.35,   -- chance de contre-attaque après une parade/esquive
	SwitchChance   = 0.3,    -- brute à plusieurs armes : chance de changer d'arme avant d'attaquer
	DisarmChance   = 0.35,   -- coup puissant encaissé : chance de perdre son arme (combat à mains nues)
	FeintChance    = 0.45,   -- coup qui aurait été fatal : chance d'une fausse fin (ralenti puis parade / esquive), 1 fois par combat
	Arena          = "random", -- "random" = arène tirée à chaque combat, ou un id de Catalog.ARENAS ("lagoon"...)
	ClashChance    = 0.14,   -- chance d'un choc d'armes (corps-à-corps bloqué)
	OutcomeWeights = { block = 50, dodge = 22, hit = 28, jump = 62 },
	ShowMoveNames  = true,   -- affiche le nom de l'attaque au-dessus du PNJ
	ShowMenu       = true,   -- dojo d'accueil (LocalScript ArenaDojo) : les combats se lancent depuis le dojo
	                         -- false = combats automatiques entre brutes tirées au hasard

	-- STYLE DE COMBAT
	--   "libre" : les PNJ tournent l'un autour de l'autre dans toute l'arène
	--   "duel"  : combat en ligne vu de côté, chacun garde son camp et court
	--             vers l'adversaire pour attaquer, puis revient à sa place
	Style = "duel",
	Duel = {
		HomeX       = 13,    -- distance de chaque camp au centre
		RunSpeed    = 34,    -- vitesse de course (studs/s)
		ReturnTime  = 0.5,   -- durée du retour au camp
		PauseMin    = 0.25,  -- pause entre deux échanges
		PauseMax    = 0.6,
		DamageMin   = 18,    -- dégâts plus forts => combats d'environ 30 s
		DamageMax   = 29,
		OutcomeWeights = { block = 22, dodge = 13, hit = 65, jump = 35 },
		ClashChance = 0.06,
	},

	-- couleurs des deux camps : gauche = la brute du joueur, droite = l'adversaire
	TeamColors = { Color3.fromRGB(80, 150, 255), Color3.fromRGB(255, 75, 55) },

	-- Sons intégrés à Studio (remplacez par vos rbxassetid://... si besoin)
	Sounds = {
		Slash = "rbxasset://sounds/swordslash.wav",
		Lunge = "rbxasset://sounds/swordlunge.wav",
		Clash = "rbxasset://sounds/unsheath.wav",
		Death = "rbxasset://sounds/uuhhh.mp3",
	},
}

-------------------------------------------------------------------------------
-- SERVICES & OUTILS
-------------------------------------------------------------------------------
local Players           = game:GetService("Players")
local RunService        = game:GetService("RunService")
local TweenService      = game:GetService("TweenService")
local Lighting          = game:GetService("Lighting")
local Debris            = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DataStoreService  = game:GetService("DataStoreService")

-- catalogue partagé avec le dojo (armes, raretés, génération des brutes)
local Catalog = require(ReplicatedStorage:WaitForChild("ArenaCatalog"))

local rad, sin, cos, clamp, random = math.rad, math.sin, math.cos, math.clamp, math.random
local I = CFrame.identity
local SND = CONFIG.Sounds

local DUEL = CONFIG.Style == "duel"
if DUEL then
	local D = CONFIG.Duel
	CONFIG.DamageMin, CONFIG.DamageMax = D.DamageMin, D.DamageMax
	CONFIG.OutcomeWeights, CONFIG.ClashChance = D.OutcomeWeights, D.ClashChance
end

-- Pose helpers : R = rotation (degrés, ordre YXZ), P = position + rotation
local function R(x, y, z) return CFrame.fromEulerAnglesYXZ(rad(x or 0), rad(y or 0), rad(z or 0)) end
local function P(px, py, pz, x, y, z) return CFrame.new(px, py, pz) * R(x, y, z) end
local function flat(v) return Vector3.new(v.X, 0, v.Z) end
local function unit(v) return v.Magnitude > 1e-4 and v.Unit or Vector3.new(0, 0, -1) end

-- Horloge de jeu (permet le ralenti)
local clock, timeScale = 0, 1
local fightStart -- os.clock() au début du combat (mesure de durée)
local function waitT(s)
	local target = clock + s
	while clock < target do RunService.Heartbeat:Wait() end
end

local Ease = {
	linear = function(a) return a end,
	out    = function(a) return 1 - (1 - a) ^ 3 end,
	inn    = function(a) return a ^ 3 end,
	inOut  = function(a) return a < 0.5 and 4 * a ^ 3 or 1 - (-2 * a + 2) ^ 3 / 2 end,
	back   = function(a) local c1 = 1.70158; local c3 = c1 + 1; return 1 + c3 * (a - 1) ^ 3 + c1 * (a - 1) ^ 2 end,
}

local EASE_NAME = {} -- fonction -> nom (envoyé aux clients avec les poses)
for name, fn in pairs(Ease) do EASE_NAME[fn] = name end

local function newTrack(v) return { from = v, to = v, v = v, t0 = 0, dur = 1e-3, ease = Ease.linear } end
local function trackSet(tr, to, dur, ease)
	tr.from, tr.to, tr.t0, tr.dur, tr.ease = tr.v, to, clock, math.max(dur or 0.2, 1e-3), ease or Ease.inOut
end
local function trackUpdate(tr)
	local a = tr.ease(clamp((clock - tr.t0) / tr.dur, 0, 1))
	if typeof(tr.from) == "Vector3" then tr.v = tr.from:Lerp(tr.to, a) else tr.v = tr.from + (tr.to - tr.from) * a end
end

local function make(class, props, parent)
	local o = Instance.new(class)
	for k, v in pairs(props) do o[k] = v end
	o.Parent = parent
	return o
end

-------------------------------------------------------------------------------
-- ARÈNE
-------------------------------------------------------------------------------
local old = workspace:FindFirstChild("CombatArena")
if old then old:Destroy() end
local Arena = make("Model", { Name = "CombatArena" }, workspace)
local FightersFolder = make("Folder", { Name = "Fighters" }, Arena)

local DecorParent = Arena -- où vont les pièces sans parent (le décor en cours de construction)
local function block(props, parent)
	if props.Anchored == nil then props.Anchored = true end
	props.TopSurface = Enum.SurfaceType.Smooth
	props.BottomSurface = Enum.SurfaceType.Smooth
	return make("Part", props, parent or DecorParent)
end

local function disc(radius, thick, topY, color, mat)
	return block({
		Shape = Enum.PartType.Cylinder, Size = Vector3.new(thick, radius * 2, radius * 2),
		CFrame = CFrame.new(0, topY - thick / 2, 0) * CFrame.Angles(0, 0, rad(90)),
		Color = color, Material = mat,
	})
end

local arenaTitle -- TextLabel au-dessus de l'arène
local arenaInfo  -- arène en cours (entrée de Catalog.ARENAS)

-- DÉCOR « Arène des Braises » (l'arène d'origine)
local function decorEmbers()
	local Rr, F = CONFIG.ArenaRadius, CONFIG.FloorY
	local ORANGE = Color3.fromRGB(255, 140, 40)

	disc(160, 1, 0.1, Color3.fromRGB(110, 88, 66), Enum.Material.Sand)              -- sol extérieur
	disc(Rr + 2.6, 1, 1, Color3.fromRGB(45, 43, 48), Enum.Material.Slate)            -- socle
	disc(Rr + 2, F, F, Color3.fromRGB(72, 70, 76), Enum.Material.Slate)              -- podium
	disc(Rr - 0.4, 0.05, F + 0.02, ORANGE, Enum.Material.Neon)                       -- anneau extérieur
	disc(Rr - 1, 0.05, F + 0.03, Color3.fromRGB(88, 84, 90), Enum.Material.Cobblestone)
	disc(9, 0.05, F + 0.04, ORANGE, Enum.Material.Neon)                              -- anneau central
	disc(8.5, 0.05, F + 0.05, Color3.fromRGB(62, 60, 66), Enum.Material.Slate)
	disc(2.2, 0.05, F + 0.06, Color3.fromRGB(255, 180, 70), Enum.Material.Neon)      -- emblème

	-- Piliers, braseros, bannières, murets
	local N = 10
	local pts = {}
	for i = 0, N - 1 do
		local a = (i + 0.5) / N * math.pi * 2
		pts[i + 1] = Vector3.new(cos(a), 0, sin(a)) * (Rr + 5)
	end
	for i, pos in ipairs(pts) do
		local side = pos.X < 0 and CONFIG.TeamColors[1] or CONFIG.TeamColors[2]
		block({ Size = Vector3.new(3.8, 1.2, 3.8), CFrame = CFrame.new(pos + Vector3.new(0, 0.6, 0)), Color = Color3.fromRGB(60, 58, 62), Material = Enum.Material.Slate })
		block({ Shape = Enum.PartType.Cylinder, Size = Vector3.new(14, 2.4, 2.4), CFrame = CFrame.new(pos + Vector3.new(0, 8.2, 0)) * CFrame.Angles(0, 0, rad(90)), Color = Color3.fromRGB(170, 160, 150), Material = Enum.Material.Marble })
		block({ Size = Vector3.new(3.4, 1, 3.4), CFrame = CFrame.new(pos + Vector3.new(0, 15.7, 0)), Color = Color3.fromRGB(60, 58, 62), Material = Enum.Material.Slate })
		local bowl = block({ Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.9, 2.8, 2.8), CFrame = CFrame.new(pos + Vector3.new(0, 16.6, 0)) * CFrame.Angles(0, 0, rad(90)), Color = Color3.fromRGB(40, 35, 30), Material = Enum.Material.CorrodedMetal })
		make("Fire", { Size = 6, Heat = 12, Color = Color3.fromRGB(255, 120, 30), SecondaryColor = Color3.fromRGB(255, 40, 0) }, bowl)
		make("PointLight", { Range = 26, Brightness = 2.2, Color = Color3.fromRGB(255, 150, 70), Shadows = true }, bowl)

		local inward = -unit(pos)
		local bpos = pos + inward * 1.35 + Vector3.new(0, 10.5, 0)
		block({ Size = Vector3.new(2.2, 6, 0.15), CFrame = CFrame.lookAt(bpos, bpos + inward), Color = side, Material = Enum.Material.Fabric })
		block({ Size = Vector3.new(2.6, 0.3, 0.3), CFrame = CFrame.lookAt(bpos + Vector3.new(0, 3.1, 0), bpos + Vector3.new(0, 3.1, 0) + inward), Color = Color3.fromRGB(200, 160, 60), Material = Enum.Material.Metal })

		local nb = pts[i % N + 1]
		local mid = (pos + nb) / 2
		if mid.Z < Rr then -- on laisse une ouverture côté tribune (+Z)
			local m = mid + Vector3.new(0, 2, 0)
			block({ Size = Vector3.new((nb - pos).Magnitude - 3.6, 4, 1.2), CFrame = CFrame.lookAt(m, m + unit(flat(mid))), Color = Color3.fromRGB(80, 76, 82), Material = Enum.Material.Cobblestone })
		end
	end

	-- Braises flottantes
	local emberZone = block({ Size = Vector3.new(Rr * 2, 1, Rr * 2), CFrame = CFrame.new(0, F + 3, 0), Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false })
	make("ParticleEmitter", {
		Shape = Enum.ParticleEmitterShape.Box, ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume,
		Rate = 30, Lifetime = NumberRange.new(5, 9), Speed = NumberRange.new(0.5, 2), SpreadAngle = Vector2.new(180, 180),
		Acceleration = Vector3.new(0, 1.2, 0), LightEmission = 1, LightInfluence = 0,
		Color = ColorSequence.new(Color3.fromRGB(255, 170, 60), Color3.fromRGB(255, 60, 20)),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.18), NumberSequenceKeypoint.new(1, 0) }),
		Transparency = NumberSequence.new(0.1, 1),
	}, emberZone)

end

-- Partie fixe (commune à toutes les arènes) : tribune, apparition, titre géant
local function buildStatic()
	local Rr, F = CONFIG.ArenaRadius, CONFIG.FloorY
	-- Tribune spectateur (+Z) avec SpawnLocation
	local tz = Rr + 15
	block({ Size = Vector3.new(28, 1, 10), CFrame = CFrame.new(0, 8.5, tz), Color = Color3.fromRGB(70, 55, 45), Material = Enum.Material.WoodPlanks })
	block({ Size = Vector3.new(28, 1.4, 0.4), CFrame = CFrame.new(0, 9.7, tz - 4.8), Color = Color3.fromRGB(50, 40, 32), Material = Enum.Material.Wood })
	for _, x in ipairs({ -13, 13 }) do
		for _, dz in ipairs({ -4, 4 }) do
			block({ Size = Vector3.new(1, 8, 1), CFrame = CFrame.new(x, 4, tz + dz), Color = Color3.fromRGB(50, 40, 32), Material = Enum.Material.Wood })
		end
	end
	block({ Size = Vector3.new(8, 9, 14), CFrame = CFrame.new(0, 4.5, tz + 12) * CFrame.Angles(0, math.pi, 0), Color = Color3.fromRGB(70, 55, 45), Material = Enum.Material.WoodPlanks }).Shape = Enum.PartType.Wedge
	for _, s in ipairs(workspace:GetDescendants()) do
		if s:IsA("SpawnLocation") then s.Enabled = false end
	end
	make("SpawnLocation", { Size = Vector3.new(6, 0.4, 6), CFrame = CFrame.new(0, 9.2, tz + 1), Anchored = true, Neutral = true, Duration = 0, Color = Color3.fromRGB(200, 160, 60), Material = Enum.Material.Metal, TopSurface = Enum.SurfaceType.Smooth }, Arena)

	-- Titre géant au-dessus de l'arène
	local titlePart = block({ Size = Vector3.new(1, 1, 1), CFrame = CFrame.new(0, F + 16, 0), Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false })
	local bb = make("BillboardGui", { Size = UDim2.new(46, 0, 7, 0), AlwaysOnTop = true, LightInfluence = 0, MaxDistance = 500 }, titlePart)
	arenaTitle = make("TextLabel", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Text = "", Font = Enum.Font.GothamBlack, TextScaled = true, TextColor3 = Color3.new(1, 1, 1), TextTransparency = 1, TextStrokeTransparency = 1 }, bb)
end

-- OUTILS DE DÉCOR (les pièces vont dans le décor en cours : DecorParent)
local DR = Random.new()
local CYL = Enum.PartType.Cylinder
local function vcyl(pos, h, d, color, mat, extra) -- cylindre vertical posé en pos
	local p = { Shape = CYL, Size = Vector3.new(h, d, d), CFrame = CFrame.new(pos + Vector3.new(0, h / 2, 0)) * CFrame.Angles(0, 0, rad(90)), Color = color, Material = mat }
	for k, v in pairs(extra or {}) do p[k] = v end
	return block(p)
end
local function podium(c)
	local Rr, F = CONFIG.ArenaRadius, CONFIG.FloorY
	disc(160, 1, 0.1, c.ground, c.groundMat)
	disc(Rr + 2.6, 1, 1, c.base, c.baseMat)
	disc(Rr + 2, F, F, c.podium, c.podiumMat)
	disc(Rr - 0.4, 0.05, F + 0.02, c.ring, Enum.Material.Neon)
	disc(Rr - 1, 0.05, F + 0.03, c.floor, c.floorMat)
	disc(9, 0.05, F + 0.04, c.ring, Enum.Material.Neon)
	disc(8.5, 0.05, F + 0.05, c.center, c.floorMat)
	disc(2.2, 0.05, F + 0.06, c.emblem, Enum.Material.Neon)
end
local function ringPoints(n, radius)
	local pts = {}
	for i = 0, n - 1 do
		local a = (i + 0.5) / n * math.pi * 2
		pts[i + 1] = Vector3.new(cos(a), 0, sin(a)) * radius
	end
	return pts
end
local function particles(props, y, size)
	local zone = block({ Size = size, CFrame = CFrame.new(0, y, 0), Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false })
	props.Shape, props.ShapeStyle = Enum.ParticleEmitterShape.Box, Enum.ParticleEmitterShapeStyle.Volume
	make("ParticleEmitter", props, zone)
end
local function glowOrb(pos, color, size, range)
	local p = block({ Shape = Enum.PartType.Ball, Size = Vector3.one * size, CFrame = CFrame.new(pos), Color = color, Material = Enum.Material.Neon })
	make("PointLight", { Range = range or 22, Brightness = 2, Color = color, Shadows = true }, p)
	return p
end
local function torch(pos, h, color, mat)
	vcyl(pos, h, 1.5, color, mat)
	local bowl = vcyl(pos + Vector3.new(0, h, 0), 0.8, 2.4, Color3.fromRGB(40, 35, 30), Enum.Material.CorrodedMetal)
	make("Fire", { Size = 5, Heat = 10, Color = Color3.fromRGB(255, 120, 30), SecondaryColor = Color3.fromRGB(255, 40, 0) }, bowl)
	make("PointLight", { Range = 24, Brightness = 2, Color = Color3.fromRGB(255, 150, 70), Shadows = true }, bowl)
end
-- relief : bloc tourné de 45° et à moitié enterré (crête triangulaire), sommet enneigé en option
local function ridge(pos, w, depth, rotY, color, mat, cap)
	local cf = CFrame.new(pos) * CFrame.Angles(0, rotY, 0) * CFrame.Angles(0, 0, rad(45))
	local s = w / math.sqrt(2)
	block({ Size = Vector3.new(s, s, depth), CFrame = cf, Color = color, Material = mat })
	if cap then
		local cs = s * 0.32
		local apex = pos + Vector3.new(0, w / 2, 0)
		local ccf = CFrame.new(apex - Vector3.new(0, cs * math.sqrt(2) / 2 - 0.15, 0)) * CFrame.Angles(0, rotY, 0) * CFrame.Angles(0, 0, rad(45))
		block({ Size = Vector3.new(cs, cs, depth + 0.6), CFrame = ccf, Color = cap, Material = Enum.Material.Snow })
	end
end
-- position au hasard autour de l'arène, hors de l'axe de la caméra (côté +Z)
local function aroundPos(rMin, rMax)
	for _ = 1, 20 do
		local a = DR:NextNumber(0, math.pi * 2)
		local p = Vector3.new(cos(a), 0, sin(a)) * DR:NextNumber(rMin, rMax)
		if p.Z < 8 then return p end
	end
	return Vector3.new(0, 0, -rMax)
end

-- DÉCOR « Lagon englouti »
local function decorLagoon()
	local Rr = CONFIG.ArenaRadius
	podium({ ground = Color3.fromRGB(214, 196, 150), groundMat = Enum.Material.Sand, base = Color3.fromRGB(150, 140, 115), baseMat = Enum.Material.Sandstone,
		podium = Color3.fromRGB(226, 212, 176), podiumMat = Enum.Material.Sandstone, ring = Color3.fromRGB(70, 225, 255),
		floor = Color3.fromRGB(196, 182, 148), floorMat = Enum.Material.Pebble, center = Color3.fromRGB(170, 160, 135), emblem = Color3.fromRGB(120, 255, 225) })
	-- eau tout autour du podium
	block({ Shape = CYL, Size = Vector3.new(0.4, 320, 320), CFrame = CFrame.new(0, 1.6, 0) * CFrame.Angles(0, 0, rad(90)),
		Color = Color3.fromRGB(35, 140, 180), Material = Enum.Material.Glass, Transparency = 0.35, Reflectance = 0.15, CanCollide = false })
	local MARBLE, WHITE = Enum.Material.Marble, Color3.fromRGB(215, 225, 225)
	local CORALS = { Color3.fromRGB(255, 105, 140), Color3.fromRGB(255, 150, 70), Color3.fromRGB(175, 95, 230), Color3.fromRGB(80, 230, 200) }
	for i, pos in ipairs(ringPoints(10, Rr + 5)) do
		local h = DR:NextNumber(5, 13) -- colonnes brisées de hauteurs différentes
		block({ Size = Vector3.new(3.6, 1, 3.6), CFrame = CFrame.new(pos + Vector3.new(0, 1.5, 0)), Color = Color3.fromRGB(200, 195, 180), Material = MARBLE })
		block({ Shape = CYL, Size = Vector3.new(h, 2.3, 2.3), Color = WHITE, Material = MARBLE,
			CFrame = CFrame.new(pos + Vector3.new(0, 2 + h / 2, 0)) * CFrame.Angles(rad(DR:NextNumber(-5, 5)), 0, rad(DR:NextNumber(-5, 5))) * CFrame.Angles(0, 0, rad(90)) })
		if i % 2 == 0 then glowOrb(pos + Vector3.new(0, 3 + h, 0), Color3.fromRGB(90, 230, 255), 1.6, 26) end
		for _ = 1, 3 do -- algues
			local off, sh = Vector3.new(DR:NextNumber(-2.5, 2.5), 0, DR:NextNumber(-2.5, 2.5)), DR:NextNumber(3, 7)
			block({ Size = Vector3.new(0.35, sh, 0.15), Color = Color3.fromRGB(40, 150, 80), Material = Enum.Material.Grass,
				CFrame = CFrame.new(pos + off + Vector3.new(0, 1.6 + sh / 2, 0)) * CFrame.Angles(rad(DR:NextNumber(-14, 14)), DR:NextNumber(0, 6.28), rad(DR:NextNumber(-14, 14))) })
		end
		for _ = 1, 4 do -- coraux lumineux
			local off, s = Vector3.new(DR:NextNumber(-3, 3), 0, DR:NextNumber(-3, 3)), DR:NextNumber(0.8, 1.8)
			block({ Shape = Enum.PartType.Ball, Size = Vector3.one * s, CFrame = CFrame.new(pos + off + Vector3.new(0, 1.8 + s * 0.3, 0)),
				Color = CORALS[DR:NextInteger(1, #CORALS)], Material = Enum.Material.Neon })
		end
	end
	-- grande arche engloutie au fond
	local az = -(Rr + 18)
	for _, x in ipairs({ -12, 12 }) do vcyl(Vector3.new(x, 1.5, az), 22, 3.4, WHITE, MARBLE) end
	block({ Size = Vector3.new(30, 2.6, 4.2), CFrame = CFrame.new(0, 24.6, az) * CFrame.Angles(0, 0, rad(3)), Color = WHITE, Material = MARBLE })
	glowOrb(Vector3.new(0, 27.6, az), Color3.fromRGB(120, 255, 230), 2.6, 45)
	for _ = 1, 6 do -- rayons de lumière venus de la surface
		local p = Vector3.new(DR:NextNumber(-50, 50), 24, DR:NextNumber(-70, -30))
		block({ Size = Vector3.new(3, 50, 3), CFrame = CFrame.new(p) * CFrame.Angles(rad(14), 0, rad(DR:NextNumber(-10, 10))),
			Color = Color3.fromRGB(180, 240, 255), Material = Enum.Material.Neon, Transparency = 0.9, CastShadow = false, CanCollide = false })
	end
	particles({ Rate = 28, Lifetime = NumberRange.new(4, 7), Speed = NumberRange.new(1.5, 3.5), SpreadAngle = Vector2.new(15, 15),
		EmissionDirection = Enum.NormalId.Top, Acceleration = Vector3.new(0, 1, 0), LightEmission = 0.4, LightInfluence = 0.3,
		Color = ColorSequence.new(Color3.fromRGB(220, 250, 255)),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.12), NumberSequenceKeypoint.new(1, 0.35) }),
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(0.8, 0.5), NumberSequenceKeypoint.new(1, 1) }),
	}, 2, Vector3.new(Rr * 3, 1, Rr * 3)) -- bulles
end

-- DÉCOR « Sommet enneigé »
local function pine(pos, s)
	vcyl(pos, 3.2 * s, 0.9 * s, Color3.fromRGB(85, 60, 40), Enum.Material.Wood)
	for k = 0, 2 do
		local r, y = (3.6 - k) * s, (2.4 + k * 2.6) * s
		vcyl(pos + Vector3.new(0, y, 0), 2.6 * s, r * 2, Color3.fromRGB(45, 85, 60), Enum.Material.Grass)
		vcyl(pos + Vector3.new(0, y + 2.6 * s, 0), 0.4 * s, r * 1.6, Color3.fromRGB(240, 245, 250), Enum.Material.Snow)
	end
end
local function decorMountain()
	local Rr, F = CONFIG.ArenaRadius, CONFIG.FloorY
	local SNOW, ROCK = Color3.fromRGB(240, 245, 250), Color3.fromRGB(105, 108, 118)
	podium({ ground = SNOW, groundMat = Enum.Material.Snow, base = Color3.fromRGB(85, 88, 98), baseMat = Enum.Material.Rock,
		podium = Color3.fromRGB(110, 113, 122), podiumMat = Enum.Material.Slate, ring = Color3.fromRGB(150, 210, 255),
		floor = Color3.fromRGB(128, 135, 148), floorMat = Enum.Material.Cobblestone, center = Color3.fromRGB(100, 105, 118), emblem = Color3.fromRGB(200, 235, 255) })
	-- chaîne de montagnes au fond
	for i = 1, 9 do
		local x = -170 + (i - 1) * 42 + DR:NextNumber(-10, 10)
		local w = DR:NextNumber(70, 120)
		ridge(Vector3.new(x, -w * 0.12, DR:NextNumber(-185, -130)), w, DR:NextNumber(40, 70), DR:NextNumber(-0.4, 0.4), ROCK, Enum.Material.Rock, SNOW)
	end
	for i = 1, 6 do -- contreforts plus proches
		local w = DR:NextNumber(25, 40)
		ridge(Vector3.new(-110 + (i - 1) * 44 + DR:NextNumber(-8, 8), -w * 0.2, DR:NextNumber(-95, -75)), w, DR:NextNumber(20, 30), DR:NextNumber(-0.5, 0.5),
			Color3.fromRGB(120, 123, 132), Enum.Material.Rock, SNOW)
	end
	for _ = 1, 26 do pine(aroundPos(Rr + 10, Rr + 48), DR:NextNumber(1, 1.8)) end
	for _ = 1, 14 do -- rochers
		local p, s = aroundPos(Rr + 4, Rr + 20), DR:NextNumber(2.5, 6)
		block({ Size = Vector3.new(s, s * 0.8, s * 1.1), CFrame = CFrame.new(p + Vector3.new(0, s * 0.25, 0)) * CFrame.Angles(DR:NextNumber(0, 6), DR:NextNumber(0, 6), DR:NextNumber(0, 6)),
			Color = Color3.fromRGB(95, 98, 108), Material = Enum.Material.Rock })
	end
	-- fanions de prière tendus au fond
	local FLAGS = { Color3.fromRGB(60, 120, 230), Color3.fromRGB(245, 245, 245), Color3.fromRGB(220, 60, 50), Color3.fromRGB(70, 170, 80), Color3.fromRGB(250, 205, 60) }
	local z = -(Rr + 7)
	for _, x in ipairs({ -24, 24 }) do vcyl(Vector3.new(x, F, z), 14, 0.5, Color3.fromRGB(80, 60, 45), Enum.Material.Wood) end
	for k = 0, 15 do
		local t = k / 15
		local p = Vector3.new(-24 + 48 * t, F + 13.5 - math.sin(t * math.pi) * 3, z)
		block({ Size = Vector3.new(1.6, 1.6, 0.05), CFrame = CFrame.new(p - Vector3.new(0, 0.9, 0)), Color = FLAGS[k % #FLAGS + 1], Material = Enum.Material.Fabric, CanCollide = false })
	end
	for _, pos in ipairs(ringPoints(4, Rr + 5)) do torch(pos, 7, Color3.fromRGB(90, 92, 100), Enum.Material.Rock) end
	particles({ Rate = 90, Lifetime = NumberRange.new(8, 12), Speed = NumberRange.new(2, 4), SpreadAngle = Vector2.new(20, 20),
		EmissionDirection = Enum.NormalId.Bottom, Acceleration = Vector3.new(1.5, -0.5, 0), LightInfluence = 1,
		Color = ColorSequence.new(Color3.new(1, 1, 1)), Size = NumberSequence.new(0.2),
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(0.9, 0.2), NumberSequenceKeypoint.new(1, 1) }),
	}, F + 26, Vector3.new(Rr * 3.5, 1, Rr * 3.5)) -- neige
end

-- DÉCOR « Canyon du désert »
local function cactus(pos, s)
	local G = Color3.fromRGB(70, 135, 70)
	vcyl(pos, 7 * s, 1.3 * s, G, Enum.Material.Grass)
	for _, side in ipairs({ -1, 1 }) do
		local y = DR:NextNumber(2.5, 4.5) * s
		block({ Shape = CYL, Size = Vector3.new(1.6 * s, 0.9 * s, 0.9 * s), CFrame = CFrame.new(pos + Vector3.new(side * 1.1 * s, y, 0)), Color = G, Material = Enum.Material.Grass })
		vcyl(pos + Vector3.new(side * 1.8 * s, y - 0.4 * s, 0), 2.6 * s, 0.9 * s, G, Enum.Material.Grass)
	end
end
local function decorDesert()
	local Rr = CONFIG.ArenaRadius
	local SAND, RED = Color3.fromRGB(226, 182, 122), Color3.fromRGB(190, 100, 62)
	podium({ ground = SAND, groundMat = Enum.Material.Sand, base = Color3.fromRGB(165, 105, 68), baseMat = Enum.Material.Sandstone,
		podium = Color3.fromRGB(205, 152, 98), podiumMat = Enum.Material.Sandstone, ring = Color3.fromRGB(255, 200, 80),
		floor = Color3.fromRGB(190, 140, 90), floorMat = Enum.Material.Sandstone, center = Color3.fromRGB(170, 120, 78), emblem = Color3.fromRGB(255, 225, 130) })
	-- mesas rouges au fond (avec strates)
	for i = 1, 8 do
		local w, h, d = DR:NextNumber(35, 70), DR:NextNumber(25, 55), DR:NextNumber(25, 40)
		local p = Vector3.new(-160 + (i - 1) * 46 + DR:NextNumber(-10, 10), h / 2, DR:NextNumber(-170, -100))
		local rot = CFrame.Angles(0, DR:NextNumber(-0.3, 0.3), 0)
		block({ Size = Vector3.new(w, h, d), CFrame = CFrame.new(p) * rot, Color = RED, Material = Enum.Material.Sandstone })
		for k = 1, 2 do
			block({ Size = Vector3.new(w + 0.4, 2, d + 0.4), CFrame = CFrame.new(p + Vector3.new(0, -h / 2 + h * k / 3, 0)) * rot, Color = Color3.fromRGB(160, 80, 50), Material = Enum.Material.Sandstone })
		end
	end
	for _ = 1, 16 do cactus(aroundPos(Rr + 8, Rr + 40), DR:NextNumber(0.8, 1.4)) end
	for _ = 1, 10 do -- ossements et pierres
		local p, s = aroundPos(Rr + 4, Rr + 25), DR:NextNumber(1.5, 4)
		block({ Size = Vector3.new(s, s * 0.6, s), CFrame = CFrame.new(p + Vector3.new(0, s * 0.2, 0)) * CFrame.Angles(0, DR:NextNumber(0, 6), DR:NextNumber(-0.3, 0.3)),
			Color = Color3.fromRGB(175, 120, 80), Material = Enum.Material.Sandstone })
	end
	-- obélisques avec braseros
	for _, pos in ipairs(ringPoints(6, Rr + 5)) do
		block({ Size = Vector3.new(2.6, 10, 2.6), CFrame = CFrame.new(pos + Vector3.new(0, 5, 0)), Color = Color3.fromRGB(205, 160, 100), Material = Enum.Material.Sandstone })
		block({ Size = Vector3.new(2.65, 0.6, 2.65), CFrame = CFrame.new(pos + Vector3.new(0, 8, 0)), Color = Color3.fromRGB(215, 170, 70), Material = Enum.Material.Metal })
		torch(pos + Vector3.new(0, 10, 0), 0.6, Color3.fromRGB(205, 160, 100), Enum.Material.Sandstone)
	end
	particles({ Rate = 14, Lifetime = NumberRange.new(5, 8), Speed = NumberRange.new(4, 7), SpreadAngle = Vector2.new(10, 10),
		EmissionDirection = Enum.NormalId.Right, Acceleration = Vector3.new(2, 0.3, 0), LightInfluence = 1,
		Color = ColorSequence.new(Color3.fromRGB(230, 195, 150)), Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.5), NumberSequenceKeypoint.new(1, 3.5) }),
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.3, 0.82), NumberSequenceKeypoint.new(1, 1) }),
	}, CONFIG.FloorY + 2, Vector3.new(Rr * 3, 3, Rr * 3)) -- poussière portée par le vent
end

local DECORS = { embers = decorEmbers, lagoon = decorLagoon, mountain = decorMountain, desert = decorDesert }

local function setupLighting()
	Lighting.EnvironmentDiffuseScale = 0.5
	Lighting.EnvironmentSpecularScale = 1
	for _, n in ipairs({ "Arena_Atmo", "Arena_Bloom", "Arena_Rays", "Arena_CC" }) do
		local o = Lighting:FindFirstChild(n) if o then o:Destroy() end
	end
	for _, o in ipairs(Lighting:GetChildren()) do
		if o:IsA("Atmosphere") then o:Destroy() end
	end
	make("Atmosphere", { Name = "Arena_Atmo" }, Lighting)
	make("BloomEffect", { Name = "Arena_Bloom", Intensity = 0.9, Size = 28, Threshold = 1.1 }, Lighting)
	make("SunRaysEffect", { Name = "Arena_Rays", Intensity = 0.12, Spread = 0.8 }, Lighting)
	make("ColorCorrectionEffect", { Name = "Arena_CC" }, Lighting)
	-- éclairage de départ ; ensuite chaque joueur applique celui de l'arène (ou du dojo)
	Catalog.applyLight(Lighting, Catalog.ARENAS[1].light)
end

-------------------------------------------------------------------------------
-- EFFETS
-------------------------------------------------------------------------------
local FXRemote = ReplicatedStorage:FindFirstChild("ArenaFX") or Instance.new("RemoteEvent")
FXRemote.Name = "ArenaFX"
FXRemote:SetAttribute("Style", CONFIG.Style) -- lu par la caméra (vue de côté en duel)
FXRemote.Parent = ReplicatedStorage
local function camFX(kind, v) FXRemote:FireAllClients(kind, v) end


local function fxAttachment(pos, life)
	local a = Instance.new("Attachment")
	a.Parent = workspace.Terrain
	a.WorldPosition = pos
	Debris:AddItem(a, life or 3)
	return a
end

local function burst(pos, color, n, speed, size, life, gravity, streaks, glow)
	local a = fxAttachment(pos, life + 1)
	local e = make("ParticleEmitter", {
		Rate = 0, Color = ColorSequence.new(color), LightEmission = glow == false and 0 or 1, LightInfluence = glow == false and 1 or 0,
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, size), NumberSequenceKeypoint.new(1, 0) }),
		Transparency = NumberSequence.new(0, 1),
		Lifetime = NumberRange.new(life * 0.5, life), Speed = NumberRange.new(speed * 0.4, speed),
		SpreadAngle = Vector2.new(180, 180), Acceleration = Vector3.new(0, -(gravity or 40), 0), Drag = 3,
		Orientation = streaks and Enum.ParticleOrientation.VelocityParallel or Enum.ParticleOrientation.FacingCamera,
		Squash = streaks and NumberSequence.new(1.5) or NumberSequence.new(0),
		TimeScale = timeScale,
	}, a)
	e:Emit(n)
end

local function flash(pos, color, brightness, range, dur)
	local a = fxAttachment(pos, dur + 0.5)
	local l = make("PointLight", { Color = color, Brightness = brightness, Range = range, Shadows = false }, a)
	TweenService:Create(l, TweenInfo.new(dur, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Brightness = 0 }):Play()
end

local function sfx(id, pos, vol, pitch)
	local a = fxAttachment(pos, 5)
	local s = make("Sound", { SoundId = id, Volume = vol or 1, PlaybackSpeed = (pitch or 1) * (timeScale < 1 and 0.6 or 1), RollOffMaxDistance = 400 }, a)
	s:Play()
end

local function sparks(pos, big)
	burst(pos, Color3.fromRGB(255, 200, 90), big and 80 or 30, big and 50 or 32, big and 0.35 or 0.25, 0.6, 55, true)
	burst(pos, Color3.new(1, 1, 1), big and 12 or 5, 6, big and 2.2 or 1.2, 0.15, 0)
	flash(pos, Color3.fromRGB(255, 200, 120), big and 12 or 6, big and 26 or 14, big and 0.5 or 0.25)
end

local function hitFX(pos, color)
	burst(pos, Color3.fromRGB(220, 30, 30), 26, 24, 0.4, 0.55, 45, true)
	burst(pos, color, 14, 14, 0.7, 0.4, 0)
	flash(pos, Color3.fromRGB(255, 80, 60), 6, 14, 0.3)
end

local function shockwave(pos, color)
	local g = Vector3.new(pos.X, CONFIG.FloorY + 0.08, pos.Z)
	local ring = block({ Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.15, 2, 2), CFrame = CFrame.new(g) * CFrame.Angles(0, 0, rad(90)), Color = color, Material = Enum.Material.Neon, CanCollide = false, CanQuery = false, CanTouch = false, Transparency = 0.1 })
	TweenService:Create(ring, TweenInfo.new(0.7, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { Size = Vector3.new(0.15, 34, 34), Transparency = 1 }):Play()
	Debris:AddItem(ring, 0.8)
	burst(g + Vector3.new(0, 0.5, 0), Color3.fromRGB(150, 125, 100), 40, 22, 1.6, 1.2, -2, false, false)
	burst(g + Vector3.new(0, 0.5, 0), color, 40, 40, 0.3, 0.7, 30, true)
	flash(g + Vector3.new(0, 2, 0), color, 10, 30, 0.6)
	camFX("shake", 1.3)
end

local function popText(pos, text, color, scale, life)
	local a = fxAttachment(pos, (life or 1) + 0.5)
	local g = make("BillboardGui", { Size = UDim2.new(5 * (scale or 1), 0, 1.4 * (scale or 1), 0), AlwaysOnTop = true, LightInfluence = 0, MaxDistance = 250 }, a)
	local t = make("TextLabel", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Text = text, Font = Enum.Font.GothamBlack, TextScaled = true, TextColor3 = color, TextStrokeTransparency = 0 }, g)
	local info = TweenInfo.new(life or 1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	TweenService:Create(g, info, { StudsOffset = Vector3.new(0, 2.5, 0) }):Play()
	TweenService:Create(t, TweenInfo.new(life or 1, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
end

local function slowmo(on)
	timeScale = on and 0.22 or 1
	camFX("slowmo", on)
end

-------------------------------------------------------------------------------
-- POSES  (R(x,y,z) en degrés — X = avant/arrière, Y = rotation, Z = écart latéral)
-- Joints : Root Waist Neck | RS RE RW (bras droit) | LS LE LW | RH RK RA (jambe droite) | LH LK LA
-------------------------------------------------------------------------------
local LEGS_WIDE = { RH = R(-18, 0, 8), RK = R(-28), RA = R(18), LH = R(32, 0, -8), LK = R(-40), LA = R(10) }
local function with(base, extra)
	local t = {}
	for k, v in pairs(base) do t[k] = v end
	for k, v in pairs(extra) do t[k] = v end
	return t
end

-- ÉPÉE (ALDRIC)
local SW = {}
SW.stance     = with(LEGS_WIDE, { Root = P(0, -0.35, 0, 0, -20, 0), Waist = R(-6, 15, 0), Neck = R(0, 5, 0),
	RS = R(45, 25, 10), RE = R(45), RW = R(-15), LS = R(25, -10, -15), LE = R(55), LW = R() })
SW.slashH_wind = { Root = P(0, -0.5, 0, 0, -45, 0), Waist = R(-5, -40, 0), Neck = R(0, 60, 0),
	RS = R(85, -115, 0), RE = R(25), RW = R(-85), LS = R(40, 30, -20), LE = R(60) }
SW.slashH_hit  = { Root = P(0, -0.6, 0, 0, 25, 0), Waist = R(-10, 45, 0), Neck = R(0, -50, 0),
	RS = R(85, 75, 0), RE = R(5), RW = R(-85), LS = R(30, -60, -40), LE = R(30) }
SW.over_wind   = { Root = P(0, -0.3, 0, 0, -10, 0), Waist = R(12, 5, 0), Neck = R(-8, 5, 0),
	RS = R(165, 15, 8), RE = R(35), RW = R(10), LS = R(150, -20, -5), LE = R(40) }
SW.over_hit    = { Root = P(0, -0.95, 0, 0, -5, 0), Waist = R(-28, 5, 0), Neck = R(15, 0, 0),
	RS = R(55, 10, 0), RE = R(5), RW = R(-85), LS = R(50, -25, 0), LE = R(30),
	RH = R(-30, 0, 6), RK = R(-50), RA = R(30), LH = R(65, 0, -6), LK = R(-75), LA = R(10) }
SW.thrust_wind = { Root = P(0, -0.5, 0, 0, -35, 0), Waist = R(-5, -10, 0), Neck = R(0, 45, 0),
	RS = R(15, -10, 25), RE = R(95), RW = R(-95), LS = R(70, -40, -10), LE = R(20) }
SW.thrust_hit  = { Root = P(0, -0.85, 0, 0, 50, 0), Waist = R(-10, 10, 0), Neck = R(0, -55, 0),
	RS = R(90, -55, 0), RE = R(0), RW = R(-90), LS = R(20, 0, -60), LE = R(10),
	RH = R(55, 0, 0), RK = R(-60), RA = R(10), LH = R(-30, 0, -6), LK = R(-20), LA = R(20) }
SW.spin_wind   = { Root = P(0, -0.6, 0, 0, -30, 0), Waist = R(-10, -30, 0), RS = R(30, -60, 40), RE = R(30), RW = R(-60), LS = R(50, 20, -30), LE = R(60) }
SW.spin        = { Root = P(0, -0.7, 0, 0, 0, 0), Waist = R(-10, 0, 0), RS = R(10, 0, 85), RE = R(0), RW = R(-90), LS = R(10, 0, -80), LE = R(10) }
SW.block       = { Root = P(0, -0.55, 0, 0, -10, 0), Waist = R(5, 10, 0), Neck = R(5, 0, 0),
	RS = R(70, 35, 0), RE = R(55), RW = R(-25), LS = R(70, -35, 0), LE = R(60) }
SW.blockHigh   = { Root = P(0, -0.7, 0, 0, -10, 0), Waist = R(8, 10, 0), Neck = R(-10, 0, 0),
	RS = R(150, 25, 0), RE = R(30), RW = R(-170, 70, 0), LS = R(140, -30, 0), LE = R(40) }
SW.lock        = { Root = P(0, -0.7, 0, 0, -10, 0), Waist = R(-15, 10, 0), RS = R(95, 20, 0), RE = R(25), RW = R(-20), LS = R(90, -30, 0), LE = R(40),
	RH = R(-35, 0, 6), RK = R(-20), RA = R(25), LH = R(45, 0, -6), LK = R(-55), LA = R(10) }
SW.victory     = { Root = P(0, 0, 0, 0, 0, 0), Waist = R(5), Neck = R(-15), RS = R(178, 0, 8), RE = R(0), RW = R(-88), LS = R(0, 0, -20), LE = R(15), LW = R(),
	RH = R(0, 0, 6), RK = R(), RA = R(), LH = R(0, 0, -6), LK = R(), LA = R() }

-- LANCE (VARGA)
local SP = {}
SP.stance      = with(LEGS_WIDE, { Root = P(0, -0.55, 0, 0, -35, 0), Waist = R(-8, 20, 0), Neck = R(0, 15, 0),
	RS = R(15, 15, 15), RE = R(75), RW = R(-88), LS = R(65, -30, 0), LE = R(25), LW = R(),
	RH = R(-20, 0, 10), RK = R(-35), RA = R(20), LH = R(40, 0, -10), LK = R(-45), LA = R(8) })
SP.thrust_wind = { Root = P(0, -0.65, 0, 0, -55, 0), Waist = R(-5, 0, 0), Neck = R(0, 55, 0),
	RS = R(-10, 0, 20), RE = R(95), RW = R(-85), LS = R(55, -45, 0), LE = R(35) }
SP.thrust_hit  = { Root = P(0, -0.85, 0, 0, 20, 0), Waist = R(-15, 10, 0), Neck = R(0, -30, 0),
	RS = R(85, -25, 0), RE = R(0), RW = R(-85), LS = R(85, -55, 0), LE = R(5),
	RH = R(-35, 0, 6), RK = R(-25), RA = R(20), LH = R(60, 0, -8), LK = R(-60), LA = R(5) }
SP.sweep       = { Root = P(0, -1.3, 0, 0, 0, 0), Waist = R(-25, 0, 0), Neck = R(20, 0, 0),
	RS = R(10, 0, 80), RE = R(0), RW = R(-90), LS = R(40, 0, -50), LE = R(30),
	RH = R(70, 0, 25), RK = R(-110), RA = R(30), LH = R(10, 0, -40), LK = R(-20), LA = R(10) }
SP.twirl       = { Root = P(0, -0.4, 0, 0, 0, 0), Waist = R(-5, 0, 0), RS = R(20, 0, 80), RE = R(0), RW = R(-90), LS = R(20, 0, -70), LE = R(10) }
SP.smash_wind  = { Root = P(0, -0.2, 0, 0, -20, 0), Waist = R(15, 10, 0), Neck = R(-10, 0, 0),
	RS = R(170, 0, 0), RE = R(20), RW = R(-30), LS = R(165, 0, 0), LE = R(25) }
SP.smash_hit   = { Root = P(0, -1.0, 0, 0, 0, 0), Waist = R(-30, 0, 0), Neck = R(15, 0, 0),
	RS = R(60, 0, 0), RE = R(0), RW = R(-75), LS = R(55, -15, 0), LE = R(20),
	RH = R(-30, 0, 6), RK = R(-50), RA = R(30), LH = R(65, 0, -6), LK = R(-75), LA = R(10) }
SP.block       = { Root = P(0, -0.6, 0, 0, -10, 0), Waist = R(0, 10, 0),
	RS = R(60, 20, 0), RE = R(60), RW = R(-30), LS = R(80, -20, -10), LE = R(40) }
SP.blockHigh   = { Root = P(0, -0.7, 0, 0, -10, 0), Waist = R(8, 10, 0), Neck = R(-10, 0, 0),
	RS = R(140, 30, 0), RE = R(20), RW = R(-160, 70, 0), LS = R(150, -30, 0), LE = R(30) }
SP.lock        = { Root = P(0, -0.7, 0, 0, -10, 0), Waist = R(-15, 10, 0), RS = R(80, 10, 20), RE = R(40), RW = R(-60), LS = R(100, -30, 0), LE = R(30),
	RH = R(-35, 0, 6), RK = R(-20), RA = R(25), LH = R(45, 0, -6), LK = R(-55), LA = R(10) }
SP.victory     = { Root = P(0, 0, 0, 0, 0, 0), Waist = R(5), Neck = R(-15), RS = R(40, 0, 10), RE = R(50), RW = R(0), LS = R(170, 0, -10), LE = R(10), LW = R(),
	RH = R(0, 0, 6), RK = R(), RA = R(), LH = R(0, 0, -6), LK = R(), LA = R() }

-- GÉNÉRIQUES
local GEN = {}
GEN.relaxed = { Root = P(0, 0, 0, 0, 0, 0), Waist = R(), Neck = R(), RS = R(10, 0, 5), RE = R(15), RW = R(), LS = R(0, 0, -5), LE = R(10), LW = R(),
	RH = R(), RK = R(), RA = R(), LH = R(), LK = R(), LA = R() }
GEN.hit   = { Root = P(0, -0.25, 0, 0, 0, 0), Waist = R(24, -20, 0), Neck = R(22, 10, 0), RS = R(35, 0, 40), RE = R(35), LS = R(55, 0, -55), LE = R(25),
	RH = R(-8, 0, 6), RK = R(-15), LH = R(25, 0, -6), LK = R(-30) }
GEN.dodge = { Root = P(0, -0.5, 0, 0, 0, 0), Waist = R(22, 0, 0), Neck = R(-12, 0, 0), LS = R(40, 0, -50), LE = R(30) }
GEN.side  = { Root = P(0, -0.7, 0, 0, 0, 0), Waist = R(-10, 0, 0), LS = R(40, 0, -50), LE = R(30) }
GEN.tuck  = { Root = P(0, 0.3, 0, 0, 0, 0), Waist = R(-15, 0, 0), RH = R(95, 0, 10), RK = R(-125), RA = R(30), LH = R(85, 0, -10), LK = R(-120), LA = R(30), LS = R(60, 0, -40) }
GEN.land  = { Root = P(0, -1.0, 0, 0, 0, 0), Waist = R(-20), RH = R(60, 0, 10), RK = R(-95), RA = R(30), LH = R(20, 0, -10), LK = R(-70), LA = R(40) }
GEN.crouch = { Root = P(0, -1.1, 0, 0, 0, 0), Waist = R(-25), RH = R(70, 0, 10), RK = R(-110), RA = R(35), LH = R(70, 0, -10), LK = R(-110), LA = R(35) }
GEN.kneel = { Root = P(0, -1.5, 0, 0, 0, 0), Waist = R(-35), Neck = R(30), RS = R(10, 0, 15), RE = R(20), RW = R(), LS = R(5, 0, -15), LE = R(10), LW = R(),
	RH = R(80, 0, 5), RK = R(-85), RA = R(), LH = R(-5, 0, -5), LK = R(-100), LA = R(10) }
GEN.lying = { Root = P(0, 0, 0, 0, 0, 0), Waist = R(10), Neck = R(-10, 30, 0), RS = R(0, 0, 100), RE = R(10), RW = R(), LS = R(0, 0, -100), LE = R(10), LW = R(),
	RH = R(5, 0, 10), RK = R(-10), RA = R(), LH = R(-5, 0, -10), LK = R(-20), LA = R() }

-- MAINS NUES (garde de boxe, poings et pieds)
local FI = {}
FI.stance     = with(LEGS_WIDE, { Root = P(0, -0.45, 0, 0, -25, 0), Waist = R(-8, 15, 0), Neck = R(5, 10, 0),
	RS = R(40, 20, 10), RE = R(110), RW = R(), LS = R(55, -20, -10), LE = R(105), LW = R() })
FI.jab_wind   = { Root = P(0, -0.5, 0, 0, -30, 0), Waist = R(-8, 10, 0), RS = R(40, 20, 10), RE = R(115), LS = R(45, -15, -10), LE = R(115) }
FI.jab        = { Root = P(0, -0.55, 0, 0, -15, 0), Waist = R(-12, 5, 0), RS = R(40, 20, 10), RE = R(115), LS = R(90, -35, 0), LE = R(5), LW = R(),
	RH = R(-20, 0, 8), RK = R(-25), LH = R(40, 0, -8), LK = R(-50) }
FI.cross_wind = { Root = P(0, -0.45, 0, 0, -40, 0), Waist = R(-5, -15, 0), Neck = R(0, 25, 0), RS = R(30, 10, 20), RE = R(125), LS = R(60, -20, -10), LE = R(100) }
FI.cross      = { Root = P(0, -0.6, 0, 0, 40, 0), Waist = R(-12, 30, 0), Neck = R(0, -35, 0), RS = R(90, -50, 0), RE = R(0), RW = R(),
	LS = R(50, -10, -20), LE = R(115), RH = R(55, 0, 0), RK = R(-60), RA = R(10), LH = R(-30, 0, -6), LK = R(-20), LA = R(20) }
FI.upper_wind = { Root = P(0, -1.05, 0, 0, -20, 0), Waist = R(-22, -10, 0), Neck = R(10, 0, 0), RS = R(5, 0, 20), RE = R(100), LS = R(55, -20, -10), LE = R(105),
	RH = R(55, 0, 8), RK = R(-80), LH = R(45, 0, -8), LK = R(-75) }
FI.upper      = { Root = P(0, -0.15, 0, 0, 25, 0), Waist = R(10, 25, 0), Neck = R(-15, -10, 0), RS = R(135, -30, 0), RE = R(55), LS = R(45, -20, -15), LE = R(110) }
FI.kick_wind  = { Root = P(0, -0.3, 0, 0, -30, 0), Waist = R(-10, 0, 0), RS = R(30, 0, 30), RE = R(90), LS = R(60, -20, -20), LE = R(100),
	RH = R(85, 0, 10), RK = R(-115), RA = R(20), LH = R(-10, 0, -6), LK = R(-20), LA = R(10) }
FI.kick       = { Root = P(0, -0.2, 0, 0, -10, 0), Waist = R(14, 0, 0), Neck = R(-10, 0, 0), RS = R(20, 0, 35), RE = R(60), LS = R(60, -20, -20), LE = R(100),
	RH = R(95, 0, 5), RK = R(-5), RA = R(-20), LH = R(-15, 0, -6), LK = R(-15), LA = R(15) }
FI.sweep      = { Root = P(0, -1.4, 0, 0, 0, 0), Waist = R(-20, 0, 0), Neck = R(15, 0, 0), RS = R(40, 0, 40), RE = R(30), LS = R(40, 0, -40), LE = R(30),
	RH = R(20, 0, 70), RK = R(-10), RA = R(), LH = R(80, 0, -10), LK = R(-120), LA = R(30) }
FI.block      = { Root = P(0, -0.6, 0, 0, -10, 0), Waist = R(10, 10, 0), Neck = R(15, 0, 0), RS = R(100, 30, 0), RE = R(115), LS = R(100, -30, 0), LE = R(115) }
FI.blockHigh  = { Root = P(0, -0.7, 0, 0, -10, 0), Waist = R(12, 10, 0), Neck = R(20, 0, 0), RS = R(140, 30, 0), RE = R(110), LS = R(140, -30, 0), LE = R(110) }
FI.lock       = { Root = P(0, -0.7, 0, 0, -10, 0), Waist = R(-20, 10, 0), Neck = R(10, 0, 0), RS = R(95, 20, 0), RE = R(40), LS = R(90, -20, 0), LE = R(40),
	RH = R(-35, 0, 6), RK = R(-20), RA = R(25), LH = R(45, 0, -6), LK = R(-55), LA = R(10) }
FI.over_wind  = FI.cross_wind
FI.victory    = { Root = P(0, 0, 0, 0, 0, 0), Waist = R(5), Neck = R(-15), RS = R(175, 0, 15), RE = R(10), RW = R(), LS = R(175, 0, -15), LE = R(10), LW = R(),
	RH = R(0, 0, 6), RK = R(), RA = R(), LH = R(0, 0, -6), LK = R(), LA = R() }

-------------------------------------------------------------------------------
-- CLIPS D'ANIMATION (générés puis publiés sur ton compte Roblox)
--   from / to : passage du clip à jouer (secondes) — les clips générés sont
--               longs et répètent le geste, on n'en garde que le meilleur moment
--   hit       : instant de l'impact dans le clip (pour caler les effets)
-------------------------------------------------------------------------------
local USE_CLIPS = true -- false = uniquement les poses procédurales
local CLIPS = {
	parrySword = { id = "rbxassetid://76870798654895",  from = 3.0,  to = 3.85, speed = 1 },
	parrySpear = { id = "rbxassetid://132852031660029", from = 2.95, to = 3.85, speed = 1 },
	lunge      = { id = "rbxassetid://139755903383452", from = 2.95, to = 4.75, speed = 1.25, hit = 3.73,
		fix = { RW = R(-120, -15, 90) } }, -- poignet corrigé (calculé sur le clip) : la lame vise l'adversaire au lieu du ciel
}
-- fix : correction (pose procédurale) ajoutée par-dessus le clip, ex. pour orienter l'arme
-- Pose neutre : laisse le clip piloter seul les articulations
local NEUTRAL = {}
for _, k in ipairs({ "Root", "Waist", "Neck", "RS", "RE", "RW", "LS", "LE", "LW", "RH", "RK", "RA", "LH", "LK", "LA" }) do NEUTRAL[k] = I end

-------------------------------------------------------------------------------
-- COMBATTANTS
-------------------------------------------------------------------------------
local JOINTS = {
	Root = { "LowerTorso", "Root" }, Waist = { "UpperTorso", "Waist" }, Neck = { "Head", "Neck" },
	RS = { "RightUpperArm", "RightShoulder" }, RE = { "RightLowerArm", "RightElbow" }, RW = { "RightHand", "RightWrist" },
	LS = { "LeftUpperArm", "LeftShoulder" }, LE = { "LeftLowerArm", "LeftElbow" }, LW = { "LeftHand", "LeftWrist" },
	RH = { "RightUpperLeg", "RightHip" }, RK = { "RightLowerLeg", "RightKnee" }, RA = { "RightFoot", "RightAnkle" },
	LH = { "LeftUpperLeg", "LeftHip" }, LK = { "LeftLowerLeg", "LeftKnee" }, LA = { "LeftFoot", "LeftAnkle" },
}

local fighters = {}

local function attachPart(f, host, props, c0)
	props.Anchored, props.CanCollide, props.Massless, props.CanQuery, props.CanTouch = false, false, true, false, false
	local p = block(props, f.model)
	if f.capture then table.insert(f.capture, p) end -- pièces de l'arme (retirées au changement d'arme)
	p.CFrame = host.CFrame * c0
	local w = Instance.new("Weld")
	w.Part0, w.Part1, w.C0 = host, p, c0
	w.Parent = p
	return p, w
end

local function addTrail(f, part, z0, z1)
	local a0 = make("Attachment", { Position = Vector3.new(0, 0, z0) }, part)
	local a1 = make("Attachment", { Position = Vector3.new(0, 0, z1) }, part)
	f.trail = make("Trail", {
		Attachment0 = a0, Attachment1 = a1, Lifetime = 0.2, MinLength = 0.05, LightEmission = 1, LightInfluence = 0,
		Color = ColorSequence.new(Color3.new(1, 1, 1), f.color), Transparency = NumberSequence.new(0.15, 1), Enabled = false,
	}, part)
	f.tip = a1
end

local function buildSword(f)
	local h = f.model.RightHand
	local grip = CFrame.new(0, -0.15, 0)
	local GOLD = Color3.fromRGB(215, 170, 70)
	attachPart(f, h, { Name = "SwordHandle", Size = Vector3.new(0.24, 0.24, 1.1), Color = Color3.fromRGB(60, 35, 25), Material = Enum.Material.Wood }, grip * CFrame.new(0, 0, 0.05))
	attachPart(f, h, { Name = "Pommel", Shape = Enum.PartType.Ball, Size = Vector3.new(0.42, 0.42, 0.42), Color = GOLD, Material = Enum.Material.Metal }, grip * CFrame.new(0, 0, 0.65))
	attachPart(f, h, { Name = "Guard", Size = Vector3.new(1.4, 0.22, 0.28), Color = GOLD, Material = Enum.Material.Metal }, grip * CFrame.new(0, 0, -0.55))
	local blade = attachPart(f, h, { Name = "Blade", Size = Vector3.new(0.38, 0.1, 4.4), Color = Color3.fromRGB(205, 210, 220), Material = Enum.Material.Metal, Reflectance = 0.35 }, grip * CFrame.new(0, 0, -2.9))
	attachPart(f, h, { Name = "BladeGlow", Size = Vector3.new(0.1, 0.12, 4.0), Color = f.color, Material = Enum.Material.Neon }, grip * CFrame.new(0, 0, -2.8))
	addTrail(f, blade, 1.6, -2.2)
	f.mid = make("Attachment", { Position = Vector3.new(0, 0, -0.4) }, blade)
end

local function buildSpear(f)
	local h = f.model.RightHand
	local grip = CFrame.new(0, -0.15, 0)
	local GOLD = Color3.fromRGB(215, 170, 70)
	local shaft = attachPart(f, h, { Name = "SpearShaft", Size = Vector3.new(0.2, 0.2, 9), Color = Color3.fromRGB(45, 30, 22), Material = Enum.Material.Wood }, grip * CFrame.new(0, 0, -2.2))
	attachPart(f, h, { Name = "Collar", Size = Vector3.new(0.32, 0.32, 0.35), Color = GOLD, Material = Enum.Material.Metal }, grip * CFrame.new(0, 0, -6.6))
	attachPart(f, h, { Name = "ButtCap", Size = Vector3.new(0.3, 0.3, 0.3), Color = GOLD, Material = Enum.Material.Metal }, grip * CFrame.new(0, 0, 2.3))
	local head = attachPart(f, h, { Name = "SpearHead", Size = Vector3.new(0.08, 0.55, 1.5), Color = Color3.fromRGB(205, 210, 220), Material = Enum.Material.Metal, Reflectance = 0.35 }, grip * CFrame.new(0, 0, -7.5))
	attachPart(f, h, { Name = "SpearTip", Size = Vector3.new(0.08, 0.26, 0.5), Color = Color3.fromRGB(205, 210, 220), Material = Enum.Material.Metal, Reflectance = 0.35 }, grip * CFrame.new(0, 0, -8.45))
	attachPart(f, h, { Name = "SpearGlow", Size = Vector3.new(0.1, 0.12, 1.7), Color = f.color, Material = Enum.Material.Neon }, grip * CFrame.new(0, 0, -7.7))
	attachPart(f, h, { Name = "Ribbon", Size = Vector3.new(0.05, 1.1, 0.3), Color = f.color, Material = Enum.Material.Fabric }, grip * CFrame.new(0, -0.6, -6.4))
	addTrail(f, head, 0.75, -1.2)
	f.mid = make("Attachment", { Position = Vector3.new(0, 0, -1.2) }, shaft)
end

-- Arme construite d'après ses formes dans le catalogue (Catalog.DISPLAY_WEAPONS)
local function weaponAttachments(f, z0, z1, zMid)
	local h, grip = f.model.RightHand, CFrame.new(0, -0.15, 0)
	local a0 = make("Attachment", { CFrame = grip * CFrame.new(0, 0, z0) }, h)
	local a1 = make("Attachment", { CFrame = grip * CFrame.new(0, 0, z1) }, h)
	f.mid = make("Attachment", { CFrame = grip * CFrame.new(0, 0, zMid) }, h)
	f.trail = make("Trail", {
		Attachment0 = a0, Attachment1 = a1, Lifetime = 0.2, MinLength = 0.05, LightEmission = 1, LightInfluence = 0,
		Color = ColorSequence.new(Color3.new(1, 1, 1), f.color), Transparency = NumberSequence.new(0.15, 1), Enabled = false,
	}, h)
	f.tip = a1
	for _, x in ipairs({ a0, a1, f.mid, f.trail }) do table.insert(f.capture, x) end -- retirés au changement d'arme
end

local function buildFromShapes(f)
	local grip = CFrame.new(0, -0.15, 0)
	for _, s in ipairs(Catalog.DISPLAY_WEAPONS[f.kind] or {}) do
		local host = s[5] == "L" and f.model.LeftHand or f.model.RightHand
		local props = { Name = s[1], Size = s[2] }
		if s[4] == "steel" then
			props.Color, props.Material, props.Reflectance = Color3.fromRGB(205, 210, 220), Enum.Material.Metal, 0.35
		elseif s[4] == "accent" then
			props.Color, props.Material = f.color, Enum.Material.Neon
		else
			props.Color = Catalog.color(s[4])
			props.Material = (s[1] == "Handle" or s[1] == "Shaft") and Enum.Material.Wood or Enum.Material.Metal
		end
		attachPart(f, host, props, grip * Catalog.shapeCFrame(s))
	end
	local t = f.kit.trailZ
	weaponAttachments(f, t[1], t[2], t[3])
end

-- Mains nues : bandages aux couleurs de l'équipe
local function buildFists(f)
	for _, n in ipairs({ "RightHand", "LeftHand" }) do
		local h = f.model[n]
		attachPart(f, h, { Name = "Wrap", Size = h.Size * 1.15, Color = f.color:Lerp(Color3.new(1, 1, 1), 0.35), Material = Enum.Material.Fabric }, CFrame.identity)
	end
	weaponAttachments(f, 0.2, -0.35, 0)
end

local function addCape(f, color)
	local ut = f.model.UpperTorso
	local h = 3.4
	local top = CFrame.new(0, ut.Size.Y / 2 - 0.05, ut.Size.Z / 2 + 0.08)
	local _, w = attachPart(f, ut, { Name = "Cape", Size = Vector3.new(ut.Size.X * 0.95, h, 0.08), Color = color, Material = Enum.Material.Fabric }, top * CFrame.new(0, -h / 2, 0))
	f.cape, f.capeTop, f.capeH = w, top, h
end

local function addArmor(f)
	local m = f.model
	local ut, head = m.UpperTorso, m.Head
	local STEEL = Color3.fromRGB(170, 175, 185)
	local GOLD = Color3.fromRGB(215, 170, 70)
	if f.kind == "sword" then
		attachPart(f, ut, { Name = "Chest", Size = Vector3.new(ut.Size.X * 0.85, ut.Size.Y * 0.7, 0.2), Color = STEEL, Material = Enum.Material.Metal, Reflectance = 0.15 }, CFrame.new(0, 0.05, -ut.Size.Z / 2 - 0.05))
		for _, n in ipairs({ "RightUpperArm", "LeftUpperArm" }) do
			local arm = m[n]
			attachPart(f, arm, { Name = "Pauldron", Size = Vector3.new(arm.Size.X + 0.35, 0.4, arm.Size.Z + 0.35), Color = STEEL, Material = Enum.Material.Metal, Reflectance = 0.15 }, CFrame.new(0, arm.Size.Y / 2 - 0.1, 0))
		end
		attachPart(f, head, { Name = "Headband", Size = Vector3.new(head.Size.X * 1.02, 0.18, head.Size.Z * 1.02), Color = f.color, Material = Enum.Material.Fabric }, CFrame.new(0, head.Size.Y * 0.22, 0))
		addCape(f, f.color:Lerp(Color3.new(0, 0, 0), 0.55))
	else
		local lt = m.LowerTorso
		attachPart(f, lt, { Name = "Sash", Size = Vector3.new(lt.Size.X + 0.1, 0.35, lt.Size.Z + 0.1), Color = f.color, Material = Enum.Material.Fabric }, CFrame.new(0, lt.Size.Y * 0.2, 0))
		local la = m.LeftUpperArm
		attachPart(f, la, { Name = "Pauldron", Size = Vector3.new(la.Size.X + 0.4, 0.45, la.Size.Z + 0.4), Color = GOLD, Material = Enum.Material.Metal, Reflectance = 0.2 }, CFrame.new(0, la.Size.Y / 2 - 0.1, 0))
		attachPart(f, head, { Name = "Mask", Size = Vector3.new(head.Size.X * 0.95, head.Size.Y * 0.35, 0.1), Color = Color3.fromRGB(30, 20, 20), Material = Enum.Material.Fabric }, CFrame.new(0, -head.Size.Y * 0.2, -head.Size.Z / 2 - 0.02))
		attachPart(f, head, { Name = "Bandana", Size = Vector3.new(head.Size.X * 1.03, 0.22, head.Size.Z * 1.03), Color = f.color, Material = Enum.Material.Fabric }, CFrame.new(0, head.Size.Y * 0.25, 0))
		addCape(f, f.color:Lerp(Color3.new(0, 0, 0), 0.55))
	end
end

local function makeHealthBar(f)
	local g = make("BillboardGui", { Name = "HPBar", Size = UDim2.new(5, 0, 1.1, 0), StudsOffset = Vector3.new(0, 2.6, 0), AlwaysOnTop = true, LightInfluence = 0, MaxDistance = 200 }, f.model.Head)
	make("TextLabel", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0.55, 0), Text = f.name, Font = Enum.Font.GothamBlack, TextScaled = true, TextColor3 = f.color, TextStrokeTransparency = 0.2 }, g)
	local back = make("Frame", { Position = UDim2.new(0, 0, 0.62, 0), Size = UDim2.new(1, 0, 0.32, 0), BackgroundColor3 = Color3.fromRGB(20, 20, 24), BorderSizePixel = 0 }, g)
	local fill = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = f.color, BorderSizePixel = 0 }, back)
	table.insert(f.hpFills, fill)
end

-- KITS D'ARMES : une entrée par arme du catalogue (ArenaCatalog.WEAPONS).
-- Nouvelle arme : ses poses (comme SW / SP), sa fonction build (comme buildSword),
-- son clip de parade, puis sa liste d'attaques (voir WEAPON_KITS.x.attacks plus bas).
-- Une arme sans kit utilise celui de l'épée.
-- trailZ = { début de la traînée, pointe, point de parade } le long de l'arme
local WEAPON_KITS = {
	sword   = { poses = SW, build = buildSword, parry = "parrySword" },
	spear   = { poses = SP, build = buildSpear, parry = "parrySpear" },
	axe     = { poses = SW, build = buildFromShapes, parry = "parrySword", trailZ = { -1.5, -3.4, -2.0 } },
	hammer  = { poses = SP, build = buildFromShapes, parry = "parrySpear", trailZ = { -3.2, -5.0, -2.5 } },
	daggers = { poses = SW, build = buildFromShapes, parry = "parrySword", trailZ = { -0.4, -1.9, -0.8 } },
	staff   = { poses = SP, build = buildFromShapes, parry = "parrySpear", trailZ = { -3.5, -5.6, -1.5 } },
	fists   = { poses = FI, build = buildFists },
}

-- Équipe une arme (retire la précédente) : modèle, poses et attaques
local function equip(f, kind)
	if f.weaponParts then
		for _, p in ipairs(f.weaponParts) do p:Destroy() end
	end
	f.weaponParts = {}
	f.capture = f.weaponParts
	f.kind, f.kit = kind, WEAPON_KITS[kind]
	f.P = f.kit.poses
	f.stance = f.P.stance
	f.kit.build(f)
	f.capture = nil
end

local function newFighter(cfg, colors, startPos)
	local desc = Instance.new("HumanoidDescription")
	desc.HeadColor, desc.TorsoColor = colors.skin, colors.torso
	desc.LeftArmColor, desc.RightArmColor = colors.arms, colors.arms
	desc.LeftLegColor, desc.RightLegColor = colors.legs, colors.legs
	desc.HeightScale, desc.WidthScale = colors.height or 1, colors.width or 1

	local ok, model = pcall(function()
		return Players:CreateHumanoidModelFromDescriptionAsync(desc, Enum.HumanoidRigType.R15)
	end)
	if not ok then error("[Arena] Impossible de créer le PNJ : " .. tostring(model)) end
	model.Name = cfg.Name
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("LuaSourceContainer") then
			d:Destroy()
		elseif d:IsA("BasePart") then
			d.CanCollide, d.CanTouch = false, false
		end
	end
	local hum = model:FindFirstChildOfClass("Humanoid")
	hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	hum.BreakJointsOnDeath, hum.RequiresNeck = false, false
	hum:SetStateEnabled(Enum.HumanoidStateType.Dead, false)
	local hrp = model:WaitForChild("HumanoidRootPart")
	hrp.Anchored = true
	model.Parent = FightersFolder

	local kind = WEAPON_KITS[cfg.Weapon] and cfg.Weapon or "sword"
	local f = {
		name = cfg.Name, title = cfg.Title, kind = kind, kit = WEAPON_KITS[kind], color = cfg.Color,
		model = model, hum = hum, hrp = hrp, hp = cfg.MaxHP or CONFIG.MaxHP,
		maxHP = cfg.MaxHP or CONFIG.MaxHP, dmgMul = cfg.DmgMul or 1,
		motors = {}, base = {}, cur = {}, poseFrom = {}, poseTo = {}, pt0 = 0, pdur = 1e-3, pease = Ease.linear,
		posT = newTrack(startPos), yawT = newTrack(0), tiltT = newTrack(0), dropT = newTrack(0),
		jumpH = 0, jumpT0 = 0, jumpDur = 0, walkUntil = 0, gaitPhase = 0, gaitAmt = 0,
		height = hum.HipHeight + hrp.Size.Y / 2, lastP = startPos, flap = 0,
		hpFills = {}, ghostFills = {},
		animator = hum:FindFirstChildOfClass("Animator") or make("Animator", {}, hum), tracks = {},
	}
	for key, info in pairs(JOINTS) do
		local part = model:FindFirstChild(info[1])
		local m = part and part:FindFirstChild(info[2])
		-- AnimationConstraint (rigs R15 actuels, pose appliquée par le client)
		-- ou Motor6D (anciens rigs, pose écrite ici dans C0)
		if m and (m:IsA("AnimationConstraint") or m:IsA("Motor6D")) then
			f.motors[key] = m
			if m:IsA("Motor6D") then f.base[key] = m.C0 end
			f.cur[key], f.poseFrom[key], f.poseTo[key] = I, I, I
		end
	end
	equip(f, kind)
	addArmor(f)
	makeHealthBar(f)
	return f
end

-------------------------------------------------------------------------------
-- MOTEUR D'ANIMATION
-------------------------------------------------------------------------------
local function stopClip(f, fade)
	if f.clip then f.clip.track:Stop(fade or 0.2); f.clip = nil end
end

local function setPose(f, pose, dur, ease, keepClip)
	if f.clip and not keepClip then stopClip(f) end -- une pose reprend la main sur le clip
	local stance = f.stance or {}
	for k in pairs(f.motors) do
		f.poseFrom[k] = f.cur[k] or I
		f.poseTo[k] = pose[k] or stance[k] or I
	end
	f.pt0, f.pdur, f.pease = clock, math.max(dur or 0.2, 1e-3), ease or Ease.inOut
	-- les clients interpolent et appliquent la pose (AnimationConstraint.Transform)
	FXRemote:FireAllClients("pose", f.model, f.poseTo, f.pdur, EASE_NAME[f.pease] or "inOut")
end

local function clampArena(p)
	local lim = CONFIG.ArenaRadius - 3
	local fp = flat(p)
	if fp.Magnitude > lim then fp = fp.Unit * lim end
	if DUEL then return Vector3.new(fp.X, CONFIG.FloorY, 0) end -- duel : tout se passe sur une ligne
	return Vector3.new(fp.X, CONFIG.FloorY, fp.Z)
end

local function moveTo(f, target, dur, ease, walk)
	trackSet(f.posT, clampArena(target), dur, ease or Ease.inOut)
	if walk then f.walkUntil = clock + dur end
end
local function dirTo(f) return unit(flat(f.opp.posT.v - f.posT.v)) end
local function lunge(f, dist, dur, ease, walk) moveTo(f, f.posT.v + dirTo(f) * dist, dur, ease or Ease.out, walk) end
local function strafe(f, dist, dur, ease) moveTo(f, f.posT.v + dirTo(f):Cross(Vector3.yAxis) * dist, dur, ease or Ease.out, true) end
local function jump(f, h, dur) f.jumpH, f.jumpT0, f.jumpDur = h, clock, dur end
local function spin(f, turns, dur, ease)
	trackSet(f.yawT, math.pi * 2 * turns, dur, ease or Ease.inOut)
	task.spawn(function()
		waitT(dur)
		f.yawT.from, f.yawT.to, f.yawT.v = 0, 0, 0
	end)
end
local function trail(f, on) if f.trail then f.trail.Enabled = on end end

local function loadClip(f, name)
	local c = CLIPS[name]
	if f.tracks[name] == nil then
		local anim = Instance.new("Animation")
		anim.AnimationId = c.id
		local ok, t = pcall(function() return f.animator:LoadAnimation(anim) end)
		if ok then
			t.Priority, t.Looped = Enum.AnimationPriority.Action, false
		else
			warn("[Arena] clip indisponible : " .. name .. " — " .. tostring(t))
		end
		f.tracks[name] = ok and t or false
	end
	return f.tracks[name]
end

-- Joue un passage de clip. Renvoie sa durée (temps de jeu) et sa config, ou nil.
local function playClip(f, name)
	local c = USE_CLIPS and CLIPS[name]
	local track = c and f.animator and loadClip(f, name)
	if not track or track.Length == 0 then return nil end -- pas (encore) chargé : poses procédurales
	stopClip(f, 0.05)
	setPose(f, c.fix and with(NEUTRAL, c.fix) or NEUTRAL, 0.08, Ease.out, true)
	track:Play(0.08, 1, c.speed * timeScale * CONFIG.GameSpeed)
	track.TimePosition = c.from
	local dur = (c.to - c.from) / c.speed
	f.clip = { track = track, speed = c.speed, endT = clock + dur }
	return dur, c
end

local function updateFighter(f, dt)
	trackUpdate(f.posT); trackUpdate(f.yawT); trackUpdate(f.tiltT); trackUpdate(f.dropT)

	-- cycle de marche (couche additive sur les jambes)
	-- clip en cours : suit le ralenti, puis rend la main à la garde
	if f.clip then
		f.clip.track:AdjustSpeed(f.clip.speed * timeScale * CONFIG.GameSpeed)
		if clock >= f.clip.endT then setPose(f, f.stance, 0.25) end
	end
	local walking = clock < f.walkUntil and not f.clip
	if walking ~= f.walkSent then f.walkSent = walking; f.model:SetAttribute("Walk", walking) end
	f.gaitAmt += ((walking and 1 or 0) - f.gaitAmt) * math.min(1, dt * 10)
	f.gaitPhase += dt * 11
	local s, c = sin(f.gaitPhase) * f.gaitAmt, cos(f.gaitPhase) * f.gaitAmt
	local gait = f.gaitAmt > 0.01 and {
		RH = R(s * 28, 0, 0), LH = R(-s * 28, 0, 0),
		RK = R(-math.max(0, c) * 35, 0, 0), LK = R(-math.max(0, -c) * 35, 0, 0),
		Root = CFrame.new(0, math.abs(c) * 0.12, 0),
	} or nil

	-- pose
	local a = f.pease(clamp((clock - f.pt0) / f.pdur, 0, 1))
	for k, m in pairs(f.motors) do
		local cur = f.poseFrom[k]:Lerp(f.poseTo[k], a)
		f.cur[k] = cur
		local g = gait and gait[k]
		if f.base[k] then m.C0 = g and f.base[k] * cur * g or f.base[k] * cur end -- Motor6D seulement
	end

	-- position / orientation
	local p = f.posT.v
	local jy = 0
	if f.jumpDur > 0 then
		local ja = (clock - f.jumpT0) / f.jumpDur
		if ja >= 1 then f.jumpDur = 0 else jy = f.jumpH * 4 * ja * (1 - ja) end
	end
	local o = f.lockLook or f.opp.posT.v
	local look = Vector3.new(o.X, p.Y, o.Z)
	if (look - p).Magnitude < 0.05 then look = p + Vector3.new(0, 0, -1) end
	f.hrp.CFrame = CFrame.lookAt(p, look) * CFrame.new(0, f.height + jy + f.dropT.v, 0)
		* CFrame.Angles(0, f.yawT.v, 0) * CFrame.Angles(f.tiltT.v, 0, 0)

	-- cape
	if f.cape and dt > 0 then
		local speed = (p - f.lastP).Magnitude / dt + math.abs(jy) * 2
		f.flap += (math.min(speed * 3, 55) - f.flap) * math.min(1, dt * 6)
		f.cape.C0 = f.capeTop * CFrame.Angles(-rad(8 + 5 * sin(clock * 6 + f.hp) + f.flap), 0, 0) * CFrame.new(0, -f.capeH / 2, 0)
	end
	f.lastP = p
end

RunService.Heartbeat:Connect(function(dt)
	local sdt = dt * timeScale * CONFIG.GameSpeed
	if FXRemote:GetAttribute("TimeScale") ~= timeScale * CONFIG.GameSpeed then
		FXRemote:SetAttribute("TimeScale", timeScale * CONFIG.GameSpeed) -- ralenti côté clients
	end
	clock += sdt
	for _, f in ipairs(fighters) do updateFighter(f, sdt) end
end)

-------------------------------------------------------------------------------
-- HUD (mode Play)
-------------------------------------------------------------------------------
local hudAnnounce = {}

local function refreshHP(f)
	local r = clamp(f.hp / f.maxHP, 0, 1)
	for _, fill in ipairs(f.hpFills) do
		if fill.Parent then fill.Size = UDim2.new(r, 0, 1, 0) end
	end
	for _, gh in ipairs(f.ghostFills) do
		if gh.Parent then
			TweenService:Create(gh, TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, 0, false, 0.35), { Size = UDim2.new(r, 0, 1, 0) }):Play()
		end
	end
end

local function makeHUD(player)
	local pg = player:WaitForChild("PlayerGui")
	local oldGui = pg:FindFirstChild("ArenaHUD")
	if oldGui then oldGui:Destroy() end
	for i = #hudAnnounce, 1, -1 do
		if not hudAnnounce[i].Parent then table.remove(hudAnnounce, i) end
	end
	local sg = make("ScreenGui", { Name = "ArenaHUD", ResetOnSpawn = false, IgnoreGuiInset = true }, pg)
	for i, f in ipairs(fighters) do
		local left = i == 1
		local anchorX = left and 0 or 1
		local holder = make("Frame", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(anchorX, 0), Position = UDim2.new(left and 0.03 or 0.97, 0, 0, 24), Size = UDim2.new(0.4, 0, 0, 64) }, sg)
		make("TextLabel", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 28), Text = f.name .. "  ·  " .. f.title, Font = Enum.Font.GothamBlack, TextSize = 24,
			TextColor3 = Color3.new(1, 1, 1), TextStrokeTransparency = 0.3, TextXAlignment = left and Enum.TextXAlignment.Left or Enum.TextXAlignment.Right }, holder)
		local back = make("Frame", { Position = UDim2.new(0, 0, 0, 32), Size = UDim2.new(1, 0, 0, 22), BackgroundColor3 = Color3.fromRGB(15, 15, 20), BorderSizePixel = 0 }, holder)
		make("UIStroke", { Color = f.color, Thickness = 2 }, back)
		local r = clamp(f.hp / f.maxHP, 0, 1)
		local ghost = make("Frame", { AnchorPoint = Vector2.new(anchorX, 0), Position = UDim2.new(anchorX, 0, 0, 0), Size = UDim2.new(r, 0, 1, 0), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0 }, back)
		local fill = make("Frame", { AnchorPoint = Vector2.new(anchorX, 0), Position = UDim2.new(anchorX, 0, 0, 0), Size = UDim2.new(r, 0, 1, 0), BackgroundColor3 = f.color, BorderSizePixel = 0 }, back)
		make("UIGradient", { Color = ColorSequence.new(f.color:Lerp(Color3.new(1, 1, 1), 0.35), f.color), Rotation = 90 }, fill)
		table.insert(f.hpFills, fill)
		table.insert(f.ghostFills, ghost)
	end
	make("TextLabel", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 30), Size = UDim2.new(0, 80, 0, 40), Text = "VS",
		Font = Enum.Font.GothamBlack, TextSize = 36, TextColor3 = Color3.fromRGB(255, 200, 80), TextStrokeTransparency = 0 }, sg)
	local ann = make("TextLabel", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0.36, 0), Size = UDim2.new(0.8, 0, 0, 90),
		Text = "", Font = Enum.Font.GothamBlack, TextScaled = true, TextColor3 = Color3.new(1, 1, 1), TextTransparency = 1, TextStrokeTransparency = 1 }, sg)
	table.insert(hudAnnounce, ann)
	make("TextLabel", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -12), Size = UDim2.new(0, 400, 0, 22),
		Text = "[C]  Caméra cinématique      [V]  Vitesse x1 / x2", Font = Enum.Font.GothamBold, TextSize = 16, TextColor3 = Color3.fromRGB(220, 220, 220), TextStrokeTransparency = 0.5 }, sg)
end

local function announce(text, color, dur)
	local labels = { arenaTitle }
	for _, l in ipairs(hudAnnounce) do table.insert(labels, l) end
	for _, l in ipairs(labels) do
		if l and l.Parent then
			l.Text, l.TextColor3 = text, color or Color3.new(1, 1, 1)
			l.TextTransparency, l.TextStrokeTransparency = 0, 0
			TweenService:Create(l, TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, dur or 1.5), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
		end
	end
end

-------------------------------------------------------------------------------
-- CHORÉGRAPHIE
-------------------------------------------------------------------------------
local function damage(d, dmg, pos)
	d.hp = math.max(0, d.hp - dmg)
	refreshHP(d)
	hitFX(pos, d.opp.color)
	popText(pos + Vector3.new(0, 1.5, 0), "-" .. dmg, Color3.fromRGB(255, 230, 90), dmg >= 15 and 1.3 or 1)
	sfx(SND.Slash, pos, 1.2, 0.75)
end

-- Réaction du défenseur juste avant l'impact
local function anticip(a, d, outcome, height, lethal)
	if lethal then slowmo(true) end
	if outcome == "block" then
		if not playClip(d, d.kit.parry) then
			setPose(d, height == "high" and d.P.blockHigh or d.P.block, 0.1, Ease.out)
		end
	elseif outcome == "dodge" then
		if DUEL or random() < 0.55 then -- en duel, pas d'esquive latérale (vue de côté)
			setPose(d, GEN.dodge, 0.12, Ease.out); lunge(d, -4.5, 0.32, Ease.out); jump(d, 0.8, 0.32)
		else
			setPose(d, GEN.side, 0.12, Ease.out); strafe(d, (random() < 0.5 and -1 or 1) * 4.5, 0.3); jump(d, 0.6, 0.3)
		end
	elseif outcome == "jump" then
		setPose(d, GEN.tuck, 0.1, Ease.out); jump(d, 5.5, 0.62)
	end
end

local function impact(a, d, outcome, dmg, opts)
	opts = opts or {}
	if outcome == "block" then
		local p = d.mid.WorldPosition:Lerp(a.tip.WorldPosition, 0.5)
		sparks(p, opts.big)
		sfx(SND.Clash, p, 1.3, 1.1 + random() * 0.3)
		lunge(d, -(opts.push or 1.4) * 0.7, 0.2, Ease.out)
		camFX("shake", opts.big and 0.8 or 0.35)
	elseif outcome == "hit" then
		damage(d, dmg, d.model.UpperTorso.Position)
		setPose(d, GEN.hit, 0.08, Ease.out)
		lunge(d, -(opts.push or 3), 0.3, Ease.out)
		camFX("shake", 0.7)
	else
		sfx(SND.Lunge, d.hrp.Position, 0.6, 1.3)
	end
end

local function approach(a, d, range)
	local delta = flat(d.posT.v - a.posT.v).Magnitude - range
	if math.abs(delta) > 0.6 then
		local t = DUEL and clamp(math.abs(delta) / CONFIG.Duel.RunSpeed, 0.15, 0.75)
			or clamp(math.abs(delta) / 14, 0.18, 0.7)
		if DUEL and delta > 0 then
			-- course penchée vers l'adversaire
			setPose(a, with(a.stance, { Root = P(0, -0.45, 0, 0, -15, 0), Waist = R(-22, 10, 0) }), 0.12, Ease.out)
		end
		lunge(a, delta, t, Ease.inOut, true)
		waitT(t * 0.85)
	end
end

-- Attaque sautée commune (épée et lance)
local function leapAttack(a, d, o, dmg, lethal, windPose, hitPose)
	approach(a, d, 11)
	setPose(a, GEN.crouch, 0.15, Ease.out); waitT(0.15)
	local dist = flat(d.posT.v - a.posT.v).Magnitude
	setPose(a, windPose, 0.25, Ease.out)
	jump(a, 7, 0.7); lunge(a, dist - 4.5, 0.7, Ease.inOut)
	sfx(SND.Lunge, a.hrp.Position, 1, 0.7)
	waitT(0.45); anticip(a, d, o, "high", lethal); waitT(0.15)
	trail(a, true); setPose(a, hitPose, 0.1, Ease.inn); waitT(0.1)
	shockwave(a.posT.v + dirTo(a) * 2, a.color)
	impact(a, d, o, dmg, { push = 3.5, big = true })
	waitT(0.4); trail(a, false)
end

local SWORD_ATTACKS = {
	{ name = "Taille horizontale", outcomes = { "block", "dodge", "hit" }, run = function(a, d, o, dmg, lethal)
		approach(a, d, 6.5)
		setPose(a, SW.slashH_wind, 0.26, Ease.out); waitT(0.2)
		anticip(a, d, o, "mid", lethal); waitT(0.08)
		trail(a, true); sfx(SND.Slash, a.hrp.Position, 1, 1)
		setPose(a, SW.slashH_hit, 0.13, Ease.out); lunge(a, 2.2, 0.15)
		waitT(0.08); impact(a, d, o, dmg)
		waitT(0.3); trail(a, false)
	end },
	{ name = "Frappe verticale", outcomes = { "block", "dodge", "hit" }, run = function(a, d, o, dmg, lethal)
		approach(a, d, 6)
		setPose(a, SW.over_wind, 0.3, Ease.out); waitT(0.25)
		anticip(a, d, o, "high", lethal); waitT(0.06)
		trail(a, true); sfx(SND.Slash, a.hrp.Position, 1, 0.85)
		setPose(a, SW.over_hit, 0.12, Ease.inn); lunge(a, 2, 0.14)
		waitT(0.1); impact(a, d, o, dmg, { push = 1.8 })
		waitT(0.35); trail(a, false)
	end },
	{ name = "Estoc", outcomes = { "block", "dodge", "hit" }, run = function(a, d, o, dmg, lethal)
		approach(a, d, 7.5)
		local dur, c = playClip(a, "lunge")
		if dur then
			-- estoc fendu (clip) : on cale les effets sur l'extension du bras
			local toHit = (c.hit - c.from) / c.speed
			waitT(toHit - 0.2)
			anticip(a, d, o, "mid", lethal)
			trail(a, true); sfx(SND.Lunge, a.hrp.Position, 1, 1)
			lunge(a, 3.5, 0.2, Ease.out)
			waitT(0.2); impact(a, d, o, dmg, { push = 2.5 })
			waitT(0.35); trail(a, false)
			waitT(math.max(0, dur - toHit - 0.35)) -- laisse jouer le retour en garde
			return
		end
		setPose(a, SW.thrust_wind, 0.25, Ease.out); waitT(0.22)
		anticip(a, d, o, "mid", lethal); waitT(0.05)
		trail(a, true); sfx(SND.Lunge, a.hrp.Position, 1, 1)
		setPose(a, SW.thrust_hit, 0.1, Ease.out); lunge(a, 3.5, 0.14, Ease.out)
		waitT(0.09); impact(a, d, o, dmg, { push = 2.5 })
		waitT(0.35); trail(a, false)
	end },
	{ name = "Tourbillon", outcomes = { "block", "dodge", "hit" }, run = function(a, d, o, dmg, lethal)
		approach(a, d, 6.5)
		setPose(a, SW.spin_wind, 0.2, Ease.out); waitT(0.18)
		trail(a, true); setPose(a, SW.spin, 0.12, Ease.out); spin(a, 1, 0.42, Ease.inOut); lunge(a, 2.5, 0.42)
		sfx(SND.Slash, a.hrp.Position, 1, 1.1)
		waitT(0.2); anticip(a, d, o, "mid", lethal); waitT(0.14)
		impact(a, d, o, dmg, { push = 3, big = true })
		waitT(0.25); trail(a, false)
	end },
	{ name = "Saut fracassant", big = true, outcomes = { "block", "dodge", "hit" }, run = function(a, d, o, dmg, lethal)
		leapAttack(a, d, o, dmg, lethal, SW.over_wind, SW.over_hit)
	end },
	{ name = "Combo triple", outcomes = { "block", "dodge", "hit" }, run = function(a, d, o, dmg, lethal)
		approach(a, d, 6.5)
		trail(a, true)
		setPose(a, SW.slashH_wind, 0.2, Ease.out); waitT(0.16)
		anticip(a, d, "block", "mid"); setPose(a, SW.slashH_hit, 0.1, Ease.out); lunge(a, 1.5, 0.12)
		sfx(SND.Slash, a.hrp.Position, 1, 1.1); waitT(0.08); impact(a, d, "block", 0)
		setPose(a, SW.over_wind, 0.18, Ease.out); waitT(0.15)
		anticip(a, d, "block", "high"); setPose(a, SW.over_hit, 0.1, Ease.inn); lunge(a, 1.5, 0.12)
		sfx(SND.Slash, a.hrp.Position, 1, 0.95); waitT(0.08); impact(a, d, "block", 0)
		setPose(a, SW.thrust_wind, 0.16, Ease.out); waitT(0.14)
		anticip(a, d, o, "mid", lethal); setPose(a, SW.thrust_hit, 0.09, Ease.out); lunge(a, 3, 0.12)
		sfx(SND.Lunge, a.hrp.Position, 1, 1); waitT(0.08); impact(a, d, o, dmg, { push = 3, big = true })
		waitT(0.35); trail(a, false)
	end },
}

local SPEAR_ATTACKS = {
	{ name = "Estoc", outcomes = { "block", "dodge", "hit" }, run = function(a, d, o, dmg, lethal)
		approach(a, d, 8.5)
		setPose(a, SP.thrust_wind, 0.25, Ease.out); waitT(0.22)
		anticip(a, d, o, "mid", lethal); waitT(0.05)
		trail(a, true); sfx(SND.Lunge, a.hrp.Position, 1, 0.9)
		setPose(a, SP.thrust_hit, 0.1, Ease.out); lunge(a, 4, 0.14, Ease.out)
		waitT(0.1); impact(a, d, o, dmg, { push = 2.6 })
		waitT(0.3); trail(a, false)
	end },
	{ name = "Triple estoc", outcomes = { "block", "dodge", "hit" }, run = function(a, d, o, dmg, lethal)
		approach(a, d, 8)
		trail(a, true)
		for i = 1, 3 do
			local last = i == 3
			local oo = last and o or (o == "dodge" and "dodge" or "block")
			setPose(a, SP.thrust_wind, 0.14, Ease.out); waitT(0.12)
			anticip(a, d, oo, "mid", last and lethal); waitT(0.03)
			sfx(SND.Lunge, a.hrp.Position, 0.9, 1 + i * 0.08)
			setPose(a, SP.thrust_hit, 0.07, Ease.out); lunge(a, 1.6, 0.09)
			waitT(0.07); impact(a, d, oo, last and dmg or 0, { push = last and 2.5 or 0.9, big = last })
		end
		waitT(0.3); trail(a, false)
	end },
	{ name = "Balayage", outcomes = { "jump", "hit" }, run = function(a, d, o, dmg, lethal)
		approach(a, d, 7)
		setPose(a, SP.sweep, 0.2, Ease.out); waitT(0.18)
		trail(a, true); spin(a, 1, 0.5, Ease.inOut); sfx(SND.Slash, a.hrp.Position, 1, 0.8)
		waitT(0.12); anticip(a, d, o, "low", lethal); waitT(0.16)
		impact(a, d, o, dmg, { push = 2 })
		if o == "jump" then
			waitT(0.3); setPose(d, GEN.land, 0.1, Ease.out); burst(d.posT.v + Vector3.new(0, 0.5, 0), Color3.fromRGB(150, 125, 100), 15, 10, 1, 0.8, -2, false, false)
			waitT(0.15)
		end
		waitT(0.25); trail(a, false)
	end },
	{ name = "Chute céleste", big = true, outcomes = { "block", "dodge", "hit" }, run = function(a, d, o, dmg, lethal)
		leapAttack(a, d, o, dmg, lethal, SP.smash_wind, SP.smash_hit)
	end },
	{ name = "Moulinet", outcomes = { "block", "dodge", "hit" }, run = function(a, d, o, dmg, lethal)
		approach(a, d, 8.5)
		trail(a, true); setPose(a, SP.twirl, 0.18, Ease.out); spin(a, 2, 0.8, Ease.inOut)
		sfx(SND.Slash, a.hrp.Position, 0.8, 1.2)
		waitT(0.8)
		setPose(a, SP.thrust_wind, 0.1, Ease.out); waitT(0.08)
		anticip(a, d, o, "mid", lethal); waitT(0.04)
		sfx(SND.Lunge, a.hrp.Position, 1, 0.9)
		setPose(a, SP.thrust_hit, 0.09, Ease.out); lunge(a, 4, 0.13, Ease.out)
		waitT(0.09); impact(a, d, o, dmg, { push = 3, big = true })
		waitT(0.3); trail(a, false)
	end },
}

-- Attaques génériques (réutilisées par les nouvelles armes) ; les poses sont
-- cherchées dans les poses de l'arme de l'attaquant (a.P[clé])
local function landing(d)
	waitT(0.3); setPose(d, GEN.land, 0.1, Ease.out)
	burst(d.posT.v + Vector3.new(0, 0.5, 0), Color3.fromRGB(150, 125, 100), 15, 10, 1, 0.8, -2, false, false)
	waitT(0.15)
end

local function basicAttack(name, range, windKey, hitKey, o)
	o = o or {}
	return { name = name, big = o.big, outcomes = o.outcomes or { "block", "dodge", "hit" }, run = function(a, d, oc, dmg, lethal)
		approach(a, d, range)
		local wind = o.wind or 0.25
		setPose(a, a.P[windKey], wind, Ease.out); waitT(wind * 0.85)
		if o.spin then trail(a, true); spin(a, o.spin, 0.45, Ease.inOut); waitT(0.22) end
		anticip(a, d, oc, o.height or "mid", lethal); waitT(0.06)
		trail(a, true); sfx(o.sound or SND.Slash, a.hrp.Position, 1, o.pitch or 1)
		setPose(a, a.P[hitKey], o.hit or 0.12, o.ease or Ease.out); lunge(a, o.step or 2, 0.14)
		waitT(0.09); impact(a, d, oc, dmg, { push = o.push or 2.2, big = o.big })
		if o.shock and oc ~= "dodge" then shockwave(a.posT.v + dirTo(a) * 2.5, a.color); camFX("shake", 0.9) end
		if oc == "jump" then landing(d) end
		waitT(0.3); trail(a, false)
	end }
end

-- Enchaînement : seuls le dernier coup compte (les précédents sont parés/esquivés)
local function comboAttack(name, range, steps, o)
	o = o or {}
	return { name = name, big = o.big, outcomes = { "block", "dodge", "hit" }, run = function(a, d, oc, dmg, lethal)
		approach(a, d, range)
		trail(a, true)
		for i, s in ipairs(steps) do
			local last = i == #steps
			local oo = last and oc or (oc == "dodge" and "dodge" or "block")
			setPose(a, a.P[s[1]], o.wind or 0.15, Ease.out); waitT((o.wind or 0.15) * 0.8)
			anticip(a, d, oo, s[3] or "mid", last and lethal); waitT(0.03)
			sfx(o.sound or SND.Slash, a.hrp.Position, 0.9, 1 + i * 0.07)
			setPose(a, a.P[s[2]], 0.08, Ease.out); lunge(a, o.step or 1.4, 0.1)
			waitT(0.07); impact(a, d, oo, last and dmg or 0, { push = last and 2.6 or 0.8, big = last })
		end
		waitT(0.3); trail(a, false)
	end }
end

local function leap(name, windKey, hitKey)
	return { name = name, big = true, outcomes = { "block", "dodge", "hit" }, run = function(a, d, o, dmg, lethal)
		leapAttack(a, d, o, dmg, lethal, a.P[windKey], a.P[hitKey])
	end }
end

local function renamed(list, names)
	local out = {}
	for i, atk in ipairs(list) do out[i] = { name = names[i] or atk.name, big = atk.big, outcomes = atk.outcomes, run = atk.run } end
	return out
end

local AXE_ATTACKS = {
	basicAttack("Coup de hache", 6, "over_wind", "over_hit", { height = "high", wind = 0.34, push = 2.6, pitch = 0.8, ease = Ease.inn }),
	basicAttack("Taille large", 6.5, "slashH_wind", "slashH_hit", { pitch = 0.9, push = 2.4 }),
	basicAttack("Fendoir tournoyant", 6.5, "spin_wind", "spin", { spin = 1, big = true, push = 3.2 }),
	comboAttack("Double taille", 6.5, { { "slashH_wind", "slashH_hit" }, { "over_wind", "over_hit", "high" } }, { wind = 0.2 }),
	leap("Fracas", "over_wind", "over_hit"),
}

local HAMMER_ATTACKS = {
	basicAttack("Écrasement", 7, "smash_wind", "smash_hit", { height = "high", wind = 0.42, push = 3, pitch = 0.65, ease = Ease.inn, shock = true }),
	basicAttack("Balayage lourd", 7, "thrust_wind", "sweep", { spin = 1, height = "low", outcomes = { "jump", "hit" }, pitch = 0.7, push = 2.5 }),
	basicAttack("Coup de manche", 8, "thrust_wind", "thrust_hit", { sound = SND.Lunge, pitch = 0.8, step = 3 }),
	leap("Séisme", "smash_wind", "smash_hit"),
}

local DAGGER_ATTACKS = {
	comboAttack("Rafale", 6, { { "thrust_wind", "thrust_hit" }, { "slashH_wind", "slashH_hit" }, { "thrust_wind", "thrust_hit" }, { "slashH_wind", "slashH_hit" } },
		{ wind = 0.12, step = 1.1, sound = SND.Lunge }),
	basicAttack("Taille croisée", 6, "slashH_wind", "slashH_hit", { wind = 0.18, hit = 0.09, pitch = 1.25 }),
	basicAttack("Estoc éclair", 7, "thrust_wind", "thrust_hit", { sound = SND.Lunge, wind = 0.16, step = 3.5, pitch = 1.2 }),
	basicAttack("Tourbillon de lames", 6.5, "spin_wind", "spin", { spin = 2, big = true, pitch = 1.2 }),
	leap("Bond de l'ombre", "over_wind", "over_hit"),
}

local STAFF_ATTACKS = renamed(SPEAR_ATTACKS, { "Coup droit", "Triple frappe", "Balayage", "Bond du moine", "Moulinet" })

local FIST_ATTACKS = {
	comboAttack("Une-deux", 4.5, { { "jab_wind", "jab" }, { "cross_wind", "cross" } }, { wind = 0.12, step = 1, sound = SND.Lunge }),
	basicAttack("Direct du droit", 4.5, "cross_wind", "cross", { sound = SND.Lunge, step = 2.2, push = 2.6 }),
	basicAttack("Uppercut", 4, "upper_wind", "upper", { wind = 0.22, push = 3, pitch = 0.9 }),
	basicAttack("Coup de pied", 5.5, "kick_wind", "kick", { wind = 0.2, push = 3, pitch = 1.1 }),
	basicAttack("Coup de pied retourné", 5.5, "kick_wind", "kick", { spin = 1, big = true, push = 3.5 }),
	basicAttack("Balayette", 5, "sweep", "sweep", { spin = 1, height = "low", outcomes = { "jump", "hit" }, push = 1.8 }),
	leap("Genou volant", "kick_wind", "kick"),
}

-- Choc des armes : corps-à-corps bloqué
local function clash(A, B)
	if CONFIG.ShowMoveNames then popText(flat((A.posT.v + B.posT.v) / 2) + Vector3.new(0, CONFIG.FloorY + 8, 0), "CHOC !", Color3.fromRGB(255, 200, 80), 1.6, 1.2) end
	local mid = (A.posT.v + B.posT.v) / 2
	setPose(A, A.P.over_wind or A.P.smash_wind, 0.25, Ease.out)
	setPose(B, B.P.smash_wind or B.P.over_wind, 0.25, Ease.out)
	waitT(0.2)
	trail(A, true); trail(B, true)
	moveTo(A, mid - dirTo(A) * 2.3, 0.35, Ease.inn, true)
	moveTo(B, mid - dirTo(B) * 2.3, 0.35, Ease.inn, true)
	waitT(0.3)
	setPose(A, A.P.lock, 0.08, Ease.out); setPose(B, B.P.lock, 0.08, Ease.out)
	waitT(0.08)
	local p = (A.mid.WorldPosition + B.mid.WorldPosition) / 2
	sparks(p, true); shockwave(mid, Color3.fromRGB(255, 190, 90)); sfx(SND.Clash, p, 1.6, 0.8)
	-- lutte
	for i = 1, 8 do
		local push = (i % 2 == 0) and 0.35 or -0.35
		lunge(A, push, 0.12, Ease.inOut); lunge(B, -push, 0.12, Ease.inOut)
		sparks((A.mid.WorldPosition + B.mid.WorldPosition) / 2 + Vector3.new(random() - 0.5, random() - 0.5, random() - 0.5) * 0.6, false)
		camFX("shake", 0.25)
		waitT(0.15)
	end
	-- séparation
	sparks((A.mid.WorldPosition + B.mid.WorldPosition) / 2, true); sfx(SND.Clash, p, 1.5, 1.2); camFX("shake", 1)
	setPose(A, GEN.dodge, 0.12, Ease.out); setPose(B, GEN.dodge, 0.12, Ease.out)
	lunge(A, -6, 0.45, Ease.out); lunge(B, -6, 0.45, Ease.out); jump(A, 1.2, 0.45); jump(B, 1.2, 0.45)
	waitT(0.5)
	trail(A, false); trail(B, false)
	setPose(A, A.stance, 0.35); setPose(B, B.stance, 0.35)
	waitT(0.35)
end

-- Tourner l'un autour de l'autre
local function circle(dur)
	local a, b = fighters[1], fighters[2]
	local mid = (a.posT.v + b.posT.v) / 2
	local newMid = mid:Lerp(Vector3.new(0, CONFIG.FloorY, 0), 0.35)
	local ang = rad(random(35, 75)) * (random() < 0.5 and -1 or 1)
	local dist = random(85, 115) / 10
	local nd = CFrame.Angles(0, ang, 0) * unit(flat(a.posT.v - b.posT.v))
	moveTo(a, newMid + nd * dist / 2, dur, Ease.inOut, true)
	moveTo(b, newMid - nd * dist / 2, dur, Ease.inOut, true)
	waitT(dur)
end

local function chooseOutcome(atk, d)
	-- l'Agilité du défenseur augmente ses chances de parer / esquiver / sauter
	local function weight(o)
		local w = CONFIG.OutcomeWeights[o] or 50
		if o ~= "hit" and d and d.evade then w *= d.evade end
		return w
	end
	local total = 0
	for _, o in ipairs(atk.outcomes) do total += weight(o) end
	local r = random() * total
	for _, o in ipairs(atk.outcomes) do
		r -= weight(o)
		if r <= 0 then return o end
	end
	return atk.outcomes[#atk.outcomes]
end

WEAPON_KITS.sword.attacks = SWORD_ATTACKS
WEAPON_KITS.spear.attacks = SPEAR_ATTACKS
WEAPON_KITS.axe.attacks = AXE_ATTACKS
WEAPON_KITS.hammer.attacks = HAMMER_ATTACKS
WEAPON_KITS.daggers.attacks = DAGGER_ATTACKS
WEAPON_KITS.staff.attacks = STAFF_ATTACKS
WEAPON_KITS.fists.attacks = FIST_ATTACKS

local function placeFighters(A, B)
	for _, f in ipairs({ A, B }) do
		f.hp, f.dead, f.lockLook = f.maxHP, false, nil
		f.yawT, f.tiltT, f.dropT = newTrack(0), newTrack(0), newTrack(0)
		f.jumpDur = 0
		refreshHP(f)
	end
	local hx = DUEL and CONFIG.Duel.HomeX or 14
	A.home, B.home = Vector3.new(-hx, CONFIG.FloorY, 0), Vector3.new(hx, CONFIG.FloorY, 0)
	A.posT, B.posT = newTrack(A.home), newTrack(B.home)
end

-- Duel : chacun retourne à son camp (en reculant, face à l'adversaire)
local function returnHome(A, B)
	local t = CONFIG.Duel.ReturnTime
	for _, f in ipairs({ A, B }) do
		if flat(f.posT.v - f.home).Magnitude > 0.5 then moveTo(f, f.home, t, Ease.inOut, true) end
	end
	waitT(t)
end

local function intro(A, B)
	placeFighters(A, B)
	setPose(A, GEN.relaxed, 0.4); setPose(B, GEN.relaxed, 0.4)
	if arenaInfo then
		announce(arenaInfo.icon .. "  " .. arenaInfo.label, Color3.fromRGB(215, 235, 255), 1.1)
		waitT(1.6)
	else
		waitT(0.6)
	end
	announce(A.name .. "  VS  " .. B.name, Color3.fromRGB(255, 210, 120), 2)
	waitT(1.6)
	-- chacun montre son arme
	for _, f in ipairs({ A, B }) do
		if f.P.twirl then -- fait tournoyer son arme (lance)
			setPose(f, f.P.twirl, 0.25); trail(f, true); spin(f, 2, 0.9, Ease.inOut); sfx(SND.Slash, f.hrp.Position, 1, 0.8)
			waitT(1)
			trail(f, false); setPose(f, f.stance, 0.35, Ease.back)
			waitT(0.5)
		else -- lève son arme
			setPose(f, f.P.victory, 0.4, Ease.back); sfx(SND.Clash, f.hrp.Position, 1, 0.9)
			flash(f.tip.WorldPosition, f.color, 8, 18, 0.8)
			waitT(0.9)
			setPose(f, f.stance, 0.4)
			waitT(0.2)
		end
	end
	for _, n in ipairs({ "3", "2", "1" }) do announce(n, Color3.new(1, 1, 1), 0.35); waitT(0.6) end
	announce("COMBAT !", Color3.fromRGB(255, 90, 60), 1)
	lunge(A, 4, 0.6, Ease.inOut, true); lunge(B, 4, 0.6, Ease.inOut, true)
	waitT(0.6)
end

local function finale(winner, loser)
	loser.dead = true
	loser.lockLook = winner.posT.v
	waitT(0.35)
	print(("[Arena] %s l'emporte en %.1f s de combat"):format(winner.name, os.clock() - (fightStart or os.clock())))
	-- sortie du ralenti progressive
	task.spawn(function()
		for i = 1, 20 do timeScale = 0.22 + 0.78 * i / 20; task.wait(0.05) end
		slowmo(false)
	end)
	setPose(loser, GEN.kneel, 0.5, Ease.out)
	sfx(SND.Death, loser.hrp.Position, 1, 1)
	setPose(winner, winner.stance, 0.5)
	waitT(1.2)
	setPose(loser, GEN.lying, 0.7, Ease.inn)
	trackSet(loser.tiltT, rad(86), 0.7, Ease.inn)
	trackSet(loser.dropT, -(loser.height - 0.6), 0.7, Ease.inn)
	waitT(0.7)
	burst(loser.posT.v + Vector3.new(0, 0.5, 0), Color3.fromRGB(150, 125, 100), 30, 14, 1.4, 1, -2, false, false)
	camFX("shake", 0.8)
	waitT(0.6)
	-- victoire
	lunge(winner, -2.5, 0.6, Ease.out, true)
	waitT(0.5)
	setPose(winner, winner.P.victory, 0.5, Ease.back)
	announce("🏆  " .. winner.name .. " L'EMPORTE !", winner.color, CONFIG.RestartDelay - 2)
	for i = 1, 5 do
		local p = winner.hrp.Position + Vector3.new((random() - 0.5) * 10, 8 + random() * 5, (random() - 0.5) * 10)
		burst(p, winner.color, 60, 35, 0.4, 1.2, 15, true)
		flash(p, winner.color, 8, 30, 0.6)
		waitT(0.35)
	end
	waitT(CONFIG.RestartDelay - 1.75)
end

local HEAL_COLOR = Color3.fromRGB(110, 255, 140)
local function heal(f, amount, label)
	amount = math.min(amount, f.maxHP - f.hp)
	if amount <= 0 then return end
	f.hp += amount
	refreshHP(f)
	popText(f.hrp.Position + Vector3.new(0, 5.5, 0), "+" .. amount .. "  " .. label, HEAL_COLOR, 0.9, 1.1)
	flash(f.hrp.Position, HEAL_COLOR, 5, 14, 0.5)
end

-- Brute à plusieurs armes : passe à l'arme suivante de son inventaire
-- (pickup = ramasse son arme après avoir été désarmée)
local function switchWeapon(f, nextKind, pickup)
	if not nextKind then
		local i = table.find(f.weapons, f.kind) or 0
		nextKind = f.weapons[i % #f.weapons + 1]
	end
	if nextKind == f.kind or not WEAPON_KITS[nextKind] then return end
	setPose(f, GEN.relaxed, 0.2)
	waitT(0.2)
	equip(f, nextKind)
	setPose(f, f.stance, 0.3, Ease.back)
	sfx(SND.Clash, f.hrp.Position, 0.8, 1.25)
	flash(f.tip.WorldPosition, f.color, 6, 14, 0.5)
	local W = Catalog.WEAPONS[nextKind]
	popText(f.hrp.Position + Vector3.new(0, 6, 0), (pickup and "Ramasse : " or "⇄ ") .. (W and W.label or nextKind), f.color, 0.9, 1)
	waitT(0.4)
end

-- Coup puissant encaissé : l'arme vole, le combat continue à mains nues
local function disarm(f)
	local W = Catalog.WEAPONS[f.kind]
	local p = f.tip.WorldPosition
	sparks(p, true); sfx(SND.Clash, p, 1.4, 0.7)
	equip(f, "fists")
	setPose(f, f.stance, 0.3)
	popText(f.hrp.Position + Vector3.new(0, 6.5, 0), "DÉSARMÉ ! (" .. (W and W.label or "arme") .. ")", Color3.fromRGB(255, 140, 60), 1, 1.2)
end

local function fight(A, B)
	intro(A, B)
	local feinted = false -- une seule fausse fin par combat
	fightStart = os.clock()
	local nextAttacker = nil
	while A.hp > 0 and B.hp > 0 do
		if not nextAttacker then
			if DUEL then
				waitT(CONFIG.Duel.PauseMin + random() * (CONFIG.Duel.PauseMax - CONFIG.Duel.PauseMin))
			else
				circle(1 + random() * 1.4)
			end
			if random() < CONFIG.ClashChance then
				clash(A, B)
				if DUEL then returnHome(A, B) end
				continue
			end
		end
		-- la Rapidité donne plus souvent l'initiative
		local a = nextAttacker or (random() * (A.speed + B.speed) < A.speed and A or B)
		local d = a.opp
		nextAttacker = nil
		local disarmed = not table.find(a.weapons, a.kind)
		if disarmed and random() < 0.5 then
			switchWeapon(a, a.weapons[1], true)
		elseif not disarmed and #a.weapons > 1 and random() < CONFIG.SwitchChance then
			switchWeapon(a)
		end
		local list = a.kit.attacks
		local atk = list[random(#list)]
		local outcome = chooseOutcome(atk, d)
		local dmg = random(CONFIG.DamageMin, CONFIG.DamageMax)
		if atk.big then dmg = math.floor(dmg * 1.4) end
		dmg *= a.dmgMul -- rareté + Force
		local W = Catalog.WEAPONS[a.kind]
		if W and W.dmg then dmg *= W.dmg end -- arme
		if d.powers.intimidate then dmg *= 0.9 end
		if d.powers.ironSkin then dmg *= 0.85 end
		local crit = outcome == "hit" and a.powers.critical and random() < 0.2
		if crit then dmg *= 1.6 end
		dmg = math.max(1, math.floor(dmg + 0.5))
		local lethal = outcome == "hit" and d.hp - dmg <= 0
		-- FAUSSE FIN : le ralenti du coup final se lance... mais le coup est paré ou esquivé
		local fake = false
		if lethal and not feinted and random() < CONFIG.FeintChance then
			local alt = {}
			for _, o in ipairs(atk.outcomes) do if o ~= "hit" then table.insert(alt, o) end end
			if #alt > 0 then
				fake, feinted, lethal, crit = true, true, false, false
				outcome = alt[random(#alt)]
			end
		end
		if CONFIG.ShowMoveNames then popText(a.hrp.Position + Vector3.new(0, 4.5, 0), atk.name, a.color, 0.9, 1.1) end
		if crit then popText(a.hrp.Position + Vector3.new(0, 6.5, 0), "CRITIQUE !", Color3.fromRGB(255, 220, 60), 1.1, 1) end
		atk.run(a, d, outcome, dmg, lethal or fake) -- lethal/fake : déclenche le ralenti
		if fake then
			popText(d.hrp.Position + Vector3.new(0, 6.5, 0), outcome == "block" and "PARÉ !" or "ESQUIVÉ !", Color3.fromRGB(255, 230, 120), 1.4, 1.3)
			if outcome == "block" then sfx(SND.Clash, d.hrp.Position, 0.8, 0.7) end
			waitT(0.12)
			slowmo(false)
		end
		if outcome == "hit" and a.powers.vampire then heal(a, math.floor(dmg * 0.3 + 0.5), "Vampirisme") end
		if outcome == "hit" and atk.big and d.hp > 0 and d.kind ~= "fists" and random() < CONFIG.DisarmChance then disarm(d) end
		if d.hp > 0 and d.powers.secondWind and not d.windUsed and d.hp < d.maxHP * 0.3 then
			d.windUsed = true
			heal(d, 25, "Second souffle")
		end
		if d.hp <= 0 then
			finale(a, d)
			return a -- le vainqueur
		end
		setPose(a, a.stance, 0.35)
		setPose(d, d.stance, 0.4)
		waitT(0.25)
		local counter = CONFIG.CounterChance + (d.powers.riposte and 0.3 or 0)
		if (outcome == "block" or outcome == "dodge" or outcome == "jump") and random() < counter then
			nextAttacker = d
			if CONFIG.ShowMoveNames then popText(d.hrp.Position + Vector3.new(0, 6, 0), "CONTRE !", d.color, 1, 0.9) end
		end
		-- duel : retour au camp, sauf en cas de contre (on riposte tout de suite)
		if DUEL and not nextAttacker then returnHome(A, B) end
	end
end

-------------------------------------------------------------------------------
-- LANCEMENT
-------------------------------------------------------------------------------
buildStatic()
setupLighting()

-- Construit le décor d'une arène (remplace le précédent)
local DecorFolder
local function buildArena(id)
	local info = Catalog.arena(id) or Catalog.ARENAS[1]
	if DecorFolder then DecorFolder:Destroy() end
	DecorFolder = make("Folder", { Name = "Decor" }, Arena)
	DecorParent = DecorFolder
	local ok, err = pcall(DECORS[info.id] or decorEmbers)
	DecorParent = Arena
	if not ok then warn("[Arena] décor " .. info.id .. " : " .. tostring(err)) end
	arenaInfo = info
	FXRemote:SetAttribute("Arena", info.id)
end
buildArena(Catalog.arena(CONFIG.Arena) and CONFIG.Arena or "embers")

-------------------------------------------------------------------------------
-- BRUTES -> COMBATTANTS
-------------------------------------------------------------------------------
local function bruteToFighter(b, side)
	local W = Catalog.WEAPONS[b.weapon] or { title = b.weapon }
	local D = Catalog.derived(b)
	local skin, outfit = Catalog.color(b.skin), Catalog.color(b.outfit)
	local f = newFighter({
		Name = b.name, Title = W.title .. "  ·  Niv. " .. b.level, Weapon = b.weapon, Color = CONFIG.TeamColors[side],
		MaxHP = D.maxHP, DmgMul = D.dmgMul,
	}, {
		skin = skin, torso = outfit, arms = b.weapon == "sword" and outfit or skin,
		legs = outfit:Lerp(Color3.new(0, 0, 0), 0.6), height = b.height,
	}, Vector3.new(side == 1 and -14 or 14, CONFIG.FloorY, 0))
	f.brute = b
	f.evade, f.speed = D.evade, D.speed
	f.weapons = {}
	for _, w in ipairs(b.weapons) do
		if WEAPON_KITS[w] then table.insert(f.weapons, w) end
	end
	if #f.weapons == 0 then f.weapons = { f.kind } end
	f.powers = {}
	for _, p in ipairs(b.powers) do f.powers[p] = true end
	return f
end

local A, B
local function setupFight(b1, b2)
	for _, f in ipairs(fighters) do stopClip(f, 0); f.model:Destroy() end
	table.clear(fighters)
	local nA, nB = bruteToFighter(b1, 1), bruteToFighter(b2, 2)
	A, B = nA, nB
	A.opp, B.opp = B, A
	fighters[1], fighters[2] = A, B
	for _, f in ipairs(fighters) do
		setPose(f, GEN.relaxed, 0.01)
		-- précharge les clips pendant l'intro (sinon le 1er usage retombe sur les poses)
		if USE_CLIPS then
			for name in pairs(CLIPS) do task.spawn(loadClip, f, name) end
		end
	end
	for _, pl in ipairs(Players:GetPlayers()) do task.spawn(makeHUD, pl) end
end
Players.PlayerAdded:Connect(function(pl)
	if #fighters == 2 then makeHUD(pl) end
end)

-------------------------------------------------------------------------------
-- COLLECTION DES JOUEURS : 3 brutes maximum, tirage gratuit, sauvegarde
-------------------------------------------------------------------------------
local store
pcall(function() store = DataStoreService:GetDataStore("ArenaBrutes_v1") end)
local profiles = {} -- player -> { brutes = {...}, dirty = bool }
local rng = Random.new()

local function storeFailed(err)
	if RunService:IsStudio() then
		-- jeu non publié / accès API désactivé : on garde tout en mémoire
		warn("[Arena] Sauvegarde des brutes indisponible dans Studio (publiez le jeu et activez "
			.. "« Enable Studio Access to API Services » pour la tester). " .. tostring(err))
		store = nil
	end
end

local function loadProfile(player)
	local prof = { brutes = {}, dirty = false }
	if store then
		local ok, data = pcall(function() return store:GetAsync("User_" .. player.UserId) end)
		if not ok then
			storeFailed(data)
			prof.noSave = store ~= nil -- échec temporaire en jeu : ne pas écraser la vraie sauvegarde
		elseif type(data) == "table" and type(data.brutes) == "table" then
			for _, b in ipairs(data.brutes) do
				local s = Catalog.sanitize(b)
				if s and #prof.brutes < Catalog.MAX_BRUTES then table.insert(prof.brutes, s) end
			end
		end
	end
	return prof
end

local function writeProfile(player, prof)
	prof.dirty = false
	if not store or prof.noSave then return end
	local ok, err = pcall(function()
		store:SetAsync("User_" .. player.UserId, { v = 1, brutes = prof.brutes }, { player.UserId })
	end)
	if not ok then storeFailed(err); prof.dirty = store ~= nil end
end

task.spawn(function() -- sauvegarde groupée (évite une écriture à chaque tirage)
	while true do
		task.wait(8)
		for pl, prof in pairs(profiles) do
			if prof.dirty then task.spawn(writeProfile, pl, prof) end
		end
	end
end)

local function onPlayer(pl)
	local prof = loadProfile(pl)
	if pl.Parent then profiles[pl] = prof end
end
for _, pl in ipairs(Players:GetPlayers()) do task.spawn(onPlayer, pl) end
Players.PlayerAdded:Connect(onPlayer)
Players.PlayerRemoving:Connect(function(pl)
	local prof = profiles[pl]
	profiles[pl] = nil
	if prof and prof.dirty then writeProfile(pl, prof) end
end)
game:BindToClose(function()
	for pl, prof in pairs(profiles) do
		if prof.dirty then writeProfile(pl, prof) end
	end
end)

-- Demandes du dojo : "get", "pull" (tirage), "release" (renvoyer), "fight" (combattre)
local BruteRemote = ReplicatedStorage:FindFirstChild("ArenaBrutes") or Instance.new("RemoteFunction")
BruteRemote.Name = "ArenaBrutes"
BruteRemote.Parent = ReplicatedStorage

local pendingFight -- { player, brute }
local currentOwner -- joueur qui a lancé le combat en cours
local speedPref = setmetatable({}, { __mode = "k" }) -- vitesse choisie par joueur (1 ou 2)
FXRemote:SetAttribute("Busy", false)
FXRemote:SetAttribute("FightInfo", "")

local function findBrute(prof, id)
	for i, b in ipairs(prof.brutes) do
		if b.id == id then return b, i end
	end
end

BruteRemote.OnServerInvoke = function(player, action, arg)
	local t0 = os.clock()
	while not profiles[player] and player.Parent and os.clock() - t0 < 15 do task.wait(0.1) end
	local prof = profiles[player]
	if not prof then return { err = "profile", brutes = {} } end
	local res = { brutes = prof.brutes, max = Catalog.MAX_BRUTES }
	if action == "pull" then
		if #prof.brutes >= Catalog.MAX_BRUTES then
			res.err = "full"
		else
			local b = Catalog.newBrute(rng)
			table.insert(prof.brutes, b)
			prof.dirty = true
			res.new = b
		end
	elseif action == "release" and type(arg) == "string" then
		local b, i = findBrute(prof, arg)
		if b and not (pendingFight and pendingFight.brute == b) and not (A and A.brute == b and FXRemote:GetAttribute("Busy")) then
			table.remove(prof.brutes, i)
			prof.dirty = true
		end
	elseif action == "fight" and type(arg) == "string" then
		local b = findBrute(prof, arg)
		if not b then
			res.err = "missing"
		elseif pendingFight or FXRemote:GetAttribute("Busy") then
			res.err = "busy"
		else
			pendingFight = { player = player, brute = b }
			FXRemote:SetAttribute("Busy", true)
			res.ok = true
		end
	elseif action == "speed" and (arg == 1 or arg == 2) then
		-- vitesse du combat : seul le joueur qui l'a lancé peut la changer
		if currentOwner and currentOwner ~= player then
			res.err = "notOwner"
		else
			speedPref[player] = arg
			if FXRemote:GetAttribute("Busy") then
				CONFIG.GameSpeed = arg
				FXRemote:SetAttribute("Speed", arg)
			end
			res.ok, res.speed = true, arg
		end
	end
	return res
end

-------------------------------------------------------------------------------
-- BOUCLE DES COMBATS
-------------------------------------------------------------------------------
-- sans dojo (ShowMenu = false) ou en mode Run (F8, personne pour cliquer) :
-- combats automatiques entre brutes tirées au hasard
local AUTO = not CONFIG.ShowMenu
pcall(function()
	if RunService:IsStudio() and RunService:IsRunMode() then AUTO = true end
end)

-- Tire l'arène du prochain combat (jamais deux fois la même de suite)
local function pickArena()
	local id = CONFIG.Arena
	if not Catalog.arena(id) then
		local pool = {}
		for _, a in ipairs(Catalog.ARENAS) do
			if not arenaInfo or a.id ~= arenaInfo.id then table.insert(pool, a.id) end
		end
		id = pool[rng:NextInteger(1, #pool)]
	end
	if not arenaInfo or arenaInfo.id ~= id then buildArena(id) end
	if AUTO then Catalog.applyLight(Lighting, arenaInfo.light) end -- sans dojo, personne ne l'applique côté joueur
end
FXRemote:SetAttribute("Speed", 1)

while true do
	local req = pendingFight
	if req or AUTO then
		pendingFight = nil
		FXRemote:SetAttribute("Busy", true)
		local mine = req and req.brute or Catalog.newBrute(rng, rng:NextInteger(1, 8))
		local opp = Catalog.newBrute(rng, mine.level) -- adversaire du même niveau
		FXRemote:SetAttribute("FightInfo", mine.name .. "  VS  " .. opp.name)
		pickArena()
		currentOwner = req and req.player
		CONFIG.GameSpeed = req and speedPref[req.player] or 1
		FXRemote:SetAttribute("Speed", CONFIG.GameSpeed)
		local ok, err = pcall(setupFight, mine, opp)
		local winner
		if ok then
			FXRemote:FireAllClients("fightStart", req and req.player.UserId or 0)
			ok, winner = pcall(fight, A, B)
			if not ok then err = winner; winner = nil end
		end
		if not ok then warn("[Arena] combat interrompu : " .. tostring(err)) end
		local won = winner ~= nil and winner == A
		local xp, ups = 0, {}
		if req and winner and profiles[req.player] then
			if won then mine.wins += 1 else mine.losses += 1 end
			xp = won and Catalog.XP_WIN or Catalog.XP_LOSS
			ups = Catalog.addXP(mine, xp, rng)
			profiles[req.player].dirty = true
		end
		slowmo(false)
		timeScale = 1
		currentOwner = nil
		CONFIG.GameSpeed = 1
		FXRemote:SetAttribute("Speed", 1)
		FXRemote:SetAttribute("Busy", false)
		FXRemote:SetAttribute("FightInfo", "")
		FXRemote:FireAllClients("fightEnd", {
			owner = req and req.player.UserId or 0, won = won,
			brute = mine.name, bruteId = mine.id, winner = winner and winner.name or "?",
			xp = xp, level = mine.level, levelUps = ups,
		})
		if not ok then task.wait(1) end
	else
		task.wait(0.1)
	end
end
