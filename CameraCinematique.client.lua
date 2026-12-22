--[[
	🎥 CAMÉRA CINÉMATIQUE — à mettre dans un LocalScript :
	   StarterPlayer > StarterPlayerScripts
	Touche C : active / désactive la caméra cinématique.
	Réagit aux tremblements et au ralenti envoyés par ArenaCombat.
]]

local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local cam = workspace.CurrentCamera
local cinematic = true
local shake, slow = 0, false
local angle, t = 0, 0
local baseCF = nil

local fx = ReplicatedStorage:WaitForChild("ArenaFX", 30)

-- Vue 2D sans perspective : utilise la caméra orthographique si elle est dispo
-- (bêta Studio : File > Beta Features > Orthographic Camera). Sinon : perspective.
local ortho = false
local function setOrtho(on)
	local ok = pcall(function()
		cam.ProjectionType = on and Enum.ProjectionType.Orthographic or Enum.ProjectionType.Perspective
		if on then cam.OrthographicSize = 24 end
	end)
	ortho = on and ok and cam.ProjectionType == Enum.ProjectionType.Orthographic
end
if fx and fx:GetAttribute("Style") == "duel" then setOrtho(true) end
if fx then
	fx.OnClientEvent:Connect(function(kind, v)
		if kind == "shake" then
			shake = math.max(shake, v)
		elseif kind == "slowmo" then
			slow = v
		end
	end)
end

UserInputService.InputBegan:Connect(function(input, gp)
	if gp then return end
	if input.KeyCode == Enum.KeyCode.C then
		cinematic = not cinematic
		if not cinematic then
			if ortho then setOrtho(false) end
			cam.CameraType = Enum.CameraType.Custom
			cam.FieldOfView = 70
		else
			baseCF = nil
			if fx and fx:GetAttribute("Style") == "duel" then setOrtho(true) end
		end
	end
end)

local function getFighters()
	local arena = workspace:FindFirstChild("CombatArena")
	local folder = arena and arena:FindFirstChild("Fighters")
	if not folder then return end
	local list = {}
	for _, m in ipairs(folder:GetChildren()) do
		local r = m:FindFirstChild("HumanoidRootPart")
		if r then table.insert(list, r) end
	end
	if #list >= 2 then return list[1], list[2] end
end

local player = game:GetService("Players").LocalPlayer
local wasMenu = false

RunService:BindToRenderStep("ArenaCinematic", Enum.RenderPriority.Camera.Value + 1, function(dt)
	-- DOJO (ArenaDojo) : c'est le dojo qui place la caméra
	if player:GetAttribute("InMenu") then
		if ortho then setOrtho(false) end
		wasMenu = true
		return
	elseif wasMenu then
		wasMenu, baseCF = false, nil
		if cinematic and fx and fx:GetAttribute("Style") == "duel" then setOrtho(true) end
	end
	if not cinematic then return end
	local a, b = getFighters()
	if not a then return end
	cam.CameraType = Enum.CameraType.Scriptable
	t += dt

	local mid = (a.Position + b.Position) / 2
	local dist = ((a.Position - b.Position) * Vector3.new(1, 0, 1)).Magnitude

	-- DUEL : vue de côté fixe (le combat se joue sur l'axe X)
	if fx and fx:GetAttribute("Style") == "duel" then
		local floorY = a.Position.Y - 2.6
		-- on suit un peu le centre de l'action, sans trop bouger
		local cx = mid.X * 0.5
		local focus = Vector3.new(cx, floorY + 4.5, 0)
		local target = CFrame.lookAt(focus + Vector3.new(0, 3, 27), focus)
		baseCF = baseCF and baseCF:Lerp(target, 1 - math.exp(-dt * 3)) or target
		local cf = baseCF
		if shake > 0.01 then
			local s = shake * 0.6
			cf = cf * CFrame.new((math.random() - 0.5) * s, (math.random() - 0.5) * s, 0)
			shake *= math.exp(-dt * 7)
		end
		cam.CFrame = cf
		-- léger zoom pendant le ralenti final
		local size = slow and 17 or 24
		if ortho then
			cam.OrthographicSize += (size - cam.OrthographicSize) * (1 - math.exp(-dt * 3))
		else
			local fovTarget = slow and 36 or 50
			cam.FieldOfView += (fovTarget - cam.FieldOfView) * (1 - math.exp(-dt * 3))
		end
		return
	end

	angle += dt * (slow and 0.04 or 0.13)
	local radius = slow and (9 + dist * 0.5) or (17 + dist * 0.9)
	local height = slow and 2.5 or (6 + math.sin(t * 0.3) * 2)
	local pos = mid + Vector3.new(math.cos(angle), 0, math.sin(angle)) * radius + Vector3.new(0, height, 0)
	local target = CFrame.lookAt(pos, mid + Vector3.new(0, 1, 0))

	baseCF = baseCF and baseCF:Lerp(target, 1 - math.exp(-dt * 4)) or target

	local cf = baseCF
	if shake > 0.01 then
		local s = shake * 0.05
		cf = cf * CFrame.Angles((math.random() - 0.5) * s, (math.random() - 0.5) * s, (math.random() - 0.5) * s * 0.5)
		shake *= math.exp(-dt * 7)
	end
	cam.CFrame = cf
	local fovTarget = slow and 45 or 65
	cam.FieldOfView += (fovTarget - cam.FieldOfView) * (1 - math.exp(-dt * 3))
end)
