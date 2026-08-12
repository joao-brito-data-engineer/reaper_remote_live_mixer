--[[
REAPER Web Mixer Bridge V2
REAPER 7.53

Ponte entre o Web Remote nativo e a API ReaScript:
- publica a lista de FX das tracks em Project ExtState
- recebe comandos do tablet via Project ExtState
- permite bypass ON/OFF e abrir o FX na tela do computador

Instalação:
1. Salve este arquivo em:
   <REAPER resource path>/Scripts/reaper_web_mixer_bridge.lua
2. Abra em Actions > Show action list > Load...
3. Execute "ReaScript: Load..."
4. Deixe o script rodando durante o uso do mixer web.
]]

local SECTION = "REAPER_WEB_MIXER"
local FX_KEY = "fx_data"
local ACTION_KEY = "fx_action"
local VERSION_KEY = "version"

local function json_escape(s)
  s = tostring(s or "")
  s = s:gsub("\\", "\\\\")
       :gsub('"', '\\"')
       :gsub("\r", "\\r")
       :gsub("\n", "\\n")
       :gsub("\t", "\\t")
  return s
end

local function track_name(tr, fallback)
  local _, name = reaper.GetTrackName(tr)
  if not name or name == "" then name = fallback end
  return name
end

local function get_track_data(index, tr, is_master)
  local fx = {}
  local count = reaper.TrackFX_GetCount(tr)

  for i = 0, count - 1 do
    local ok, name = reaper.TrackFX_GetFXName(tr, i, "")
    if not ok then name = "FX " .. tostring(i + 1) end

    local enabled = reaper.TrackFX_GetEnabled(tr, i)
    local offline = reaper.TrackFX_GetOffline(tr, i)

    fx[#fx + 1] = string.format(
      '{"index":%d,"name":"%s","enabled":%s,"offline":%s}',
      i,
      json_escape(name),
      enabled and "true" or "false",
      offline and "true" or "false"
    )
  end

  local name
  if is_master then
    name = "MASTER"
  else
    name = track_name(tr, "Track " .. tostring(index))
  end

  return string.format(
    '{"index":%d,"name":"%s","fx":[%s]}',
    index,
    json_escape(name),
    table.concat(fx, ",")
  )
end

local function publish_fx()
  local tracks = {}

  -- Web mixer index 0 = MASTER
  tracks[#tracks + 1] = get_track_data(0, reaper.GetMasterTrack(0), true)

  local count = reaper.CountTracks(0)
  for i = 0, count - 1 do
    local tr = reaper.GetTrack(0, i)
    tracks[#tracks + 1] = get_track_data(i + 1, tr, false)
  end

  local json = '{"version":2,"tracks":[' .. table.concat(tracks, ",") .. ']}'
  reaper.SetProjExtState(0, SECTION, FX_KEY, json)
  reaper.SetProjExtState(0, SECTION, VERSION_KEY, tostring(os.time()))
end

local function get_track_by_web_index(index)
  index = tonumber(index)
  if not index then return nil end

  if index == 0 then
    return reaper.GetMasterTrack(0)
  end

  if index >= 1 and index <= reaper.CountTracks(0) then
    return reaper.GetTrack(0, index - 1)
  end

  return nil
end

local function handle_action()
  local _, action = reaper.GetProjExtState(0, SECTION, ACTION_KEY)
  if not action or action == "" then return end

  -- Format:
  -- action|trackIndex|fxIndex|value
  -- action = toggle / bypass / open
  --
  -- Example:
  -- bypass|2|1|0
  -- open|2|1|1
  local parts = {}
  for part in tostring(action):gmatch("([^|]*)|?") do
    parts[#parts + 1] = part
  end

  local command = parts[1]
  local track_index = tonumber(parts[2])
  local fx_index = tonumber(parts[3])
  local value = tonumber(parts[4])

  if not command or not track_index or not fx_index then
    reaper.SetProjExtState(0, SECTION, ACTION_KEY, "")
    return
  end

  local tr = get_track_by_web_index(track_index)
  if not tr then
    reaper.SetProjExtState(0, SECTION, ACTION_KEY, "")
    return
  end

  local fx_count = reaper.TrackFX_GetCount(tr)
  if fx_index < 0 or fx_index >= fx_count then
    reaper.SetProjExtState(0, SECTION, ACTION_KEY, "")
    return
  end

  if command == "bypass" then
    local enabled = value == 1
    reaper.TrackFX_SetEnabled(tr, fx_index, enabled)
  elseif command == "toggle" then
    local enabled = reaper.TrackFX_GetEnabled(tr, fx_index)
    reaper.TrackFX_SetEnabled(tr, fx_index, not enabled)
  elseif command == "open" then
    -- 3 = show floating FX window
    reaper.TrackFX_Show(tr, fx_index, 3)
  end

  -- Consume the command.
  reaper.SetProjExtState(0, SECTION, ACTION_KEY, "")
end

local last_publish = 0
local last_action = ""

local function loop()
  handle_action()

  local now = reaper.time_precise()
  if now - last_publish >= 0.25 then
    publish_fx()
    last_publish = now
  end

  reaper.defer(loop)
end

publish_fx()
reaper.SetProjExtState(0, SECTION, ACTION_KEY, "")
reaper.SetProjExtState(0, SECTION, VERSION_KEY, tostring(os.time()))
loop()
