/***
 *   @addon         DDI-Travel
 *   @component     Client user interface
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
 *                  Builds the destination list, administration interface,
 *                  destination editor, and inspection controls; handles
 *                  client-side UI state and camera/input presentation.
 */



local DTravel = DDI.Travel
local DBase = DanLib.Func
local DNet = DanLib.Net
local DUI = DanLib.UI
local DHook = DanLib.Hook
local DTimer = DanLib.Timer
local DTable = DanLib.Table
local DUtils = DanLib.Utils
local DFileUtil = DanLib.FileUtil
local DNetworkUtil = DanLib.NetworkUtil
local DCustomUtils = DanLib.CustomUtils.Create

local AdminFrame
local LocationsFrame

local _IsValid = IsValid
local _Vector = Vector
local _Angle = Angle
local _LerpAngle = LerpAngle
local _LerpVector = LerpVector
local _istable = istable
local _tostring = tostring
local _tonumber = tonumber
local _isvector = isvector
local _stringmatch = string.match
local _stringformat = string.format
local _stringgmatch = string.gmatch
local _stringupper = string.upper
local _mathmin = math.min
local _mathmax = math.max
local _mathabs = math.abs
local _mathClamp = math.Clamp
local _RealTime = RealTime
local _Color = Color
local _ipairs = ipairs
local _pairs = pairs
local _bitbor = bit.bor
local _bitband = bit.band
local _bitbnot = bit.bnot
local _drawSimpleText = draw.SimpleText
local _inputIsKeyDown = input.IsKeyDown
local _inputIsMouseDown = input.IsMouseDown
local _font16 = 'danlib_font_16'
local _font18 = 'danlib_font_18'

local function _removePanel(panel)
    if _IsValid(panel) then
        panel:CloseFrame()
    end
end

local function _parseVector(value)
    local x, y, z = _stringmatch(_tostring(value or ''), '^%s*([%-%d%.]+)%s+([%-%d%.]+)%s+([%-%d%.]+)%s*$')
    x, y, z = _tonumber(x), _tonumber(y), _tonumber(z)
    if (not x or not y or not z) then
        return nil
    end
    return _Vector(x, y, z)
end

local function _vectorText(value)
    if (not _isvector(value)) then
        return '0 0 0'
    end
    return _stringformat('%.2f %.2f %.2f', value.x, value.y, value.z)
end

local function _addLabel(parent, text, height)
    local label = DCustomUtils(parent)
    label:PinMargin(TOP, 8, 5, 8, 0)
    label:SetTall(height or 22)
    label:ApplyText(text, _font16, 0, nil, DBase:Theme('text'), TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
    return label
end

local function _addInput(parent, placeholder, value, maxChar)
    return DBase.CreateTextEntry(parent, {
        placeholder = placeholder,
        value = value or '',
        maxChar = maxChar or 128,
        tall = 30,
        dock_indent = { TOP, 8, 4, 8, 0 }
    })
end

local function _openLocationEditor(existing)
    _removePanel(LocationsFrame)
    LocationsFrame = nil
    _removePanel(AdminFrame)
    AdminFrame = nil

    local isDraft = _istable(existing) and existing._draft == true
    local editing = _istable(existing) and not isDraft

    -- Mark the editor as active even before valid bounds are entered. The
    -- client render filters use this flag to clear unrelated world/HUD visuals.
    DTravel.EditorActive = true

    local frame = DBase.CreateUIFrame()
    frame:SetSize(450, 600)
    frame:SetTitle(editing and DBase:L('#travel.editor.title.edit') or DBase:L('#travel.editor.title.new'))
    frame:MakePopup()
    frame:SetPos(frame:GetPosition('RIGHT', 70))
    frame:ShowCloseButton(false)

    local body = DBase.CreateUIScroll(frame)
    body:Pin(nil, 10)
    body:GetCanvas():DockPadding(0, 0, 8, 8)

    local function _addField(labelText, placeholder, value, maxChar, tall)
        local label = _addLabel(body, labelText, 22)
        local entry = _addInput(body, placeholder, value, maxChar)
        entry:SetTall(tall or 34)
        return label, entry
    end

    local _, idEntry = _addField(DBase:L('#travel.editor.unique_id'), DBase:L('#travel.editor.unique_id.placeholder'), existing and existing.id or '', 48)
    local _, planetEntry = _addField(DBase:L('#travel.editor.planet_id'), DBase:L('#travel.editor.planet_id.placeholder'), existing and existing.planet or '', 48)
    local _, nameEntry = _addField(DBase:L('#travel.editor.destination_name'), DBase:L('#travel.editor.destination_name.placeholder'), existing and existing.name or '', 96)
    local _, modelEntry = _addField(DBase:L('#travel.editor.model_optional'), DBase:L('#travel.editor.model.placeholder'), existing and existing.model or '', 256)
    local _, descriptionEntry = _addField(DBase:L('#travel.editor.description'), DBase:L('#travel.editor.description.placeholder'), existing and existing.description or '', 512)

    _addLabel(body, DBase:L('#travel.editor.spawn_mode'))
    local modeCombo = DBase.CreateUIComboBox(body, {
        dock_indent = { TOP, 8, 4, 8 },
        tall = 34,
        value = (existing and existing.spawnMode) or 'random',
        choices = {
            {
                text = DBase:L('#travel.editor.spawn_random'),
                value = 'random',
            },
            {
                text = DBase:L('#travel.editor.spawn_center'),
                value = 'center',
            },
            {
                text = DBase:L('#travel.editor.spawn_points'),
                value = 'points',
            }
        },
        onSelect = function(combo, index, value, data)
            updateMode(data)
        end
    })

    _addLabel(body, DBase:L('#travel.editor.safety_clearance'))
    local selectedClearance = _tonumber(existing and existing.spawnClearance) or 24

    local clearanceChoices = {
        { text = DBase:L('#travel.editor.clearance_none'), value = 0 },
        { text = DBase:L('#travel.editor.clearance_small'), value = 16 },
        { text = DBase:L('#travel.editor.clearance_standard'), value = 24 },
        { text = DBase:L('#travel.editor.clearance_large'), value = 48 },
        { text = DBase:L('#travel.editor.clearance_xlarge'), value = 72 },
        { text = DBase:L('#travel.editor.clearance_max'), value = 96 }
    }

    local hasClearance = false
    for _, option in _ipairs(clearanceChoices) do
        if (selectedClearance == option.value) then
            hasClearance = true
            break
        end
    end

    if (not hasClearance) then
        selectedClearance = 24
    end

    local clearanceCombo = DBase.CreateUIComboBox(body, {
        dock_indent = { TOP, 8, 4, 8, 0 },
        tall = 34,
        value = selectedClearance,
        choices = clearanceChoices,
        onSelect = function(combo, index, value, data)
            selectedClearance = _tonumber(data) or 24
        end
    })

    local refreshOrientationPreview
    local spawnAngles = existing and existing.spawnAngles or angle_zero
    local spawnPitch = _tonumber(spawnAngles.p) or 0
    local spawnYaw = _tonumber(spawnAngles.y) or 0
    local spawnRoll = _tonumber(spawnAngles.r) or 0

    local function _createSpawnAngleSlider(label, value, onChange)
        local tickValues = { -180, -135, -90, -45, 0, 45, 90, 135, 180 }
        local ticks = { }

        for _, angle in _ipairs(tickValues) do
            ticks[#ticks + 1] = {
                value = angle,
                label = _tostring(angle) .. '°'
            }
        end

        return DBase.CreateLabeledSlider(body, {
            label = label,
            font = _font18,
            labelGap = 36,
            min = -180,
            max = 180,
            value = value,
            decimals = 0,
            showPercent = false,
            showValue = false,
            snapToMarks = true,
            ticks = ticks,
            tall = 34,
            dock_indent = { TOP, nil, 10 },
            onChange = onChange,
        })
    end

    local pitchSlider = _createSpawnAngleSlider(DBase:L('#travel.editor.pitch'), spawnPitch, function(value)
        spawnPitch = value
        if refreshOrientationPreview then
            refreshOrientationPreview()
        end
    end)

    local yawSlider = _createSpawnAngleSlider(DBase:L('#travel.editor.yaw'), spawnYaw, function(value)
        spawnYaw = value
        if refreshOrientationPreview then
            refreshOrientationPreview()
        end
    end)

    local rollSlider = _createSpawnAngleSlider(DBase:L('#travel.editor.roll'), spawnRoll, function(value)
        spawnRoll = value
        if refreshOrientationPreview then
            refreshOrientationPreview()
        end
    end)

    local pointsLabel = _addLabel(body, DBase:L('#travel.editor.fixed_spawn_locations'))
    local pointsEntry = _addInput(body, DBase:L('#travel.editor.fixed_spawn_placeholder'), existing and (function()
        local out = { }
        for _, v in _ipairs(existing.spawnPoints or { }) do
            out[#out + 1] = _vectorText(v)
        end
        return DTable:Concat(out, '; ')
    end)() or '', 2048, 58)

    -- The bounds inputs are constructed immediately after the spawn-point controls.
    local aEntry, bEntry
    local pointActions = DCustomUtils(body)
    pointActions:PinMargin(TOP, 8, 4, 8, 0)
    pointActions:SetTall(30)

    local pointsHint = DCustomUtils(pointActions)
    pointsHint:PinMargin(LEFT, 0, 0, 8, 0)
    pointsHint:SetWide(230)
    pointsHint:ApplyText(DBase:L('#travel.editor.crosshair_hint'), 'danlib_font_14', 0, nil, DBase:GetColor('Gray'), TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)

    DBase.CreateUIButton(pointActions, {
        dock = { RIGHT, 0 },
        autoWidth = 20,
        tall = 30,
        text = { DBase:L('#travel.editor.crosshair_add'), 'danlib_font_14' },
        click = function()
            local pPlayer = LocalPlayer()
            if (not _IsValid(pPlayer)) then
                return
            end

            local trace = pPlayer:GetEyeTrace()
            if (not trace or not trace.Hit) then
                DBase:ScreenNotification('DDI-Travel', DBase:L('#travel.editor.crosshair_error'), 'ERROR')
                return
            end

            if (not _IsValid(aEntry) or not _IsValid(bEntry)) then
                DBase:ScreenNotification('DDI-Travel', DBase:L('#travel.editor.boundaries_loading'), 'ERROR')
                return
            end

            local a, b = _parseVector(aEntry:GetValue()), _parseVector(bEntry:GetValue())
            if (not a or not b) then
                DBase:ScreenNotification('DDI-Travel', DBase:L('#travel.editor.boundaries_required'), 'ERROR')
                return
            end

            local mins = _Vector(_mathmin(a.x, b.x), _mathmin(a.y, b.y), _mathmin(a.z, b.z))
            local maxs = _Vector(_mathmax(a.x, b.x), _mathmax(a.y, b.y), _mathmax(a.z, b.z))
            local hit = trace.HitPos
            local point = _Vector(_mathClamp(hit.x, mins.x, maxs.x), _mathClamp(hit.y, mins.y, maxs.y), _mathClamp(hit.z, mins.z, maxs.z))
            local wasClamped = point:DistToSqr(hit) > 1
            local current = pointsEntry:GetValue() or ''
            local value = _vectorText(point)

            pointsEntry:SetValue(current ~= '' and (current .. '; ' .. value) or value)

            if wasClamped then
                DBase:ScreenNotification('DDI-Travel', DBase:L('#travel.editor.point_clamped'), 'INFO')
            end

            if refreshOrientationPreview then
                refreshOrientationPreview()
            end
        end
    })

    local aLabel, aEntry = _addField(DBase:L('#travel.editor.boundary_a'), DBase:L('#travel.editor.boundary_a.placeholder'), existing and _vectorText(existing.boundA) or '0 0 0', 64)
    local bLabel, bEntry = _addField(DBase:L('#travel.editor.boundary_b'), DBase:L('#travel.editor.boundary_b.placeholder'), existing and _vectorText(existing.boundB) or '0 0 0', 64)

    refreshOrientationPreview = function(value)
        local a, b = _parseVector(aEntry:GetValue()), _parseVector(bEntry:GetValue())
        if (not a or not b) then
            DTravel.EditorPreview = nil
            return
        end

        local previewPoints = { }
        for token in _stringgmatch(pointsEntry:GetValue() or '', '[^;]+') do
            local point = _parseVector(token)
            if point then
                previewPoints[#previewPoints + 1] = point
            end
        end

        DTravel.EditorPreview = {
            id = editing and _tostring(existing.id) or nil,
            boundA = a,
            boundB = b,
            spawnMode = selectedMode,
            spawnPoints = previewPoints,
            spawnAngles = _Angle(spawnPitch, spawnYaw, spawnRoll),
            spawnClearance = selectedClearance
        }
    end

    local function _setPointsVisible(visible)
        local height = visible and 22 or 0
        pointsLabel:SetTall(height)
        pointsLabel:SetVisible(visible)
        pointsEntry:SetTall(visible and 58 or 0)
        pointsEntry:SetVisible(visible)
        pointActions:SetTall(visible and 36 or 0)
        pointActions:SetVisible(visible)

        if body:GetCanvas() then
            body:GetCanvas():InvalidateLayout(true)
        end
    end

    local function updateMode(mode)
        selectedMode = mode or 'random'
        _setPointsVisible(selectedMode == 'points')
        refreshOrientationPreview()
    end

    pointsEntry:ApplyEvent('OnChange', function()
        refreshOrientationPreview() 
    end)

    aEntry:ApplyEvent('OnChange', function()
        refreshOrientationPreview()
    end)

    bEntry:ApplyEvent('OnChange', function()
        refreshOrientationPreview()
    end)

    local function _stopInspectionCamera()
        local camera = frame.TravelCamera
        if camera then
            local worldPanel = vgui.GetWorldPanel()
            if _IsValid(worldPanel) then
                worldPanel:SetCursor('arrow')
            end

            if _IsValid(frame) then
                frame:SetCursor('arrow')
            end

            DHook:Remove('CalcView', camera.calcHook)
            DHook:Remove('CreateMove', camera.moveHook)
            DHook:Remove('Think', camera.thinkHook)
            DHook:Remove('PostRenderVGUI', camera.hudHook)
            frame.TravelCamera = nil
        end
    end

    frame.OnRemove = function()
        _stopInspectionCamera()
        DTravel.EditorActive = false
        DTravel.EditorPreview = nil
        if DTravel.EditorInspectHook then
            DHook:Remove('Think', DTravel.EditorInspectHook)
            DTravel.EditorInspectHook = nil
        end
        gui.EnableScreenClicker(false)
    end

    -- F6 opens a client-only fly camera. The player entity and its server-side
    -- position remain untouched; only CalcView is moved while inspection runs.
    local function beginInspection()
        if (not _IsValid(frame) or frame.TravelInspecting) then
            return
        end

        local pPlayer = LocalPlayer()
        if (not _IsValid(pPlayer)) then
            return
        end

        local boundA = DTravel.EditorPreview and DTravel.EditorPreview.boundA
        local boundB = DTravel.EditorPreview and DTravel.EditorPreview.boundB
        local center = _isvector(boundA) and _isvector(boundB) and (boundA + boundB) * 0.5 or pPlayer:EyePos()
        local mins = _isvector(boundA) and _isvector(boundB) and _Vector(_mathmin(boundA.x, boundB.x), _mathmin(boundA.y, boundB.y), _mathmin(boundA.z, boundB.z)) or center - _Vector(128, 128, 128)
        local maxs = _isvector(boundA) and _isvector(boundB) and _Vector(_mathmax(boundA.x, boundB.x), _mathmax(boundA.y, boundB.y), _mathmax(boundA.z, boundB.z)) or center + _Vector(128, 128, 128)
        local extent = maxs - mins
        local distance = _mathmax(extent.x, extent.y, extent.z, 256) * 0.85
        local cameraOrigin = center + _Vector(distance * 0.65, -distance, distance * 0.35)
        local cameraAngles = (center - cameraOrigin):Angle()
        local playerAngles = pPlayer:EyeAngles()

        local camera = {
            origin = pPlayer:EyePos(),
            angles = playerAngles,
            targetLookAngles = cameraAngles,
            isDraggingLook = false,
            startOrigin = pPlayer:EyePos(),
            startAngles = playerAngles,
            targetOrigin = cameraOrigin,
            targetAngles = cameraAngles,
            transitionStart = _RealTime(),
            transitionDuration = 1.0,
            velocity = _Vector(0, 0, 0),
            playerAngles = playerAngles,
            lastCursorX = nil,
            lastCursorY = nil,
            lastFrame = _RealTime()
        }

        local hookID = 'DDI.Travel.EditorFlycam.' .. _tostring(frame)
        camera.calcHook = hookID .. '.CalcView'
        camera.moveHook = hookID .. '.CreateMove'
        camera.thinkHook = hookID .. '.Think'
        camera.hudHook = hookID .. '.HUDPaint'
        frame.TravelCamera = camera
        frame.TravelInspecting = true
        frame:SetVisible(true)
        frame:MakePopup()
        gui.EnableScreenClicker(true)

        DHook:Add('CalcView', camera.calcHook, function(viewPly, origin, angles, fov)
            if (not _IsValid(frame) or not frame.TravelInspecting or frame.TravelCamera ~= camera) then
                return
            end

            return {
                origin = camera.origin,
                angles = camera.angles,
                fov = fov
            }
        end)

        DHook:Add('CreateMove', camera.moveHook, function(cmd)
            if (not _IsValid(frame) or not frame.TravelInspecting or frame.TravelCamera ~= camera) then
                return
            end

            -- The player view is always locked. Camera look is handled
            -- separately from the free cursor while it is outside the editor.
            cmd:SetViewAngles(camera.playerAngles)
            cmd:SetForwardMove(0)
            cmd:SetSideMove(0)
            cmd:SetUpMove(0)

            local buttons = cmd:GetButtons()
            buttons = _bitband(buttons, _bitbnot(_bitbor(IN_FORWARD, IN_BACK, IN_MOVELEFT, IN_MOVERIGHT, IN_JUMP, IN_DUCK, IN_SPEED, IN_WALK)))
            cmd:SetButtons(buttons)
        end)

        DHook:Add('Think', camera.thinkHook, function()
            if (not _IsValid(frame) or not frame.TravelInspecting or frame.TravelCamera ~= camera) then
                return
            end

            local now = _RealTime()
            local dt = _mathmin(_mathmax(now - (camera.lastFrame or now), 0), 0.05)
            camera.lastFrame = now

            local cursorX, cursorY = gui.MousePos()
            local panelX, panelY = frame:GetPos()
            local panelW, panelH = frame:GetSize()

            local cursorOnPanel = cursorX >= panelX and cursorX <= panelX + panelW and cursorY >= panelY and cursorY <= panelY + panelH
            local canNavigate = not cursorOnPanel
            local draggingLook = canNavigate and _inputIsMouseDown(MOUSE_LEFT)

            local function setInspectionCursor(cursor)
                if _IsValid(frame) then
                    frame:SetCursor(cursor)
                end

                local worldPanel = vgui.GetWorldPanel()
                if _IsValid(worldPanel) then
                    worldPanel:SetCursor(cursor)
                end
            end

            -- Rotate camera while holding the left mouse button outside the editor.
            if draggingLook then
                setInspectionCursor('sizeall')
                if (camera.lastCursorX and camera.lastCursorY) then
                    local mouseX = cursorX - camera.lastCursorX
                    local mouseY = cursorY - camera.lastCursorY
                    local sensitivity = 0.16
                    camera.targetLookAngles.y = camera.targetLookAngles.y - mouseX * sensitivity
                    camera.targetLookAngles.p = _mathClamp(camera.targetLookAngles.p + mouseY * sensitivity, -89, 89)
                    camera.targetLookAngles.r = 0
                end
                camera.lastCursorX = cursorX
                camera.lastCursorY = cursorY
            else
                if camera.isDraggingLook then
                    setInspectionCursor('arrow')
                end

                camera.lastCursorX = nil
                camera.lastCursorY = nil
            end
            camera.isDraggingLook = draggingLook

            -- Camera movement.
            local forward = canNavigate and ((_inputIsKeyDown(KEY_W) and 1 or 0) - (_inputIsKeyDown(KEY_S) and 1 or 0)) or 0
            local side = canNavigate and ((_inputIsKeyDown(KEY_D) and 1 or 0) - (_inputIsKeyDown(KEY_A) and 1 or 0)) or 0
            local vertical = canNavigate and ((_inputIsKeyDown(KEY_SPACE) and 1 or 0) - (_inputIsKeyDown(KEY_LCONTROL) and 1 or 0)) or 0

            local wish = camera.angles:Forward() * forward + camera.angles:Right() * side + _Vector(0, 0, vertical)
            if (wish:LengthSqr() > 0) then
                wish:Normalize()
            end

            -- Initial camera transition.
            local transition = _mathClamp((now - camera.transitionStart) / camera.transitionDuration, 0, 1)
            if (transition < 1) then
                local eased = transition * transition * (3 - 2 * transition)
                camera.origin = _LerpVector(eased, camera.startOrigin or camera.origin, camera.targetOrigin)
                camera.angles = _LerpAngle(eased, camera.startAngles or camera.angles, camera.targetAngles)
                camera.velocity = _Vector(0, 0, 0)
            else
                camera.angles = _LerpAngle(_mathmin(dt * 14, 1), camera.angles, camera.targetLookAngles)
                camera.angles.r = 0
                local speed = _inputIsKeyDown(KEY_LSHIFT) and 1500 or 550
                local targetVelocity = wish * speed
                camera.velocity = _LerpVector(_mathmin(dt * 7, 1), camera.velocity, targetVelocity)
                camera.origin = camera.origin + camera.velocity * dt
            end
        end)

        DHook:Add('PostRenderVGUI', camera.hudHook, function()
            if (not _IsValid(frame) or not frame.TravelInspecting or frame.TravelCamera ~= camera) then
                return
            end

            local sw, sh = DanLib.ScrW, DanLib.ScrH
            local margin = _mathmin(sw, sh) * 0.055
            local left, top, right, bottom = margin, margin, sw - margin, sh - margin
            local lineColor = DBase:GetColor('DarkOrange')
            local lineThickness = 3

            -- Draw a line with actual pixel thickness.
            local function _DrawThickLine(x1, y1, x2, y2, drawColor, thickness)
                thickness = thickness or lineThickness
                if (_mathabs(y2 - y1) < 0.001) then
                    -- Horizontal line.
                    DUtils:DrawRect(_mathmin(x1, x2), y1 - thickness * 0.5, _mathabs(x2 - x1), thickness, drawColor)
                elseif (_mathabs(x2 - x1) < 0.001) then
                    -- Vertical line.
                    DUtils:DrawRect(x1 - thickness * 0.5, _mathmin(y1, y2), thickness, _mathabs(y2 - y1), drawColor)
                end
            end

            -- Frame sides and top.
            _DrawThickLine(left, top, right, top, lineColor)
            _DrawThickLine(left, top, left, bottom, lineColor)
            _DrawThickLine(right, top, right, bottom, lineColor)

            -- Center crosshair.
            local cx, cy = sw * 0.5, sh * 0.5
            DUtils:DrawLine(cx - 8, cy, cx + 8, cy, lineColor)
            DUtils:DrawLine(cx, cy - 8, cx, cy + 8, lineColor)

            -- Bottom-center title.
            local editingText = DBase:L('#travel.editor.inspect_mode')
            local editingFont = 'danlib_font_bold_30'
            local textWidth = DUtils:TextSize(editingText, editingFont).w
            local textPadding = 18
            local lineGap = 12
            local centerY = bottom
            local textLeft = cx - textWidth * 0.5 - textPadding
            local textRight = cx + textWidth * 0.5 + textPadding

            -- Bottom line adapts to the text width.
            _DrawThickLine(left, centerY, textLeft - lineGap, centerY, lineColor)
            _DrawThickLine(textRight + lineGap, centerY, right, centerY, lineColor)

            -- Text is placed below the line.
            _drawSimpleText(_stringupper(editingText), editingFont, cx, centerY, color, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
            -- Camera controls.
            _drawSimpleText(DBase:L('#travel.editor.camera_controls'), _font18, right, bottom + 30, color, TEXT_ALIGN_RIGHT, TEXT_ALIGN_BOTTOM)
        end)
    end

    updateMode(selectedMode)
    refreshOrientationPreview()

    local footer = DCustomUtils(frame)
    footer:SetTall(30)
    footer:Pin(BOTTOM, 10)

    DBase.CreateUIButton(footer, {
        dock_indent = { RIGHT, 4 },
        autoWidth = 30,
        text = { DBase:L('#travel.editor.cancel'), _font18 },
        click = function()
            frame:Close()
        end
    })

    DBase.CreateUIButton(footer, {
        dock_indent = { RIGHT },
        autoWidth = 30,
        background = { DBase:GetColor('DarkGreen'), 6 },
        text = { editing and DBase:L('#travel.editor.save') or DBase:L('#travel.editor.create'), _font18 },
        click = function()
            local a, b = _parseVector(aEntry:GetValue()), _parseVector(bEntry:GetValue())
            if (not a or not b) then
                DBase:ScreenNotification(DBase:L('#travel.editor.invalid_coordinates.title'), DBase:L('#travel.editor.invalid_coordinates.message'), 'ERROR')
                return
            end

            local spawnPoints = { }
            for token in _stringgmatch(pointsEntry:GetValue() or '', '[^;]+') do
                local point = _parseVector(token)
                if point then
                    spawnPoints[#spawnPoints + 1] = point
                end
            end

            if (selectedMode == 'points' and #spawnPoints == 0) then
                DBase:ScreenNotification(DBase:L('#travel.editor.no_spawn_points.title'), DBase:L('#travel.editor.no_spawn_points.message'), 'ERROR')
                return
            end

            local planetID = _tostring(planetEntry:GetValue() or ''):Trim()
            if (planetID == '') then
                DBase:ScreenNotification(DBase:L('#travel.editor.planet_missing.title'), DBase:L('#travel.editor.planet_missing.message'), 'ERROR')
                planetEntry:RequestFocus()
                return
            end

            local payload = {
                spawnMode = selectedMode,
                spawnAngles = _Angle(spawnPitch, spawnYaw, spawnRoll),
                spawnPoints = spawnPoints,
                spawnClearance = selectedClearance,
                id = editing and _tostring(existing.id) or idEntry:GetValue(),
                planet = planetID,
                name = nameEntry:GetValue(),
                model = modelEntry:GetValue(),
                description = descriptionEntry:GetValue(),
                boundA = a,
                boundB = b
            }

            DNet:Open(editing and 'DDITravel.Update' or 'DDITravel.Create')
                :Tbl(payload)
                :Up()

            DTravel.EditorPreview = nil
            frame:Close()
        end
    })

    DTimer:Simple(nil, function()
        if _IsValid(frame) then
            beginInspection()
        end
    end)
end


local function _openAdmin(locations)
    _removePanel(AdminFrame)
    AdminFrame = DBase.CreateUIFrame()
    AdminFrame:SetSize(600, 500)
    AdminFrame:Center()
    AdminFrame:SetTitle(DBase:L('#travel.admin.title'))
    AdminFrame:MakePopup()

    local ordered = { }
    local enabledCount = 0
    for id, location in _pairs(locations or { }) do
        local locationID = _tostring(id)
        ordered[#ordered + 1] = {
            id = locationID,
            sortName = _tostring(location.name or locationID):lower(),
            data = location
        }

        if (location.enabled ~= false) then
            enabledCount = enabledCount + 1
        end
    end
    DTable:Sort(ordered, function(a, b)
        if (a.sortName == b.sortName) then
            return a.id < b.id
        end
        return a.sortName < b.sortName
    end)

    local scroll = DBase.CreateUIScroll(AdminFrame)
    scroll:Pin(nil, 12)

    if (#ordered == 0) then
        local empty = DCustomUtils(scroll)
        empty:PinMargin(TOP, 4, 4, 4, 0)
        empty:SetTall(100)
        empty:ApplyBackground(DBase:Theme('secondary_dark'), 6)
        empty:ApplyText(DBase:L('#travel.admin.empty'), _font18, 18, nil, DBase:GetColor('Gray'), TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
    end

    local function _addInfo(parent, text, y, color)
        local label = DCustomUtils(parent)
        label:PinMargin(TOP, 12, y, 12, 0)
        label:SetTall(20)
        label:ApplyText(text, 'danlib_font_14', 0, nil, color or DBase:GetColor('Gray'), TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        return label
    end

    -- Cache model checks for this menu build. Several locations often reuse
    -- the same model, and both checks can touch filesystem/model metadata.
    local modelValidity = { }

    for _, item in _ipairs(ordered) do
        local id, location = item.id, item.data
        local card = DCustomUtils(scroll)
        card:PinMargin(TOP, 4, nil, 4, 6)
        card:SetTall(80)
        local isEnabled = location.enabled ~= false
        card:ApplyBackground(isEnabled and DBase:Theme('secondary_dark') or _Color(78, 25, 31, 245), 6)

        local modelPath = _tostring(location.model or '')
        local modelExists = false
        if (modelPath ~= '') then
            modelExists = modelValidity[modelPath]
            if (modelExists == nil) then
                modelExists = DNetworkUtil:IsValidModel(modelPath) and DFileUtil:Exists(modelPath, 'GAME')
                modelValidity[modelPath] = modelExists
            end
        end

        local preview = DCustomUtils(card)
        preview:SetPos(10, 10)
        preview:SetSize(60, 60)
        preview:ApplyBackground(_Color(22, 24, 29, 255), 6)

        if modelExists then
            local modelPanel = DBase:CreateModelPanel(preview, 'DModelPanel')
            modelPanel:Pin()
            modelPanel.ModelPanel:SetMouseInputEnabled(true)
            modelPanel.ModelPanel:CoagulationModel(modelPath)
            modelPanel.ModelPanel:ApplyTooltip((modelPath ~= '' and modelPath or 'not set'), nil, nil, TOP)
        else
            local placeholder = DCustomUtils(preview)
            placeholder:Pin()
            placeholder:ApplyText(modelPath == '' and DBase:L('#travel.admin.model_missing') or DBase:L('#travel.admin.model_not_found'), _font16, nil, nil, _Color(135, 140, 150), TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
        end

        local statusText = isEnabled and DBase:L('#travel.admin.active') or DBase:L('#travel.admin.disabled')
        local statusColor = isEnabled and DBase:GetColor('DarkGreen') or DBase:GetColor('Red')
        card:ApplyEvent(nil, function(sl, w, h)
            _drawSimpleText(DBase:L('#travel.admin.status', { status = statusText }), _font16, 85, 20, statusColor, TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
            _drawSimpleText(_tostring(location.name or DBase:L('#travel.admin.untitled')), _font16, 85, 40, DBase:Theme('text'), TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
            _drawSimpleText(DBase:L('#travel.admin.id', { id = id }), _font16, 85, 60, DBase:Theme('text'), TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER)
        end)

        local actions = DCustomUtils(card)
        actions:PinMargin(TOP, nil, 8, 8)
        actions:SetTall(30)

        DBase.CreateUIButton(actions, {
            dock = { RIGHT },
            autoWidth = 20,
            text = { DBase:L(isEnabled and '#travel.admin.disable' or '#travel.admin.enable'), _font16 },
            hover = isEnabled and { _Color(180, 55, 55), nil, 6 } or { _Color(45, 145, 85), nil, 6 },
            click = function()
                DNet:Open('DDITravel.SetEnabled'):Tbl({
                    id = id,
                    enabled = not isEnabled
                }):Up()
            end
        })

        DBase.CreateUIButton(actions, {
            dock_indent = { RIGHT, nil, nil, 6 },
            autoWidth = 20,
            text = { DBase:L('#travel.admin.delete'), _font16 },
            hover = { _Color(180, 55, 55), nil, 6 },
            click = function()
                DBase:QueriesPopup(DBase:L('#travel.admin.delete_confirm_title'), DBase:L('#travel.admin.delete_confirm', { id = _tostring(location.name or id) }), DBase:L('#travel.admin.delete'), function()
                    DNet:Open('DDITravel.Delete'):Tbl({
                        id = id
                    }):Up()
                end)
            end
        })

        DBase.CreateUIButton(actions, {
            dock_indent = { RIGHT, nil, nil, 6 },
            autoWidth = 20,
            text = { DBase:L('#travel.admin.edit'), _font16 },
            click = function()
                _openLocationEditor(location)
            end
        })
    end
end

local function _openLocations(locations, currentID)
    _removePanel(LocationsFrame)
    LocationsFrame = DBase.CreateUIFrame()
    LocationsFrame:SetSize(440, _mathmin(520, DanLib.ScrH - 60))
    LocationsFrame:SetPos(LocationsFrame:GetPosition('RIGHT', 20))
    LocationsFrame:SetTitle(DBase:L('#travel.locations.title'))
    LocationsFrame:MakePopup()

    local scroll = DBase.CreateUIScroll(LocationsFrame)
    scroll:PinMargin(nil, 8, 8, 8, 8)
    scroll:GetCanvas():DockPadding(0, 0, 6, 8)

    local ordered = { }
    for id, location in _pairs(locations or { }) do
        ordered[#ordered + 1] = {
            id = _tostring(id),
            data = location
        }
    end
    DTable:Sort(ordered, function(a, b)
        return a.id < b.id
    end)

    for _, item in _ipairs(ordered) do
        local id, location = item.id, item.data
        local row = DCustomUtils(scroll)
        row:PinMargin(TOP, 4, 4, 4, 0)
        row:SetTall(76)
        row:ApplyBackground(DBase:Theme('secondary_dark'), 6)

        local modelPath = _tostring(location.model or '')
        if (modelPath ~= '') then
            local modelPanel = DBase:CreateModelPanel(row)
            modelPanel:Pin(LEFT, 4)
            modelPanel.ModelPanel:SetMouseInputEnabled(true)
            modelPanel.ModelPanel:CoagulationModel(modelPath)
        end

        local title = DCustomUtils(row)
        title:Pin(TOP, 8)
        title:SetTall(28)
        title:ApplyText(_tostring(location.name or id), _font18, 0, nil, DBase:Theme('text'), TEXT_ALIGN_LEFT)

        local button = DBase.CreateUIButton(row, {
            dock = { BOTTOM, 8 },
            tall = 30,
            text = { _tostring(id) == _tostring(currentID) and DBase:L('#travel.locations.current') or DBase:L('#travel.locations.move'), _font16 },
            click = function()
                if (_tostring(id) == _tostring(currentID)) then
                    return
                end
                DNet:Open('DDITravel.Transport'):Str(id):Up()
                LocationsFrame:Close()
            end
        })

        if (_tostring(id) == _tostring(currentID)) then
            button:SetEnabled(false)
        end
    end
end

DNet:On('DDITravel.OpenLocations', function()
    local locations = DNet:Tbl() or { }
    local currentID = DNet:Str() or ''
    _openLocations(locations, currentID)
end)

DNet:On('DDITravel.CloseLocations', function()
    _removePanel(LocationsFrame)
end)

DNet:On('DDITravel.AdminOpen', function()
    _openAdmin(DNet:Tbl() or { })
end)

DNet:On('DDITravel.ToolDraft', function()
    local draft = DNet:Tbl() or { }
    draft._draft = true
    _openLocationEditor(draft)
end)

DNet:On('DDITravel.ToolZones', function()
    DTravel.ClientZones = DNet:Tbl() or { }
    DTravel.ClientZonesReceived = true
end)
