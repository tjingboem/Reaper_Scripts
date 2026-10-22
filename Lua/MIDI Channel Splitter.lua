-- @description MIDI Channel Splitter: send each MIDI channel of the selected track to its own synth track
-- @version 1.0
-- @requires ReaImGui 0.10
--
-- Select the track that carries the MIDI (an item with notes on several channels, or a MIDI input). For every MIDI
-- channel you choose, the script creates a synth track and a MIDI-only send from the source track that passes only
-- that channel. The source track and its items are not touched; nothing is copied. Each new track gets a synth
-- (ReaSynth by default, or any plug-in name you type, or none).
--
-- Why: an instrument that has one global pitch bend (ReaSynth and most simple synths) can only follow one channel's
-- bend. One synth per channel gives every channel its own bend, so notes on different channels can be tuned
-- independently (for instance the tuned channel bank of ReaAC's Spectral module, or MPE material).
--
-- The new tracks are put in a collapsed folder under the source track (one thin line instead of up to 16 tracks).
-- They are tagged, so pressing Build again replaces the old set, and Remove deletes it.

if not reaper or not reaper.ImGui_CreateContext then
  if reaper then
    reaper.ShowMessageBox("ReaImGui 0.10 or newer is required.\nInstall it with ReaPack, then run this script again.",
      "MIDI Channel Splitter", 0)
  end
  return
end

local TAG = "P_EXT:MIDI_CHANNEL_SPLITTER"

-- ── Pure helpers (tested offline) ───────────────────────────────────────────

local M = {}

-- I_MIDIFLAGS of a send: low 5 bits = source channel (0 = all, 1..16), the next 5 bits = destination channel
-- (0 = keep the original channel, 1..16 = force that channel). Any other bits of `flags` are kept.
function M.midiFlags(flags, srcChannel, destChannel)
  flags = math.floor(flags or 0)
  flags = flags & ~(31 | (31 << 5))
  return flags | (srcChannel & 31) | ((destChannel & 31) << 5)
end

function M.channelName(base, ch)
  return string.format("%s ch %02d", base, ch)
end

-- The channels (1..16) in a set { [ch] = true }, as a sorted array.
function M.sortedChannels(set)
  local out = {}
  for ch in pairs(set) do out[#out + 1] = ch end
  table.sort(out)
  return out
end

M.TAG = TAG
_G.MIDI_CHANNEL_SPLITTER_HELPERS = M   -- for the offline test

-- ── REAPER side ─────────────────────────────────────────────────────────────

local function trackGUID(track)
  local _, g = reaper.GetSetMediaTrackInfo_String(track, "GUID", "", false)
  return g
end

local function trackName(track)
  local _, n = reaper.GetSetMediaTrackInfo_String(track, "P_NAME", "", false)
  return n
end

-- The channels used by the notes and the controller events (including pitch bend) of the MIDI items on `track`:
-- the selected items if any of them is selected on that track, otherwise all items.
local function detectChannels(track)
  local items, anySelected = {}, false
  for i = 0, reaper.CountTrackMediaItems(track) - 1 do
    local it = reaper.GetTrackMediaItem(track, i)
    items[#items + 1] = it
    if reaper.IsMediaItemSelected(it) then anySelected = true end
  end
  local set = {}
  for _, it in ipairs(items) do
    if not anySelected or reaper.IsMediaItemSelected(it) then
      local take = reaper.GetActiveTake(it)
      if take and reaper.TakeIsMIDI(take) then
        local _, nNotes, nCC = reaper.MIDI_CountEvts(take)
        for n = 0, nNotes - 1 do
          local ok, _, _, _, _, chan = reaper.MIDI_GetNote(take, n)
          if ok then set[chan + 1] = true end
        end
        for c = 0, nCC - 1 do
          local ok, _, _, _, _, chan = reaper.MIDI_GetCC(take, c)
          -- CC events carry the channel too; a channel that only has controller events still needs a synth
          if ok and chan then set[chan + 1] = true end
        end
      end
    end
  end
  return M.sortedChannels(set)
end

-- Deletes the tracks this script made for `source` (the folder and its children).
local function removeBuilt(source)
  local guid = trackGUID(source)
  local doomed = {}
  for i = 0, reaper.CountTracks(0) - 1 do
    local tr = reaper.GetTrack(0, i)
    local _, tag = reaper.GetSetMediaTrackInfo_String(tr, TAG, "", false)
    if tag == guid then doomed[#doomed + 1] = tr end
  end
  for i = #doomed, 1, -1 do reaper.DeleteTrack(doomed[i]) end
  return #doomed
end

-- Builds the tracks. settings: channels (array of 1..16), fxName (string, "" = no synth), destChannel (0 = keep, 1..16),
-- folder (bool). Returns a message.
local function build(source, settings)
  local channels = settings.channels
  if #channels == 0 then return "no channels to build" end
  reaper.Undo_BeginBlock()
  reaper.PreventUIRefresh(1)
  removeBuilt(source)

  local guid = trackGUID(source)
  local base = trackName(source)
  if base == "" then base = "MIDI" end
  local srcIdx = math.floor(reaper.GetMediaTrackInfo_Value(source, "IP_TRACKNUMBER")) - 1
  local at = srcIdx + 1

  local parent
  if settings.folder then
    reaper.InsertTrackAtIndex(at, true)
    parent = reaper.GetTrack(0, at)
    reaper.GetSetMediaTrackInfo_String(parent, "P_NAME", base .. " - channel synths", true)
    reaper.GetSetMediaTrackInfo_String(parent, TAG, guid, true)
    at = at + 1
  end

  local failedFx = 0
  local children = {}
  for _, ch in ipairs(channels) do
    reaper.InsertTrackAtIndex(at, true)
    local child = reaper.GetTrack(0, at)
    at = at + 1
    children[#children + 1] = child
    reaper.GetSetMediaTrackInfo_String(child, "P_NAME", M.channelName(base, ch), true)
    reaper.GetSetMediaTrackInfo_String(child, TAG, guid, true)

    -- MIDI-only send from the source: audio none, MIDI source channel ch, destination as chosen
    local idx = reaper.CreateTrackSend(source, child)
    if idx >= 0 then
      reaper.SetTrackSendInfo_Value(source, 0, idx, "I_SRCCHAN", -1)
      local flags = reaper.GetTrackSendInfo_Value(source, 0, idx, "I_MIDIFLAGS")
      reaper.SetTrackSendInfo_Value(source, 0, idx, "I_MIDIFLAGS", M.midiFlags(flags, ch, settings.destChannel or 0))
    end

    if settings.fxName and settings.fxName ~= "" then
      local fx = reaper.TrackFX_AddByName(child, settings.fxName, false, -1)
      if fx < 0 then failedFx = failedFx + 1 end
    end
  end

  if parent then
    reaper.SetMediaTrackInfo_Value(parent, "I_FOLDERDEPTH", 1)
    reaper.SetMediaTrackInfo_Value(parent, "I_FOLDERCOMPACT", 2)        -- collapsed to a thin line
    reaper.SetMediaTrackInfo_Value(children[#children], "I_FOLDERDEPTH", -1)
  end

  reaper.PreventUIRefresh(-1)
  reaper.TrackList_AdjustWindows(false)
  reaper.UpdateArrange()
  reaper.Undo_EndBlock("MIDI Channel Splitter: build " .. #channels .. " channel tracks", -1)
  local msg = string.format("built %d channel track(s) for \"%s\"", #channels, base)
  if failedFx > 0 then msg = msg .. string.format("; the plug-in \"%s\" was not found on %d track(s)", settings.fxName, failedFx) end
  return msg
end

-- ── Window ──────────────────────────────────────────────────────────────────

local ctx = reaper.ImGui_CreateContext("MIDI Channel Splitter")
local open = true
local fxName = "ReaSynth"
local useDetect = true
local fromCh, toCh = 1, 16
local destKeep = true
local folder = true
local detected, detectedFor = {}, nil
local status = ""

local function loop()
  reaper.ImGui_SetNextWindowSize(ctx, 520, 0, reaper.ImGui_Cond_FirstUseEver())
  local visible
  visible, open = reaper.ImGui_Begin(ctx, "MIDI Channel Splitter", open, reaper.ImGui_WindowFlags_AlwaysAutoResize())
  if visible then
    local source = reaper.GetSelectedTrack(0, 0)
    if not source then
      reaper.ImGui_TextDisabled(ctx, "Select the track that carries the MIDI.")
    else
      reaper.ImGui_Text(ctx, "Source track: " .. (trackName(source) ~= "" and trackName(source) or "(unnamed)"))
      reaper.ImGui_Separator(ctx)

      local _
      _, useDetect = reaper.ImGui_Checkbox(ctx, "Use the channels found in the items of the source track", useDetect)
      if useDetect then
        local g = trackGUID(source)
        if detectedFor ~= g then detected, detectedFor = detectChannels(source), g end
        if reaper.ImGui_Button(ctx, "Detect again", 120, 0) then detected = detectChannels(source) end
        reaper.ImGui_SameLine(ctx)
        local list = {}
        for _, ch in ipairs(detected) do list[#list + 1] = tostring(ch) end
        reaper.ImGui_Text(ctx, #list > 0 and ("channels: " .. table.concat(list, " ")) or "no MIDI channels found")
      else
        _, fromCh = reaper.ImGui_SliderInt(ctx, "From channel", fromCh, 1, 16)
        _, toCh = reaper.ImGui_SliderInt(ctx, "To channel", toCh, 1, 16)
        if toCh < fromCh then toCh = fromCh end
      end

      reaper.ImGui_Spacing(ctx)
      _, fxName = reaper.ImGui_InputText(ctx, "Synth on each track (empty = none)", fxName)
      _, destKeep = reaper.ImGui_Checkbox(ctx, "Keep each message on its own channel (off: send everything to channel 1)", destKeep)
      _, folder = reaper.ImGui_Checkbox(ctx, "Put the new tracks in a collapsed folder", folder)

      reaper.ImGui_Spacing(ctx)
      if reaper.ImGui_Button(ctx, "Build", 140, 0) then
        local channels = {}
        if useDetect then
          channels = detectChannels(source)
        else
          for c = fromCh, toCh do channels[#channels + 1] = c end
        end
        status = build(source, { channels = channels, fxName = fxName, destChannel = destKeep and 0 or 1, folder = folder })
      end
      reaper.ImGui_SameLine(ctx)
      if reaper.ImGui_Button(ctx, "Remove built tracks", 160, 0) then
        reaper.Undo_BeginBlock()
        local n = removeBuilt(source)
        reaper.TrackList_AdjustWindows(false)
        reaper.UpdateArrange()
        reaper.Undo_EndBlock("MIDI Channel Splitter: remove", -1)
        status = string.format("removed %d track(s)", n)
      end
      reaper.ImGui_Spacing(ctx)
      reaper.ImGui_TextDisabled(ctx, "The source track still plays all channels through its own synth, if it has one.")
    end
    if status ~= "" then reaper.ImGui_Text(ctx, status) end
    reaper.ImGui_End(ctx)
  end
  if open then reaper.defer(loop) end
end

reaper.defer(loop)
