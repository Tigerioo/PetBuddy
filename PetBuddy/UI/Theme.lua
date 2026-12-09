-- PetBuddy UI/Theme.lua
-- Flagship Obsidian Forge Design System (aligned with CraftForge / GearForge):
--   * Warm obsidian & charcoal-clay surfaces (#14110F / #1E1916 / #26201B)
--   * Forged amber-copper primary (#E08E45) + quenched jade nav (#42D4C4)
--   * Pure vector line glyphs (zero tofu), 4px smooth scroll (zero 2004 grey scrollbar),
--     real ON/OFF toggle switches, KPI stat tiles, progress bars & pill badges.

local _, ns = ...

local Theme = {}
ns.Theme = Theme

local WHITE = "Interface\\Buttons\\WHITE8x8"
Theme.WHITE = WHITE

local floor = math.floor
local max = math.max
local min = math.min
local pcall = pcall

Theme.Colors = {
    bg           = { 0.078, 0.067, 0.060, 0.97 }, -- #14110F Deep Obsidian
    bgHeader     = { 0.055, 0.047, 0.042, 0.99 }, -- #0E0C0B Forged Header
    bgPanel      = { 0.102, 0.086, 0.076, 0.96 }, -- #1A1613 Secondary Pane
    bgCard       = { 0.129, 0.110, 0.096, 0.96 }, -- #211C18 Card Surface
    bgSubCard    = { 0.098, 0.082, 0.072, 0.94 }, -- #191512 Row Surface
    bgInset      = { 0.055, 0.047, 0.043, 0.95 }, -- #0E0C0B Recessed Track
    bgHover      = { 0.195, 0.160, 0.132, 0.92 }, -- #322922 Warm Hover
    bgActive     = { 0.245, 0.155, 0.088, 0.56 }, -- Amber Active Fill
    bgButton     = { 0.135, 0.114, 0.098, 0.90 },

    amber        = { 0.878, 0.557, 0.271, 1.00 }, -- #E08E45
    amberBright  = { 0.955, 0.675, 0.390, 1.00 }, -- #F4AC63
    amberMuted   = { 0.620, 0.384, 0.173, 0.85 },
    amberPress   = { 0.710, 0.396, 0.133, 1.00 },
    amberSoft    = { 0.878, 0.557, 0.271, 0.18 },

    jade         = { 0.259, 0.831, 0.769, 1.00 }, -- #42D4C4
    jadeBg       = { 0.080, 0.230, 0.215, 0.65 },
    green        = { 0.345, 0.788, 0.561, 1.00 }, -- #58C98F
    greenBg      = { 0.095, 0.225, 0.160, 0.70 },
    orange       = { 0.949, 0.714, 0.325, 1.00 }, -- #F2B653
    orangeBg     = { 0.250, 0.170, 0.065, 0.72 },
    red          = { 0.910, 0.388, 0.365, 1.00 }, -- #E8635D
    redBg        = { 0.270, 0.090, 0.090, 0.76 },

    border       = { 0.460, 0.395, 0.335, 0.32 },
    borderSoft   = { 0.420, 0.360, 0.305, 0.20 },
    borderAccent = { 0.878, 0.557, 0.271, 0.68 },
    topSheen     = { 0.949, 0.667, 0.380, 0.22 },
    divider      = { 0.520, 0.440, 0.370, 0.22 },

    text         = { 0.955, 0.930, 0.902, 1.00 }, -- #F4EDE6
    textSub      = { 0.690, 0.640, 0.596, 1.00 }, -- #B0A398
    textDim      = { 0.470, 0.425, 0.388, 1.00 }, -- #786C63
    textDark     = { 0.090, 0.058, 0.030, 1.00 },
}

Theme.Hex = {
    amber  = "|cffE08E45",
    jade   = "|cff42D4C4",
    white  = "|cffF4EDE6",
    sub    = "|cffB0A398",
    dim    = "|cff786C63",
    green  = "|cff58C98F",
    orange = "|cffF2B653",
    red    = "|cffE8635D",
    endc   = "|r",
}

local function unpackC(c, alpha)
    return c[1], c[2], c[3], alpha or c[4] or 1
end
Theme.Unpack = unpackC

-- ---------------------------------------------------------------------------
-- Surface & Framing Primitives
-- ---------------------------------------------------------------------------

function Theme.StylePanel(frame, bgColor, borderColor, opts)
    bgColor = bgColor or Theme.Colors.bg
    borderColor = borderColor or Theme.Colors.border

    if not frame._pbBg then
        local bg = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
        bg:SetAllPoints(frame)
        bg:SetTexture(WHITE)
        frame._pbBg = bg
    end
    frame._pbBg:SetVertexColor(unpackC(bgColor))

    if not frame._pbBorders then
        local borders = {}
        local edges = {
            { "TOPLEFT", "TOPRIGHT", nil, 1 },
            { "BOTTOMLEFT", "BOTTOMRIGHT", nil, 1 },
            { "TOPLEFT", "BOTTOMLEFT", 1, nil },
            { "TOPRIGHT", "BOTTOMRIGHT", 1, nil },
        }
        for i = 1, 4 do
            local e = edges[i]
            local tex = frame:CreateTexture(nil, "BORDER", nil, 2)
            tex:SetTexture(WHITE)
            tex:SetPoint(e[1], frame, e[1], 0, 0)
            tex:SetPoint(e[2], frame, e[2], 0, 0)
            if e[3] then tex:SetWidth(e[3]) end
            if e[4] then tex:SetHeight(e[4]) end
            borders[i] = tex
        end
        frame._pbBorders = borders
    end
    for i = 1, 4 do
        frame._pbBorders[i]:SetVertexColor(unpackC(borderColor))
    end

    if opts and opts.topSheen then
        if not frame._pbSheen then
            local sh = frame:CreateTexture(nil, "BORDER", nil, 3)
            sh:SetTexture(WHITE)
            sh:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -1)
            sh:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -1, -1)
            sh:SetHeight(1)
            frame._pbSheen = sh
        end
        frame._pbSheen:SetVertexColor(unpackC(Theme.Colors.topSheen))
        frame._pbSheen:Show()
    end

    if opts and opts.accentBar then
        Theme.SetAccentBar(frame, opts.accentColor or Theme.Colors.amber)
    end
end

function Theme.SetAccentBar(frame, color)
    if not frame._pbAccent then
        local bar = frame:CreateTexture(nil, "OVERLAY", nil, 2)
        bar:SetTexture(WHITE)
        bar:SetWidth(2)
        bar:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -1)
        bar:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 1)
        frame._pbAccent = bar
    end
    frame._pbAccent:SetVertexColor(unpackC(color or Theme.Colors.amber))
    frame._pbAccent:Show()
    return frame._pbAccent
end

function Theme.CreateDivider(parent, isVertical)
    local line = parent:CreateTexture(nil, "ARTWORK")
    line:SetTexture(WHITE)
    if isVertical then
        line:SetWidth(1)
    else
        line:SetHeight(1)
    end
    line:SetVertexColor(unpackC(Theme.Colors.divider))
    return line
end

function Theme.CreateText(parent, size, color, justifyH)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    if fs.SetFont and _G.STANDARD_TEXT_FONT then
        fs:SetFont(_G.STANDARD_TEXT_FONT, size or 12, "")
    end
    fs:SetTextColor(unpackC(color or Theme.Colors.text))
    if justifyH then
        fs:SetJustifyH(justifyH)
    end
    if fs.SetShadowOffset then
        fs:SetShadowOffset(1, -1)
        fs:SetShadowColor(0, 0, 0, 0.72)
    end
    return fs
end

-- ---------------------------------------------------------------------------
-- Zero-Tofu Pure Vector Line Glyphs (pooled & leak-free)
-- Kinds: "close", "minus", "plus", "check", "chevron_right", "bars", "sliders", "lock", "unlock"
-- ---------------------------------------------------------------------------

local function acquireStroke(holder, idx, x1, y1, x2, y2, thickness, color)
    local ln = holder._pool[idx]
    if not ln then
        ln = holder:CreateLine(nil, "OVERLAY")
        ln:SetTexture(WHITE)
        holder._pool[idx] = ln
    end
    ln:SetStartPoint("CENTER", holder, x1, y1)
    ln:SetEndPoint("CENTER", holder, x2, y2)
    ln:SetThickness(thickness or 1.5)
    ln:SetVertexColor(unpackC(color or Theme.Colors.textSub))
    ln:Show()
    return ln
end

function Theme.CreateGlyph(parent, kind, size, color)
    size = size or 12
    color = color or Theme.Colors.textSub
    local holder = _G.CreateFrame("Frame", nil, parent)
    holder:SetSize(size, size)
    holder._pool = {}
    holder._used = 0
    holder._color = color
    local r = size * 0.34

    local function draw(k, col)
        local c = col or holder._color
        local n = 0
        local function line(x1, y1, x2, y2, thick)
            n = n + 1
            acquireStroke(holder, n, x1, y1, x2, y2, thick, c)
        end
        if k == "close" then
            line(-r, -r, r, r, 1.6)
            line(-r, r, r, -r, 1.6)
        elseif k == "minus" then
            line(-r, 0, r, 0, 1.6)
        elseif k == "plus" then
            line(-r, 0, r, 0, 1.6)
            line(0, -r, 0, r, 1.6)
        elseif k == "check" then
            line(-r, 0, -r * 0.25, -r * 0.80, 1.8)
            line(-r * 0.25, -r * 0.80, r, r * 0.80, 1.8)
        elseif k == "chevron_right" then
            line(-r * 0.4, r * 0.75, r * 0.4, 0, 1.5)
            line(r * 0.4, 0, -r * 0.4, -r * 0.75, 1.5)
        elseif k == "bars" then
            line(-r, r * 0.70, r, r * 0.70, 1.5)
            line(-r, 0, r, 0, 1.5)
            line(-r, -r * 0.70, r, -r * 0.70, 1.5)
        elseif k == "sliders" then
            line(-r, r * 0.55, r, r * 0.55, 1.3)
            line(-r * 0.25, r * 0.95, -r * 0.25, r * 0.15, 2.2)
            line(-r, -r * 0.55, r, -r * 0.55, 1.3)
            line(r * 0.30, -r * 0.15, r * 0.30, -r * 0.95, 2.2)
        elseif k == "lock" then
            line(-r * 0.8, -r * 0.85, r * 0.8, -r * 0.85, 1.5)
            line(-r * 0.8, 0, r * 0.8, 0, 1.5)
            line(-r * 0.8, -r * 0.85, -r * 0.8, 0, 1.5)
            line(r * 0.8, -r * 0.85, r * 0.8, 0, 1.5)
            line(-r * 0.45, 0, -r * 0.45, r * 0.75, 1.4)
            line(r * 0.45, 0, r * 0.45, r * 0.75, 1.4)
            line(-r * 0.45, r * 0.75, r * 0.45, r * 0.75, 1.4)
        elseif k == "unlock" then
            line(-r * 0.8, -r * 0.85, r * 0.8, -r * 0.85, 1.5)
            line(-r * 0.8, 0, r * 0.8, 0, 1.5)
            line(-r * 0.8, -r * 0.85, -r * 0.8, 0, 1.5)
            line(r * 0.8, -r * 0.85, r * 0.8, 0, 1.5)
            line(-r * 0.45, 0, -r * 0.45, r * 0.75, 1.4)
            line(-r * 0.45, r * 0.75, r * 0.35, r * 0.75, 1.4)
        else
            line(-r * 0.4, 0, r * 0.4, 0, size * 0.38)
        end
        for i = n + 1, #holder._pool do
            holder._pool[i]:Hide()
        end
        holder._used = n
        holder._kind = k
        holder._color = c
    end

    draw(kind, color)
    function holder:SetKind(k, c)
        draw(k, c or self._color)
    end
    function holder:SetColor(c)
        self._color = c
        for i = 1, self._used do
            self._pool[i]:SetVertexColor(unpackC(c))
        end
    end
    return holder
end

function Theme.CreateIconButton(parent, size, glyphKind, color, tipText)
    local btn = _G.CreateFrame("Button", nil, parent)
    btn:SetSize(size or 24, size or 24)
    Theme.StylePanel(btn, { 0.13, 0.11, 0.095, 0.45 }, Theme.Colors.borderSoft)

    local glyph = Theme.CreateGlyph(btn, glyphKind, floor((size or 24) * 0.52), color or Theme.Colors.textSub)
    glyph:SetPoint("CENTER", btn, "CENTER", 0, 0)
    btn._glyph = glyph
    btn._tip = tipText

    btn:SetScript("OnEnter", function(selfBtn)
        selfBtn._pbBg:SetVertexColor(unpackC(Theme.Colors.bgHover))
        selfBtn._glyph:SetColor(Theme.Colors.amberBright)
        if selfBtn._tip and _G.GameTooltip then
            _G.GameTooltip:SetOwner(selfBtn, "ANCHOR_BOTTOM")
            _G.GameTooltip:SetText(selfBtn._tip, unpackC(Theme.Colors.text))
            _G.GameTooltip:Show()
        end
    end)
    btn:SetScript("OnLeave", function(selfBtn)
        selfBtn._pbBg:SetVertexColor(0.13, 0.11, 0.095, 0.45)
        selfBtn._glyph:SetColor(color or Theme.Colors.textSub)
        if _G.GameTooltip and _G.GameTooltip.Hide then
            _G.GameTooltip:Hide()
        end
    end)

    function btn:SetGlyph(k, c) self._glyph:SetKind(k, c) end
    function btn:SetTip(t) self._tip = t end
    return btn
end

-- ---------------------------------------------------------------------------
-- Buttons, Badges, Progress Bar, Toggle Switch, Square Icon, KPI Tile
-- ---------------------------------------------------------------------------

function Theme.CreatePrimaryButton(parent, width, height, text, toneName)
    local btn = _G.CreateFrame("Button", nil, parent)
    btn:SetSize(width or 80, height or 26)

    local TONES = {
        amber = { base = Theme.Colors.amber, hover = Theme.Colors.amberBright, press = Theme.Colors.amberPress, ink = Theme.Colors.textDark },
        jade  = { base = { 0.18, 0.68, 0.62, 1.0 }, hover = { 0.26, 0.80, 0.74, 1.0 }, press = { 0.13, 0.52, 0.48, 1.0 }, ink = Theme.Colors.textDark },
    }
    btn._tone = TONES[toneName or "amber"] or TONES.amber

    local bg = btn:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(btn)
    bg:SetTexture(WHITE)
    bg:SetVertexColor(unpackC(btn._tone.base))
    btn._bg = bg

    local topE = btn:CreateTexture(nil, "BORDER")
    topE:SetTexture(WHITE)
    topE:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
    topE:SetPoint("TOPRIGHT", btn, "TOPRIGHT", 0, 0)
    topE:SetHeight(1)
    topE:SetVertexColor(1, 0.92, 0.80, 0.45)

    local lbl = Theme.CreateText(btn, 11, btn._tone.ink, "CENTER")
    lbl:SetPoint("LEFT", btn, "LEFT", 4, 0)
    lbl:SetPoint("RIGHT", btn, "RIGHT", -4, 0)
    if lbl.SetShadowOffset then lbl:SetShadowOffset(0, 0) end
    lbl:SetText(text or "")
    btn.label = lbl

    btn:SetScript("OnEnter", function(s)
        if not s._disabled then s._bg:SetVertexColor(unpackC(s._tone.hover)) end
    end)
    btn:SetScript("OnLeave", function(s)
        if not s._disabled then s._bg:SetVertexColor(unpackC(s._tone.base)) end
    end)
    btn:SetScript("OnMouseDown", function(s)
        if not s._disabled then s._bg:SetVertexColor(unpackC(s._tone.press)) end
    end)
    btn:SetScript("OnMouseUp", function(s)
        if not s._disabled then s._bg:SetVertexColor(unpackC(s._tone.hover)) end
    end)
    return btn
end

function Theme.CreateButton(parent, width, height, label, style)
    if style == "primary" then
        return Theme.CreatePrimaryButton(parent, width, height, label, "amber")
    end
    local btn = _G.CreateFrame("Button", nil, parent)
    btn:SetSize(width or 72, height or 24)

    local isJade = (style == "jade")
    local isDanger = (style == "danger")
    local isGhost = (style == "ghost")

    local baseBg = isJade and Theme.Colors.jadeBg
        or isDanger and Theme.Colors.redBg
        or isGhost and { 0.12, 0.10, 0.09, 0.35 }
        or Theme.Colors.bgButton
    local borderC = isJade and { 0.259, 0.831, 0.769, 0.60 }
        or isDanger and { 0.910, 0.388, 0.365, 0.60 }
        or isGhost and Theme.Colors.borderSoft
        or Theme.Colors.border
    local textC = isJade and Theme.Colors.jade
        or isDanger and Theme.Colors.red
        or Theme.Colors.text

    Theme.StylePanel(btn, baseBg, borderC)

    local fs = Theme.CreateText(btn, (width and width <= 26) and 11 or 11, textC, "CENTER")
    local padX = (width and width <= 26) and 1 or 5
    fs:SetPoint("LEFT", btn, "LEFT", padX, 0)
    fs:SetPoint("RIGHT", btn, "RIGHT", -padX, 0)
    fs:SetText(label or "")
    btn.label = fs
    btn._baseBg = baseBg
    btn._borderC = borderC
    btn._textC = textC

    btn:SetScript("OnEnter", function(s)
        if s._active then return end
        Theme.StylePanel(s, Theme.Colors.bgHover, Theme.Colors.borderAccent)
    end)
    btn:SetScript("OnLeave", function(s)
        if s._active then return end
        Theme.StylePanel(s, s._baseBg, s._borderC)
    end)

    function btn:SetActive(active)
        self._active = active and true or false
        if self._active then
            Theme.StylePanel(self, Theme.Colors.bgActive, Theme.Colors.borderAccent)
            self.label:SetTextColor(unpackC(Theme.Colors.amberBright))
        else
            Theme.StylePanel(self, self._baseBg, self._borderC)
            self.label:SetTextColor(unpackC(self._textC))
        end
    end
    return btn
end

function Theme.CreateBadge(parent, text, bgColor, textColor)
    local f = _G.CreateFrame("Frame", nil, parent)
    f:SetHeight(17)
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(f)
    bg:SetTexture(WHITE)
    bg:SetVertexColor(unpackC(bgColor or Theme.Colors.amberSoft))
    f._bg = bg

    local lbl = Theme.CreateText(f, 10, textColor or Theme.Colors.amberBright, "CENTER")
    lbl:SetPoint("LEFT", f, "LEFT", 5, 0)
    lbl:SetPoint("RIGHT", f, "RIGHT", -5, 0)
    f._lbl = lbl

    function f:SetBadge(t, bgc, tc)
        self._lbl:SetText(t or "")
        if bgc then self._bg:SetVertexColor(unpackC(bgc)) end
        if tc then self._lbl:SetTextColor(unpackC(tc)) end
        local tw = (self._lbl.GetStringWidth and self._lbl:GetStringWidth()) or (#(t or "") * 6)
        self:SetWidth(max(28, floor(tw) + 12))
    end
    f:SetBadge(text, bgColor, textColor)
    return f
end

function Theme.CreateSquareIcon(parent, size, tex, borderColor)
    local holder = _G.CreateFrame("Frame", nil, parent)
    holder:SetSize(size or 32, size or 32)
    Theme.StylePanel(holder, Theme.Colors.bgInset, borderColor or Theme.Colors.border)

    local icon = holder:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", holder, "TOPLEFT", 2, -2)
    icon:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -2, 2)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    if tex then icon:SetTexture(tex) end
    holder.icon = icon

    function holder:SetIcon(t)
        if self.icon and self.icon.SetTexture then
            self.icon:SetTexture(t or 132185)
        end
    end
    return holder
end

function Theme.CreateProgressBar(parent, width, height)
    local bar = _G.CreateFrame("Frame", nil, parent)
    bar:SetSize(width or 160, height or 6)
    Theme.StylePanel(bar, Theme.Colors.bgInset, Theme.Colors.borderSoft)

    local fill = bar:CreateTexture(nil, "ARTWORK")
    fill:SetPoint("TOPLEFT", bar, "TOPLEFT", 1, -1)
    fill:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 1, 1)
    fill:SetWidth(1)
    fill:SetTexture(WHITE)
    fill:SetVertexColor(unpackC(Theme.Colors.amber))
    bar._fill = fill

    function bar:SetProgress(frac, color)
        frac = max(0, min(1, frac or 0))
        local innerW = max(1, (self:GetWidth() or width or 160) - 2)
        if frac <= 0.001 then
            self._fill:Hide()
        else
            self._fill:SetWidth(max(2, floor(innerW * frac)))
            self._fill:Show()
        end
        if color then
            self._fill:SetVertexColor(unpackC(color))
        end
    end
    return bar
end

-- Real ON/OFF pill switch row (replaces amateur full-width buttons in settings)
function Theme.CreateSwitchRow(parent, label, onToggle)
    local row = _G.CreateFrame("Button", nil, parent)
    row:SetHeight(26)

    local hover = row:CreateTexture(nil, "BACKGROUND")
    hover:SetAllPoints(row)
    hover:SetTexture(WHITE)
    hover:SetVertexColor(unpackC(Theme.Colors.bgHover, 0))
    row._hover = hover

    local fs = Theme.CreateText(row, 11, Theme.Colors.text, "LEFT")
    fs:SetPoint("LEFT", row, "LEFT", 6, 0)
    fs:SetPoint("RIGHT", row, "RIGHT", -44, 0)
    fs:SetText(label or "")
    row.label = fs

    local track = _G.CreateFrame("Frame", nil, row)
    track:SetSize(30, 14)
    track:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    Theme.StylePanel(track, Theme.Colors.bgInset, Theme.Colors.border)

    local knob = track:CreateTexture(nil, "ARTWORK")
    knob:SetSize(10, 10)
    knob:SetTexture(WHITE)
    track._knob = knob
    row._track = track

    function row:SetChecked(on)
        self._checked = on and true or false
        track._knob:ClearAllPoints()
        if self._checked then
            Theme.StylePanel(track, Theme.Colors.greenBg, Theme.Colors.green)
            track._knob:SetPoint("RIGHT", track, "RIGHT", -2, 0)
            track._knob:SetVertexColor(unpackC(Theme.Colors.green))
        else
            Theme.StylePanel(track, Theme.Colors.bgInset, Theme.Colors.border)
            track._knob:SetPoint("LEFT", track, "LEFT", 2, 0)
            track._knob:SetVertexColor(unpackC(Theme.Colors.textDim))
        end
    end

    row:SetScript("OnEnter", function(s) s._hover:SetVertexColor(unpackC(Theme.Colors.bgHover, 0.55)) end)
    row:SetScript("OnLeave", function(s) s._hover:SetVertexColor(unpackC(Theme.Colors.bgHover, 0)) end)
    row:SetScript("OnClick", function()
        if onToggle then onToggle() end
    end)

    row:SetChecked(false)
    return row
end

-- Compact KPI stat tile (label top, large value center, subtext bottom)
function Theme.CreateStatTile(parent, label)
    local tile = _G.CreateFrame("Frame", nil, parent)
    Theme.StylePanel(tile, Theme.Colors.bgSubCard, Theme.Colors.borderSoft)

    local top = Theme.CreateText(tile, 10, Theme.Colors.textDim, "LEFT")
    top:SetPoint("TOPLEFT", tile, "TOPLEFT", 10, -7)
    top:SetPoint("TOPRIGHT", tile, "TOPRIGHT", -10, -7)
    top:SetText(label or "")
    tile.titleFS = top

    local val = Theme.CreateText(tile, 16, Theme.Colors.text, "LEFT")
    val:SetPoint("TOPLEFT", tile, "TOPLEFT", 10, -21)
    val:SetPoint("TOPRIGHT", tile, "TOPRIGHT", -10, -21)
    tile.valFS = val

    local sub = Theme.CreateText(tile, 10, Theme.Colors.textSub, "LEFT")
    sub:SetPoint("BOTTOMLEFT", tile, "BOTTOMLEFT", 10, 7)
    sub:SetPoint("BOTTOMRIGHT", tile, "BOTTOMRIGHT", -10, 7)
    tile.subFS = sub

    return tile
end

-- ---------------------------------------------------------------------------
-- Custom 4px Thin Smooth Scroll (Zero 2004 grey scrollbar buttons!)
-- ---------------------------------------------------------------------------

function Theme.CreateSmoothScroll(parent)
    local scroll = _G.CreateFrame("ScrollFrame", nil, parent)
    scroll:EnableMouseWheel(true)
    if scroll.SetClipsChildren then
        scroll:SetClipsChildren(true)
    end

    local child = _G.CreateFrame("Frame", nil, scroll)
    child:SetSize(240, 1)
    scroll:SetScrollChild(child)

    local track = _G.CreateFrame("Frame", nil, scroll)
    track:SetWidth(4)
    track:SetPoint("TOPRIGHT", scroll, "TOPRIGHT", 0, -2)
    track:SetPoint("BOTTOMRIGHT", scroll, "BOTTOMRIGHT", 0, 2)

    local trackBg = track:CreateTexture(nil, "BACKGROUND")
    trackBg:SetAllPoints(track)
    trackBg:SetTexture(WHITE)
    trackBg:SetVertexColor(0.36, 0.30, 0.25, 0.22)

    local thumb = track:CreateTexture(nil, "ARTWORK")
    thumb:SetWidth(4)
    thumb:SetTexture(WHITE)
    thumb:SetVertexColor(unpackC(Theme.Colors.amberMuted, 0.85))

    local scrollOffset = 0
    local contentHeight = 1

    local function updateThumb()
        local w = scroll:GetWidth() or 0
        if w > 12 then
            child:SetWidth(w - 8)
        end
        if scroll.UpdateScrollChildRect then
            pcall(scroll.UpdateScrollChildRect, scroll)
        end

        local viewH = scroll:GetHeight() or 0
        if viewH < 10 then viewH = 260 end
        local maxScroll = max(0, contentHeight - viewH)
        if scrollOffset > maxScroll then scrollOffset = maxScroll end
        if scrollOffset < 0 then scrollOffset = 0 end
        scroll:SetVerticalScroll(scrollOffset)

        if maxScroll <= 2 then
            track:Hide()
            return
        end
        track:Show()
        local trackH = max(20, (track:GetHeight() or viewH) - 4)
        local thumbH = max(24, floor(trackH * (viewH / contentHeight)))
        local travel = max(1, trackH - thumbH)
        local topOff = floor((scrollOffset / maxScroll) * travel)
        thumb:ClearAllPoints()
        thumb:SetPoint("TOP", track, "TOP", 0, -topOff)
        thumb:SetHeight(thumbH)
    end

    scroll:SetScript("OnMouseWheel", function(_, delta)
        local viewH = scroll:GetHeight() or 260
        if viewH < 10 then viewH = 260 end
        local maxScroll = max(0, contentHeight - viewH)
        scrollOffset = max(0, min(maxScroll, scrollOffset - (delta * 42)))
        updateThumb()
    end)
    scroll:SetScript("OnSizeChanged", updateThumb)
    scroll:SetScript("OnShow", updateThumb)

    function scroll:SetContentHeight(h, resetScroll)
        contentHeight = max(1, h or 1)
        child:SetHeight(contentHeight)
        if resetScroll then scrollOffset = 0 end
        updateThumb()
    end

    return scroll, child
end
