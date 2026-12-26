std = "lua51"
max_line_length = 120
unused = true
unused_args = true
unused_secondaries = true
redefined = true

globals = {
  "TimeToCraftDB",
  "SLASH_TIMETOCRAFT1",
  "SLASH_TIMETOCRAFT2",
  SlashCmdList = { other_fields = true },
}

read_globals = {
  -- Core WoW / FrameXML globals
  "CreateFrame",
  "CreateColor",
  "UIParent",
  "BackdropTemplateMixin",
  "hooksecurefunc",
  "issecretvalue",
  "GetTime",
  "C_Timer",

  -- Spell & casting APIs
  "C_Spell",
  "GetSpellInfo",
  "UnitCastingInfo",
  "CastingInfo",
  "OverlayPlayerCastingBarFrame",
  "PlayerCastingBarFrame",
  "CastingBarFrame",

  -- Item APIs
  "C_Item",
  "GetItemInfo",

  -- Modern Professions UI
  "C_TradeSkillUI",
  "ProfessionsFrame",

  -- Classic TradeSkill UI
  "TradeSkillFrame",
  "TradeSkillRankFrame",
  "TradeSkillInputBox",
  "TradeSkillCreateAllButton",
  "TradeSkillCreateButton",
  "TradeSkillCancelButton",
  "TradeSkillFrame_Update",
  "TradeSkillFrame_SetSelection",
  "GetTradeSkillSelectionIndex",
  "GetTradeSkillInfo",
  "DoTradeSkill",

  -- Classic Craft UI (Enchanting, etc.)
  "CraftFrame",
  "CraftCreateButton",
  "CraftCancelButton",
  "CraftFrame_Update",
  "CraftFrame_SetSelection",
  "GetCraftSelectionIndex",
  "GetCraftInfo",
  "DoCraft",
}
