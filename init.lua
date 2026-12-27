local ui = kiri.ui
local t = require("src.strings")

local EVENT = kiri.shortcuts.event
local EVENT_CHOICES = { EVENT.power_volume_down, EVENT.volume_up_down }

-- What tells that a screenshot was taken: each is a setting, a switch and a pair of texts of that name.
local CUES = { "notify", "flash", "sound" }
local EVENT_PREF = "event"
local NOTIFICATION = "taken"

local function pref(key, fallback)
  local value = kiri.value(kiri.prefs.get { key = key })
  if value == nil then return fallback end
  return value
end

local function is_cue(id)
  for _, cue in ipairs(CUES) do
    if cue == id then return true end
  end
  return false
end

local function read_status(state)
  local shortcut = kiri.value(kiri.shortcuts.status(), {})
  local screenshot = kiri.value(kiri.screenshot.status(), {})
  local notifications = kiri.value(kiri.notifications.status(), {})
  local listening_for = (shortcut.events or {})[1]
  state.enabled = listening_for ~= nil
  state.event = listening_for or pref(EVENT_PREF, EVENT.power_volume_down)
  state.system_waits = shortcut.system_action_waits == true
  state.shizuku_running = screenshot.shizuku_running == true
  state.always_allowed = screenshot.always_allowed == true
  for _, cue in ipairs(CUES) do
    state[cue] = pref(cue, true)
  end
  state.may_notify = notifications.allowed == true
  return state
end

local function commit_status(busy)
  local state = read_status(kiri.state())
  state.busy = busy
  kiri.commit(state)
end

local function take()
  local taken = kiri.screenshot.take { sound = pref("sound", true), flash = pref("flash", true) }
  if not taken.ok then
    kiri.toast(t("failed", taken.error.message))
    return
  end
  local shot = taken.value
  if not pref("notify", true) then return end
  kiri.notifications.show {
    id = NOTIFICATION,
    title = t("saved"),
    text = t("saved_detail", shot.width_px, shot.height_px),
    image_uri = shot.uri,
    open_uri = shot.uri,
    share_uri = shot.uri,
    edit_uri = shot.uri,
    delete_uri = shot.uri,
  }
end

local function listen(event)
  -- A press cannot ask for the permission, so this does.
  local allowed = kiri.screenshot.check()
  local result = allowed.ok and kiri.shortcuts.set { events = { event } } or allowed
  if not result.ok and result.error.code ~= "denied" then kiri.toast(result.error.message) end
end

local function run(state, work)
  if state.busy then return state end
  state.busy = true
  kiri.spawn(function()
    work()
    commit_status(false)
  end)
  return state
end

local function choose_event(state, event)
  if state.event == event then return state end
  state.event = event
  return run(state, function()
    kiri.prefs.set { key = EVENT_PREF, value = event }
    if state.enabled then listen(event) end
  end)
end

local function view(state)
  local ready = state.shizuku_running and not state.busy
  local items = {}
  if not state.shizuku_running then items[#items + 1] = ui.note { text = t("shizuku_stopped") } end
  items[#items + 1] = ui.segmented_card {
    child = ui.switch {
      id = "enabled",
      label = t("png_screenshots"),
      supporting = t(state.event),
      checked = state.enabled,
      enabled = state.enabled and not state.busy or ready,
    },
  }
  if state.enabled and not state.always_allowed then
    items[#items + 1] = ui.note { text = t("always_allow") }
  end

  items[#items + 1] = ui.section_header { text = t("shortcut") }
  local choices = {}
  for i, event in ipairs(EVENT_CHOICES) do
    choices[i] = ui.choice_row {
      id = "event:" .. event,
      label = t(event),
      selected = state.event == event,
      enabled = not state.busy and (state.shizuku_running or not state.enabled),
    }
  end
  items[#items + 1] = ui.segmented_column { items = choices }
  if state.system_waits then
    items[#items + 1] = ui.note { text = t("system_waits") }
  elseif state.enabled and state.event == EVENT.power_volume_down then
    items[#items + 1] = ui.note { text = t("system_too") }
  elseif state.event == EVENT.volume_up_down then
    items[#items + 1] = ui.note { text = t("volume_moves") }
  end

  items[#items + 1] = ui.section_header { text = t("feedback") }
  local cues = {}
  for i, cue in ipairs(CUES) do
    cues[i] = ui.switch {
      id = cue,
      label = t(cue),
      supporting = t(cue .. "_summary"),
      checked = state[cue],
    }
  end
  items[#items + 1] = ui.segmented_column { items = cues }
  if state.notify and not state.may_notify then
    items[#items + 1] = ui.note { text = t("notifications_off") }
  end
  items[#items + 1] = ui.button { id = "take", label = t("take_now"), enabled = ready }
  items[#items + 1] = ui.note { text = t("saved_where") .. "\n" .. t("protected") }

  return ui.screen {
    top_bar = ui.top_bar { title = t("title"), back = true },
    body = ui.list { spacing_dp = 13, items = items },
  }
end

return {
  is_active = function()
    return #(kiri.value(kiri.shortcuts.status(), {}).events or {}) > 0
  end,

  on_shortcut = take,

  init = function()
    return read_status { busy = false }
  end,

  update = function(state, event)
    if event.type == "resume" then return read_status(state) end
    if event.type == "click" then
      if event.id == "take" then return run(state, take) end
      local chosen = string.match(event.id, "^event:(.+)$")
      if chosen then return choose_event(state, chosen) end
    elseif event.type == "change" and is_cue(event.id) then
      state[event.id] = event.value == true
      kiri.prefs.set { key = event.id, value = state[event.id] }
    elseif event.type == "change" and event.id == "enabled" then
      if event.value ~= true then return run(state, kiri.shortcuts.clear) end
      return run(state, function()
        listen(state.event)
      end)
    end
    return state
  end,

  view = view,
}
