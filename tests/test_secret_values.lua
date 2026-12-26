local function makeSecret(label)
  local sentinel = {}
  local function forbid()
    error("attempt to operate on a secret value: " .. tostring(label), 2)
  end
  return setmetatable(sentinel, {
    __eq = forbid,
    __lt = forbid,
    __le = forbid,
    __add = forbid,
    __sub = forbid,
    __mul = forbid,
    __div = forbid,
    __concat = forbid,
    __tostring = function()
      return "<secret:" .. tostring(label) .. ">"
    end,
  })
end

local function createMockEnv()
  local secrets = {}
  local registeredEvents = {}
  local registeredUnitEvents = {}
  local castBarAlphaCalls = {}
  local castBarAlpha = 1
  local castBarScripts = {}
  local castBarHooks = {}
  local eventHandler = nil
  local castingInfoReturn = {}

  local function registerSecret(label)
    local s = makeSecret(label)
    secrets[s] = true
    return s
  end

  local castBar = {
    GetAlpha = function()
      return castBarAlpha
    end,
    SetAlpha = function(self, alpha)
      castBarAlpha = alpha
      castBarAlphaCalls[#castBarAlphaCalls + 1] = alpha
      if castBarHooks.SetAlpha then
        for i = 1, #castBarHooks.SetAlpha do
          castBarHooks.SetAlpha[i](self, alpha)
        end
      end
    end,
    HookScript = function(_, scriptName, fn)
      castBarScripts[scriptName] = castBarScripts[scriptName] or {}
      table.insert(castBarScripts[scriptName], fn)
    end,
  }

  local env = {
    _G = nil,
    pairs = pairs,
    ipairs = ipairs,
    next = next,
    type = type,
    tostring = tostring,
    tonumber = tonumber,
    pcall = pcall,
    error = error,
    math = math,
    string = string,
    table = table,
    print = function() end,
    SlashCmdList = {},
    TimeToCraftDB = {},
    PlayerCastingBarFrame = castBar,
    GetTime = function()
      return 100
    end,
    issecretvalue = function(v)
      return secrets[v] == true
    end,
    UnitCastingInfo = function()
      return unpack(castingInfoReturn)
    end,
    hooksecurefunc = function(target, methodName, fn)
      if target == castBar and type(methodName) == "string" then
        castBarHooks[methodName] = castBarHooks[methodName] or {}
        table.insert(castBarHooks[methodName], fn)
      end
    end,
    CreateFrame = function()
      return {
        RegisterEvent = function(_, event)
          registeredEvents[event] = true
        end,
        RegisterUnitEvent = function(_, event, unit)
          registeredUnitEvents[event] = unit
        end,
        SetScript = function(_, scriptName, fn)
          if scriptName == "OnEvent" then
            eventHandler = fn
          end
        end,
      }
    end,
  }
  env._G = env

  local chunk, err = loadfile("TimeToCraft.lua")
  if not chunk then
    error("failed to load TimeToCraft.lua: " .. tostring(err))
  end
  setfenv(chunk, env)
  chunk()

  return {
    env = env,
    registerSecret = registerSecret,
    registeredEvents = registeredEvents,
    registeredUnitEvents = registeredUnitEvents,
    castBar = castBar,
    castBarAlphaCalls = castBarAlphaCalls,
    fireEvent = function(event, ...)
      eventHandler(nil, event, ...)
    end,
    fireCastBarShow = function()
      local list = castBarScripts.OnShow or {}
      for i = 1, #list do
        list[i](castBar)
      end
    end,
    setCastingInfo = function(...)
      castingInfoReturn = { ... }
    end,
  }
end

local passed = 0
local failed = 0

local function test(name, fn)
  local ok, err = pcall(fn)
  if ok then
    passed = passed + 1
    print("PASS " .. name)
  else
    failed = failed + 1
    print("FAIL " .. name .. "\n  " .. tostring(err))
  end
end

test("uses RegisterUnitEvent for player spellcast events and ignores secret arg1", function()
  local mock = createMockEnv()
  mock.fireEvent("ADDON_LOADED", "TimeToCraft")

  assert(mock.registeredUnitEvents["UNIT_SPELLCAST_START"] == "player", "expected RegisterUnitEvent for player")
  local secretUnit = mock.registerSecret("unit")
  mock.fireEvent("UNIT_SPELLCAST_START", secretUnit)
  mock.fireEvent("UNIT_SPELLCAST_SUCCEEDED", secretUnit)
  mock.fireEvent("UNIT_SPELLCAST_STOP", secretUnit)
  mock.fireEvent("UNIT_SPELLCAST_INTERRUPTED", secretUnit)
  mock.fireEvent("UNIT_SPELLCAST_FAILED", secretUnit)
  mock.fireEvent("ADDON_LOADED", secretUnit)
end)

test("ignores secret UnitCastingInfo values during combat when no craft is active", function()
  local mock = createMockEnv()
  mock.fireEvent("ADDON_LOADED", "TimeToCraft")

  local secretSpell = mock.registerSecret("spellName")
  local secretStart = mock.registerSecret("startTimeMS")
  local secretEnd = mock.registerSecret("endTimeMS")
  local secretID = mock.registerSecret("spellID")
  mock.setCastingInfo(secretSpell, nil, nil, secretStart, secretEnd, nil, nil, nil, secretID)

  mock.fireEvent("UNIT_SPELLCAST_START", "player")
end)

test("cast bar hooks ignore secret alpha and do not touch alpha when not suppressing", function()
  local mock = createMockEnv()
  mock.fireEvent("ADDON_LOADED", "TimeToCraft")

  local secretAlpha = mock.registerSecret("alpha")
  mock.castBar:SetAlpha(secretAlpha)
  mock.fireCastBarShow()

  assert(#mock.castBarAlphaCalls == 1, "expected no extra SetAlpha calls when not suppressing")
end)

print(string.format("\nSummary: %d passed, %d failed, %d total", passed, failed, passed + failed))
if failed > 0 then
  os.exit(1)
end
