-- language: Luau, file: roblox_aimbot_bee_v5.lua, target: Roblox (executor environment)
-- ESP fixed: all ESP functions declared before the 👁️ button, so the click
-- handler has valid references. Nearest-enemy highlight + 100-stud range intact.

local Players          = game:GetService("Players")
local RunService       = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TweenService     = game:GetService("TweenService")
local Lighting         = game:GetService("Lighting")

local LocalPlayer = Players.LocalPlayer
local Camera      = workspace.CurrentCamera

-- ============================================================
-- THEME
-- ============================================================
local YELLOW     = Color3.fromRGB(255, 220, 40)
local YELLOW_DIM = Color3.fromRGB(180, 150, 20)
local GREEN      = Color3.fromRGB(30, 180, 70)
local RED        = Color3.fromRGB(180, 40, 40)
local DARK       = Color3.fromRGB(22, 20, 10)

-- ============================================================
-- CONFIG
-- ============================================================
local CONFIG = {
    SMOOTHING      = 0.25,
    PREDICT        = true,
    PREDICT_SCALE  = 1.0,
    BONE           = "Head",
    FOV            = 120,
    TEAM_CHECK     = true,
    VISIBLE_ONLY   = false,
    AIM_FOV_PUNCH  = 12,
    ASSIST_RANGE   = 60,
    ASSIST_PULL    = 0.10,
    ASSIST_BONE    = "Head",
    ASSIST_CIRCLE  = 28,
    HITBOX_RADIUS  = 20,
    POV_MAX        = 120,
    POV_DEFAULT    = 70,
    BEE_AUDIO      = "rbxassetid://109163251768827",
    BEE_COUNT      = 26,
    BEE_LIFETIME   = 2.2,
    ESP_COLOR      = YELLOW,
    ESP_NEAR_COLOR = Color3.fromRGB(255, 255, 120),
    ESP_RANGE      = 100,
    ESP_BEE_RATE   = 0.35,
    SUNSET         = true,
    BEE_AMBIENT    = true,
}

local aim    = { enabled = false, set_state = function(on) end }
local assist = { enabled = false, set_state = function(on) end }
local esp    = { enabled = false, set_state = function(on) end }
local hitbox_scale_mul = 1

-- ============================================================
-- SUNSET LIGHTING
-- ============================================================
local original_lighting = {}
local function save_lighting()
    original_lighting = {
        ClockTime = Lighting.ClockTime, Brightness = Lighting.Brightness,
        Ambient = Lighting.Ambient, OutdoorAmbient = Lighting.OutdoorAmbient,
        ColorShift_Top = Lighting.ColorShift_Top, FogColor = Lighting.FogColor,
        FogEnd = Lighting.FogEnd,
    }
end
local function apply_sunset()
    if not CONFIG.SUNSET then return end
    if not next(original_lighting) then save_lighting() end
    Lighting.ClockTime      = 17.6
    Lighting.Brightness     = 2.2
    Lighting.Ambient        = Color3.fromRGB(80, 55, 40)
    Lighting.OutdoorAmbient = Color3.fromRGB(120, 80, 60)
    Lighting.ColorShift_Top = Color3.fromRGB(255, 140, 70)
    Lighting.FogColor       = Color3.fromRGB(255, 150, 90)
    Lighting.FogEnd         = 600
end
apply_sunset()

-- ============================================================
-- POV 120 CLAMP + AIM PUNCH
-- ============================================================
local fov_punch_active = false
local fov_base = CONFIG.POV_DEFAULT
RunService.RenderStepped:Connect(function()
    if Camera.FieldOfView > CONFIG.POV_MAX then
        Camera.FieldOfView = CONFIG.POV_MAX
    end
end)
local function apply_fov_punch(on)
    if on and not fov_punch_active then
        fov_punch_active = true
        fov_base = math.min(Camera.FieldOfView, CONFIG.POV_MAX)
        TweenService:Create(Camera, TweenInfo.new(0.18, Enum.EasingStyle.Quad), {
            FieldOfView = math.min(fov_base + CONFIG.AIM_FOV_PUNCH, CONFIG.POV_MAX),
        }):Play()
    elseif not on and fov_punch_active then
        fov_punch_active = false
        TweenService:Create(Camera, TweenInfo.new(0.25, Enum.EasingStyle.Quad), {
            FieldOfView = fov_base,
        }):Play()
    end
end

-- ============================================================
-- HITBOX SCALING
-- ============================================================
local original_sizes = {}
local function restore_all_hitboxes()
    for part, size in pairs(original_sizes) do
        if part and part.Parent then pcall(function() part.Size = size end) end
    end
    table.clear(original_sizes)
end
local function scale_char_hitbox(char)
    if not char or char == LocalPlayer.Character then return end
    for _, name in ipairs({"Head", "Torso", "HumanoidRootPart"}) do
        local part = char:FindFirstChild(name)
        if part and part:IsA("BasePart") then
            if not original_sizes[part] then original_sizes[part] = part.Size end
            part.Size = original_sizes[part] * hitbox_scale_mul
        end
    end
end
local function apply_hitbox_visuals()
    if not aim.enabled then restore_all_hitboxes(); return end
    hitbox_scale_mul = 1 + (math.clamp(CONFIG.HITBOX_RADIUS, 1, 50) - 1) * (4 / 49)
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer and plr.Team ~= LocalPlayer.Team then
            local char = plr.Character
            if char and char:FindFirstChildOfClass("Humanoid") then scale_char_hitbox(char) end
        end
    end
end

-- ============================================================
-- BEE VFX
-- ============================================================
local function play_bee_sound(volume)
    local snd = Instance.new("Sound")
    snd.SoundId = CONFIG.BEE_AUDIO; snd.Volume = volume or 0.9
    snd.Parent = workspace; snd:Play()
    task.delay(4, function() snd:Destroy() end)
end

local function make_bee(pos, size_mul)
    size_mul = size_mul or 1
    local model = Instance.new("Model"); model.Name = "Bee"
    local body = Instance.new("Part")
    body.Size = Vector3.new(0.7, 0.55, 1.0) * size_mul
    body.Color = YELLOW; body.Material = Enum.Material.Neon
    body.Anchored = false; body.CanCollide = false; body.Massless = true
    body.CFrame = CFrame.new(pos); body.Parent = model
    local stripe = Instance.new("Part")
    stripe.Size = Vector3.new(0.72, 0.57, 0.35) * size_mul
    stripe.Color = Color3.fromRGB(30, 25, 10); stripe.Material = Enum.Material.SmoothPlastic
    stripe.Anchored = false; stripe.CanCollide = false; stripe.Massless = true
    stripe.CFrame = body.CFrame; stripe.Parent = model
    local weld = Instance.new("WeldConstraint")
    weld.Part0 = body; weld.Part1 = stripe; weld.Parent = body
    local wing = Instance.new("Part")
    wing.Size = Vector3.new(0.5, 0.05, 0.35) * size_mul
    wing.Color = Color3.fromRGB(255, 250, 200); wing.Material = Enum.Material.Glass
    wing.Transparency = 0.35; wing.Anchored = false; wing.CanCollide = false; wing.Massless = true
    wing.CFrame = body.CFrame * CFrame.new(0, 0.35 * size_mul, 0); wing.Parent = model
    local wweld = Instance.new("WeldConstraint")
    wweld.Part0 = body; wweld.Part1 = wing; wweld.Parent = body
    local light = Instance.new("PointLight")
    light.Color = YELLOW; light.Range = 8 * size_mul; light.Brightness = 2.5; light.Parent = body
    local bb = Instance.new("BillboardGui")
    bb.Size = UDim2.new(0, 32 * size_mul, 0, 32 * size_mul); bb.AlwaysOnTop = true; bb.Parent = body
    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.fromScale(1, 1); lbl.BackgroundTransparency = 1
    lbl.Text = "🐝"; lbl.TextScaled = true; lbl.Parent = bb
    local a1 = Instance.new("Attachment"); a1.Position = Vector3.new(0.3, 0, 0); a1.Parent = body
    local a2 = Instance.new("Attachment"); a2.Position = Vector3.new(-0.3, 0, 0); a2.Parent = body
    local trail = Instance.new("Trail")
    trail.Attachment0 = a1; trail.Attachment1 = a2
    trail.Color = ColorSequence.new(YELLOW); trail.Transparency = NumberSequence.new(0.3)
    trail.Lifetime = 0.5; trail.MinLength = 0.1; trail.Parent = body
    return model, body, wing
end

local function spawn_bee_swarm(position, count, size_mul, sound)
    local container = Instance.new("Model"); container.Name = "BeeSwarm"; container.Parent = workspace
    local ring = Instance.new("Part")
    ring.Shape = Enum.PartType.Cylinder; ring.Size = Vector3.new(0.2, 0.2, 0.2)
    ring.Color = YELLOW; ring.Material = Enum.Material.Neon
    ring.Anchored = true; ring.CanCollide = false; ring.Transparency = 0.2
    ring.CFrame = CFrame.new(position) * CFrame.Angles(0, 0, math.rad(90)); ring.Parent = container
    TweenService:Create(ring, TweenInfo.new(0.9, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
        Size = Vector3.new(0.2, 14, 14), Transparency = 1,
    }):Play()
    local bees = {}
    for i = 1, count do
        local p = position + Vector3.new(math.random(-2, 2), math.random(-1, 2), math.random(-2, 2))
        local model, body, wing = make_bee(p, size_mul or 1)
        model.Parent = container
        local dir = (p - position)
        if dir.Magnitude < 0.1 then dir = Vector3.new(0, 1, 0) end
        dir = dir.Unit
        body.AssemblyLinearVelocity = dir * math.random(10, 22) + Vector3.new(0, math.random(4, 10), 0)
        body.AssemblyAngularVelocity = Vector3.new(math.random(-8, 8), math.random(-8, 8), math.random(-8, 8))
        task.spawn(function()
            local t0 = tick()
            while body.Parent and tick() - t0 < CONFIG.BEE_LIFETIME do
                wing.CFrame = body.CFrame * CFrame.new(0, 0.35, 0) * CFrame.Angles(0, 0, math.sin(tick() * 40) * 0.9)
                RunService.Heartbeat:Wait()
            end
        end)
        table.insert(bees, body)
    end
    if sound then play_bee_sound(0.9) end
    for _, body in ipairs(bees) do
        TweenService:Create(body, TweenInfo.new(CONFIG.BEE_LIFETIME, Enum.EasingStyle.Quad), {
            Transparency = 1, Size = Vector3.new(0.05, 0.05, 0.05),
        }):Play()
    end
    task.delay(CONFIG.BEE_LIFETIME + 0.4, function() container:Destroy() end)
end

local function on_enemy_killed(char)
    if not aim.enabled then return end
    local root = char and (char:FindFirstChild("HumanoidRootPart") or char:FindFirstChild("Head"))
    if root then
        spawn_bee_swarm(root.Position, CONFIG.BEE_COUNT, 1.2, true)
        task.delay(0.12, function()
            if root and root.Parent then
                spawn_bee_swarm(root.Position + Vector3.new(0, 4, 0), 12, 1.0, false)
            end
        end)
    end
end

-- ============================================================
-- ============ ESP BLOCK — DEFINED BEFORE GUI =================
-- ============================================================
local esp_gui = nil
local esp_boxes, esp_tracers, esp_labels, esp_health = {}, {}, {}, {}

local function ensure_esp_gui()
    if esp_gui and esp_gui.Parent then return esp_gui end
    esp_gui = Instance.new("ScreenGui")
    esp_gui.Name = "AimbotESP"; esp_gui.ResetOnSpawn = false
    esp_gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    esp_gui.Parent = (gethui and gethui()) or game:GetService("CoreGui")
    return esp_gui
end

local function make_box_for(plr)
    local frame = Instance.new("Frame")
    frame.BackgroundTransparency = 1; frame.BorderSizePixel = 0
    frame.Visible = false; frame.ZIndex = 5
    frame.Parent = ensure_esp_gui()
    local stroke = Instance.new("UIStroke")
    stroke.Color = CONFIG.ESP_COLOR; stroke.Thickness = 2; stroke.Parent = frame
    return frame, stroke
end
local function make_tracer_for(plr)
    local frame = Instance.new("Frame")
    frame.BackgroundColor3 = CONFIG.ESP_COLOR; frame.BorderSizePixel = 0
    frame.Visible = false; frame.ZIndex = 4
    frame.Parent = ensure_esp_gui()
    return frame
end
local function make_name_label_for(plr)
    local lbl = Instance.new("TextLabel")
    lbl.BackgroundTransparency = 1; lbl.TextColor3 = YELLOW; lbl.TextScaled = true
    lbl.Font = Enum.Font.GothamBold
    lbl.TextStrokeTransparency = 0.4; lbl.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
    lbl.Visible = false; lbl.ZIndex = 6; lbl.Parent = ensure_esp_gui()
    return lbl
end
local function make_health_label_for(plr)
    local lbl = Instance.new("TextLabel")
    lbl.BackgroundTransparency = 1; lbl.TextColor3 = YELLOW; lbl.TextScaled = true
    lbl.Font = Enum.Font.GothamBold
    lbl.TextStrokeTransparency = 0.4; lbl.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
    lbl.Visible = false; lbl.ZIndex = 6; lbl.Parent = ensure_esp_gui()
    return lbl
end

local function cleanup_esp()
    for _, f in pairs(esp_boxes)   do f:Destroy() end
    for _, f in pairs(esp_tracers) do f:Destroy() end
    for _, f in pairs(esp_labels)  do f:Destroy() end
    for _, f in pairs(esp_health)  do f:Destroy() end
    table.clear(esp_boxes); table.clear(esp_tracers)
    table.clear(esp_labels); table.clear(esp_health)
end

local function project_esp(pos)
    local sp = Camera:WorldToViewportPoint(pos)
    if sp.Z <= 0 then return nil end
    return sp.X, sp.Y, sp.Z
end

local function collect_esp_targets()
    local list = {}
    local cam_pos = Camera.CFrame.Position
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer then
            local char = plr.Character
            local hum  = char and char:FindFirstChildOfClass("Humanoid")
            local head = char and char:FindFirstChild("Head")
            local root = char and (char:FindFirstChild("HumanoidRootPart") or char:FindFirstChild("Torso"))
            if hum and head and root and hum.Health > 0 then
                if not (CONFIG.TEAM_CHECK and plr.Team == LocalPlayer.Team) then
                    local dist = (root.Position - cam_pos).Magnitude
                    if dist <= CONFIG.ESP_RANGE then
                        table.insert(list, { plr = plr, char = char, head = head, root = root, dist = dist })
                    end
                end
            end
        end
    end
    table.sort(list, function(a, b) return a.dist < b.dist end)
    return list
end

local function hide_esp_for(plr)
    if esp_boxes[plr]   then esp_boxes[plr].Visible = false end
    if esp_tracers[plr] then esp_tracers[plr].Visible = false end
    if esp_labels[plr]  then esp_labels[plr].Visible = false end
    if esp_health[plr]  then esp_health[plr].Visible = false end
end

local function update_esp_for_player(entry, is_nearest)
    local plr, head, root = entry.plr, entry.head, entry.root
    local hum = entry.char:FindFirstChildOfClass("Humanoid")
    local tx, ty = project_esp(head.Position + Vector3.new(0, 1, 0))
    local bx, by = project_esp(root.Position - Vector3.new(0, 2.5, 0))
    if not (tx and ty and bx and by) then hide_esp_for(plr); return end
    local vp = Camera.ViewportSize
    local h = math.max(by - ty, 10)
    local w = h * 0.55
    local box = esp_boxes[plr]
    local stroke = box and box:FindFirstChildOfClass("UIStroke")
    if not box then
        local b, s = make_box_for(plr); esp_boxes[plr] = b; stroke = s; box = b
    end
    stroke.Color = is_nearest and CONFIG.ESP_NEAR_COLOR or CONFIG.ESP_COLOR
    stroke.Thickness = is_nearest and 3 or 2
    box.Visible = true
    box.Position = UDim2.new(0, tx - w / 2, 0, ty)
    box.Size = UDim2.new(0, w, 0, h)

    local tracer = esp_tracers[plr] or (function()
        local t = make_tracer_for(plr); esp_tracers[plr] = t; return t end)()
    tracer.Visible = true
    tracer.BackgroundColor3 = is_nearest and CONFIG.ESP_NEAR_COLOR or CONFIG.ESP_COLOR
    local from_x, from_y = vp.X / 2, vp.Y
    local to_x, to_y     = tx, ty + h / 2
    local dx, dy = to_x - from_x, to_y - from_y
    local length = math.sqrt(dx * dx + dy * dy)
    local angle  = math.atan2(dy, dx)
    tracer.AnchorPoint = Vector2.new(0.5, 0.5)
    tracer.Position = UDim2.new(0, (from_x + to_x) / 2, 0, (from_y + to_y) / 2)
    tracer.Size = UDim2.new(0, 2, 0, length)
    tracer.Rotation = math.deg(angle) - 90

    local name_lbl = esp_labels[plr] or (function()
        local l = make_name_label_for(plr); esp_labels[plr] = l; return l end)()
    name_lbl.Visible = true
    name_lbl.Text = plr.DisplayName
    name_lbl.TextColor3 = is_nearest and CONFIG.ESP_NEAR_COLOR or YELLOW
    name_lbl.Position = UDim2.new(0, tx - w / 2, 0, ty - 18)
    name_lbl.Size = UDim2.new(0, w, 0, 16)

    local hp_lbl = esp_health[plr] or (function()
        local l = make_health_label_for(plr); esp_health[plr] = l; return l end)()
    hp_lbl.Visible = true
    local hp_pct = 0
    if hum and hum.MaxHealth > 0 then
        hp_pct = math.floor((hum.Health / hum.MaxHealth) * 100 + 0.5)
    end
    hp_lbl.Text = tostring(hp_pct) .. "%"
    hp_lbl.TextColor3 = is_nearest and CONFIG.ESP_NEAR_COLOR or YELLOW
    hp_lbl.Position = UDim2.new(0, tx - w / 2, 0, ty + h + 2)
    hp_lbl.Size = UDim2.new(0, w, 0, 16)
end

local function esp_step()
    if not esp.enabled then return end
    local targets = collect_esp_targets()
    local visible_set = {}
    for i, entry in ipairs(targets) do
        visible_set[entry.plr] = true
        update_esp_for_player(entry, i == 1)
    end
    for plr, _ in pairs(esp_boxes)   do if not visible_set[plr] then hide_esp_for(plr) end end
    for plr, _ in pairs(esp_tracers) do if not visible_set[plr] then hide_esp_for(plr) end end
    for plr, _ in pairs(esp_labels)  do if not visible_set[plr] then hide_esp_for(plr) end end
    for plr, _ in pairs(esp_health)  do if not visible_set[plr] then hide_esp_for(plr) end end
end

local esp_bee_accum = 0
RunService.Heartbeat:Connect(function(dt)
    esp_step()
    if not esp.enabled then return end
    esp_bee_accum = esp_bee_accum + dt
    if esp_bee_accum >= CONFIG.ESP_BEE_RATE then
        esp_bee_accum = 0
        for _, entry in ipairs(collect_esp_targets()) do
            local sp = Camera:WorldToViewportPoint(entry.root.Position)
            if sp.Z > 0 then
                spawn_bee_swarm(entry.root.Position + Vector3.new(0, 2, 0), 4, 0.7, false)
            end
        end
    end
end)

-- ============================================================
-- ============ AIM ASSIST BLOCK ==============================
-- ============================================================
local assist_gui = nil
local assist_circle = nil

local function ensure_assist_gui()
    if assist_gui and assist_gui.Parent then return assist_gui end
    assist_gui = Instance.new("ScreenGui")
    assist_gui.Name = "AimAssistCircle"; assist_gui.ResetOnSpawn = false
    assist_gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    assist_gui.Parent = (gethui and gethui()) or game:GetService("CoreGui")
    local circle = Instance.new("Frame")
    circle.AnchorPoint = Vector2.new(0.5, 0.5)
    circle.Size = UDim2.new(0, CONFIG.ASSIST_CIRCLE * 2, 0, CONFIG.ASSIST_CIRCLE * 2)
    circle.BackgroundTransparency = 1; circle.BorderSizePixel = 0
    circle.Visible = false; circle.ZIndex = 3; circle.Parent = assist_gui
    local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(1, 0); c.Parent = circle
    local stroke = Instance.new("UIStroke")
    stroke.Color = YELLOW; stroke.Thickness = 2.5; stroke.Transparency = 0.15; stroke.Parent = circle
    local dot = Instance.new("Frame")
    dot.AnchorPoint = Vector2.new(0.5, 0.5); dot.Size = UDim2.new(0, 4, 0, 4)
    dot.Position = UDim2.new(0.5, 0, 0.5, 0); dot.BackgroundColor3 = YELLOW
    dot.BorderSizePixel = 0; dot.ZIndex = 4; dot.Parent = circle
    local dc = Instance.new("UICorner"); dc.CornerRadius = UDim.new(1, 0); dc.Parent = dot
    assist_circle = circle
    return assist_gui
end

local function find_assist_target()
    local cam_pos = Camera.CFrame.Position
    local cam_look = Camera.CFrame.LookVector
    local best, best_dist = nil, math.huge
    for _, plr in ipairs(Players:GetPlayers()) do
        if plr ~= LocalPlayer then
            local char = plr.Character
            local hum  = char and char:FindFirstChildOfClass("Humanoid")
            local part = char and char:FindFirstChild(CONFIG.ASSIST_BONE)
            if not part then part = char and char:FindFirstChild("Head") end
            if hum and part and hum.Health > 0
               and not (CONFIG.TEAM_CHECK and plr.Team == LocalPlayer.Team) then
                local to = part.Position - cam_pos
                local dist = to.Magnitude
                if dist > 0 and dist <= CONFIG.ASSIST_RANGE then
                    local dot = cam_look:Dot(to.Unit)
                    if dot > 0.15 and dist < best_dist then
                        best, best_dist = part.Position, dist
                    end
                end
            end
        end
    end
    return best
end

local function assist_step()
    ensure_assist_gui()
    if not assist.enabled then
        assist_circle.Visible = false
        return
    end
    local target = find_assist_target()
    if not target then
        assist_circle.Visible = false
        return
    end
    local tx, ty = project_esp(target)
    if not tx or not ty then
        assist_circle.Visible = false
        return
    end
    assist_circle.Visible = true
    assist_circle.Position = UDim2.new(0, tx, 0, ty)
    local cam_pos = Camera.CFrame.Position
    local target_cf = CFrame.new(cam_pos, target)
    local alpha = math.clamp(CONFIG.ASSIST_PULL, 0.01, 0.5)
    Camera.CFrame = Camera.CFrame:Lerp(target_cf, alpha)
end
RunService.RenderStepped:Connect(assist_step)

-- ============================================================
-- ============ AIM (full lock) ==============================
-- ============================================================
local function get_root(char)
    return char and (char:FindFirstChild("HumanoidRootPart") or char:FindFirstChild("Torso"))
end
local function is_alive(char)
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    return hum and hum.Health > 0
end
local function passes_filter(plr, char)
    if plr == LocalPlayer then return false end
    if not is_alive(char) then return false end
    if CONFIG.TEAM_CHECK and plr.Team == LocalPlayer.Team then return false end
    return true
end
local function get_aim_position(char)
    local part = char:FindFirstChild(CONFIG.BONE)
    if not part then part = get_root(char) or char:FindFirstChild("Head") end
    if not part or not part:IsA("BasePart") then return nil end
    local pos = part.Position
    if CONFIG.PREDICT then
        local vel = part.AssemblyLinearVelocity
        local dist = (pos - Camera.CFrame.Position).Magnitude
        local speed = 1000
        local t = math.clamp(dist / speed, 0, 0.25) * CONFIG.PREDICT_SCALE
        pos = pos + vel * t
    end
    return pos
end
local function screen_distance(pos)
    local sp, on = Camera:WorldToViewportPoint(pos)
    if not on then return math.huge end
    local vp = Camera.ViewportSize
    return math.sqrt((sp.X - vp.X / 2) ^ 2 + (sp.Y - vp.Y / 2) ^ 2)
end
local function is_visible(pos)
    local origin = Camera.CFrame.Position
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = {LocalPlayer.Character}
    local hit = workspace:Raycast(origin, pos - origin, params)
    return hit == nil or (hit.Position - pos).Magnitude < 2
end
local function find_target()
    local best, best_dist = nil, CONFIG.FOV
    for _, plr in ipairs(Players:GetPlayers()) do
        local char = plr.Character
        if passes_filter(plr, char) then
            local aim_pos = get_aim_position(char)
            if aim_pos then
                local d = screen_distance(aim_pos)
                if d < best_dist and (not CONFIG.VISIBLE_ONLY or is_visible(aim_pos)) then
                    best, best_dist = aim_pos, d
                end
            end
        end
    end
    return best
end
local function aim_step()
    if not aim.enabled then return end
    local target = find_target()
    if target then apply_fov_punch(true) else apply_fov_punch(false) end
    if not target then return end
    local cam_pos = Camera.CFrame.Position
    local target_cf = CFrame.new(cam_pos, target)
    local alpha = 1 - math.clamp(CONFIG.SMOOTHING, 0, 0.99)
    Camera.CFrame = Camera.CFrame:Lerp(target_cf, alpha)
end
RunService.RenderStepped:Connect(aim_step)

-- ============================================================
-- CHARACTER HOOKS + RESPAWN PERSISTENCE
-- ============================================================
local hooked_chars = {}
local function hook_character(plr, char)
    if not char or hooked_chars[char] then return end
    hooked_chars[char] = true
    task.wait(0.1)
    if aim.enabled and plr ~= LocalPlayer then scale_char_hitbox(char) end
    local hum = char:FindFirstChildOfClass("Humanoid") or char:WaitForChild("Humanoid", 5)
    if hum then
        hum.Died:Connect(function()
            hooked_chars[char] = nil
            on_enemy_killed(char)
        end)
    end
end
for _, plr in ipairs(Players:GetPlayers()) do
    if plr.Character then hook_character(plr, plr.Character) end
    plr.CharacterAdded:Connect(function(char) hook_character(plr, char) end)
end
Players.PlayerAdded:Connect(function(plr)
    plr.CharacterAdded:Connect(function(char) hook_character(plr, char) end)
end)
LocalPlayer.CharacterAdded:Connect(function()
    task.wait(0.2)
    if aim.enabled then apply_hitbox_visuals() end
end)

-- ============================================================
-- AMBIENT BEES
-- ============================================================
local ambient_accum = 0
local function spawn_ambient_bee()
    local cam_cf = Camera.CFrame
    local random_pos = cam_cf.Position + cam_cf.LookVector * math.random(8, 30)
        + cam_cf.RightVector * math.random(-15, 15)
        + cam_cf.UpVector   * math.random(-8, 10)
    local _, body = make_bee(random_pos, 0.5)
    body.Anchored = false
    body.AssemblyLinearVelocity = Vector3.new(math.random(-3, 3), math.random(0.5, 2), math.random(-3, 3))
    TweenService:Create(body, TweenInfo.new(3, Enum.EasingStyle.Quad), { Transparency = 1 }):Play()
    task.delay(3.2, function()
        if body and body.Parent then body.Parent:Destroy() end
    end)
end
RunService.Heartbeat:Connect(function(dt)
    if CONFIG.BEE_AMBIENT then
        ambient_accum = ambient_accum + dt
        if ambient_accum >= 0.18 then
            ambient_accum = 0
            spawn_ambient_bee()
        end
    end
end)

-- ============================================================
-- GUI (device picker + controls) — ESP buttons wired to real functions
-- ============================================================
local function get_gui_parent()
    return (gethui and gethui()) or game:GetService("CoreGui")
end
local function new_screengui(name)
    local gui = Instance.new("ScreenGui")
    gui.Name = name; gui.ResetOnSpawn = false
    gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    gui.Parent = get_gui_parent()
    return gui
end

local function show_device_picker(on_pick)
    local gui = new_screengui("DevicePicker")
    local shade = Instance.new("Frame")
    shade.Size = UDim2.fromScale(1, 1); shade.BackgroundColor3 = Color3.fromRGB(10, 10, 12)
    shade.BackgroundTransparency = 0.15; shade.BorderSizePixel = 0; shade.Parent = gui
    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, 0, 0, 90); title.Position = UDim2.new(0, 0, 0.5, -190)
    title.BackgroundTransparency = 1; title.Text = "🐝 CHOOSE DEVICE'S USED 🐝"
    title.TextColor3 = YELLOW; title.TextScaled = true; title.Font = Enum.Font.GothamBold
    title.Parent = shade
    local function make_choice(pos, label, emoji, on_click)
        local btn = Instance.new("TextButton")
        btn.Size = UDim2.new(0, 190, 0, 190); btn.Position = pos
        btn.BackgroundColor3 = DARK; btn.BorderSizePixel = 0; btn.Text = ""
        btn.Parent = shade
        local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, 18); c.Parent = btn
        local s = Instance.new("UIStroke"); s.Color = YELLOW; s.Thickness = 2; s.Transparency = 0.4; s.Parent = btn
        local emo = Instance.new("TextLabel")
        emo.Size = UDim2.new(1, 0, 0, 110); emo.Position = UDim2.new(0, 0, 0, 12)
        emo.BackgroundTransparency = 1; emo.Text = emoji; emo.TextScaled = true
        emo.Font = Enum.Font.GothamBold; emo.Parent = btn
        local txt = Instance.new("TextLabel")
        txt.Size = UDim2.new(1, 0, 0, 46); txt.Position = UDim2.new(0, 0, 1, -56)
        txt.BackgroundTransparency = 1; txt.Text = label; txt.TextColor3 = YELLOW
        txt.TextScaled = true; txt.Font = Enum.Font.GothamBold; txt.Parent = btn
        btn.MouseButton1Click:Connect(function() gui:Destroy(); on_click() end)
    end
    make_choice(UDim2.new(0.5, -210, 0.5, -40), "Mobile", "📱", function() on_pick("mobile") end)
    make_choice(UDim2.new(0.5, 20,   0.5, -40), "PC",     "🖥️", function() on_pick("pc") end)
end

local function build_controls(device)
    local gui = new_screengui("AimbotUI")

    local holder = Instance.new("Frame")
    holder.AnchorPoint = Vector2.new(1, 0)
    holder.Size = UDim2.new(0, 190, 0, 170)
    holder.Position = UDim2.new(1, -12, 0, 12)
    holder.BackgroundTransparency = 1; holder.Parent = gui

    local toggle = Instance.new("TextButton")
    toggle.Size = UDim2.new(0, 48, 0, 48)
    toggle.BackgroundColor3 = RED; toggle.BorderSizePixel = 0; toggle.Text = ""
    toggle.Parent = holder
    local tc = Instance.new("UICorner"); tc.CornerRadius = UDim.new(1, 0); tc.Parent = toggle
    local ts = Instance.new("UIStroke"); ts.Color = YELLOW; ts.Thickness = 2.5; ts.Transparency = 0.3; ts.Parent = toggle
    local tl = Instance.new("TextLabel")
    tl.Size = UDim2.fromScale(1, 1); tl.BackgroundTransparency = 1; tl.Text = "OFF"
    tl.TextColor3 = YELLOW; tl.TextScaled = true
    tl.Font = Enum.Font.GothamBold; tl.Parent = toggle

    local panel = Instance.new("Frame")
    panel.Size = UDim2.new(0, 130, 0, 48); panel.Position = UDim2.new(0, 0, 0, 54)
    panel.BackgroundColor3 = DARK; panel.BackgroundTransparency = 0.05
    panel.BorderSizePixel = 0; panel.Visible = false; panel.Parent = holder
    local pc = Instance.new("UICorner"); pc.CornerRadius = UDim.new(0, 8); pc.Parent = panel
    local ps = Instance.new("UIStroke"); ps.Color = YELLOW; ps.Thickness = 1.5; ps.Transparency = 0.4; ps.Parent = panel
    local header = Instance.new("TextLabel")
    header.Size = UDim2.new(1, -8, 0, 14); header.Position = UDim2.new(0, 4, 0, 2)
    header.BackgroundTransparency = 1; header.Text = "HITBOX 1-50"
    header.TextColor3 = YELLOW; header.TextScaled = true
    header.Font = Enum.Font.GothamBold; header.TextXAlignment = Enum.TextXAlignment.Left; header.Parent = panel
    local value_label = Instance.new("TextLabel")
    value_label.Size = UDim2.new(0, 24, 0, 14); value_label.Position = UDim2.new(1, -26, 0, 2)
    value_label.BackgroundTransparency = 1; value_label.Text = tostring(CONFIG.HITBOX_RADIUS)
    value_label.TextColor3 = YELLOW; value_label.TextScaled = true
    value_label.Font = Enum.Font.GothamBold; value_label.Parent = panel
    local track = Instance.new("Frame")
    track.Size = UDim2.new(1, -8, 0, 6); track.Position = UDim2.new(0, 4, 0, 28)
    track.BackgroundColor3 = YELLOW_DIM; track.BorderSizePixel = 0; track.Parent = panel
    local trc = Instance.new("UICorner"); trc.CornerRadius = UDim.new(1, 0); trc.Parent = track
    local fill = Instance.new("Frame")
    fill.Size = UDim2.new((CONFIG.HITBOX_RADIUS - 1) / 49, 0, 1, 0)
    fill.BackgroundColor3 = YELLOW; fill.BorderSizePixel = 0; fill.Parent = track
    local fc = Instance.new("UICorner"); fc.CornerRadius = UDim.new(1, 0); fc.Parent = fill
    local knob = Instance.new("TextButton")
    knob.Size = UDim2.new(0, 16, 0, 16); knob.AnchorPoint = Vector2.new(0.5, 0)
    knob.Position = UDim2.new((CONFIG.HITBOX_RADIUS - 1) / 49, 0, 0.5, -8)
    knob.BackgroundColor3 = YELLOW; knob.BorderSizePixel = 0
    knob.Text = ""; knob.AutoButtonColor = false; knob.Parent = track
    local kc = Instance.new("UICorner"); kc.CornerRadius = UDim.new(1, 0); kc.Parent = knob
    local function refresh_slider()
        local frac = (CONFIG.HITBOX_RADIUS - 1) / 49
        fill.Size = UDim2.new(frac, 0, 1, 0)
        knob.Position = UDim2.new(frac, 0, 0.5, -8)
        value_label.Text = tostring(CONFIG.HITBOX_RADIUS)
    end
    local function set_from_x(abs_x)
        local ta, tw = track.AbsolutePosition.X, track.AbsoluteSize.X
        local frac = math.clamp((abs_x - ta) / tw, 0, 1)
        CONFIG.HITBOX_RADIUS = math.floor(frac * 49 + 0.5) + 1
        refresh_slider()
        if aim.enabled then apply_hitbox_visuals() end
    end
    local dragging = false
    knob.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
            dragging = true; set_from_x(i.Position.X)
        end
    end)
    track.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
            set_from_x(i.Position.X)
        end
    end)
    UserInputService.InputChanged:Connect(function(i)
        if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
            set_from_x(i.Position.X)
        end
    end)
    UserInputService.InputEnded:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end)

    local function apply_state(on)
        aim.enabled = on
        toggle.BackgroundColor3 = on and GREEN or RED
        tl.Text = on and "ON" or "OFF"
        panel.Visible = on
        if on then apply_hitbox_visuals()
        else restore_all_hitboxes(); apply_fov_punch(false) end
    end
    aim.set_state = apply_state
    toggle.MouseButton1Click:Connect(function() apply_state(not aim.enabled) end)
    apply_state(false); refresh_slider()

    -- assist toggle
    local assist_btn = Instance.new("TextButton")
    assist_btn.AnchorPoint = Vector2.new(1, 0)
    assist_btn.Size = UDim2.new(0, 48, 0, 48)
    assist_btn.Position = UDim2.new(1, 0, 0, 0)
    assist_btn.BackgroundColor3 = RED; assist_btn.BorderSizePixel = 0
    assist_btn.Text = "🎯"; assist_btn.TextScaled = true; assist_btn.Font = Enum.Font.GothamBold
    assist_btn.Parent = gui
    local ac = Instance.new("UICorner"); ac.CornerRadius = UDim.new(1, 0); ac.Parent = assist_btn
    local as_ = Instance.new("UIStroke"); as_.Color = YELLOW; as_.Thickness = 2.5; as_.Transparency = 0.3; as_.Parent = assist_btn

    local assist_panel = Instance.new("Frame")
    assist_panel.Size = UDim2.new(0, 130, 0, 48); assist_panel.Position = UDim2.new(1, -130, 0, 54)
    assist_panel.BackgroundColor3 = DARK; assist_panel.BackgroundTransparency = 0.05
    assist_panel.BorderSizePixel = 0; assist_panel.Visible = false; assist_panel.Parent = gui
    local apc = Instance.new("UICorner"); apc.CornerRadius = UDim.new(0, 8); apc.Parent = assist_panel
    local aps = Instance.new("UIStroke"); aps.Color = YELLOW; aps.Thickness = 1.5; aps.Transparency = 0.4; aps.Parent = assist_panel
    local aheader = Instance.new("TextLabel")
    aheader.Size = UDim2.new(1, -8, 0, 14); aheader.Position = UDim2.new(0, 4, 0, 2)
    aheader.BackgroundTransparency = 1; aheader.Text = "ASSIST 1-150"
    aheader.TextColor3 = YELLOW; aheader.TextScaled = true
    aheader.Font = Enum.Font.GothamBold; aheader.TextXAlignment = Enum.TextXAlignment.Left; aheader.Parent = assist_panel
    local aval = Instance.new("TextLabel")
    aval.Size = UDim2.new(0, 30, 0, 14); aval.Position = UDim2.new(1, -32, 0, 2)
    aval.BackgroundTransparency = 1; aval.Text = tostring(CONFIG.ASSIST_RANGE)
    aval.TextColor3 = YELLOW; aval.TextScaled = true; aval.Font = Enum.Font.GothamBold; aval.Parent = assist_panel
    local atrack = Instance.new("Frame")
    atrack.Size = UDim2.new(1, -8, 0, 6); atrack.Position = UDim2.new(0, 4, 0, 28)
    atrack.BackgroundColor3 = YELLOW_DIM; atrack.BorderSizePixel = 0; atrack.Parent = assist_panel
    local atrc = Instance.new("UICorner"); atrc.CornerRadius = UDim.new(1, 0); atrc.Parent = atrack
    local afill = Instance.new("Frame")
    afill.Size = UDim2.new((CONFIG.ASSIST_RANGE - 1) / 149, 0, 1, 0)
    afill.BackgroundColor3 = YELLOW; afill.BorderSizePixel = 0; afill.Parent = atrack
    local afc = Instance.new("UICorner"); afc.CornerRadius = UDim.new(1, 0); afc.Parent = afill
    local aknob = Instance.new("TextButton")
    aknob.Size = UDim2.new(0, 16, 0, 16); aknob.AnchorPoint = Vector2.new(0.5, 0)
    aknob.Position = UDim2.new((CONFIG.ASSIST_RANGE - 1) / 149, 0, 0.5, -8)
    aknob.BackgroundColor3 = YELLOW; aknob.BorderSizePixel = 0
    aknob.Text = ""; aknob.AutoButtonColor = false; aknob.Parent = atrack
    local akc = Instance.new("UICorner"); akc.CornerRadius = UDim.new(1, 0); akc.Parent = aknob
    local function refresh_assist_slider()
        local frac = (CONFIG.ASSIST_RANGE - 1) / 149
        afill.Size = UDim2.new(frac, 0, 1, 0)
        aknob.Position = UDim2.new(frac, 0, 0.5, -8)
        aval.Text = tostring(CONFIG.ASSIST_RANGE)
    end
    local function assist_set_from_x(abs_x)
        local ta, tw = atrack.AbsolutePosition.X, atrack.AbsoluteSize.X
        local frac = math.clamp((abs_x - ta) / tw, 0, 1)
        CONFIG.ASSIST_RANGE = math.floor(frac * 149 + 0.5) + 1
        refresh_assist_slider()
    end
    local a_dragging = false
    aknob.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
            a_dragging = true; assist_set_from_x(i.Position.X)
        end
    end)
    atrack.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
            assist_set_from_x(i.Position.X)
        end
    end)
    UserInputService.InputChanged:Connect(function(i)
        if a_dragging and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
            assist_set_from_x(i.Position.X)
        end
    end)
    UserInputService.InputEnded:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
            a_dragging = false
        end
    end)
    local function apply_assist_state(on)
        assist.enabled = on
        assist_btn.BackgroundColor3 = on and GREEN or RED
        assist_panel.Visible = on
        if not on then
            ensure_assist_gui()
            assist_circle.Visible = false
        end
    end
    assist.set_state = apply_assist_state
    assist_btn.MouseButton1Click:Connect(function() apply_assist_state(not assist.enabled) end)
    apply_assist_state(false)
    refresh_assist_slider()

    -- ESP button — all functions are defined ABOVE, safe to call
    local esp_btn = Instance.new("TextButton")
    esp_btn.AnchorPoint = Vector2.new(1, 0.5)
    esp_btn.Size = UDim2.new(0, 48, 0, 48); esp_btn.Position = UDim2.new(1, -12, 0.5, 0)
    esp_btn.BackgroundColor3 = RED; esp_btn.BorderSizePixel = 0
    esp_btn.Text = "👁️"; esp_btn.TextScaled = true; esp_btn.Font = Enum.Font.GothamBold
    esp_btn.Parent = gui
    local ec = Instance.new("UICorner"); ec.CornerRadius = UDim.new(1, 0); ec.Parent = esp_btn
    local es = Instance.new("UIStroke"); es.Color = YELLOW; es.Thickness = 2.5; es.Transparency = 0.3; es.Parent = esp_btn

    local function apply_esp_state(on)
        esp.enabled = on
        esp_btn.BackgroundColor3 = on and GREEN or RED
        if on then
            ensure_esp_gui()
            -- force an immediate refresh so boxes show on the same frame as click
            task.spawn(function() esp_step() end)
        else
            cleanup_esp()
        end
    end
    esp.set_state = apply_esp_state
    esp_btn.MouseButton1Click:Connect(function() apply_esp_state(not esp.enabled) end)
    apply_esp_state(false)

    if device == "pc" then
        UserInputService.InputBegan:Connect(function(input, gp)
            if gp then return end
            if input.KeyCode == Enum.KeyCode.E then aim.set_state(not aim.enabled)
            elseif input.KeyCode == Enum.KeyCode.F then esp.set_state(not esp.enabled)
            elseif input.KeyCode == Enum.KeyCode.R then assist.set_state(not assist.enabled) end
        end)
        print("[aimbot] PC — E aim, F ESP, R assist")
    else
        print("[aimbot] MOBILE — tap circles")
    end
    return gui
end

show_device_picker(function(choice) build_controls(choice) end)