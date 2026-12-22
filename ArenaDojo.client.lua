--[[
	🏯 DOJO — écran d'accueil, à mettre dans un LocalScript :
	   StarterPlayer > StarterPlayerScripts   (nom : ArenaDojo)

	Le joueur arrive dans son dojo : ses brutes (3 maximum) attendent sur
	leurs tatamis. Il peut :
	  · INVOQUER une brute (tirage gratuit : arme, rareté, apparence au hasard)
	  · RENVOYER une brute pour libérer une place
	  · choisir une brute et COMBATTRE un adversaire tiré au hasard
	  · REGARDER le combat en cours d'un autre joueur
	Le dojo est construit localement (chaque joueur voit le sien), loin de l'arène.
	Nécessite ArenaCombat (serveur) et le ModuleScript ReplicatedStorage.ArenaCatalog.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local Lighting = game:GetService("Lighting")

local player = Players.LocalPlayer
local fx = ReplicatedStorage:WaitForChild("ArenaFX", 30)
local remote = ReplicatedStorage:WaitForChild("ArenaBrutes", 30)
local catalogModule = ReplicatedStorage:WaitForChild("ArenaCatalog", 30)
if not (fx and remote and catalogModule) then
	warn("[Dojo] ArenaCombat ou ArenaCatalog introuvable")
	return
end
local Catalog = require(catalogModule)
local cam = workspace.CurrentCamera
local pgui = player:WaitForChild("PlayerGui")

player:SetAttribute("InMenu", true) -- la caméra cinématique laisse la main au dojo

local rad, sin, cos = math.rad, math.sin, math.cos
local MAX = Catalog.MAX_BRUTES
local GOLD = Color3.fromRGB(255, 200, 80)
local RED = Color3.fromRGB(255, 90, 70)
local WHITE = Color3.new(1, 1, 1)
local WOOD = Color3.fromRGB(120, 82, 50)
local WOOD_DARK = Color3.fromRGB(58, 36, 24)
local LACQUER = Color3.fromRGB(150, 32, 26)
local PAPER = Color3.fromRGB(242, 232, 210)
local SHOJI = Color3.fromRGB(214, 196, 164)
local BRASS = Color3.fromRGB(215, 170, 70)

local function make(class, props, parent)
	local o = Instance.new(class)
	for k, v in pairs(props) do o[k] = v end
	o.Parent = parent
	return o
end
local function tween(o, t, props, style, dir, delay)
	local tw = TweenService:Create(o, TweenInfo.new(t, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out, 0, false, delay or 0), props)
	tw:Play()
	return tw
end
local function NSK(t, v) return NumberSequenceKeypoint.new(t, v) end

-------------------------------------------------------------------------------
-- LE DOJO (décor 3D local)
-------------------------------------------------------------------------------
local ORIGIN = CFrame.new(0, 0, 700) -- loin de l'arène
local SLOT_Z = -4
local FLOOR_TOP = 0.8 -- dessus des estrades
local SLOT_X = {}
for i = 1, MAX do SLOT_X[i] = (i - (MAX + 1) / 2) * 9 end

local old = workspace:FindFirstChild("Dojo")
if old then old:Destroy() end
local dojo = make("Model", { Name = "Dojo" }, workspace)

local function part(size, cf, color, material, extra)
	local p = Instance.new("Part")
	p.Anchored, p.CanCollide, p.CanTouch, p.CanQuery = true, false, false, false
	p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
	p.Size, p.CFrame, p.Color = size, ORIGIN * cf, color
	p.Material = material or Enum.Material.SmoothPlastic
	if extra then
		for k, v in pairs(extra) do p[k] = v end
	end
	p.Parent = dojo
	return p
end
local function at(x, y, z) return CFrame.new(x, y, z) end
local M = Enum.Material

-- sol et tatamis
-- dessus à y = 0.05 : la Baseplate du jeu a son dessus à 0 (sinon les deux sols scintillent)
part(Vector3.new(68, 1, 48), at(0, -0.45, -2), WOOD, M.WoodPlanks)
part(Vector3.new(31, 0.2, 13), at(0, 0.1, SLOT_Z), Color3.fromRGB(40, 46, 34), M.Fabric)
for i = 0, 4 do
	for j = 0, 3 do
		local c = (i + j) % 2 == 0 and Color3.fromRGB(201, 190, 130) or Color3.fromRGB(188, 180, 120)
		part(Vector3.new(5.8, 0.25, 2.8), at(-12 + i * 6, 0.125, SLOT_Z - 4.5 + j * 3), c, M.Fabric)
	end
end

-- estrades des brutes + anneau de rareté
local rings = {}
for i, x in ipairs(SLOT_X) do
	part(Vector3.new(5.6, 0.55, 5.6), at(x, 0.525, SLOT_Z), WOOD_DARK, M.Wood)
	part(Vector3.new(5.9, 0.12, 5.9), at(x, 0.3, SLOT_Z), BRASS, M.Metal)
	rings[i] = part(Vector3.new(0.06, 4.8, 4.8), at(x, FLOOR_TOP + 0.03, SLOT_Z) * CFrame.Angles(0, 0, rad(90)),
		Color3.fromRGB(150, 150, 150), M.Neon, { Shape = Enum.PartType.Cylinder, Transparency = 0.8, CastShadow = false })
end

-- mur du fond : soubassement, shoji (papier + croisillons), linteau, mur enduit
local BACK = -18
part(Vector3.new(68, 3, 1), at(0, 1.5, BACK), WOOD_DARK, M.Wood)
part(Vector3.new(68, 10, 0.4), at(0, 8, BACK + 0.1), SHOJI, M.Fabric)
for x = -33, 33, 2.75 do part(Vector3.new(0.22, 10, 0.5), at(x, 8, BACK + 0.35), WOOD_DARK, M.Wood) end
for y = 3.1, 13.1, 2.5 do part(Vector3.new(68, 0.22, 0.5), at(0, y, BACK + 0.35), WOOD_DARK, M.Wood) end
part(Vector3.new(68, 0.9, 1.3), at(0, 13.4, BACK + 0.3), WOOD_DARK, M.Wood)
part(Vector3.new(68, 10, 1), at(0, 18.8, BACK), Color3.fromRGB(222, 210, 188), M.Plaster)

-- murs latéraux (shoji)
for _, sx in ipairs({ -33.5, 33.5 }) do
	part(Vector3.new(1, 3, 40), at(sx, 1.5, 2), WOOD_DARK, M.Wood)
	part(Vector3.new(0.4, 10, 40), at(sx, 8, 2), SHOJI, M.Fabric)
	for z = -17, 21, 2.75 do part(Vector3.new(0.5, 10, 0.22), at(sx + (sx < 0 and 0.3 or -0.3), 8, z), WOOD_DARK, M.Wood) end
	for y = 3.1, 13.1, 2.5 do part(Vector3.new(0.5, 0.22, 40), at(sx + (sx < 0 and 0.3 or -0.3), y, 2), WOOD_DARK, M.Wood) end
	part(Vector3.new(1, 10, 40), at(sx, 18.8, 2), Color3.fromRGB(222, 210, 188), M.Plaster)
end

-- piliers laqués
local function pillar(x, z)
	part(Vector3.new(1.7, 24, 1.7), at(x, 12, z), LACQUER, M.SmoothPlastic)
	part(Vector3.new(2.3, 1, 2.3), at(x, 0.5, z), Color3.fromRGB(30, 22, 18), M.Slate)
	part(Vector3.new(1.85, 0.35, 1.85), at(x, 13.4, z), BRASS, M.Metal)
end
for _, x in ipairs({ -32.5, -16, 16, 32.5 }) do pillar(x, BACK + 1) end
for _, x in ipairs({ -32.5, 32.5 }) do pillar(x, 4); pillar(x, 16) end

-- plafond et poutres
part(Vector3.new(68, 1, 48), at(0, 24.5, -2), WOOD_DARK, M.Wood)
for z = -14, 18, 8 do part(Vector3.new(68, 1.3, 1.3), at(0, 23.4, z), Color3.fromRGB(45, 28, 20), M.Wood) end

-- rouleau calligraphié au centre du mur
local scroll = part(Vector3.new(4.6, 8, 0.1), at(0, 18.6, BACK + 0.6), PAPER, M.Fabric)
local sg = make("SurfaceGui", { Face = Enum.NormalId.Back, SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud, PixelsPerStud = 40, LightInfluence = 1 }, scroll)
make("TextLabel", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 0.86), Position = UDim2.fromScale(0, 0.04), Text = "道\n場",
	Font = Enum.Font.SourceSansBold, TextScaled = true, TextColor3 = Color3.fromRGB(25, 20, 18) }, sg)
make("Frame", { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.fromScale(0.72, 0.95), Size = UDim2.fromOffset(34, 34),
	BackgroundColor3 = Color3.fromRGB(190, 30, 25), BorderSizePixel = 0 }, sg)
for _, y in ipairs({ 22.75, 14.45 }) do
	part(Vector3.new(5.4, 0.35, 0.35), at(0, y, BACK + 0.65), WOOD_DARK, M.Wood)
	for _, x in ipairs({ -2.85, 2.85 }) do part(Vector3.new(0.3, 0.42, 0.42), at(x, y, BACK + 0.65), BRASS, M.Metal) end
end

-- râtelier d'armes (toutes les armes du catalogue) à gauche
local function displayWeapon(weaponId, cf, accent)
	for _, s in ipairs(Catalog.DISPLAY_WEAPONS[weaponId] or {}) do
		if s[5] == "L" then continue end -- une seule dague sur le râtelier
		local col, mat
		if s[4] == "steel" then
			col, mat = Color3.fromRGB(205, 210, 220), M.Metal
		elseif s[4] == "accent" then
			col, mat = accent, M.Neon
		else
			col = Catalog.color(s[4])
			mat = (s[1] == "Handle" or s[1] == "Shaft") and M.Wood or M.Metal
		end
		local p = part(s[2], cf * Catalog.shapeCFrame(s), col, mat)
		if s[4] == "steel" then p.Reflectance = 0.3 end
	end
end
do
	local rx, rz = -24.5, BACK + 1.6
	for _, x in ipairs({ -5, 5 }) do part(Vector3.new(0.6, 9, 0.6), at(rx + x, 4.5, rz), WOOD_DARK, M.Wood) end
	for _, y in ipairs({ 2.2, 7.2 }) do part(Vector3.new(10.6, 0.5, 0.7), at(rx, y, rz), WOOD_DARK, M.Wood) end
	local ids = {}
	for _, id in ipairs(Catalog.weaponIds()) do
		if #(Catalog.DISPLAY_WEAPONS[id] or {}) > 0 then table.insert(ids, id) end -- (pas les mains nues)
	end
	local step = math.min(2.2, 9.4 / #ids)
	for k, id in ipairs(ids) do
		local x = rx + (k - (#ids + 1) / 2) * step
		displayWeapon(id, at(x, 3.2, rz + 0.6) * CFrame.Angles(rad(90), 0, 0), GOLD)
	end
end

-- gong à droite
do
	local gx, gz = 24.5, BACK + 2.2
	for _, x in ipairs({ -3.6, 3.6 }) do part(Vector3.new(0.7, 10, 0.7), at(gx + x, 5, gz), WOOD_DARK, M.Wood) end
	part(Vector3.new(9, 0.8, 0.9), at(gx, 10.2, gz), LACQUER, M.SmoothPlastic)
	part(Vector3.new(0.35, 6.2, 6.2), at(gx, 5.6, gz) * CFrame.Angles(0, rad(90), 0), Color3.fromRGB(196, 146, 62), M.Metal,
		{ Shape = Enum.PartType.Cylinder, Reflectance = 0.15 })
	part(Vector3.new(0.5, 1.6, 1.6), at(gx, 5.6, gz + 0.1) * CFrame.Angles(0, rad(90), 0), Color3.fromRGB(150, 105, 40), M.Metal,
		{ Shape = Enum.PartType.Cylinder })
	for _, x in ipairs({ -1.6, 1.6 }) do part(Vector3.new(0.08, 1.7, 0.08), at(gx + x, 9.3, gz), Color3.fromRGB(30, 25, 20)) end
end

-- lanternes en papier
local function lantern(x, y, z)
	part(Vector3.new(0.1, 24 - y, 0.1), at(x, (24 + y) / 2, z), Color3.fromRGB(30, 25, 20))
	local ball = part(Vector3.new(2.6, 3.2, 2.6), at(x, y, z), Color3.fromRGB(235, 120, 55), M.Neon, { Shape = Enum.PartType.Ball, Transparency = 0.05, CastShadow = false })
	for _, dy in ipairs({ -1.65, 1.65 }) do
		part(Vector3.new(0.5, 1.4, 1.4), at(x, y + dy, z) * CFrame.Angles(0, 0, rad(90)), Color3.fromRGB(35, 25, 20), M.Wood, { Shape = Enum.PartType.Cylinder })
	end
	make("PointLight", { Range = 30, Brightness = 1.2, Color = Color3.fromRGB(255, 170, 100), Shadows = true }, ball)
end
lantern(-12, 16, -9); lantern(12, 16, -9); lantern(-25, 15, 5); lantern(25, 15, 5)

-- lumière d'ambiance + projecteur sur la brute choisie
local fill = part(Vector3.new(0.2, 0.2, 0.2), at(0, 11, 10), WHITE, nil, { Transparency = 1, CastShadow = false })
make("PointLight", { Range = 45, Brightness = 0.6, Color = Color3.fromRGB(255, 205, 160) }, fill)
local spot = part(Vector3.new(0.2, 0.2, 0.2), at(SLOT_X[1], 21, SLOT_Z + 3), WHITE, nil, { Transparency = 1, CastShadow = false })
make("SpotLight", { Face = Enum.NormalId.Bottom, Angle = 38, Range = 30, Brightness = 4, Color = Color3.fromRGB(255, 235, 205), Shadows = true }, spot)

-------------------------------------------------------------------------------
-- LES BRUTES EXPOSÉES
-------------------------------------------------------------------------------
local JOINTS = {
	Root = { "LowerTorso", "Root" }, Waist = { "UpperTorso", "Waist" }, Neck = { "Head", "Neck" },
	RS = { "RightUpperArm", "RightShoulder" }, RE = { "RightLowerArm", "RightElbow" }, RW = { "RightHand", "RightWrist" },
	LS = { "LeftUpperArm", "LeftShoulder" }, LE = { "LeftLowerArm", "LeftElbow" }, LW = { "LeftHand", "LeftWrist" },
	RH = { "RightUpperLeg", "RightHip" }, RK = { "RightLowerLeg", "RightKnee" }, RA = { "RightFoot", "RightAnkle" },
	LH = { "LeftUpperLeg", "LeftHip" }, LK = { "LeftLowerLeg", "LeftKnee" }, LA = { "LeftFoot", "LeftAnkle" },
}
local rigs = {} -- model -> { joints, pose, phase }

local function slotCF(i)
	local turn = -(SLOT_X[i] / 9) * 14 -- ceux des côtés se tournent un peu vers le centre
	return ORIGIN * at(SLOT_X[i], FLOOR_TOP, SLOT_Z) * CFrame.Angles(0, rad(180 + turn), 0)
end

local function weld(model, host, props, c0)
	local p = Instance.new("Part")
	p.CanCollide, p.CanTouch, p.CanQuery, p.Massless, p.Anchored = false, false, false, true, false
	for k, v in pairs(props) do p[k] = v end
	p.CFrame = host.CFrame * c0
	make("Weld", { Part0 = host, Part1 = p, C0 = c0 }, p)
	p.Parent = model
	return p
end

local function newBruteModel(b, cf)
	local skin, outfit = Catalog.color(b.skin), Catalog.color(b.outfit)
	local arms = b.weapon == "sword" and outfit or skin
	local desc = Instance.new("HumanoidDescription")
	desc.HeadColor, desc.TorsoColor = skin, outfit
	desc.LeftArmColor, desc.RightArmColor = arms, arms
	desc.LeftLegColor = outfit:Lerp(Color3.new(0, 0, 0), 0.6)
	desc.RightLegColor = desc.LeftLegColor
	desc.HeightScale = b.height or 1
	local ok, m = pcall(function()
		return Players:CreateHumanoidModelFromDescriptionAsync(desc, Enum.HumanoidRigType.R15)
	end)
	if not ok then
		warn("[Dojo] brute non créée : " .. tostring(m))
		return nil
	end
	m.Name = b.name
	for _, d in ipairs(m:GetDescendants()) do
		if d:IsA("LuaSourceContainer") then
			d:Destroy()
		elseif d:IsA("BasePart") then
			d.CanCollide, d.CanTouch, d.CanQuery = false, false, false
		end
	end
	local hum = m:FindFirstChildOfClass("Humanoid")
	hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	hum.BreakJointsOnDeath, hum.RequiresNeck = false, false
	hum:SetStateEnabled(Enum.HumanoidStateType.Dead, false)
	local hrp = m:WaitForChild("HumanoidRootPart")
	hrp.Anchored = true

	local rarColor = Catalog.color(Catalog.rarity(b.rarity).color)
	-- bandeau à la couleur de la rareté
	local head = m:FindFirstChild("Head")
	if head then
		weld(m, head, { Name = "Band", Size = Vector3.new(head.Size.X * 1.04, 0.2, head.Size.Z * 1.04), Color = rarColor, Material = M.Fabric },
			CFrame.new(0, head.Size.Y * 0.22, 0))
	end
	-- arme décorative (main droite ; main gauche pour la 2e dague)
	local hand = m:FindFirstChild("RightHand")
	if hand and b.weapon == "fists" then -- mains nues : bandages
		for _, h in ipairs({ hand, m:FindFirstChild("LeftHand") }) do
			weld(m, h, { Name = "Wrap", Size = h.Size * 1.15, Color = rarColor:Lerp(Color3.new(1, 1, 1), 0.4), Material = M.Fabric }, CFrame.identity)
		end
	elseif hand then
		local grip = CFrame.new(0, -0.15, 0)
		for _, s in ipairs(Catalog.DISPLAY_WEAPONS[b.weapon] or Catalog.DISPLAY_WEAPONS.sword) do
			local host = s[5] == "L" and m:FindFirstChild("LeftHand") or hand
			local props = { Name = s[1], Size = s[2] }
			if s[4] == "steel" then
				props.Color, props.Material, props.Reflectance = Color3.fromRGB(205, 210, 220), M.Metal, 0.3
			elseif s[4] == "accent" then
				props.Color, props.Material = rarColor, M.Neon
			else
				props.Color = Catalog.color(s[4])
				props.Material = (s[1] == "Handle" or s[1] == "Shaft") and M.Wood or M.Metal
			end
			weld(m, host, props, grip * Catalog.shapeCFrame(s))
		end
	end

	hrp.CFrame = cf * CFrame.new(0, hum.HipHeight + hrp.Size.Y / 2, 0)
	m.Parent = dojo

	local rig = { joints = {}, pose = Catalog.DISPLAY_POSES[b.weapon] or Catalog.DISPLAY_POSES.sword, phase = math.random() * 6 }
	for key, info in pairs(JOINTS) do
		local p = m:FindFirstChild(info[1])
		local j = p and p:FindFirstChild(info[2])
		if j and (j:IsA("AnimationConstraint") or j:IsA("Motor6D")) then rig.joints[key] = j end
	end
	rigs[m] = rig
	return m
end

-- garde + respiration, appliquées à chaque frame
local dclock = 0
RunService.PreSimulation:Connect(function(dt)
	dclock += dt
	for m, rig in pairs(rigs) do
		if not m.Parent then
			rigs[m] = nil
			continue
		end
		local br = sin(dclock * 1.7 + rig.phase)
		local extra = {
			Root = CFrame.new(0, br * 0.04, 0), Waist = CFrame.Angles(rad(br * 1.5), 0, 0),
			Neck = CFrame.Angles(rad(-br * 1.2), 0, 0), LS = CFrame.Angles(rad(-br * 2), 0, 0), RS = CFrame.Angles(rad(br * 1.5), 0, 0),
		}
		for k, j in pairs(rig.joints) do
			local p = rig.pose[k] or CFrame.identity
			local e = extra[k]
			j.Transform = e and p * e or p
		end
	end
end)

-------------------------------------------------------------------------------
-- INTERFACE
-------------------------------------------------------------------------------
local gui = make("ScreenGui", { Name = "ArenaDojo", IgnoreGuiInset = true, ResetOnSpawn = false, DisplayOrder = 10, ZIndexBehavior = Enum.ZIndexBehavior.Sibling }, pgui)
local root = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 }, gui)
local vig = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BorderSizePixel = 0 }, root)
make("UIGradient", { Rotation = 90, Transparency = NumberSequence.new({ NSK(0, 0.3), NSK(0.2, 1), NSK(0.62, 1), NSK(1, 0.15) }) }, vig)

-- taille de l'interface selon l'écran (chaque bloc a son UIScale)
local uiS = 1
local uiScales = {}
local function scaled(obj)
	table.insert(uiScales, make("UIScale", { Scale = uiS }, obj))
	return obj
end
local function rescale()
	local v = cam.ViewportSize
	uiS = math.clamp(math.min(v.X / 1100, v.Y / 680), 0.55, 1.4)
	for _, s in ipairs(uiScales) do s.Scale = uiS end
end

local function panel(props, parent, strokeColor)
	props.BackgroundColor3 = props.BackgroundColor3 or Color3.fromRGB(18, 14, 14)
	props.BackgroundTransparency = props.BackgroundTransparency or 0.15
	local f = make("Frame", props, parent)
	make("UICorner", { CornerRadius = UDim.new(0, 12) }, f)
	local s = make("UIStroke", { Color = strokeColor or BRASS, Thickness = 2, Transparency = 0.25, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, f)
	return f, s
end
local function text(props, parent)
	props.BackgroundTransparency = 1
	props.TextColor3 = props.TextColor3 or WHITE
	props.Font = props.Font or Enum.Font.GothamBold
	if props.TextStrokeTransparency == nil then props.TextStrokeTransparency = 0.6 end
	return make("TextLabel", props, parent)
end

-- bouton avec dégradé ; set(enabled) le grise
local function button(parent, props, label, c1, c2, size)
	props.BackgroundColor3, props.Text, props.AutoButtonColor = WHITE, "", false
	local b = make("TextButton", props, parent)
	make("UICorner", { CornerRadius = UDim.new(0, 12) }, b)
	local grad = make("UIGradient", { Rotation = 90, Color = ColorSequence.new(c1, c2) }, b)
	local stroke = make("UIStroke", { Color = c1:Lerp(WHITE, 0.5), Thickness = 2, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, b)
	local sc = make("UIScale", { Scale = 1 }, b)
	local l = text({ Size = UDim2.fromScale(1, 1), Text = label, Font = Enum.Font.GothamBlack, TextSize = size or 28,
		TextStrokeColor3 = c2:Lerp(Color3.new(0, 0, 0), 0.6), TextStrokeTransparency = 0.3, ZIndex = 2 }, b)
	local obj = { button = b, label = l, enabled = true }
	function obj.set(on)
		obj.enabled = on
		grad.Color = on and ColorSequence.new(c1, c2) or ColorSequence.new(Color3.fromRGB(95, 90, 88), Color3.fromRGB(60, 56, 55))
		stroke.Color = on and c1:Lerp(WHITE, 0.5) or Color3.fromRGB(120, 115, 110)
		l.TextTransparency = on and 0 or 0.35
	end
	local function hover(on) tween(sc, 0.12, { Scale = (on and obj.enabled) and 1.05 or 1 }) end
	b.MouseEnter:Connect(function() hover(true) end)
	b.MouseLeave:Connect(function() hover(false) end)
	b.SelectionGained:Connect(function() hover(true) end)
	b.SelectionLost:Connect(function() hover(false) end)
	return obj
end

-- en-tête
local header = scaled(make("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(30, 18), Size = UDim2.fromOffset(460, 100) }, root))
local title = text({ Size = UDim2.new(1, 0, 0, 60), Text = "DOJO", Font = Enum.Font.GothamBlack, TextSize = 58, TextXAlignment = Enum.TextXAlignment.Left, TextStrokeTransparency = 0.4 }, header)
make("UIGradient", { Rotation = 90, Color = ColorSequence.new(Color3.fromRGB(255, 244, 215), GOLD) }, title)
local countLabel = text({ Position = UDim2.fromOffset(3, 60), Size = UDim2.new(1, 0, 0, 24), Text = "", TextSize = 19,
	TextColor3 = Color3.fromRGB(235, 222, 200), TextXAlignment = Enum.TextXAlignment.Left }, header)

-- état de l'arène (en haut à droite)
local arenaBox = scaled((panel({ AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -24, 0, 24), Size = UDim2.fromOffset(340, 62) }, root)))
local arenaLabel = text({ Position = UDim2.fromOffset(16, 0), Size = UDim2.new(1, -32, 1, 0), Text = "", TextSize = 16,
	TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = true }, arenaBox)
local watchBtn = button(arenaBox, { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0.5, 0), Size = UDim2.fromOffset(112, 40), Visible = false },
	"REGARDER", Color3.fromRGB(120, 170, 255), Color3.fromRGB(50, 90, 200), 17)

-- barre du bas : fiche de la brute | COMBATTRE | INVOQUER
local bar = scaled(make("Frame", { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -20), Size = UDim2.fromOffset(1000, 140), BackgroundTransparency = 1 }, root))
make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Center,
	VerticalAlignment = Enum.VerticalAlignment.Bottom, Padding = UDim.new(0, 18), SortOrder = Enum.SortOrder.LayoutOrder }, bar)

local info, infoStroke = panel({ LayoutOrder = 1, Size = UDim2.fromOffset(360, 140) }, bar)
local nameL = text({ Position = UDim2.fromOffset(18, 10), Size = UDim2.new(1, -36, 0, 36), Text = "", Font = Enum.Font.GothamBlack, TextSize = 32, TextXAlignment = Enum.TextXAlignment.Left }, info)
local rarL = text({ Position = UDim2.fromOffset(18, 46), Size = UDim2.new(1, -36, 0, 22), Text = "", TextSize = 18, TextXAlignment = Enum.TextXAlignment.Left }, info)
local statsL = text({ Position = UDim2.fromOffset(18, 74), Size = UDim2.new(1, -36, 0, 20), Text = "", Font = Enum.Font.GothamMedium, TextSize = 16,
	TextColor3 = Color3.fromRGB(225, 215, 200), TextXAlignment = Enum.TextXAlignment.Left }, info)
local recordL = text({ Position = UDim2.fromOffset(18, 102), Size = UDim2.fromOffset(140, 20), Text = "", Font = Enum.Font.GothamMedium, TextSize = 15,
	TextColor3 = Color3.fromRGB(190, 180, 165), TextXAlignment = Enum.TextXAlignment.Left }, info)
local releaseBtn = make("TextButton", { Name = "ReleaseButton", AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -12, 1, -10), Size = UDim2.fromOffset(100, 30),
	BackgroundColor3 = Color3.fromRGB(60, 20, 20), BackgroundTransparency = 0.3, Text = "Renvoyer", Font = Enum.Font.GothamBold, TextSize = 14,
	TextColor3 = Color3.fromRGB(255, 160, 150), AutoButtonColor = true }, info)
local sheetBtn = make("TextButton", { Name = "SheetButton", AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -120, 1, -10), Size = UDim2.fromOffset(84, 30),
	BackgroundColor3 = Color3.fromRGB(70, 50, 15), BackgroundTransparency = 0.2, Text = "Fiche", Font = Enum.Font.GothamBold, TextSize = 15,
	TextColor3 = GOLD, AutoButtonColor = true }, info)
make("UICorner", { CornerRadius = UDim.new(0, 8) }, sheetBtn)
make("UIStroke", { Color = BRASS, Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, sheetBtn)
make("UICorner", { CornerRadius = UDim.new(0, 8) }, releaseBtn)
make("UIStroke", { Color = Color3.fromRGB(200, 70, 60), Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, releaseBtn)

local fightHolder = make("Frame", { LayoutOrder = 2, BackgroundTransparency = 1, Size = UDim2.fromOffset(270, 140) }, bar)
local fightBtn = button(fightHolder, { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 14), Size = UDim2.fromOffset(270, 92) },
	"COMBATTRE", Color3.fromRGB(255, 190, 90), Color3.fromRGB(230, 80, 30), 36)
local fightHint = text({ Position = UDim2.fromOffset(0, 112), Size = UDim2.new(1, 0, 0, 20), Text = "contre un adversaire tiré au hasard",
	Font = Enum.Font.GothamMedium, TextSize = 14, TextColor3 = Color3.fromRGB(225, 215, 200) }, fightHolder)

local pullHolder = make("Frame", { LayoutOrder = 3, BackgroundTransparency = 1, Size = UDim2.fromOffset(320, 140) }, bar)
local pullBtn = button(pullHolder, { Position = UDim2.fromOffset(0, 14), Size = UDim2.fromOffset(320, 70) },
	"INVOQUER UNE BRUTE", Color3.fromRGB(200, 140, 255), Color3.fromRGB(110, 50, 200), 24)
local oddsL = text({ Position = UDim2.fromOffset(0, 90), Size = UDim2.new(1, 0, 0, 44), Text = "", Font = Enum.Font.GothamMedium, TextSize = 14,
	TextColor3 = Color3.fromRGB(225, 215, 200), TextWrapped = true, RichText = true }, pullHolder)

-- message éphémère
local toastL = text({ AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.2), Size = UDim2.new(0.8, 0, 0, 46), Text = "",
	Font = Enum.Font.GothamBlack, TextSize = 34, TextTransparency = 1, TextStrokeTransparency = 1, ZIndex = 30 }, gui)
local toastId = 0

-- vitesse du combat (bouton visible pendant les combats ; touche V)
local speedBtn = make("TextButton", { Name = "SpeedButton", AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -24, 1, -24), Size = UDim2.fromOffset(190, 48),
	BackgroundColor3 = Color3.fromRGB(28, 20, 16), BackgroundTransparency = 0.15, Text = "", AutoButtonColor = true, Visible = false, ZIndex = 20 }, gui)
make("UICorner", { CornerRadius = UDim.new(0, 10) }, speedBtn)
local speedStroke = make("UIStroke", { Color = BRASS, Thickness = 2, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, speedBtn)
local speedL = text({ Size = UDim2.fromScale(1, 1), Text = "", Font = Enum.Font.GothamBlack, TextSize = 18, ZIndex = 21 }, speedBtn)
scaled(speedBtn)
local function refreshSpeed()
	local fast = fx and (fx:GetAttribute("Speed") or 1) >= 2
	speedL.Text = fast and "▶▶  VITESSE x2" or "▶  VITESSE x1"
	speedL.TextColor3 = fast and GOLD or WHITE
	speedStroke.Color = fast and GOLD or BRASS
end
if fx then fx:GetAttributeChangedSignal("Speed"):Connect(refreshSpeed) end
refreshSpeed()
local function toast(msg, color, dur)
	toastId += 1
	local id = toastId
	toastL.Text, toastL.TextColor3 = msg, color or WHITE
	toastL.TextTransparency, toastL.TextStrokeTransparency = 0, 0.3
	task.delay(dur or 2.5, function()
		if id == toastId then tween(toastL, 0.5, { TextTransparency = 1, TextStrokeTransparency = 1 }) end
	end)
end

-- carte de révélation d'une nouvelle brute
local reveal = make("Frame", { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -24), Size = UDim2.fromOffset(500, 230), Visible = false,
	BackgroundColor3 = Color3.fromRGB(16, 12, 14), BackgroundTransparency = 0.08, ZIndex = 20 }, root)
make("UICorner", { CornerRadius = UDim.new(0, 14) }, reveal)
local revealStroke = make("UIStroke", { Thickness = 3, Color = GOLD, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, reveal)
local revealScale = make("UIScale", { Scale = 1 }, reveal)
local rvTop = text({ Position = UDim2.fromOffset(0, 12), Size = UDim2.new(1, 0, 0, 22), Text = "NOUVELLE BRUTE !", TextSize = 18, TextColor3 = GOLD, ZIndex = 21 }, reveal)
local rvName = text({ Position = UDim2.fromOffset(0, 36), Size = UDim2.new(1, 0, 0, 56), Text = "", Font = Enum.Font.GothamBlack, TextSize = 52, ZIndex = 21 }, reveal)
local rvRar = text({ Position = UDim2.fromOffset(0, 94), Size = UDim2.new(1, 0, 0, 28), Text = "", Font = Enum.Font.GothamBlack, TextSize = 24, ZIndex = 21 }, reveal)
local rvStats = text({ Position = UDim2.fromOffset(0, 124), Size = UDim2.new(1, 0, 0, 20), Text = "", Font = Enum.Font.GothamMedium, TextSize = 16,
	TextColor3 = Color3.fromRGB(225, 215, 200), ZIndex = 21 }, reveal)
local okBtn = button(reveal, { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -14), Size = UDim2.fromOffset(220, 52), ZIndex = 21 },
	"CONTINUER", Color3.fromRGB(255, 190, 90), Color3.fromRGB(230, 80, 30), 24)
okBtn.label.ZIndex = 22

-- FICHE DE LA BRUTE (page plein écran)
local sheet = make("TextButton", { Name = "Sheet", Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.3,
	Text = "", AutoButtonColor = false, Visible = false, ZIndex = 40 }, gui)
local sheetPanel, sheetStroke = panel({ AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(960, 590),
	BackgroundColor3 = Color3.fromRGB(22, 16, 14), BackgroundTransparency = 0.03 }, sheet)
scaled(sheetPanel)
local view = make("ViewportFrame", { Position = UDim2.fromOffset(22, 22), Size = UDim2.fromOffset(300, 320), BackgroundColor3 = Color3.fromRGB(52, 34, 26),
	Ambient = Color3.fromRGB(150, 125, 110), LightColor = Color3.fromRGB(255, 225, 190), LightDirection = Vector3.new(-0.6, -1, -0.8) }, sheetPanel)
make("UICorner", { CornerRadius = UDim.new(0, 10) }, view)
make("UIStroke", { Color = BRASS, Thickness = 1, Transparency = 0.4, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, view)
local viewCam = make("Camera", { FieldOfView = 35 }, view)
view.CurrentCamera = viewCam
local portrait
local shName = text({ Position = UDim2.fromOffset(22, 350), Size = UDim2.fromOffset(300, 38), Text = "", Font = Enum.Font.GothamBlack, TextSize = 34 }, sheetPanel)
local shRar = text({ Position = UDim2.fromOffset(22, 388), Size = UDim2.fromOffset(300, 22), Text = "", TextSize = 18 }, sheetPanel)
local shLevel = text({ Position = UDim2.fromOffset(22, 418), Size = UDim2.fromOffset(300, 26), Text = "", Font = Enum.Font.GothamBlack, TextSize = 22, TextColor3 = GOLD }, sheetPanel)
local xpBack = make("Frame", { Position = UDim2.fromOffset(22, 450), Size = UDim2.fromOffset(300, 20), BackgroundColor3 = Color3.fromRGB(45, 32, 26), BorderSizePixel = 0 }, sheetPanel)
make("UICorner", { CornerRadius = UDim.new(0, 10) }, xpBack)
local xpFill = make("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = GOLD, BorderSizePixel = 0 }, xpBack)
make("UICorner", { CornerRadius = UDim.new(0, 10) }, xpFill)
make("UIGradient", { Color = ColorSequence.new(Color3.fromRGB(255, 225, 140), Color3.fromRGB(240, 150, 40)) }, xpFill)
local xpText = text({ Size = UDim2.fromScale(1, 1), Text = "", TextSize = 13, TextStrokeTransparency = 0.3, ZIndex = 2 }, xpBack)
local shRecord = text({ Position = UDim2.fromOffset(22, 478), Size = UDim2.fromOffset(300, 20), Text = "", Font = Enum.Font.GothamMedium, TextSize = 15,
	TextColor3 = Color3.fromRGB(225, 215, 200) }, sheetPanel)
text({ Position = UDim2.fromOffset(22, 500), Size = UDim2.fromOffset(300, 30), TextWrapped = true, Font = Enum.Font.GothamMedium, TextSize = 13,
	TextColor3 = Color3.fromRGB(180, 170, 155), Text = ("Victoire : +%d XP  ·  Défaite : +%d XP\nUn bonus au hasard à chaque niveau"):format(Catalog.XP_WIN, Catalog.XP_LOSS) }, sheetPanel)
text({ Position = UDim2.fromOffset(348, 18), Size = UDim2.fromOffset(420, 40), Text = "FICHE DE LA BRUTE", Font = Enum.Font.GothamBlack, TextSize = 28,
	TextColor3 = GOLD, TextXAlignment = Enum.TextXAlignment.Left }, sheetPanel)
local closeBtn = button(sheetPanel, { Name = "CloseButton", AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 22, 1, -12), Size = UDim2.fromOffset(300, 40) },
	"FERMER", Color3.fromRGB(160, 150, 145), Color3.fromRGB(85, 76, 72), 18)
local list = make("ScrollingFrame", { Position = UDim2.fromOffset(348, 68), Size = UDim2.new(1, -366, 1, -84), BackgroundTransparency = 1, BorderSizePixel = 0,
	ScrollBarThickness = 6, ScrollBarImageColor3 = BRASS, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
	ScrollingDirection = Enum.ScrollingDirection.Y }, sheetPanel)
make("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, list)

-- fondu au noir (transitions dojo <-> arène)
local fade = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 50 }, gui)

-- étiquettes au-dessus des estrades (cliquables), placées à l'écran à chaque frame
local tagLayer = make("Frame", { Name = "Tags", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 0 }, gui)
local tags = {}
for i, x in ipairs(SLOT_X) do
	local btn = scaled(make("TextButton", { Name = "DojoTag" .. i, AnchorPoint = Vector2.new(0.5, 1), Size = UDim2.fromOffset(220, 76),
		BackgroundTransparency = 1, Text = "" }, tagLayer))
	local arrow = text({ Size = UDim2.new(1, 0, 0, 20), Text = "▼", TextSize = 18, TextColor3 = GOLD, Visible = false }, btn)
	local n = text({ Position = UDim2.fromOffset(0, 20), Size = UDim2.new(1, 0, 0, 30), Text = "", Font = Enum.Font.GothamBlack, TextSize = 26, TextStrokeTransparency = 0.25 }, btn)
	local r = text({ Position = UDim2.fromOffset(0, 50), Size = UDim2.new(1, 0, 0, 20), Text = "", TextSize = 16, TextStrokeTransparency = 0.25 }, btn)
	tags[i] = { world = ORIGIN * Vector3.new(x, 8.6, SLOT_Z), btn = btn, name = n, rar = r, arrow = arrow }
end
rescale()
cam:GetPropertyChangedSignal("ViewportSize"):Connect(rescale)

-------------------------------------------------------------------------------
-- ÉTAT ET LOGIQUE
-------------------------------------------------------------------------------
local slots = {}      -- i -> brute (table du serveur) ou nil
local slotModels = {} -- i -> { id, model }
local selected = 1
local busyUI = false  -- une action est en cours
local inDojo = true
local focusSlot = nil -- caméra rapprochée sur une estrade
local releaseArmed = false

local function countBrutes()
	local n = 0
	for i = 1, MAX do if slots[i] then n += 1 end end
	return n
end
local function firstFree()
	for i = 1, MAX do if not slots[i] then return i end end
end

local function dissolve(model)
	rigs[model] = nil
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("BasePart") and d.Transparency < 1 then tween(d, 0.45, { Transparency = 1 }) end
		if d:IsA("Decal") then tween(d, 0.45, { Transparency = 1 }) end
	end
	task.delay(0.5, function() model:Destroy() end)
end

local function spawnSlot(i, b)
	local entry = { id = b.id }
	slotModels[i] = entry
	task.spawn(function()
		local m = newBruteModel(b, slotCF(i))
		if not m then return end
		if slotModels[i] ~= entry then m:Destroy() return end
		entry.model = m
	end)
	return entry
end

local function waitModel(entry, timeout)
	local t0 = os.clock()
	while not entry.model and os.clock() - t0 < (timeout or 6) do task.wait() end
	return entry.model
end

-- range la liste du serveur dans les emplacements (une brute garde sa place)
local function syncSlots(list)
	local ids = {}
	for _, b in ipairs(list) do ids[b.id] = b end
	for i = 1, MAX do
		if slots[i] and not ids[slots[i].id] then slots[i] = nil end
		if slots[i] then slots[i] = ids[slots[i].id] end -- données à jour (victoires...)
	end
	for _, b in ipairs(list) do
		local placed = false
		for i = 1, MAX do if slots[i] and slots[i].id == b.id then placed = true end end
		if not placed then
			local i = firstFree()
			if i then slots[i] = b end
		end
	end
	for i = 1, MAX do
		local s, e = slots[i], slotModels[i]
		if e and (not s or e.id ~= s.id) then
			if e.model then dissolve(e.model) end
			slotModels[i], e = nil, nil
		end
		if s and not e then spawnSlot(i, s) end
	end
end

local function plural(n, word) return ("%d %s%s"):format(n, word, n > 1 and "s" or "") end

local function refreshUI()
	local n = countBrutes()
	countLabel.Text = ("Tes brutes : %d / %d"):format(n, MAX)
	local busy = fx:GetAttribute("Busy") == true

	for i = 1, MAX do
		local b, tg = slots[i], tags[i]
		local sel = i == selected
		if b then
			local rar = Catalog.rarity(b.rarity)
			local rc = Catalog.color(rar.color)
			tg.name.Text, tg.name.TextColor3 = b.name, sel and GOLD or WHITE
			tg.rar.Text, tg.rar.TextColor3 = ("Niv. %d · %s"):format(b.level or 1, rar.label), rc
			rings[i].Color, rings[i].Transparency = rc, sel and 0.05 or 0.45
		else
			tg.name.Text, tg.name.TextColor3 = "+", sel and GOLD or Color3.fromRGB(200, 190, 175)
			tg.rar.Text, tg.rar.TextColor3 = "Emplacement libre", Color3.fromRGB(200, 190, 175)
			rings[i].Color, rings[i].Transparency = Color3.fromRGB(170, 160, 150), sel and 0.5 or 0.8
		end
		tg.arrow.Visible = sel
	end

	local b = slots[selected]
	if b then
		local rar = Catalog.rarity(b.rarity)
		local rc = Catalog.color(rar.color)
		local W = Catalog.WEAPONS[b.weapon]
		nameL.Text = b.name
		rarL.Text, rarL.TextColor3 = string.upper(rar.label) .. "  ·  " .. (W and W.title or b.weapon), rc
		statsL.Text = ("NIVEAU %d   ·   %d / %d XP   ·   %d arme%s, %d pouvoir%s"):format(b.level or 1, b.xp or 0, Catalog.xpToNext(b.level or 1),
			#b.weapons, #b.weapons > 1 and "s" or "", #b.powers, #b.powers > 1 and "s" or "")
		recordL.Text = ("%d vict. · %d déf."):format(b.wins or 0, b.losses or 0)
		infoStroke.Color = rc
		releaseBtn.Visible = true
		sheetBtn.Visible = true
	else
		nameL.Text = n == 0 and "AUCUNE BRUTE" or "PLACE LIBRE"
		rarL.Text, rarL.TextColor3 = "Invoque une brute pour ce tatami", Color3.fromRGB(200, 190, 175)
		statsL.Text = "Arme, rareté et allure tirées au hasard"
		recordL.Text = ""
		infoStroke.Color = BRASS
		releaseBtn.Visible = false
		sheetBtn.Visible = false
	end
	if not releaseArmed then releaseBtn.Text = "Renvoyer" end

	fightBtn.set(b ~= nil and not busy and not busyUI)
	fightHint.Text = busy and "l'arène est occupée…" or (b and "contre un adversaire tiré au hasard" or "choisis d'abord une brute")
	local full = n >= MAX
	pullBtn.set(not full and not busyUI)
	pullBtn.label.Text = full and ("DOJO PLEIN  %d/%d"):format(n, MAX) or "INVOQUER UNE BRUTE"
	oddsL.Text = full and "Renvoie une brute pour faire de la place"
		or ("Gratuit  ·  <font color=\"#bebebe\">Commun %d%%</font> · <font color=\"#50a0ff\">Rare %d%%</font>\n<font color=\"#b95fff\">Épique %d%%</font> · <font color=\"#ffc33c\">Légendaire %d%%</font>"):format(
			Catalog.RARITIES[1].chance, Catalog.RARITIES[2].chance, Catalog.RARITIES[3].chance, Catalog.RARITIES[4].chance)

	-- arène
	local fightInfo = fx:GetAttribute("FightInfo") or ""
	arenaLabel.Text = busy and ("⚔  Combat en cours\n" .. fightInfo) or "⚔  L'arène est libre"
	arenaLabel.Size = busy and UDim2.new(1, -150, 1, 0) or UDim2.new(1, -32, 1, 0)
	watchBtn.button.Visible = busy

	-- projecteur
	tween(spot, 0.5, { CFrame = ORIGIN * at(SLOT_X[selected], 21, SLOT_Z + 3) }, Enum.EasingStyle.Sine)
end

local function selectSlot(i)
	if i < 1 or i > MAX then return end
	selected = i
	releaseArmed = false
	refreshUI()
end

local function apply(res)
	if type(res) == "table" and type(res.brutes) == "table" then
		syncSlots(res.brutes)
		if not slots[selected] then
			for i = 1, MAX do if slots[i] then selected = i break end end
		end
	end
	refreshUI()
end

local function invoke(...)
	local ok, res = pcall(remote.InvokeServer, remote, ...)
	if not ok then
		warn("[Dojo] " .. tostring(res))
		return nil
	end
	return res
end

-- effets 3D de l'invocation
local function summonFX(i, color)
	local base = at(SLOT_X[i], FLOOR_TOP, SLOT_Z)
	local pillarP = part(Vector3.new(18, 0.5, 0.5), base * CFrame.new(0, 9, 0) * CFrame.Angles(0, 0, rad(90)), color, M.Neon,
		{ Shape = Enum.PartType.Cylinder, Transparency = 0.1, CastShadow = false })
	tween(pillarP, 0.9, { Size = Vector3.new(18, 3.4, 3.4), Transparency = 0.35 }, Enum.EasingStyle.Sine, Enum.EasingDirection.In)
	local light = make("PointLight", { Range = 22, Brightness = 0, Color = color }, pillarP)
	tween(light, 0.9, { Brightness = 5 })
	-- rayons derrière la brute
	local rays = {}
	for k = 0, 7 do
		local r = part(Vector3.new(0.35, 16, 0.05), base * CFrame.new(0, 5, -2.2) * CFrame.Angles(0, 0, rad(k * 22.5)), color, M.Neon,
			{ Transparency = 1, CastShadow = false })
		tween(r, 0.6, { Transparency = 0.55 }, nil, nil, 0.5)
		rays[#rays + 1] = r
	end
	local spinning = true
	task.spawn(function()
		local a = 0
		while spinning do
			a += RunService.RenderStepped:Wait() * 0.6
			for k, r in ipairs(rays) do
				r.CFrame = ORIGIN * base * CFrame.new(0, 5, -2.2) * CFrame.Angles(0, 0, a + rad((k - 1) * 22.5))
			end
		end
	end)
	return function() -- éclat final
		local flash = part(Vector3.new(1, 1, 1), base * CFrame.new(0, 3, 0), color, M.Neon, { Shape = Enum.PartType.Ball, Transparency = 0, CastShadow = false })
		tween(flash, 0.5, { Size = Vector3.new(12, 12, 12), Transparency = 1 })
		tween(pillarP, 0.5, { Size = Vector3.new(18, 0.1, 0.1), Transparency = 1 })
		task.delay(0.6, function() flash:Destroy(); pillarP:Destroy() end)
		return function() -- fin : on retire les rayons
			spinning = false
			for _, r in ipairs(rays) do tween(r, 0.4, { Transparency = 1 }) end
			task.delay(0.45, function() for _, r in ipairs(rays) do r:Destroy() end end)
		end
	end
end

local function playSound(id, vol, pitch)
	local s = make("Sound", { SoundId = id, Volume = vol or 0.6, PlaybackSpeed = pitch or 1 }, gui)
	s:Play()
	s.Ended:Connect(function() s:Destroy() end)
end

-- carte au centre bas (nouvelle brute, montée de niveau) ; attend CONTINUER
local function showCard(top, title, line, color, sub)
	rvTop.Text = top
	rvName.Text = title
	rvRar.Text, rvRar.TextColor3 = line, color
	rvStats.Text = sub or ""
	revealStroke.Color = color
	revealScale.Scale = 0.6 * uiS
	reveal.Visible = true
	tween(revealScale, 0.35, { Scale = uiS }, Enum.EasingStyle.Back)
	if UserInputService.PreferredInput == Enum.PreferredInput.Gamepad then GuiService.SelectedObject = okBtn.button end
	okBtn.button.Activated:Wait()
	reveal.Visible = false
end

local function statLine(b)
	local parts = {}
	for _, s in ipairs(Catalog.STATS) do table.insert(parts, s.label .. " " .. (b.stats[s.id] or 0)) end
	return table.concat(parts, "  ·  ")
end

local function doPull()
	if busyUI or not pullBtn.enabled then return end
	local i = firstFree()
	if not i then return end
	busyUI = true
	selectSlot(i)
	focusSlot = i
	bar.Visible = false
	local res = invoke("pull")
	if not res or res.err or not res.new then
		focusSlot, bar.Visible, busyUI = nil, true, false
		apply(res)
		toast(res and res.err == "full" and "Ton dojo est plein (3/3)" or "Invocation impossible, réessaie", RED)
		return
	end
	local nb = res.new
	local rar = Catalog.rarity(nb.rarity)
	local rc = Catalog.color(rar.color)
	local burst = summonFX(i, rc)
	playSound("rbxasset://sounds/swordlunge.wav", 0.5, 0.6)
	task.wait(1)
	apply(res)
	local entry = slotModels[i]
	if entry then waitModel(entry, 6) end
	local finish = burst()
	playSound("rbxasset://sounds/unsheath.wav", 0.8, rar.id == "legendary" and 0.7 or 1)
	showCard("NOUVELLE BRUTE !", nb.name, string.upper(rar.label) .. "  ·  "
		.. (Catalog.WEAPONS[nb.weapon] and Catalog.WEAPONS[nb.weapon].title or nb.weapon) .. "  ·  Niv. 1", rc, statLine(nb))
	finish()
	focusSlot = nil
	bar.Visible = true
	busyUI = false
	refreshUI()
	if UserInputService.PreferredInput == Enum.PreferredInput.Gamepad then GuiService.SelectedObject = fightBtn.button end
end

local function doRelease()
	local b = slots[selected]
	if busyUI or not b then return end
	if not releaseArmed then
		releaseArmed = true
		releaseBtn.Text = "Confirmer ?"
		task.delay(3, function()
			if releaseArmed then releaseArmed = false; releaseBtn.Text = "Renvoyer" end
		end)
		return
	end
	releaseArmed = false
	busyUI = true
	local res = invoke("release", b.id)
	busyUI = false
	apply(res)
	if res and not slots[selected] then toast(b.name .. " quitte le dojo", Color3.fromRGB(230, 220, 205), 2) end
end

-- remplit la fiche d'une brute
local sheetOpen = false
local rowOrder = 0
local function row(h)
	rowOrder += 1
	return make("Frame", { LayoutOrder = rowOrder, BackgroundTransparency = 1, Size = UDim2.new(1, -12, 0, h) }, list)
end
local function sectionTitle(t)
	local r = row(34)
	text({ Position = UDim2.fromOffset(0, 8), Size = UDim2.new(1, 0, 0, 24), Text = t, Font = Enum.Font.GothamBlack, TextSize = 19, TextColor3 = GOLD,
		TextXAlignment = Enum.TextXAlignment.Left }, r)
end
local function note(t, h)
	local r = row(h or 20)
	text({ Size = UDim2.fromScale(1, 1), Text = t, Font = Enum.Font.GothamMedium, TextSize = 14, TextColor3 = Color3.fromRGB(200, 190, 175),
		TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, TextWrapped = true }, r)
end
local PURPLE = Color3.fromRGB(185, 95, 255)

local function fillSheet(b)
	for _, c in ipairs(list:GetChildren()) do
		if not c:IsA("UIListLayout") then c:Destroy() end
	end
	rowOrder = 0
	local rar = Catalog.rarity(b.rarity)
	local rc = Catalog.color(rar.color)
	local D = Catalog.derived(b)
	local W1 = Catalog.WEAPONS[b.weapon]
	shName.Text = b.name
	shRar.Text, shRar.TextColor3 = string.upper(rar.label) .. "  ·  " .. (W1 and W1.title or b.weapon), rc
	shLevel.Text = "NIVEAU " .. b.level
	local need = Catalog.xpToNext(b.level)
	xpFill.Size = UDim2.fromScale(math.clamp(b.xp / need, 0, 1), 1)
	xpText.Text = ("%d / %d XP"):format(b.xp, need)
	shRecord.Text = plural(b.wins or 0, "victoire") .. "  ·  " .. plural(b.losses or 0, "défaite")
	sheetStroke.Color = rc

	sectionTitle("CARACTÉRISTIQUES")
	for _, s in ipairs(Catalog.STATS) do
		local v = b.stats[s.id] or 0
		local r = row(26)
		text({ Size = UDim2.new(0, 150, 1, 0), Text = s.icon .. "  " .. s.label, TextSize = 17, TextXAlignment = Enum.TextXAlignment.Left }, r)
		text({ Position = UDim2.fromOffset(150, 0), Size = UDim2.new(0, 34, 1, 0), Text = tostring(v), Font = Enum.Font.GothamBlack, TextSize = 19, TextColor3 = GOLD }, r)
		local back = make("Frame", { Position = UDim2.new(0, 192, 0.5, -6), Size = UDim2.fromOffset(160, 12), BackgroundColor3 = Color3.fromRGB(45, 32, 26), BorderSizePixel = 0 }, r)
		make("UICorner", { CornerRadius = UDim.new(0, 6) }, back)
		local fillF = make("Frame", { Size = UDim2.fromScale(math.clamp(v / 12, 0.05, 1), 1), BackgroundColor3 = GOLD, BorderSizePixel = 0 }, back)
		make("UICorner", { CornerRadius = UDim.new(0, 6) }, fillF)
		text({ Position = UDim2.fromOffset(366, 0), Size = UDim2.new(1, -366, 1, 0), Text = s.desc, Font = Enum.Font.GothamMedium, TextSize = 13,
			TextColor3 = Color3.fromRGB(200, 190, 175), TextXAlignment = Enum.TextXAlignment.Left }, r)
	end
	note(("❤ %d PV    ·    ⚔ dégâts ×%.2f    ·    🌀 évitement ×%.2f    ·    ⚡ initiative ×%.2f"):format(D.maxHP, D.dmgMul, D.evade, D.speed))

	local all = 0
	for _, id in ipairs(Catalog.weaponIds()) do
		if not Catalog.WEAPONS[id].innate then all += 1 end
	end
	sectionTitle(("ARMES   %d"):format(#b.weapons))
	local r = row(math.ceil(#b.weapons / 4) * 74 - 8)
	make("UIGridLayout", { CellSize = UDim2.fromOffset(134, 66), CellPadding = UDim2.fromOffset(8, 8), SortOrder = Enum.SortOrder.LayoutOrder }, r)
	for i, id in ipairs(b.weapons) do
		local W = Catalog.WEAPONS[id]
		local chip = panel({ LayoutOrder = i, BackgroundColor3 = Color3.fromRGB(45, 30, 22) }, r, id == b.weapon and GOLD or Color3.fromRGB(80, 160, 255))
		text({ Position = UDim2.fromOffset(0, 6), Size = UDim2.new(1, 0, 0, 22), Text = (id == b.weapon and "★ " or "") .. (W and W.label or id), Font = Enum.Font.GothamBlack, TextSize = 19 }, chip)
		text({ Position = UDim2.fromOffset(0, 29), Size = UDim2.new(1, 0, 0, 15), Text = ("Dégâts ×%.2f"):format(W and W.dmg or 1),
			Font = Enum.Font.GothamBold, TextSize = 12, TextColor3 = GOLD }, chip)
		text({ Position = UDim2.fromOffset(4, 45), Size = UDim2.new(1, -8, 0, 15), Text = W and W.desc or "", TextScaled = true,
			Font = Enum.Font.GothamMedium, TextColor3 = Color3.fromRGB(210, 200, 185) }, chip)
	end
	note((#b.weapons > 1 and "Elle change d'arme pendant les combats. " or "")
		.. ("Armes à gagner en montant de niveau : %d. Désarmée par un coup puissant, elle se bat à mains nues."):format(all), 36)

	sectionTitle(("POUVOIRS   %d / %d"):format(#b.powers, #Catalog.POWERS))
	if #b.powers == 0 then note("Aucun pouvoir pour l'instant : ils se gagnent en montant de niveau.") end
	for _, id in ipairs(b.powers) do
		local p = Catalog.power(id)
		local card = panel({ Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(45, 30, 22) }, row(48), PURPLE)
		text({ Position = UDim2.fromOffset(14, 5), Size = UDim2.new(1, -28, 0, 20), Text = "✦  " .. p.label, Font = Enum.Font.GothamBlack, TextSize = 17,
			TextXAlignment = Enum.TextXAlignment.Left }, card)
		text({ Position = UDim2.fromOffset(14, 26), Size = UDim2.new(1, -28, 0, 16), Text = p.desc, Font = Enum.Font.GothamMedium, TextSize = 13,
			TextColor3 = Color3.fromRGB(210, 200, 185), TextXAlignment = Enum.TextXAlignment.Left }, card)
	end

	sectionTitle("PROGRESSION")
	if #b.history == 0 then
		note("Gagne de l'expérience en combattant : chaque niveau donne un bonus au hasard (arme, pouvoir ou caractéristique).", 36)
	end
	for k = #b.history, 1, -1 do
		local h = b.history[k]
		local rr = row(22)
		text({ Size = UDim2.new(0, 70, 1, 0), Text = "Niv. " .. tostring(h.level), Font = Enum.Font.GothamBlack, TextSize = 15, TextColor3 = GOLD,
			TextXAlignment = Enum.TextXAlignment.Left }, rr)
		text({ Position = UDim2.fromOffset(70, 0), Size = UDim2.new(1, -70, 1, 0), Text = Catalog.bonusText(h), TextSize = 15,
			TextColor3 = h.kind == "power" and PURPLE or h.kind == "weapon" and Color3.fromRGB(120, 180, 255) or WHITE,
			TextXAlignment = Enum.TextXAlignment.Left }, rr)
	end
	list.CanvasPosition = Vector2.zero

	-- portrait 3D (copie de la brute exposée sur son estrade)
	if portrait then portrait:Destroy(); portrait = nil end
	local e = slotModels[selected]
	if e and e.model then
		local ok, c = pcall(function() return e.model:Clone() end)
		local hrp = ok and c and c:FindFirstChild("HumanoidRootPart")
		if hrp then
			portrait = c
			c.Parent = view
			local center = hrp.Position + Vector3.new(0, 0.4, 0)
			viewCam.CFrame = CFrame.lookAt(center + hrp.CFrame.LookVector * 10 + hrp.CFrame.RightVector * 2.5 + Vector3.new(0, 1.5, 0), center)
		elseif ok and c then
			c:Destroy()
		end
	end
end

local function openSheet()
	local b = slots[selected]
	if busyUI or not b then return end
	fillSheet(b)
	sheetOpen = true
	sheet.Visible = true
	sheetPanel.Position = UDim2.new(0.5, 0, 0.5, 30)
	tween(sheetPanel, 0.25, { Position = UDim2.fromScale(0.5, 0.5) }, Enum.EasingStyle.Back)
	if UserInputService.PreferredInput == Enum.PreferredInput.Gamepad then GuiService.SelectedObject = closeBtn.button end
end
local function closeSheet()
	sheetOpen = false
	sheet.Visible = false
	if portrait then portrait:Destroy(); portrait = nil end
	if UserInputService.PreferredInput == Enum.PreferredInput.Gamepad then GuiService.SelectedObject = fightBtn.button end
end

-- HUD du combat : caché tant qu'on est dans le dojo
local function setHUD(on)
	local h = pgui:FindFirstChild("ArenaHUD")
	if h then h.Enabled = on end
end
pgui.ChildAdded:Connect(function(c)
	if c.Name == "ArenaHUD" and c:IsA("ScreenGui") then c.Enabled = not inDojo end
end)

-- éclairage : celui du dojo, ou celui de l'arène tirée (appliqué ici, côté joueur,
-- pour que le dojo garde toujours sa propre lumière)
local function dojoLighting(on)
	local info = Catalog.arena(fx and fx:GetAttribute("Arena")) or Catalog.ARENAS[1]
	Catalog.applyLight(Lighting, on and Catalog.DOJO_LIGHT or info.light)
end
Lighting.ChildAdded:Connect(function(c)
	if c:IsA("Atmosphere") or c:IsA("ColorCorrectionEffect") then task.defer(function() dojoLighting(inDojo) end) end
end)
if fx then
	fx:GetAttributeChangedSignal("Arena"):Connect(function()
		if not inDojo then dojoLighting(false) end
	end)
end

local function setDojoVisible(on)
	inDojo = on
	root.Visible = on
	tagLayer.Visible = on
	player:SetAttribute("InMenu", on)
	setHUD(not on)
	dojoLighting(on)
	speedBtn.Visible = not on
	if on then
		cam.FieldOfView = 50
	elseif GuiService.SelectedObject and GuiService.SelectedObject:IsDescendantOf(gui) then
		GuiService.SelectedObject = nil
	end
end

local function transition(on)
	tween(fade, 0.35, { BackgroundTransparency = 0 })
	task.wait(0.38)
	setDojoVisible(on)
	if on then apply(invoke("get")) end
	task.wait(on and 1 or 0.1) -- laisse l'éclairage du dojo se recalculer derrière le noir
	tween(fade, 0.5, { BackgroundTransparency = 1 })
end

local function doFight()
	local b = slots[selected]
	if busyUI or not b or not fightBtn.enabled then return end
	busyUI = true
	refreshUI()
	local res = invoke("fight", b.id)
	busyUI = false
	if res and res.ok then
		transition(false)
	else
		apply(res)
		toast(res and res.err == "busy" and "L'arène est occupée : réessaie dans un instant" or "Combat impossible pour l'instant", RED)
	end
end

local function doWatch()
	if busyUI or not inDojo then return end
	transition(false)
end

local function toggleSpeed()
	if inDojo or not fx then return end
	local want = (fx:GetAttribute("Speed") or 1) >= 2 and 1 or 2
	local res = invoke("speed", want)
	if res and res.err == "notOwner" then
		toast("Seul le joueur qui a lancé le combat peut changer la vitesse", RED)
	end
end

-- branchements
fightBtn.button.Activated:Connect(doFight)
speedBtn.Activated:Connect(toggleSpeed)
UserInputService.InputBegan:Connect(function(input, gp)
	if gp or inDojo then return end
	if input.KeyCode == Enum.KeyCode.V or input.KeyCode == Enum.KeyCode.ButtonY then task.spawn(toggleSpeed) end
end)
pullBtn.button.Activated:Connect(doPull)
releaseBtn.Activated:Connect(doRelease)
sheetBtn.Activated:Connect(openSheet)
closeBtn.button.Activated:Connect(closeSheet)
watchBtn.button.Activated:Connect(doWatch)
for i, tg in ipairs(tags) do
	tg.btn.Activated:Connect(function()
		if busyUI then return end
		if slots[i] then
			if selected == i then openSheet() else selectSlot(i) end
		elseif selected == i then
			doPull()
		else
			selectSlot(i)
		end
	end)
end
-- clavier / manette : gauche-droite pour changer de brute
UserInputService.InputBegan:Connect(function(input, gp)
	if not inDojo or busyUI then return end
	if gp and input.UserInputType == Enum.UserInputType.Keyboard then return end -- chat, etc.
	local k = input.KeyCode
	if sheetOpen and (k == Enum.KeyCode.Escape or k == Enum.KeyCode.ButtonB) then closeSheet() return end
	local step = (k == Enum.KeyCode.Left or k == Enum.KeyCode.ButtonL1) and -1 or (k == Enum.KeyCode.Right or k == Enum.KeyCode.ButtonR1) and 1 or 0
	if step == 0 then return end
	local i = selected
	for _ = 1, MAX do
		i = (i - 1 + step) % MAX + 1
		if slots[i] or not sheetOpen then break end -- fiche ouverte : on passe d'une brute à l'autre
	end
	selectSlot(i)
	if sheetOpen and slots[selected] then fillSheet(slots[selected]) end
end)

fx:GetAttributeChangedSignal("Busy"):Connect(refreshUI)
fx:GetAttributeChangedSignal("FightInfo"):Connect(refreshUI)
fx.OnClientEvent:Connect(function(kind, data)
	if kind ~= "fightEnd" then return end
	task.spawn(function()
		if not inDojo then transition(true) end
		if type(data) == "table" and data.owner == player.UserId then
			local xp = ("   (+%d XP)"):format(tonumber(data.xp) or 0)
			if data.won then
				toast("VICTOIRE !  " .. tostring(data.brute) .. " remporte le combat" .. xp, GOLD, 3.5)
			else
				toast("DÉFAITE…  " .. tostring(data.brute) .. " s'incline face à " .. tostring(data.winner) .. xp, RED, 3.5)
			end
			-- montée(s) de niveau : un bonus tiré au hasard par niveau
			local ups = type(data.levelUps) == "table" and data.levelUps or {}
			if #ups > 0 and not busyUI then
				for i = 1, MAX do
					if slots[i] and slots[i].id == data.bruteId then selectSlot(i) end
				end
				busyUI = true
				bar.Visible = false
				focusSlot = selected
				task.wait(1.2)
				local burst = summonFX(selected, GOLD)
				playSound("rbxasset://sounds/swordlunge.wav", 0.5, 0.8)
				task.wait(0.8)
				local finish = burst()
				playSound("rbxasset://sounds/unsheath.wav", 0.8, 1.1)
				for _, up in ipairs(ups) do
					local c = up.kind == "power" and Color3.fromRGB(185, 95, 255) or up.kind == "weapon" and Color3.fromRGB(80, 160, 255) or GOLD
					showCard(("NIVEAU %d !"):format(tonumber(up.level) or 0), tostring(data.brute), Catalog.bonusText(up), c, Catalog.bonusDesc(up))
				end
				finish()
				focusSlot = nil
				bar.Visible = true
				busyUI = false
				refreshUI()
			end
		end
	end)
end)

-- caméra du dojo
local camX, t = 0, 0
local camDist = 30
RunService:BindToRenderStep("ArenaDojoCam", Enum.RenderPriority.Camera.Value + 2, function(dt)
	if not inDojo then return end
	t += dt
	cam.CameraType = Enum.CameraType.Scriptable
	local k = 1 - math.exp(-dt * 3)
	local tx = focusSlot and SLOT_X[focusSlot] or SLOT_X[selected] * 0.35
	camX += (tx - camX) * k
	camDist += ((focusSlot and 17 or 30) - camDist) * k
	local pos = Vector3.new(camX * 0.8 + sin(t * 0.23) * 0.6, 5.5 + camDist * 0.1 + sin(t * 0.31) * 0.15, SLOT_Z + camDist)
	local look = Vector3.new(camX, focusSlot and 2.4 or 6.2, SLOT_Z - 3)
	cam.CFrame = ORIGIN * CFrame.lookAt(pos, look)
	cam.FieldOfView = 50
	-- étiquettes qui suivent les estrades
	for _, tg in ipairs(tags) do
		local v, onScreen = cam:WorldToViewportPoint(tg.world)
		tg.btn.Visible = onScreen and not focusSlot
		tg.btn.Position = UDim2.fromOffset(v.X, v.Y)
	end
end)

-- manette : on sélectionne COMBATTRE (ou INVOQUER) d'office
local function padFocus()
	if UserInputService.PreferredInput == Enum.PreferredInput.Gamepad and inDojo and not busyUI then
		GuiService.SelectedObject = slots[selected] and fightBtn.button or pullBtn.button
	end
end
UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(padFocus)

-- démarrage
setDojoVisible(true)
refreshUI()
task.spawn(function()
	local res
	for _ = 1, 5 do
		res = invoke("get")
		if res then break end
		task.wait(1)
	end
	apply(res)
	padFocus()
	if countBrutes() == 0 then
		toast("Bienvenue au dojo ! Invoque ta première brute", GOLD, 4)
	end
end)
