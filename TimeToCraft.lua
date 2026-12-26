local ADDON_NAME = "TimeToCraft"
local UPDATE_INTERVAL = 0.03
local BATCH_IDLE_TIMEOUT = 1.5

local db = { castTimes = {} }
local activeCraft = nil

local professionsWidget = nil
local floatingWidget = nil
local tradeSkillBar = nil
local craftBar = nil

local professionsHooked = false
local tradeSkillHooked = false
local craftHooked = false
local craftApiHooked = false
local castBarHooked = false
local castBarSuppressed = false
local settingCastBarAlpha = false

local function IsSecretValue(value)
  return type(issecretvalue) == "function" and issecretvalue(value) == true
end

local function FormatDuration(seconds)
  if type(seconds) ~= "number" or seconds <= 0 then
    return "00s"
  end

  local total = math.ceil(seconds)
  local hours = math.floor(total / 3600)
  local mins = math.floor((total % 3600) / 60)
  local secs = total % 60

  if hours > 0 then
    return string.format("%dh %02dm %02ds", hours, mins, secs)
  end

  if mins > 0 then
    return string.format("%02dm %02ds", mins, secs)
  end

  return string.format("%02ds", secs)
end

local function LookupSpellCastTimeSeconds(spellIdentifier)
  if IsSecretValue(spellIdentifier) or not spellIdentifier or spellIdentifier == "" then
    return nil
  end

  if C_Spell and C_Spell.GetSpellInfo then
    local info = C_Spell.GetSpellInfo(spellIdentifier)
    if info and not IsSecretValue(info.castTime) and info.castTime and info.castTime > 0 then
      return info.castTime / 1000
    end
  end

  if GetSpellInfo then
    local _, _, _, castTime = GetSpellInfo(spellIdentifier)
    if not IsSecretValue(castTime) and castTime and castTime > 0 then
      return castTime / 1000
    end
  end

  return nil
end

local function GetRecipeCastTime(recipeID, recipeName)
  if recipeID then
    local cachedByID = db.castTimes[recipeID]
    if type(cachedByID) == "number" and cachedByID > 0 then
      return cachedByID
    end
  end

  if type(recipeName) == "string" and recipeName ~= "" then
    local cachedByName = db.castTimes[recipeName]
    if type(cachedByName) == "number" and cachedByName > 0 then
      return cachedByName
    end
  end

  if recipeID then
    local byID = LookupSpellCastTimeSeconds(recipeID)
    if byID then
      return byID
    end
  end

  if type(recipeName) == "string" and recipeName ~= "" then
    return LookupSpellCastTimeSeconds(recipeName)
  end

  return nil
end

local function SaveRecipeCastTime(recipeID, recipeName, durationSeconds)
  if type(durationSeconds) ~= "number" or durationSeconds <= 0 then
    return
  end
  local rounded = math.floor(durationSeconds * 100 + 0.5) / 100
  if recipeID then
    db.castTimes[recipeID] = rounded
  end
  if type(recipeName) == "string" and recipeName ~= "" then
    db.castTimes[recipeName] = rounded
  end
end

local function GetPlayerCastingInfo()
  if UnitCastingInfo then
    return UnitCastingInfo("player")
  end
  if CastingInfo then
    return CastingInfo()
  end
  return nil
end

local function GetActiveCraftProgress(now)
  if not activeCraft then
    return nil
  end

  local totalCount = math.max(1, activeCraft.totalCount or 1)
  local completed = activeCraft.completedCount or 0
  local remainingCasts = math.max(0, totalCount - completed)
  local perCast = activeCraft.castDuration or GetRecipeCastTime(activeCraft.recipeID, activeCraft.recipeName)

  local castFraction = 0
  local totalRemaining = nil

  if activeCraft.castInFlight and activeCraft.castEnd then
    local currentRemaining = math.max(0, activeCraft.castEnd - now)
    local duration = activeCraft.castDuration or perCast or 0
    if duration > 0 then
      castFraction = math.max(0, math.min(1, 1 - (currentRemaining / duration)))
    end
    local queuedAfter = math.max(0, remainingCasts - 1)
    totalRemaining = currentRemaining + (queuedAfter * (perCast or 0))
  elseif perCast and perCast > 0 then
    totalRemaining = remainingCasts * perCast
  end

  local progressValue = math.min(totalCount, completed + castFraction)
  return {
    completed = completed,
    total = totalCount,
    progress = progressValue,
    itemProgress = castFraction,
    remainingSeconds = totalRemaining,
  }
end

local function BuildActiveCraftText(now)
  local state = GetActiveCraftProgress(now)
  if not state then
    return nil
  end

  if state.remainingSeconds then
    return string.format("Time left: |cffffffff%s|r", FormatDuration(state.remainingSeconds))
  end

  return string.format("Time left: |cffffffff%d/%d — —|r", state.completed, state.total)
end

local function GetProfessionsSelectedQuantity(page)
  local box = page and page.CreateMultipleInputBox
  if not box then
    return 1
  end

  local qty
  if box.GetValue then
    qty = tonumber(box:GetValue())
  end
  if not qty and box.GetText then
    qty = tonumber(box:GetText())
  end
  if not qty or qty < 1 then
    return 1
  end
  return math.floor(qty)
end

local function GetProfessionsMaxQuantity(page, recipeInfo)
  if page and page.GetCraftableCount then
    local ok, count = pcall(page.GetCraftableCount, page)
    if ok and type(count) == "number" and count >= 0 then
      return count
    end
  end

  if recipeInfo and type(recipeInfo.numAvailable) == "number" then
    return recipeInfo.numAvailable
  end

  return 0
end

local function PositionProfessionsWidget(form)
  if not professionsWidget or not form then
    return
  end

  local anchor = nil
  local auct = _G.AuctionatorCraftingInfoProfessionsFrame
  if auct and auct:IsShown() then
    anchor = auct
  else
    local reagents = form.Reagents
    local opt = form.OptionalReagents
    local optBelowReagents = opt and opt:IsShown() and reagents and reagents:IsShown()
      and opt:GetBottom() and reagents:GetBottom() and opt:GetBottom() < reagents:GetBottom()
    if optBelowReagents then
      anchor = opt
    elseif reagents and reagents:IsShown() then
      anchor = reagents
    end
  end

  professionsWidget:ClearAllPoints()
  if anchor then
    professionsWidget:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -10)
  else
    professionsWidget:SetPoint("BOTTOMLEFT", form, "BOTTOMLEFT", 18, 40)
  end
end

local function GetBlizzardCastBars()
  local bars = {}
  if OverlayPlayerCastingBarFrame then
    table.insert(bars, OverlayPlayerCastingBarFrame)
  end
  if PlayerCastingBarFrame then
    table.insert(bars, PlayerCastingBarFrame)
  end
  if CastingBarFrame then
    table.insert(bars, CastingBarFrame)
  end
  return bars
end

local function ShouldSuppressBlizzardCastBar()
  return activeCraft ~= nil
end

local function SyncBlizzardCastBarVisibility()
  local suppress = ShouldSuppressBlizzardCastBar()
  if not suppress and not castBarSuppressed then
    return
  end
  local targetAlpha = suppress and 0 or 1
  castBarSuppressed = suppress
  for _, castBar in ipairs(GetBlizzardCastBars()) do
    local currentAlpha = castBar:GetAlpha()
    if IsSecretValue(currentAlpha) or currentAlpha ~= targetAlpha then
      settingCastBarAlpha = true
      castBar:SetAlpha(targetAlpha)
      settingCastBarAlpha = false
    end
  end
end

local function HookBlizzardCastBar()
  if castBarHooked then
    return
  end
  local bars = GetBlizzardCastBars()
  if #bars == 0 then
    return
  end
  castBarHooked = true

  for _, castBar in ipairs(bars) do
    castBar:HookScript("OnShow", SyncBlizzardCastBarVisibility)
    hooksecurefunc(castBar, "SetAlpha", function(self, alpha)
      if settingCastBarAlpha or not ShouldSuppressBlizzardCastBar() then
        return
      end
      if IsSecretValue(alpha) or alpha ~= 0 then
        settingCastBarAlpha = true
        self:SetAlpha(0)
        settingCastBarAlpha = false
      end
    end)
  end
end

local function IsRecipeActiveCraft(recipeInfo)
  if not activeCraft or not recipeInfo then
    return false
  end
  if activeCraft.recipeID and recipeInfo.recipeID and activeCraft.recipeID == recipeInfo.recipeID then
    return true
  end
  if activeCraft.recipeName and recipeInfo.name and activeCraft.recipeName == recipeInfo.name then
    return true
  end
  return false
end

local function GetPrimaryCastBarAnchor()
  return PlayerCastingBarFrame or CastingBarFrame or OverlayPlayerCastingBarFrame
end

local DEFAULT_BAR_TEXTURE = "Interface\\TargetingFrame\\UI-StatusBar"
local WHITE_TEXTURE = "Interface\\Buttons\\WHITE8X8"

local cachedRankBarStyle = {
  fill = {
    texture = DEFAULT_BAR_TEXTURE,
    atlas = nil,
    isFlipbook = false,
    texCoords = nil,
    r = 0.0,
    g = 0.44,
    b = 0.87,
    a = 1.0,
    blendMode = "BLEND",
  },
  flare = nil,
}

local function FindFlipBookInfoInObject(obj)
  if not obj or not obj.GetAnimationGroups then
    return nil
  end
  local groups = { obj:GetAnimationGroups() }
  for _, group in ipairs(groups) do
    if group and group.GetAnimations then
      local anims = { group:GetAnimations() }
      for _, anim in ipairs(anims) do
        if anim and anim.GetObjectType and anim:GetObjectType() == "FlipBook" then
          local rows = anim.GetFlipBookRows and anim:GetFlipBookRows() or 1
          local cols = anim.GetFlipBookColumns and anim:GetFlipBookColumns() or 1
          local frames = anim.GetFlipBookFrames and anim:GetFlipBookFrames() or (rows * cols)
          local duration = anim.GetDuration and anim:GetDuration() or 2.0
          if rows > 1 or cols > 1 then
            return {
              rows = rows,
              cols = cols,
              frames = frames,
              duration = (duration and duration > 0) and duration or 2.0,
            }
          end
        end
      end
    end
  end
  return nil
end

local function FindFlipBookInfo(rankBar, fillTex)
  local candidates = { fillTex, rankBar and rankBar.Fill, rankBar }
  for _, obj in ipairs(candidates) do
    local info = FindFlipBookInfoInObject(obj)
    if info then
      return info
    end
  end
  return nil
end

local function ExtractTextureStyle(tex, ownerBar)
  if not tex or (tex.GetObjectType and tex:GetObjectType() ~= "Texture") then
    return nil
  end

  local atlas = tex.GetAtlas and tex:GetAtlas() or nil
  local texture = tex.GetTexture and tex:GetTexture() or nil
  if not atlas and not texture then
    return nil
  end

  local r, g, b, a = 1, 1, 1, 1
  if ownerBar and ownerBar.GetStatusBarColor then
    r, g, b, a = ownerBar:GetStatusBarColor()
  elseif tex.GetVertexColor then
    r, g, b, a = tex:GetVertexColor()
  end

  local isFlipbook = type(atlas) == "string" and atlas:lower():find("flipbook", 1, true) ~= nil
  local flipInfo = isFlipbook and FindFlipBookInfo(ownerBar, tex) or nil
  local blendMode = (tex.GetBlendMode and tex:GetBlendMode()) or "BLEND"

  return {
    texture = texture or DEFAULT_BAR_TEXTURE,
    atlas = atlas,
    isFlipbook = isFlipbook,
    flipInfo = flipInfo,
    r = r or 1,
    g = g or 1,
    b = b or 1,
    a = (a and a > 0.05) and a or 1,
    blendMode = blendMode,
  }
end

local function FindFirstTextureInFrame(frame, depth)
  if not frame or (depth or 0) > 3 then
    return nil
  end
  if frame.GetObjectType and frame:GetObjectType() == "Texture" then
    return frame
  end

  if frame.GetRegions then
    local regions = { frame:GetRegions() }
    for _, region in ipairs(regions) do
      if region and region.GetObjectType and region:GetObjectType() == "Texture" then
        local atlas = region.GetAtlas and region:GetAtlas()
        local texture = region.GetTexture and region:GetTexture()
        if atlas or texture then
          return region
        end
      end
    end
  end

  if frame.GetChildren then
    local children = { frame:GetChildren() }
    for _, child in ipairs(children) do
      local found = FindFirstTextureInFrame(child, (depth or 0) + 1)
      if found then
        return found
      end
    end
  end

  return nil
end

local function CollectTextures(frame, out, depth)
  if not frame or (depth or 0) > 3 then
    return
  end
  if frame.GetRegions then
    local regions = { frame:GetRegions() }
    for _, region in ipairs(regions) do
      if region and region.GetObjectType and region:GetObjectType() == "Texture" then
        table.insert(out, region)
      end
    end
  end
  if frame.GetChildren then
    local children = { frame:GetChildren() }
    for _, child in ipairs(children) do
      CollectTextures(child, out, (depth or 0) + 1)
    end
  end
end

local function CaptureBlizzardRankBarStyle()
  local rankBar = ProfessionsFrame and ProfessionsFrame.CraftingPage and ProfessionsFrame.CraftingPage.RankBar
  if rankBar then
    local fillTex = FindFirstTextureInFrame(rankBar.Fill, 0)
      or FindFirstTextureInFrame(rankBar.Bar, 0)
      or (rankBar.GetStatusBarTexture and rankBar:GetStatusBarTexture())
    local flareTex = FindFirstTextureInFrame(rankBar.Flare, 0)

    if not fillTex or not flareTex then
      local allTextures = {}
      CollectTextures(rankBar, allTextures, 0)
      for _, tex in ipairs(allTextures) do
        local atlas = tex.GetAtlas and tex:GetAtlas() or ""
        local name = (tex.GetDebugName and tex:GetDebugName()) or (tex.GetName and tex:GetName()) or ""
        local tag = (tostring(atlas) .. " " .. tostring(name)):lower()
        if not flareTex and (tag:find("flare", 1, true) or tag:find("glow", 1, true)) then
          flareTex = tex
        elseif not fillTex and (tag:find("fill", 1, true) or tag:find("skillbar", 1, true))
          and not tag:find("bg", 1, true)
          and not tag:find("background", 1, true)
          and not tag:find("border", 1, true)
          and not tag:find("flare", 1, true) then
          fillTex = tex
        end
      end
    end

    local fillStyle = ExtractTextureStyle(fillTex, rankBar)
    if fillStyle then
      cachedRankBarStyle.fill = fillStyle
    end
    local flareStyle = ExtractTextureStyle(flareTex, nil)
    if flareStyle then
      cachedRankBarStyle.flare = flareStyle
    end
    return cachedRankBarStyle
  end

  if TradeSkillRankFrame and TradeSkillRankFrame.GetStatusBarTexture then
    local tex = TradeSkillRankFrame:GetStatusBarTexture()
    local fillStyle = ExtractTextureStyle(tex, TradeSkillRankFrame)
    if fillStyle then
      cachedRankBarStyle.fill = fillStyle
    end
  end

  return cachedRankBarStyle
end

local function SyncFlipBookAnimation(widget, flipInfo)
  if not widget or not widget.progressFill then
    return
  end

  if not flipInfo then
    if widget.fillAnimGroup then
      widget.fillAnimGroup:Stop()
    end
    return
  end

  if not widget.fillAnimGroup then
    local group = widget.progressFill:CreateAnimationGroup()
    group:SetLooping("REPEAT")
    local anim = group:CreateAnimation("FlipBook")
    widget.fillAnimGroup = group
    widget.fillFlipAnim = anim
  end

  local anim = widget.fillFlipAnim
  if anim.SetFlipBookRows then
    anim:SetFlipBookRows(flipInfo.rows)
  end
  if anim.SetFlipBookColumns then
    anim:SetFlipBookColumns(flipInfo.cols)
  end
  if anim.SetFlipBookFrames then
    anim:SetFlipBookFrames(flipInfo.frames)
  end
  anim:SetDuration(flipInfo.duration or 2.0)

  if not widget.fillAnimGroup:IsPlaying() then
    widget.fillAnimGroup:Play()
  end
end

local function ApplyBlizzardBarStyle(widget)
  if not widget or not widget.progressFill then
    return
  end

  local style = CaptureBlizzardRankBarStyle()
  local fill = style.fill
  local fillKey = fill and (tostring(fill.atlas) .. ":" .. tostring(fill.texture)) or ""

  if fill and widget.appliedFillKey ~= fillKey then
    widget.appliedFillKey = fillKey
    if fill.atlas and widget.progressFill.SetAtlas then
      widget.progressFill:SetAtlas(fill.atlas, false)
    else
      widget.progressFill:SetTexture(fill.texture or DEFAULT_BAR_TEXTURE)
      widget.progressFill:SetTexCoord(0, 1, 0, 1)
    end
    widget.progressFill:SetVertexColor(fill.r or 1, fill.g or 1, fill.b or 1, 1)
    if widget.progressFill.SetBlendMode and fill.blendMode then
      widget.progressFill:SetBlendMode(fill.blendMode)
    end
    SyncFlipBookAnimation(widget, fill.flipInfo)
  elseif fill and fill.flipInfo and widget.fillAnimGroup and not widget.fillAnimGroup:IsPlaying() then
    widget.fillAnimGroup:Play()
  end

  local flare = style.flare
  local flareKey = flare and (tostring(flare.atlas) .. ":" .. tostring(flare.texture)) or "fallback"
  if widget.itemGlow and widget.appliedFlareKey ~= flareKey then
    widget.appliedFlareKey = flareKey
    if flare then
      if flare.atlas and widget.itemGlow.SetAtlas then
        widget.itemGlow:SetAtlas(flare.atlas, false)
      else
        widget.itemGlow:SetTexture(flare.texture or WHITE_TEXTURE)
        widget.itemGlow:SetTexCoord(0, 1, 0, 1)
      end
      widget.itemGlow:SetVertexColor(flare.r or 1, flare.g or 1, flare.b or 1, 1)
      widget.itemGlow:SetBlendMode("ADD")
      widget.itemGlow:SetAlpha(0.65)
    else
      widget.itemGlow:SetTexture(WHITE_TEXTURE)
      widget.itemGlow:SetTexCoord(0, 1, 0, 1)
      widget.itemGlow:SetBlendMode("ADD")
      if widget.itemGlow.SetGradient and CreateColor then
        widget.itemGlow:SetGradient(
          "HORIZONTAL",
          CreateColor(1.0, 0.78, 0.20, 0.08),
          CreateColor(1.0, 0.94, 0.62, 0.72)
        )
      else
        widget.itemGlow:SetVertexColor(1.0, 0.85, 0.35, 0.45)
      end
    end
  end
end

local function UpdateProgressBarVisuals(widget, progressFraction, itemFraction)
  if not widget or not widget.barHolder then
    return
  end

  ApplyBlizzardBarStyle(widget)

  local clampedTotal = math.max(0, math.min(1, progressFraction or 0))
  local clampedItem = math.max(0, math.min(1, itemFraction or 0))

  local innerWidth = math.max(0, (widget.barHolder:GetWidth() or 0) - 4)

  if clampedTotal > 0 and innerWidth > 0 then
    if widget.progressMask then
      widget.progressMask:SetWidth(math.max(1, innerWidth * clampedTotal))
    else
      widget.progressFrame:SetWidth(math.max(1, innerWidth * clampedTotal))
    end
    widget.progressFrame:Show()
  else
    widget.progressFrame:Hide()
  end

  if clampedItem > 0 and innerWidth > 0 then
    widget.itemClip:SetWidth(math.max(1, innerWidth * clampedItem))
    widget.itemClip:Show()
  else
    widget.itemClip:SetWidth(0.001)
    widget.itemClip:Hide()
  end
end

local function AttachProgressBars(target, barHolder)
  local baseLevel = barHolder:GetFrameLevel() or 1

  local progressFrame = CreateFrame("Frame", nil, barHolder)
  progressFrame:SetPoint("TOPLEFT", barHolder, "TOPLEFT", 2, -2)
  progressFrame:SetPoint("BOTTOMRIGHT", barHolder, "BOTTOMRIGHT", -2, 2)
  progressFrame:SetFrameLevel(baseLevel + 1)
  progressFrame:Hide()

  local progressFill = progressFrame:CreateTexture(nil, "ARTWORK")
  progressFill:SetAllPoints(progressFrame)

  local progressMask = nil
  if progressFrame.CreateMaskTexture and progressFill.AddMaskTexture then
    progressMask = progressFrame:CreateMaskTexture()
    progressMask:SetTexture(WHITE_TEXTURE, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    progressMask:SetPoint("TOPLEFT", progressFrame, "TOPLEFT", 0, 0)
    progressMask:SetPoint("BOTTOMLEFT", progressFrame, "BOTTOMLEFT", 0, 0)
    progressMask:SetWidth(1)
    progressFill:AddMaskTexture(progressMask)
  end

  local itemClip = CreateFrame("Frame", nil, barHolder)
  itemClip:SetPoint("TOPLEFT", barHolder, "TOPLEFT", 2, -2)
  itemClip:SetPoint("BOTTOMLEFT", barHolder, "BOTTOMLEFT", 2, 2)
  itemClip:SetWidth(0.001)
  itemClip:SetFrameLevel(baseLevel + 2)
  itemClip:Hide()

  local itemGlow = itemClip:CreateTexture(nil, "OVERLAY")
  itemGlow:SetAllPoints(itemClip)

  local textOverlay = CreateFrame("Frame", nil, barHolder)
  textOverlay:SetAllPoints(barHolder)
  textOverlay:SetFrameLevel(baseLevel + 3)

  local barText = textOverlay:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  barText:SetPoint("LEFT", textOverlay, "LEFT", 6, 0)
  barText:SetPoint("RIGHT", textOverlay, "RIGHT", -6, 0)
  barText:SetJustifyH("CENTER")
  barText:SetWordWrap(false)

  target.barHolder = barHolder
  target.progressFrame = progressFrame
  target.progressFill = progressFill
  target.progressMask = progressMask
  target.itemClip = itemClip
  target.itemGlow = itemGlow
  target.barText = barText

  ApplyBlizzardBarStyle(target)
end

local function CreateFloatingWidget()
  if floatingWidget then
    return floatingWidget
  end

  local anchor = GetPrimaryCastBarAnchor()
  local barHolder = CreateFrame("Frame", nil, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  barHolder:SetSize(208, 18)
  barHolder:SetFrameStrata("HIGH")
  if anchor then
    barHolder:SetPoint("CENTER", anchor, "CENTER", 0, 0)
  else
    barHolder:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 150)
  end

  if barHolder.SetBackdrop then
    barHolder:SetBackdrop({
      bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true,
      tileSize = 16,
      edgeSize = 10,
      insets = { left = 2, right = 2, top = 2, bottom = 2 },
    })
    barHolder:SetBackdropColor(0.06, 0.06, 0.06, 0.92)
    barHolder:SetBackdropBorderColor(0.55, 0.48, 0.35, 0.95)
  end

  local topText = barHolder:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  topText:SetPoint("BOTTOM", barHolder, "TOP", 0, 4)
  topText:SetJustifyH("CENTER")

  barHolder.topText = topText
  AttachProgressBars(barHolder, barHolder)
  barHolder:Hide()

  floatingWidget = barHolder
  return floatingWidget
end

local function UpdateFloatingDisplay()
  if not activeCraft then
    if floatingWidget then
      floatingWidget:Hide()
    end
    SyncBlizzardCastBarVisibility()
    return
  end

  local widget = CreateFloatingWidget()
  local anchor = GetPrimaryCastBarAnchor()
  if anchor then
    local w = anchor.GetWidth and anchor:GetWidth() or 0
    if type(w) == "number" and w > 0 then
      widget:SetWidth(w)
    end
    local s = anchor.GetScale and anchor:GetScale() or 1
    if type(s) == "number" and s > 0 then
      widget:SetScale(s)
    end
    widget:ClearAllPoints()
    widget:SetPoint("CENTER", anchor, "CENTER", 0, 0)
  end

  local now = GetTime()
  local state = GetActiveCraftProgress(now)
  widget.topText:SetText(BuildActiveCraftText(now))
  UpdateProgressBarVisuals(widget, state.progress / state.total, state.itemProgress)

  local pct = math.floor((state.progress / state.total) * 100 + 0.5)
  local title = activeCraft.displayName or activeCraft.recipeName or "Crafting"
  widget.barText:SetText(string.format("%s — %d / %d (%d%%)", title, state.completed, state.total, pct))
  widget:Show()
  SyncBlizzardCastBarVisibility()
end

local function UpdateProfessionsDisplay()
  local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
  local form = page and page.SchematicForm
  if not professionsWidget or not ProfessionsFrame or not ProfessionsFrame:IsShown()
    or not page or not page:IsShown() or not form then
    SyncBlizzardCastBarVisibility()
    return
  end

  local recipeInfo = form.GetRecipeInfo and form:GetRecipeInfo()
  if not recipeInfo then
    professionsWidget:Hide()
    SyncBlizzardCastBarVisibility()
    return
  end

  PositionProfessionsWidget(form)
  SyncBlizzardCastBarVisibility()

  if activeCraft and activeCraft.source == "professions" and IsRecipeActiveCraft(recipeInfo) then
    local now = GetTime()
    local state = GetActiveCraftProgress(now)
    professionsWidget.topText:SetText(BuildActiveCraftText(now))
    UpdateProgressBarVisuals(professionsWidget, state.progress / state.total, state.itemProgress)
    local pct = math.floor((state.progress / state.total) * 100 + 0.5)
    professionsWidget.barText:SetText(string.format("%d / %d (%d%%)", state.completed, state.total, pct))
    professionsWidget:Show()
    return
  end

  local castTime = GetRecipeCastTime(recipeInfo.recipeID, recipeInfo.name)
  local qty = GetProfessionsSelectedQuantity(page)
  local maxQty = GetProfessionsMaxQuantity(page, recipeInfo)

  local targetCount = maxQty <= 0 and 0 or qty
  if maxQty <= 0 then
    professionsWidget.topText:SetText("Time: |cffffffff0s|r")
  elseif not castTime then
    professionsWidget.topText:SetText("Time: |cffffffff—|r")
  else
    professionsWidget.topText:SetText(string.format("Time: |cffffffff%s|r", FormatDuration(castTime * qty)))
  end

  UpdateProgressBarVisuals(professionsWidget, 0, 0)
  professionsWidget.barText:SetText(string.format("0 / %d", targetCount))
  professionsWidget:Show()
end

local function BuildTradeSkillPreviewText()
  if not GetTradeSkillSelectionIndex or not GetTradeSkillInfo then
    return ""
  end

  local index = GetTradeSkillSelectionIndex()
  if not index or index <= 0 then
    return ""
  end

  local skillName, skillType, numAvailable = GetTradeSkillInfo(index)
  if not skillName or skillType == "header" then
    return ""
  end

  local castTime = GetRecipeCastTime(nil, skillName)
  if not castTime then
    return "|cffffd100Time:|r —"
  end

  local qty = 1
  if TradeSkillInputBox and TradeSkillInputBox.GetText then
    qty = tonumber(TradeSkillInputBox:GetText()) or 1
  end
  if qty < 1 then
    qty = 1
  end

  local maxQty = tonumber(numAvailable) or 0
  if maxQty <= 0 then
    return "|cffffd100Time:|r 0s"
  end

  return string.format("|cffffd100Time:|r %s", FormatDuration(castTime * qty))
end

local function BuildCraftPreviewText()
  if not GetCraftSelectionIndex or not GetCraftInfo then
    return ""
  end

  local index = GetCraftSelectionIndex()
  if not index or index <= 0 then
    return ""
  end

  local craftName, _, craftType = GetCraftInfo(index)
  if not craftName or craftType == "header" then
    return ""
  end

  local castTime = GetRecipeCastTime(nil, craftName)
  if not castTime then
    return "|cffffd100Time:|r —"
  end

  return string.format("|cffffd100Time:|r %s", FormatDuration(castTime))
end

local function UpdateTradeSkillDisplay()
  if not tradeSkillBar or not TradeSkillFrame or not TradeSkillFrame:IsShown() then
    return
  end

  local text
  if activeCraft and activeCraft.source == "tradeskill" then
    text = BuildActiveCraftText(GetTime())
  else
    text = BuildTradeSkillPreviewText()
  end

  if text and text ~= "" then
    tradeSkillBar.text:SetText(text)
    tradeSkillBar:Show()
  else
    tradeSkillBar:Hide()
  end
end

local function UpdateCraftDisplay()
  if not craftBar or not CraftFrame or not CraftFrame:IsShown() then
    return
  end

  local text
  if activeCraft and activeCraft.source == "craft" then
    text = BuildActiveCraftText(GetTime())
  else
    text = BuildCraftPreviewText()
  end

  if text and text ~= "" then
    craftBar.text:SetText(text)
    craftBar:Show()
  else
    craftBar:Hide()
  end
end

local function UpdateAllDisplays()
  UpdateFloatingDisplay()
  UpdateProfessionsDisplay()
  UpdateTradeSkillDisplay()
  UpdateCraftDisplay()
end

local function CreateProfessionsWidget(parent)
  local container = CreateFrame("Frame", nil, parent)
  container:SetSize(280, 42)
  container:SetFrameLevel((parent:GetFrameLevel() or 1) + 20)

  local topText = container:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  topText:SetPoint("TOPLEFT", container, "TOPLEFT", 0, 0)
  topText:SetPoint("TOPRIGHT", container, "TOPRIGHT", 0, 0)
  topText:SetJustifyH("LEFT")

  local barHolder = CreateFrame("Frame", nil, container, BackdropTemplateMixin and "BackdropTemplate" or nil)
  barHolder:SetPoint("TOPLEFT", topText, "BOTTOMLEFT", 0, -4)
  barHolder:SetSize(250, 20)

  if barHolder.SetBackdrop then
    barHolder:SetBackdrop({
      bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true,
      tileSize = 16,
      edgeSize = 10,
      insets = { left = 2, right = 2, top = 2, bottom = 2 },
    })
    barHolder:SetBackdropColor(0.06, 0.06, 0.06, 0.9)
    barHolder:SetBackdropBorderColor(0.55, 0.48, 0.35, 0.9)
  end

  container.topText = topText
  AttachProgressBars(container, barHolder)

  return container
end

local function CreateStatusBar(parent, leftAnchor, rightAnchor, leftOffset, rightOffset, yOffset)
  local bar = CreateFrame("Frame", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  bar:SetHeight(24)
  bar:SetFrameStrata("HIGH")
  bar:SetPoint("TOPLEFT", leftAnchor, "BOTTOMLEFT", leftOffset or 0, yOffset or -2)
  bar:SetPoint("TOPRIGHT", rightAnchor, "BOTTOMRIGHT", rightOffset or 0, yOffset or -2)

  if bar.SetBackdrop then
    bar:SetBackdrop({
      bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true,
      tileSize = 16,
      edgeSize = 12,
      insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    bar:SetBackdropColor(0.05, 0.05, 0.05, 0.92)
    bar:SetBackdropBorderColor(0.55, 0.55, 0.55, 0.95)
  end

  local text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  text:SetPoint("LEFT", bar, "LEFT", 10, 0)
  text:SetPoint("RIGHT", bar, "RIGHT", -10, 0)
  text:SetJustifyH("LEFT")
  bar.text = text

  return bar
end

local function ResolveCraftDisplayName(recipeID, recipeName)
  if recipeID and C_TradeSkillUI and C_TradeSkillUI.GetRecipeOutputItemData then
    local ok, outputData = pcall(C_TradeSkillUI.GetRecipeOutputItemData, recipeID)
    if ok and outputData and outputData.itemID then
      if C_Item and C_Item.GetItemNameByID then
        local itemName = C_Item.GetItemNameByID(outputData.itemID)
        if itemName and itemName ~= "" then
          return itemName
        end
      end
      if GetItemInfo then
        local itemName = GetItemInfo(outputData.itemID)
        if itemName and itemName ~= "" then
          return itemName
        end
      end
    end
  end
  return recipeName
end

local function StartModernCraft(recipeID, numCasts)
  if not recipeID then
    return
  end

  local recipeInfo = C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo and C_TradeSkillUI.GetRecipeInfo(recipeID)
  local recipeName = recipeInfo and recipeInfo.name or nil
  local displayName = ResolveCraftDisplayName(recipeID, recipeName)
  local count = tonumber(numCasts) or 1
  if count < 1 then
    count = 1
  end

  activeCraft = {
    source = "professions",
    recipeID = recipeID,
    recipeName = recipeName,
    displayName = displayName,
    totalCount = math.floor(count),
    completedCount = 0,
    castDuration = GetRecipeCastTime(recipeID, recipeName),
    castEnd = nil,
    castInFlight = false,
    lastSuccessTime = GetTime(),
  }
  UpdateAllDisplays()
end

local function HookModernCraftAPIs()
  if craftApiHooked or not C_TradeSkillUI then
    return
  end
  craftApiHooked = true

  if C_TradeSkillUI.CraftRecipe then
    hooksecurefunc(C_TradeSkillUI, "CraftRecipe", function(recipeID, numCasts)
      StartModernCraft(recipeID, numCasts)
    end)
  end
  if C_TradeSkillUI.CraftEnchant then
    hooksecurefunc(C_TradeSkillUI, "CraftEnchant", function(recipeID, numCasts)
      StartModernCraft(recipeID, numCasts)
    end)
  end
  if C_TradeSkillUI.CraftSalvage then
    hooksecurefunc(C_TradeSkillUI, "CraftSalvage", function(recipeID, numCasts)
      StartModernCraft(recipeID, numCasts)
    end)
  end
end

local function ScheduleProfessionsUpdate()
  UpdateProfessionsDisplay()
  if C_Timer and C_Timer.After then
    C_Timer.After(0, UpdateProfessionsDisplay)
  end
end

local function HookProfessionsUI()
  if professionsHooked or not ProfessionsFrame or not ProfessionsFrame.CraftingPage then
    return
  end
  professionsHooked = true

  HookModernCraftAPIs()

  local page = ProfessionsFrame.CraftingPage
  local form = page.SchematicForm

  professionsWidget = CreateProfessionsWidget(form or page)

  if form and form.Init then
    hooksecurefunc(form, "Init", ScheduleProfessionsUpdate)
  end

  local box = page.CreateMultipleInputBox
  if box then
    if box.HookScript then
      box:HookScript("OnTextChanged", UpdateProfessionsDisplay)
    end
    if box.SetValue then
      hooksecurefunc(box, "SetValue", UpdateProfessionsDisplay)
    end
    if box.IncrementButton and box.IncrementButton.HookScript then
      box.IncrementButton:HookScript("OnClick", UpdateProfessionsDisplay)
    end
    if box.DecrementButton and box.DecrementButton.HookScript then
      box.DecrementButton:HookScript("OnClick", UpdateProfessionsDisplay)
    end
  end

  page:HookScript("OnShow", ScheduleProfessionsUpdate)
  page:HookScript("OnHide", SyncBlizzardCastBarVisibility)
  ProfessionsFrame:HookScript("OnShow", ScheduleProfessionsUpdate)
  ProfessionsFrame:HookScript("OnHide", SyncBlizzardCastBarVisibility)
  HookBlizzardCastBar()
  ScheduleProfessionsUpdate()
end

local function HookTradeSkillUI()
  if tradeSkillHooked or not TradeSkillFrame then
    return
  end
  tradeSkillHooked = true

  local leftAnchor = TradeSkillCreateAllButton or TradeSkillCreateButton or TradeSkillFrame
  local rightAnchor = TradeSkillCancelButton or TradeSkillCreateButton or TradeSkillFrame
  tradeSkillBar = CreateStatusBar(TradeSkillFrame, leftAnchor, rightAnchor, -2, 2, -4)

  if TradeSkillFrame_Update then
    hooksecurefunc("TradeSkillFrame_Update", UpdateTradeSkillDisplay)
  end
  if TradeSkillFrame_SetSelection then
    hooksecurefunc("TradeSkillFrame_SetSelection", UpdateTradeSkillDisplay)
  end
  if TradeSkillInputBox and TradeSkillInputBox.HookScript then
    TradeSkillInputBox:HookScript("OnTextChanged", UpdateTradeSkillDisplay)
  end
  if DoTradeSkill then
    hooksecurefunc("DoTradeSkill", function(index, repeatCount)
      local skillName = GetTradeSkillInfo and GetTradeSkillInfo(index)
      if not skillName then
        return
      end
      local count = tonumber(repeatCount) or 1
      if count < 1 then
        count = 1
      end
      activeCraft = {
        source = "tradeskill",
        recipeID = nil,
        recipeName = skillName,
        totalCount = math.floor(count),
        completedCount = 0,
        castDuration = GetRecipeCastTime(nil, skillName),
        castEnd = nil,
        castInFlight = false,
        lastSuccessTime = GetTime(),
      }
      UpdateTradeSkillDisplay()
    end)
  end

  TradeSkillFrame:HookScript("OnShow", UpdateTradeSkillDisplay)
  UpdateTradeSkillDisplay()
end

local function HookCraftUI()
  if craftHooked or not CraftFrame then
    return
  end
  craftHooked = true

  local leftAnchor = CraftCreateButton or CraftFrame
  local rightAnchor = CraftCancelButton or CraftCreateButton or CraftFrame
  craftBar = CreateStatusBar(CraftFrame, leftAnchor, rightAnchor, -2, 2, -4)

  if CraftFrame_Update then
    hooksecurefunc("CraftFrame_Update", UpdateCraftDisplay)
  end
  if CraftFrame_SetSelection then
    hooksecurefunc("CraftFrame_SetSelection", UpdateCraftDisplay)
  end
  if DoCraft then
    hooksecurefunc("DoCraft", function(index)
      local craftName = GetCraftInfo and GetCraftInfo(index)
      if not craftName then
        return
      end
      activeCraft = {
        source = "craft",
        recipeID = nil,
        recipeName = craftName,
        totalCount = 1,
        completedCount = 0,
        castDuration = GetRecipeCastTime(nil, craftName),
        castEnd = nil,
        castInFlight = false,
        lastSuccessTime = GetTime(),
      }
      UpdateCraftDisplay()
    end)
  end

  CraftFrame:HookScript("OnShow", UpdateCraftDisplay)
  UpdateCraftDisplay()
end

local function HookAllFrames()
  HookProfessionsUI()
  HookTradeSkillUI()
  HookCraftUI()
end

local function ClearActiveCraft()
  if not activeCraft then
    if floatingWidget then
      floatingWidget:Hide()
    end
    SyncBlizzardCastBarVisibility()
    return
  end
  activeCraft = nil
  if floatingWidget then
    floatingWidget:Hide()
  end
  SyncBlizzardCastBarVisibility()
  UpdateAllDisplays()
end

local function DoesCastMatchActiveCraft(spellName, spellID)
  if not activeCraft then
    return false
  end
  if not IsSecretValue(spellID) and activeCraft.recipeID and spellID and activeCraft.recipeID == spellID then
    return true
  end
  if not IsSecretValue(spellName) and activeCraft.recipeName and spellName and activeCraft.recipeName == spellName then
    return true
  end
  return false
end

local function HandleSpellcastStart()
  if not activeCraft then
    return
  end

  local spellName, _, _, startTimeMS, endTimeMS, _, _, _, spellID = GetPlayerCastingInfo()
  if IsSecretValue(spellName) or IsSecretValue(startTimeMS) or IsSecretValue(endTimeMS) or IsSecretValue(spellID) then
    return
  end
  if not spellName or type(startTimeMS) ~= "number" or type(endTimeMS) ~= "number" then
    return
  end

  local duration = (endTimeMS - startTimeMS) / 1000
  if DoesCastMatchActiveCraft(spellName, spellID) then
    if duration > 0 then
      activeCraft.castDuration = duration
      SaveRecipeCastTime(activeCraft.recipeID or spellID, activeCraft.recipeName or spellName, duration)
    end
    activeCraft.castEnd = endTimeMS / 1000
    activeCraft.castInFlight = true
    UpdateAllDisplays()
  end
end

local function HandleSpellcastSucceeded()
  if not activeCraft or not activeCraft.castInFlight then
    return
  end

  activeCraft.castInFlight = false
  activeCraft.castEnd = nil
  activeCraft.completedCount = activeCraft.completedCount + 1
  activeCraft.lastSuccessTime = GetTime()

  if activeCraft.completedCount >= activeCraft.totalCount then
    ClearActiveCraft()
  else
    UpdateAllDisplays()
  end
end

local function HandleSpellcastStop()
  if not activeCraft then
    return
  end
  -- STOP fires after SUCCEEDED too; only cancel if the cast stopped without succeeding.
  if activeCraft.castInFlight then
    ClearActiveCraft()
  end
end

local eventFrame = CreateFrame("Frame")
local function SafeRegisterEvent(frame, eventName)
  pcall(frame.RegisterEvent, frame, eventName)
end

local function SafeRegisterUnitEvent(frame, eventName, unit)
  if type(frame.RegisterUnitEvent) == "function" then
    local ok = pcall(frame.RegisterUnitEvent, frame, eventName, unit)
    if ok then
      return
    end
  end
  SafeRegisterEvent(frame, eventName)
end

SafeRegisterEvent(eventFrame, "ADDON_LOADED")
SafeRegisterEvent(eventFrame, "TRADE_SKILL_SHOW")
SafeRegisterEvent(eventFrame, "CRAFT_SHOW")
SafeRegisterUnitEvent(eventFrame, "UNIT_SPELLCAST_START", "player")
SafeRegisterUnitEvent(eventFrame, "UNIT_SPELLCAST_SUCCEEDED", "player")
SafeRegisterUnitEvent(eventFrame, "UNIT_SPELLCAST_STOP", "player")
SafeRegisterUnitEvent(eventFrame, "UNIT_SPELLCAST_INTERRUPTED", "player")
SafeRegisterUnitEvent(eventFrame, "UNIT_SPELLCAST_FAILED", "player")

eventFrame:SetScript("OnEvent", function(_, event, arg1)
  if event == "ADDON_LOADED" then
    if IsSecretValue(arg1) then
      return
    end
    if arg1 == ADDON_NAME then
      if type(TimeToCraftDB) ~= "table" then
        TimeToCraftDB = {}
      end
      if type(TimeToCraftDB.castTimes) ~= "table" then
        TimeToCraftDB.castTimes = {}
      end
      db = TimeToCraftDB
      HookBlizzardCastBar()
      HookModernCraftAPIs()
      HookAllFrames()
    elseif arg1 == "Blizzard_Professions" then
      HookProfessionsUI()
    elseif arg1 == "Blizzard_TradeSkillUI" then
      HookTradeSkillUI()
    elseif arg1 == "Blizzard_CraftUI" then
      HookCraftUI()
    end
  elseif event == "TRADE_SKILL_SHOW" then
    HookAllFrames()
    ScheduleProfessionsUpdate()
    UpdateTradeSkillDisplay()
  elseif event == "CRAFT_SHOW" then
    HookCraftUI()
    UpdateCraftDisplay()
  elseif not IsSecretValue(arg1) and arg1 == "player" then
    if event == "UNIT_SPELLCAST_START" then
      HandleSpellcastStart()
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
      HandleSpellcastSucceeded()
    elseif event == "UNIT_SPELLCAST_STOP" then
      HandleSpellcastStop()
    elseif event == "UNIT_SPELLCAST_INTERRUPTED" or event == "UNIT_SPELLCAST_FAILED" then
      ClearActiveCraft()
    end
  end
end)

local elapsedSinceUpdate = 0
eventFrame:SetScript("OnUpdate", function(_, elapsed)
  if not activeCraft then
    return
  end

  elapsedSinceUpdate = elapsedSinceUpdate + elapsed
  if elapsedSinceUpdate < UPDATE_INTERVAL then
    return
  end
  elapsedSinceUpdate = 0

  local now = GetTime()
  if not activeCraft.castInFlight and (now - activeCraft.lastSuccessTime) > BATCH_IDLE_TIMEOUT then
    ClearActiveCraft()
    return
  end

  UpdateAllDisplays()
end)

SLASH_TIMETOCRAFT1 = "/timetocraft"
SLASH_TIMETOCRAFT2 = "/ttc"
SlashCmdList["TIMETOCRAFT"] = function(msg)
  local cmd = (msg or ""):lower():match("^%s*(.-)%s*$")
  if cmd == "reset" then
    db.castTimes = {}
    UpdateAllDisplays()
    print("|cff00ff00TimeToCraft|r: Cleared saved recipe cast times.")
    return
  end

  if cmd == "debug" then
    local style = CaptureBlizzardRankBarStyle()
    local fill = style.fill or {}
    local flip = fill.flipInfo or {}
    local flare = style.flare or {}
    print(string.format(
      "|cff00ff00TimeToCraft|r: fill(atlas=%s, flip=%dx%d/%d@%.1fs) flare(atlas=%s)",
      tostring(fill.atlas), flip.rows or 1, flip.cols or 1, flip.frames or 1, flip.duration or 0,
      tostring(flare.atlas)
    ))
    return
  end

  local count = 0
  for _ in pairs(db.castTimes) do
    count = count + 1
  end
  local hooked = professionsHooked and "ProfessionsFrame" or (tradeSkillHooked and "TradeSkillFrame" or "none yet")
  print(string.format("|cff00ff00TimeToCraft|r: Hooked=%s, learned=%d. Use '/ttc reset' to clear.", hooked, count))
end
