--[[
	🦴 POSES DES PNJ — à mettre dans un LocalScript :
	   StarterPlayer > StarterPlayerScripts

	Les rigs R15 récents utilisent des AnimationConstraint au lieu des Motor6D :
	on ne peut plus écrire C0. Le serveur (ArenaCombat) envoie donc chaque pose
	cible ; ce script l'interpole et la multiplie dans Transform à chaque frame,
	par-dessus les clips d'animation éventuels (méthode recommandée par Roblox).
]]

local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local fx = ReplicatedStorage:WaitForChild("ArenaFX", 30)
if not fx then return end

local I = CFrame.identity
local rad, sin, cos, clamp = math.rad, math.sin, math.cos, math.clamp
local function R(x, y, z) return CFrame.fromEulerAnglesYXZ(rad(x or 0), rad(y or 0), rad(z or 0)) end

-- mêmes noms que dans ArenaCombat
local JOINTS = {
	Root = { "LowerTorso", "Root" }, Waist = { "UpperTorso", "Waist" }, Neck = { "Head", "Neck" },
	RS = { "RightUpperArm", "RightShoulder" }, RE = { "RightLowerArm", "RightElbow" }, RW = { "RightHand", "RightWrist" },
	LS = { "LeftUpperArm", "LeftShoulder" }, LE = { "LeftLowerArm", "LeftElbow" }, LW = { "LeftHand", "LeftWrist" },
	RH = { "RightUpperLeg", "RightHip" }, RK = { "RightLowerLeg", "RightKnee" }, RA = { "RightFoot", "RightAnkle" },
	LH = { "LeftUpperLeg", "LeftHip" }, LK = { "LeftLowerLeg", "LeftKnee" }, LA = { "LeftFoot", "LeftAnkle" },
}

local Ease = {
	linear = function(a) return a end,
	out    = function(a) return 1 - (1 - a) ^ 3 end,
	inn    = function(a) return a ^ 3 end,
	inOut  = function(a) return a < 0.5 and 4 * a ^ 3 or 1 - (-2 * a + 2) ^ 3 / 2 end,
	back   = function(a) local c1 = 1.70158; local c3 = c1 + 1; return 1 + c3 * (a - 1) ^ 3 + c1 * (a - 1) ^ 2 end,
}

local clock = 0
local rigs = {} -- model -> état

local function getRig(model)
	local s = rigs[model]
	if s then return s end
	s = { joints = {}, from = {}, to = {}, cur = {}, lastIn = {}, lastOut = {},
		t0 = 0, dur = 1e-3, ease = Ease.linear, gaitAmt = 0, gaitPhase = 0 }
	for key, info in pairs(JOINTS) do
		local part = model:FindFirstChild(info[1])
		local j = part and part:FindFirstChild(info[2])
		-- les Motor6D (anciens rigs) sont posés directement par le serveur
		if j and j:IsA("AnimationConstraint") then
			s.joints[key] = j
			s.from[key], s.to[key], s.cur[key] = I, I, I
		end
	end
	if next(s.joints) == nil then return nil end
	local hum = model:FindFirstChildOfClass("Humanoid")
	s.animator = hum and hum:FindFirstChildOfClass("Animator")
	rigs[model] = s
	return s
end

fx.OnClientEvent:Connect(function(kind, model, pose, dur, easeName)
	if kind ~= "pose" or typeof(model) ~= "Instance" then return end
	local s = getRig(model)
	if not s then return end
	for k in pairs(s.joints) do
		s.from[k] = s.cur[k] or I
		s.to[k] = pose[k] or I
	end
	s.t0, s.dur, s.ease = clock, math.max(dur or 0.2, 1e-3), Ease[easeName] or Ease.inOut
end)

RunService.PreSimulation:Connect(function(dt)
	local sdt = dt * (fx:GetAttribute("TimeScale") or 1)
	clock += sdt
	for model, s in pairs(rigs) do
		if not model.Parent then rigs[model] = nil; continue end

		-- cycle de marche (couche additive sur les jambes), comme côté serveur
		local walking = model:GetAttribute("Walk") == true
		s.gaitAmt += ((walking and 1 or 0) - s.gaitAmt) * math.min(1, sdt * 10)
		s.gaitPhase += sdt * 11
		local gs, gc = sin(s.gaitPhase) * s.gaitAmt, cos(s.gaitPhase) * s.gaitAmt
		local gait = s.gaitAmt > 0.01 and {
			RH = R(gs * 28, 0, 0), LH = R(-gs * 28, 0, 0),
			RK = R(-math.max(0, gc) * 35, 0, 0), LK = R(-math.max(0, -gc) * 35, 0, 0),
			Root = CFrame.new(0, math.abs(gc) * 0.12, 0),
		} or nil

		local a = s.ease(clamp((clock - s.t0) / s.dur, 0, 1))
		-- aucun clip en cours : la pose part du neutre (sinon la dernière image
		-- d'un clip arrêté resterait collée, ex. accroupi après une parade)
		if not s.animator or not s.animator.Parent then
			local hum = model:FindFirstChildOfClass("Humanoid")
			s.animator = hum and hum:FindFirstChildOfClass("Animator")
		end
		local clipOn = s.animator ~= nil and #s.animator:GetPlayingAnimationTracks() > 0
		for k, j in pairs(s.joints) do
			local cur = s.from[k]:Lerp(s.to[k], a)
			s.cur[k] = cur
			local g = gait and gait[k]
			local offset = g and cur * g or cur
			-- Transform est réécrit par l'Animator quand un clip joue ; sinon il
			-- garde notre dernière valeur : on repart alors de la base précédente
			-- pour ne pas empiler la pose sur elle-même à chaque frame.
			local t = clipOn and j.Transform or I
			local lastOut = s.lastOut[k]
			if clipOn and lastOut and t:FuzzyEq(lastOut, 1e-4) then t = s.lastIn[k] end
			s.lastIn[k] = t
			local out = offset * t
			j.Transform = out
			s.lastOut[k] = out
		end
	end
end)
