/***
 *   @addon         DDI-Travel
 *   @component     Travel zone placement tool
 *   @version       2.0.0
 *   @license       MIT License
 *   @author        DDI Scripts
 *
 *   @contact
 *                  Discord: discord.gg/CND6B5sH3j
 *                  GitHub: https://github.com/denchik5133/DDI-Travel
 *                  Documentation: https://ddi-docs.site/travel
 *
 *   @description
 *                  Implements the 3D zone-placement tool,
 *                  including world-space bounds, placement stages,
 *                  orientation preview, measurements, and localized HUD rendering.
 */



local DBase = DanLib.Func
local DNet = DanLib.Net
local DUtils = DanLib.Utils
local DTimer = DanLib.Timer
local DHook = DanLib.Hook
local DTheme = DanLib.Config.Theme
local DNetworkUtil = DanLib.NetworkUtil

local DTravel = DDI.Travel

local _pairs = pairs
local _ipairs = ipairs
local _IsValid = IsValid
local _mathmin = math.min
local _mathmax = math.max
local _mathClamp = math.Clamp
local _Vector = Vector
local _Angle = Angle
local _CurTime = CurTime
local _tostring = tostring
local _tonumber = tonumber
local _isvector = isvector
local _stringgmatch = string.gmatch
local _stringformat = string.format
local _Color = Color
local _setmetatable = setmetatable

local MIN_AIM_DISTANCE = 32
local MAX_AIM_DISTANCE = 2000
local AIM_DISTANCE_STEP = 16
local MIN_SIZE = 32
local MAT_BEAM = Material('effects/laser1')
local MAT_GLOW = Material('sprites/light_glow02_add')
local MAT_FILL

if CLIENT then
    MAT_FILL = CreateMaterial('ddi_travel_tool_preview_fill', 'UnlitGeneric', {
        ['$basetexture'] = 'vgui/white',
        ['$translucent'] = '1',
        ['$vertexcolor'] = '1',
        ['$vertexalpha'] = '1',
        ['$ignorez'] = '0',
        ['$nolod'] = '1',
        ['$nofog'] = '0'
    })
end

local function _defaultAimDistance()
    return _mathClamp(_tonumber(DTravel.GetConfig('ToolAimDistance', 200)) or 200, 64, 2048)
end

local function _resetPlacement(self, armed)
    self.travel_pointA = nil
    self.travel_state = armed and 'pointA' or nil
end

-- Resolve the crosshair to the exact same world-space point for preview and
-- click placement. This intentionally follows the original DDI tool logic:
-- trace from the shoot position along the aim vector for the selected range.
-- Do NOT calculate point B from a sphere around A; that changes the point away
-- from the crosshair and was the source of the inconsistent placement.
local function _getAimPoint(pPlayer, weapon, _anchor)
    if (not _IsValid(pPlayer)) then
        return nil
    end

    local startPos = pPlayer:GetShootPos()
    local aim = pPlayer:GetAimVector()
    local distance = _tonumber(weapon and weapon.travel_aim_distance) or _defaultAimDistance()
    local trace = DNetworkUtil:TraceLine({
        start = startPos,
        endpos = startPos + aim * distance,
        filter = pPlayer
    })

    if (not trace or not _isvector(trace.HitPos)) then
        return startPos + aim * distance
    end

    if (_IsValid(trace.Entity) and trace.Entity:IsPlayer()) then
        return nil
    end

    return trace.HitPos
end

local function _getBounds(a, b)
    local mins = _Vector(_mathmin(a.x, b.x), _mathmin(a.y, b.y), _mathmin(a.z, b.z))
    local maxs = _Vector(_mathmax(a.x, b.x), _mathmax(a.y, b.y), _mathmax(a.z, b.z))
    return mins, maxs
end

local function _getCorners(mins, maxs)
    return {
        _Vector(mins.x, mins.y, mins.z),
        _Vector(maxs.x, mins.y, mins.z),
        _Vector(maxs.x, maxs.y, mins.z),
        _Vector(mins.x, maxs.y, mins.z),
        _Vector(mins.x, mins.y, maxs.z),
        _Vector(maxs.x, mins.y, maxs.z),
        _Vector(maxs.x, maxs.y, maxs.z),
        _Vector(mins.x, maxs.y, maxs.z)
    }
end

local BOX_EDGES = {
    { 1, 2 },
    { 2, 3 },
    { 3, 4 },
    { 4, 1 },
    { 5, 6 },
    { 6, 7 },
    { 7, 8 },
    { 8, 5 },
    { 1, 5 },
    { 2, 6 },
    { 3, 7 },
    { 4, 8 }
}

local BOX_FACES = {
    { 1, 2, 3, 4 },
    { 5, 8, 7, 6 },
    { 1, 5, 6, 2 },
    { 2, 6, 7, 3 },
    { 3, 7, 8, 4 },
    { 4, 8, 5, 1 }
}

local savedVolumeGeometry = _setmetatable({ },{
    __mode = 'k'
})

local function _drawVolume(a, b, color, thickness, cacheKey)
    if (not a or not b) then
        return
    end

    local geometry = cacheKey and savedVolumeGeometry[cacheKey] or nil
    if (not geometry or geometry.boundA ~= a or geometry.boundB ~= b) then
        local mins, maxs = _getBounds(a, b)
        local size = maxs - mins
        geometry = {
            boundA = a,
            boundB = b,
            corners = _getCorners(mins, maxs),
            minDimension = _mathmin(size.x, size.y, size.z)
        }
        if cacheKey then
            savedVolumeGeometry[cacheKey] = geometry
        end
    end

    local corners = geometry.corners
    local minDimension = geometry.minDimension

    -- Scale beam thickness and corner markers to the actual zone dimensions.
    -- This keeps small zones visually compact without making large zones noisy.
    local adaptiveThickness = _mathClamp(minDimension * 0.025, 0.6, 2.0)
    local cornerSize = _mathClamp(minDimension * 0.09, 2.5, 6)
    local fillColor = _Color(color.r, color.g, color.b, 24)

    local _renderSetMaterial = render.SetMaterial
    local _renderDrawQuad = render.DrawQuad
    local _renderDrawBeam = render.DrawBeam
    local _renderDrawSprite = render.DrawSprite

    if MAT_FILL then
        _renderSetMaterial(MAT_FILL)
        for i = 1, #BOX_FACES do
            local face = BOX_FACES[i]
            local p1, p2, p3, p4 = corners[face[1]], corners[face[2]], corners[face[3]], corners[face[4]]
            _renderDrawQuad(p1, p2, p3, p4, fillColor)
            _renderDrawQuad(p4, p3, p2, p1, fillColor)
        end
    end

    _renderSetMaterial(MAT_BEAM)
    for i = 1, #BOX_EDGES do
        local edge = BOX_EDGES[i]
        _renderDrawBeam(corners[edge[1]], corners[edge[2]], adaptiveThickness, 0, 1, color)
    end

    _renderSetMaterial(MAT_GLOW)
    for i = 1, 8 do
        local point = corners[i]
        _renderDrawSprite(point, cornerSize, cornerSize, color)
    end
end

-- Draw a compact orientation gizmo: forward (nose), right (wing axis),
-- and up. This makes Pitch/Yaw/Roll understandable in world space.
local function _getOrientationScale(a, b, preferred)
    if (not _isvector(a) or not _isvector(b)) then
        return preferred or 72
    end

    local mins, maxs = _getBounds(a, b)
    local size = maxs - mins
    local minDimension = _mathmin(size.x, size.y, size.z)
    -- Keep the nose/axis indicator proportional to the smallest zone axis.
    -- The cap preserves readability for tiny zones and avoids oversized arrows.
    return _mathClamp(minDimension * 0.16, 6, preferred or 88)
end

local function _drawOrientation(origin, angles, scale)
    if (not origin) then
        return
    end

    angles = angles or angle_zero
    scale = scale or 72
    local forward = angles:Forward()
    local right = angles:Right()
    local up = angles:Up()

    local _renderSetMaterial = render.SetMaterial
    local _renderDrawBeam = render.DrawBeam
    local _renderDrawSprite = render.DrawSprite

    _renderSetMaterial(MAT_BEAM)
    _renderDrawBeam(origin, origin + forward * scale, 4, 0, 1, _Color(255, 145, 55, 245))
    _renderDrawBeam(origin, origin + right * (scale * 0.55), 2.5, 0, 1, _Color(80, 190, 255, 235))
    _renderDrawBeam(origin, origin + up * (scale * 0.55), 2.5, 0, 1, _Color(100, 235, 130, 235))

    _renderSetMaterial(MAT_GLOW)
    _renderDrawSprite(origin, 10, 10, DBase:GetColor('DarkOrange'))
    _renderDrawSprite(origin + forward * scale, 8, 8, _Color(255, 145, 55, 245))
end

local function _formatUnits(value)
    return _stringformat('%.1f', _tonumber(value) or 0)
end

local function _measureToolText(font, text)
    return DUtils:GetTextSize(_tostring(text or ''), font)
end

local function _wrapToolText(text, font, maxWidth)
    text = _tostring(text or '')
    local lines, line = { }, ''

    for word in _stringgmatch(text, '%S+') do
        local candidate = (line == '') and word or (line .. ' ' .. word)
        if (line ~= '' and _measureToolText(font, candidate) > maxWidth) then
            lines[#lines + 1] = line
            line = word
        else
            line = candidate
        end
    end

    if (line ~= '') then
        lines[#lines + 1] = line
    end
    return lines
end

local function _drawToolPanel(self, pPlayer, point)
    local _drawSimpleText = draw.SimpleText
    local _drawRoundedBox = draw.RoundedBox
    local _TEXT_ALIGN_TOP = TEXT_ALIGN_TOP
    local _TEXT_ALIGN_LEFT = TEXT_ALIGN_LEFT
    local _TEXT_ALIGN_CENTER = TEXT_ALIGN_CENTER

    local sw, sh = DanLib.ScrW, DanLib.ScrH
    local hasA = _isvector(self.travel_pointA)
    local aimDistance = _tonumber(self.travel_aim_distance) or _defaultAimDistance()
    local shootPos = pPlayer:GetShootPos()
    local actualDistance = _isvector(point) and shootPos:Distance(point) or 0

    -- Keep the panel compact, but calculate its height from the translated
    -- strings instead of relying on fixed positions designed for English.
    local panelW = _mathClamp(sw * 0.225, 340, 440)
    panelW = _mathmin(panelW, sw - 20)
    local scale = panelW / 520
    local function _size(v)
        return v * scale
    end

    local innerW = panelW - _size(80)
    local titleFont = 'danlib_font_medium_24'
    local bodyFont = 'danlib_font_16'
    local phaseFont = 'danlib_font_20'
    local metricFont = 'danlib_font_16'
    local titleLines = _wrapToolText(DBase:L('#travel.tool.title'), titleFont, innerW)
    local descriptionLines = _wrapToolText(DBase:L('#travel.tool.description'), bodyFont, innerW)
    local phaseLines = _wrapToolText(DBase:L(hasA and '#travel.tool.phase_second' or '#travel.tool.phase_first'), phaseFont, innerW - _size(76))

    local values = { _formatUnits(aimDistance) .. ' ' .. DBase:L('#travel.tool.units'), '- ' .. DBase:L('#travel.tool.change'), _formatUnits(actualDistance) .. ' ' .. DBase:L('#travel.tool.units') }
    local labels = {
        DBase:L('#travel.tool.metric_trace_range'),
        DBase:L('#travel.tool.metric_mouse_wheel'),
        DBase:L('#travel.tool.metric_actual_distance')
    }

    local contentW = panelW - _size(58)
    local colW = contentW / 3
    local metricTextW = colW - _size(12)
    local labelLines, valueLines = { }, { }
    local maxMetricLines = 1
    for i = 1, 3 do
        labelLines[i] = _wrapToolText(labels[i], metricFont, metricTextW)
        valueLines[i] = _wrapToolText(values[i], metricFont, metricTextW)
        maxMetricLines = _mathmax(maxMetricLines, #labelLines[i] + #valueLines[i])
    end

    local top = _size(20)
    local titleH = #titleLines * _size(29)
    local descriptionH = #descriptionLines * _size(21)
    local headerBottom = top + titleH + _size(7) + descriptionH
    local stepY = headerBottom + _size(22)
    local stepH = _mathmax(_size(56), #phaseLines * _size(25) + _size(16))
    local metricsTop = stepY + stepH + _size(22)
    local metricContentH = _size(54) + maxMetricLines * _size(20) + _size(6)
    local panelH = metricsTop + metricContentH + _size(22)
    panelH = _mathmin(panelH, sh - 20)

    local x = sw - panelW - _size(18)
    local y = (sh - panelH) * 0.5
    local bg = _Color(19, 23, 28, 200)
    local inset = _Color(28, 32, 38, 220)
    local border = _Color(105, 113, 123, 200)

    surface.DrawOutlinedRoundedRect(x, y, panelW, panelH, _size(18), 2, border)
    _drawRoundedBox(_size(16), x + _size(4), y + _size(4), panelW - _size(8), panelH - _size(8), bg)

    local left = x + _size(40)
    local textY = y + top
    for i = 1, #titleLines do
        _drawSimpleText(titleLines[i], titleFont, left, textY, DBase:GetColor('White'), _TEXT_ALIGN_LEFT, _TEXT_ALIGN_TOP)
        textY = textY + _size(29)
    end
    textY = textY + _size(7)
    for i = 1, #descriptionLines do
        _drawSimpleText(descriptionLines[i], bodyFont, left, textY, DBase:GetColor('Silver'), _TEXT_ALIGN_LEFT, _TEXT_ALIGN_TOP)
        textY = textY + _size(21)
    end

    local separatorY = y + headerBottom + _size(10)
    DUtils:DrawRect(left - _size(8), separatorY, panelW - _size(60), 1, border)

    -- The phase capsule grows vertically when a translation needs more lines.
    local stepX, stepTop = left, y + stepY
    local stepW = panelW - _size(80)
    local step = hasA and DBase:GetColor('DarkOrange') or DBase:GetColor('Blue')
    _drawRoundedBox(_size(30), stepX + _size(1), stepTop, stepW, stepH, inset)
    surface.DrawGradientRoundedRect(stepX, stepTop, stepW, stepH, _size(30), 1, 0, { step, _Color(48, 53, 61, 255) })

    local badgeSize = _mathmin(stepH, _size(56))
    _drawRoundedBox(_size(30), stepX, stepTop, badgeSize + _size(4), stepH, step)
    _drawSimpleText(hasA and '02' or '01', 'danlib_font_medium_28', stepX + badgeSize * 0.5, stepTop + stepH * 0.5, _Color(15, 48, 83), _TEXT_ALIGN_CENTER, _TEXT_ALIGN_CENTER)

    local phaseY = stepTop + (stepH - #phaseLines * _size(25)) * 0.5
    for i = 1, #phaseLines do
        _drawSimpleText(phaseLines[i], phaseFont, stepX + badgeSize + _size(18), phaseY, DBase:GetColor('White'), _TEXT_ALIGN_LEFT, _TEXT_ALIGN_TOP)
        phaseY = phaseY + _size(25)
    end

    -- Metric columns independently wrap their labels and values. Long words
    -- and translations therefore cannot collide with neighboring columns.
    local centers = {
        x + _size(29) + colW * 0.5,
        x + _size(29) + colW * 1.5,
        x + _size(29) + colW * 2.5
    }
    for i = 1, 2 do
        DUtils:DrawRect(x + _size(29) + colW * i, y + metricsTop + _size(5), _mathmax(1, _size(1.15)), panelH - metricsTop - _size(17), _Color(132, 143, 156, 20))
    end

    local iconSize = _size(36)
    local iconTop = y + metricsTop + _size(8)
    local iconColor = _Color(232, 237, 243, 255)
    local icons = { '5cAdgHq', 'Ve4TwjJ', '1lKkrgD' }
    for i = 1, 3 do
        DUtils:DrawIcon(centers[i] - iconSize * 0.5, iconTop, iconSize, iconSize, icons[i], iconColor)
    end

    local lineY = iconTop + iconSize + _size(10)
    for i = 1, 3 do
        local currentY = lineY
        for j = 1, #labelLines[i] do
            _drawSimpleText(labelLines[i][j], metricFont, centers[i], currentY, DBase:GetColor('Silver'), _TEXT_ALIGN_CENTER, _TEXT_ALIGN_TOP)
            currentY = currentY + _size(20)
        end
        currentY = currentY + _size(3)
        for j = 1, #valueLines[i] do
            _drawSimpleText(valueLines[i][j], metricFont, centers[i], currentY, DBase:GetColor('White'), _TEXT_ALIGN_CENTER, _TEXT_ALIGN_TOP)
            currentY = currentY + _size(20)
        end
    end
end

local TOOL = DBase.CreateWeapon('ddi_travel_tool')
TOOL:SetBase('weapon_base')
TOOL:SetPrintName(DBase:L('#travel.weapon.name'))
TOOL:SetCategory('[DDI] Tool')
TOOL:SetAuthor('DDI Scripts')
TOOL:SetPurpose(DBase:L('#travel.weapon.purpose'))
TOOL:SetInstructions(DBase:L('#travel.weapon.instructions'))
TOOL:SetSpawnable(true)
TOOL:SetAdminOnly(false)
TOOL:SetViewModel('models/weapons/v_pistol.mdl')
TOOL:SetModel('models/weapons/w_pistol.mdl')
TOOL:SetSlot(5)
TOOL:SetSlotPos(2)
TOOL:SetDrawAmmo(false)
TOOL:SetDrawCrosshair(true)
TOOL:SetPrimary({
    ClipSize = -1,
    DefaultClip = -1,
    Automatic = false,
    Ammo = ''
})
TOOL:SetSecondary({
    ClipSize = -1,
    DefaultClip = -1,
    Automatic = false,
    Ammo = ''
})

TOOL:OnDeploy(function(self)
    if CLIENT then
        self.travel_aim_distance = _defaultAimDistance()
        _resetPlacement(self, true)
        Travel.ClientZonesReceived = false
        DNet:Open('DDITravel.ToolOpen'):Up()
        -- Retry the snapshot while this SWEP remains active. This covers the
        -- client/server deploy ordering and the first HUD frame race.
        for _, delay in _ipairs({ 0.15, 0.6, 1.25 }) do
            DTimer:Simple(delay, function()
                if (_IsValid(self) and _IsValid(LocalPlayer()) and LocalPlayer():GetActiveWeapon() == self and not Travel.ClientZonesReceived) then
                    DNet:Open('DDITravel.ToolZonesRequest'):Up()
                end
            end)
        end
    end
    return true
end)

TOOL:OnHolster(function(self)
    if CLIENT then
        _resetPlacement(self, false)
    end
    return true
end)

TOOL:OnPrimaryAttack(function(self)
    if (not IsFirstTimePredicted()) then
        return
    end
    self:SetNextPrimaryFire(_CurTime() + 0.2)

    if (not CLIENT) then
        return
    end

    local pPlayer = LocalPlayer()
    local point = _getAimPoint(pPlayer, self, self.travel_pointA)
    if (not point) then
        return
    end

    if (not self.travel_pointA) then
        self.travel_pointA = point
        self.travel_state = 'pointB'
        return
    end

    local mins, maxs = _getBounds(self.travel_pointA, point)
    local size = maxs - mins
    if (size.x < MIN_SIZE or size.y < MIN_SIZE or size.z < MIN_SIZE) then
        self.travel_invalid = true
        return
    end

    DNet:Open('DDITravel.ToolCreate')
        :Vec(self.travel_pointA)
        :Vec(point)
        :Up()

    _resetPlacement(self, true)
    self.travel_invalid = false
end)

TOOL:OnSecondaryAttack(function(self)
    if (not IsFirstTimePredicted()) then
        return
    end
    self:SetNextSecondaryFire(_CurTime() + 0.25)

    if CLIENT then
        _resetPlacement(self, true)
        self.travel_invalid = false
    end
end)

TOOL:OnReload(function(self)
    if (not IsFirstTimePredicted() or not CLIENT) then
        return
    end

    if self.travel_reloadHeld then
        return
    end

    self.travel_reloadHeld = true
    _resetPlacement(self, true)
    self.travel_invalid = false
end)

TOOL:OnClientThink(function(self)
    if input.WasMousePressed(MOUSE_WHEEL_UP) then
        self.travel_aim_distance = _mathmin(MAX_AIM_DISTANCE, (_tonumber(self.travel_aim_distance) or _defaultAimDistance()) + AIM_DISTANCE_STEP)
    elseif input.WasMousePressed(MOUSE_WHEEL_DOWN) then
        self.travel_aim_distance = _mathmax(MIN_AIM_DISTANCE, (_tonumber(self.travel_aim_distance) or _defaultAimDistance()) - AIM_DISTANCE_STEP)
    end

    if self.travel_reloadHeld then
        local pPlayer = LocalPlayer()
        if (not input.IsKeyDown(KEY_R) and (not _IsValid(pPlayer) or not pPlayer:KeyDown(IN_RELOAD))) then
            self.travel_reloadHeld = false
        end
    end
end)

TOOL:OnDrawHUD(function(self)
    if (not CLIENT or (DTravel and DTravel.EditorActive)) then
        return
    end

    local pPlayer = LocalPlayer()
    if (not _IsValid(pPlayer)) then
        return
    end

    local point = _getAimPoint(pPlayer, self, self.travel_pointA)
    if (not point) then
        return
    end

    local _renderSetMaterial = render.SetMaterial
    local _renderDrawSprite = render.DrawSprite
    local _renderDrawWireframeSphere = render.DrawWireframeSphere

    cam.Start3D()
        if self.travel_pointA then
            local mins, maxs = _getBounds(self.travel_pointA, point)
            local size = maxs - mins
            local valid = size.x >= MIN_SIZE and size.y >= MIN_SIZE and size.z >= MIN_SIZE
            local color = (valid and not self.travel_invalid) and DBase:GetColor('DarkOrange') or DBase:GetColor('Red')
            _drawVolume(self.travel_pointA, point, color, 2.5)
            -- Point A is a fixed world-space position; never recompute it from
            -- the player's current aim after the first click.
            _renderSetMaterial(MAT_GLOW)
            _renderDrawSprite(self.travel_pointA, 14, 14, _Color(90, 235, 130, 255))
            _renderDrawWireframeSphere(self.travel_pointA, 7, 12, 12, _Color(90, 235, 130, 255), true)
            _renderDrawSprite(point, 12, 12, DBase:GetColor('DarkOrange'))
            _renderDrawWireframeSphere(point, 5, 10, 10, DBase:GetColor('DarkOrange'), true)
        else
            _renderSetMaterial(MAT_GLOW)
            _renderDrawSprite(point, 12, 12, DBase:GetColor('DarkOrange'))
            _renderDrawWireframeSphere(point, 5, 10, 10, DBase:GetColor('DarkOrange'), true)
        end
    cam.End3D()

    _drawToolPanel(self, pPlayer, point)
end)

-- Render the editor's live zone preview independently from the SWEP HUD.
-- The admin can open/edit a saved location from the management menu without
-- equipping the placement tool; the preview must remain visible in world space.
-- Keep saved zones visible whenever the Travel tool is equipped. During
-- editing, draw the saved zones plus the current editor preview. The selected
-- zone is omitted from the saved pass so it is not drawn twice.
DHook:Add('PostDrawTranslucentRenderables', 'DDITravel.EditorWorldPreview', function(_, sky)
    if sky then
        return
    end

    local pPlayer = LocalPlayer()
    if (not _IsValid(pPlayer)) then
        return
    end

    local activeWeapon = pPlayer:GetActiveWeapon()
    local toolEquipped = _IsValid(activeWeapon) and activeWeapon:GetClass() == 'ddi_travel_tool'
    local editorActive = DTravel and DTravel.EditorActive == true
    local editorPreview = DTravel and DTravel.EditorPreview

    -- MODE 1: the tool is in hand, the editor is closed.
    -- We display all saved zones.
    if (toolEquipped and not editorActive) then
        for id, saved in _pairs(DTravel.ClientZones or { }) do
            if (saved.enabled ~= false and _isvector(saved.boundA) and _isvector(saved.boundB)) then
                _drawVolume(saved.boundA, saved.boundB, DBase:GetColor('DarkBlue'), 1.5, saved)

                local pads = saved.spawnPoints or { }
                local heading = saved.spawnAngles or angle_zero
                local spawnAngle = _Angle(heading.p or 0, heading.y or 0, heading.r or 0)

                if (saved.spawnMode == 'points') then
                    for _, pad in _ipairs(pads) do
                        if _isvector(pad) then
                            _drawOrientation(pad, spawnAngle, _getOrientationScale(saved.boundA, saved.boundB, 72))
                        end
                    end
                else
                    _drawOrientation((saved.boundA + saved.boundB) * 0.5, spawnAngle, _getOrientationScale(saved.boundA, saved.boundB, 72))
                end
            end
        end
    end

    -- MODE 2: the editor is open.
    -- We don’t draw the saved zones. We draw only the active frame.
    if (not editorActive) then
        return
    end

    if (not editorPreview or not _isvector(editorPreview.boundA) or not _isvector(editorPreview.boundB)) then
        return
    end

    _drawVolume(editorPreview.boundA, editorPreview.boundB, DBase:GetColor('DarkOrange'), 2.5)

    local previewAngle = editorPreview.spawnAngles or angle_zero
    if (editorPreview.spawnMode == 'points' and #(editorPreview.spawnPoints or { }) > 0) then
        for _, pad in _ipairs(editorPreview.spawnPoints) do
            if _isvector(pad) then
                _drawOrientation(pad, previewAngle, _getOrientationScale(editorPreview.boundA, editorPreview.boundB, 88))
            end
        end
    else
        _drawOrientation((editorPreview.boundA + editorPreview.boundB) * 0.5, previewAngle, _getOrientationScale(editorPreview.boundA, editorPreview.boundB, 88))
    end
end)

-- Editor-only visual isolation. VGUI editor panels remain visible.
DHook:Add('PreDrawViewModel', 'DDITravel.EditorHideViewModel', function()
    if (DTravel and DTravel.EditorActive) then
        return true
    end
end)

DHook:Add('PrePlayerDraw', 'DDITravel.EditorHidePlayers', function()
    if (DTravel and DTravel.EditorActive) then
        return true
    end
end)

DHook:Add('HUDShouldDraw', 'DDITravel.EditorHideHUD', function()
    if (DTravel and DTravel.EditorActive) then
        return false
    end
end)

-- Hide HUDPaint overlays from other addons; the editor is a VGUI frame.
DHook:Add('HUDPaint', 'DDITravel.EditorHideHUDPaint', function()
    if (DTravel and DTravel.EditorActive) then
        return true
    end
end)

-- Opaque world props/models are hidden; our zone frame is rendered later.
DHook:Add('PreDrawOpaqueRenderables', 'DDITravel.EditorHideOpaqueWorld', function()
    if (DTravel and DTravel.EditorActive) then
        return true
    end
end)

TOOL:Register()
