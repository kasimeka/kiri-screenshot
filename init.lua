local ui = kiri.ui
local t = require("src.strings")

local EVENT = kiri.shortcuts.event
local EVENT_CHOICES = { EVENT.power_volume_down, EVENT.volume_up_down }

-- What tells that a screenshot was taken: each is a setting, a switch and a pair of texts of that name.
local CUES = { "notify", "sound" }
local EVENT_PREF = "event"
local STEALTH_PREF = "stealth"
local GALLERY_FOLDER = "DCIM/Screenshots"
local PAGE_ROWS = 256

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

local function index_of(shots, uri)
  for i, shot in ipairs(shots) do
    if shot.uri == uri then return i end
  end
  return nil
end

-- The picture that the notification was tapped for, shown once the pictures are known.
local function note_opened(state)
  local opened = kiri.value(kiri.app.opened())
  local file = opened and opened.files[1]
  if file then state.to_view = file.uri end
end

-- Waits for the phone's answers, so only inside a task.
local function read_status()
  local shortcut = kiri.value(kiri.shortcuts.status(), {})
  local screenshot = kiri.value(kiri.screenshot.status(), {})
  local notifications = kiri.value(kiri.notifications.status(), {})
  local page = kiri.value(kiri.storage.list { limit = PAGE_ROWS }, { items = {}, total = 0 })
  local listening_for = (shortcut.events or {})[1]
  return {
    loaded = true,
    listening = listening_for ~= nil,
    event = listening_for,
    system_waits = shortcut.system_action_waits == true,
    shizuku_running = screenshot.shizuku_running == true,
    always_allowed = screenshot.always_allowed == true,
    protected_note = not screenshot.protected_supported and "protected"
      or screenshot.protected_always_allowed and "protected_shown"
      or "protected_asks",
    may_notify = notifications.allowed == true,
    shots = page.items,
    shots_total = page.total,
  }
end

-- What the user did while the phone was asked stays.
local function commit_status(status, busy)
  local state = kiri.state()
  for key, value in pairs(status) do
    state[key] = value
  end
  if state.to_view and index_of(state.shots, state.to_view) then state.viewing = state.to_view end
  state.to_view = nil
  if state.viewing and not index_of(state.shots, state.viewing) then state.viewing = nil end
  state.busy = busy
  kiri.commit(state)
end

-- Where the picture goes is all that a stealth screenshot differs in.
---@param shot KiriScreenshot
---@return KiriOk<KiriStoredFile> | KiriOk<KiriGalleryPicture> | KiriErr
local function save(shot, stealth)
  if stealth then return kiri.storage.write { name = shot.name, stream = shot.stream } end
  return kiri.gallery.save { name = shot.name, folder = GALLERY_FOLDER, stream = shot.stream }
end

-- With protected windows where that is allowed for good, as a press cannot ask. A phone on which it fails still gives the
-- rest of the screen.
local function shoot()
  local sound = pref("sound", true)
  local status = kiri.value(kiri.screenshot.status(), {})
  if status.protected_supported and status.protected_always_allowed then
    local taken = kiri.screenshot.take { sound = sound, protected = true }
    if taken.ok then return taken end
  end
  return kiri.screenshot.take { sound = sound }
end

local function take()
  local stealth = pref(STEALTH_PREF, false)
  local taken = shoot()
  if not taken.ok then
    kiri.toast(t("failed", taken.error.message))
    return
  end
  local saved = save(taken.value, stealth)
  if not saved.ok then
    kiri.toast(t("failed", saved.error.message))
    return
  end
  local shot, file = taken.value, saved.value
  if not pref("notify", true) then return end
  kiri.notifications.show {
    id = shot.name,
    title = t(stealth and "saved_stealth" or "saved"),
    text = t("saved_detail", shot.width_px, shot.height_px),
    image_uri = file.uri,
    open_uri = file.uri,
    share_uri = file.uri,
    -- An editor would write its result where every app sees it.
    edit_uri = not stealth and file.uri or nil,
    delete_uri = file.uri,
  }
end

local function listen(event)
  -- A press cannot ask for the permission, so this does.
  local allowed = kiri.screenshot.check()
  if allowed.ok and kiri.value(kiri.screenshot.status(), {}).protected_supported then
    kiri.screenshot.check { protected = true }
  end
  local result = allowed.ok and kiri.shortcuts.set { events = { event } } or allowed
  if not result.ok and result.error.code ~= "denied" then kiri.toast(result.error.message) end
end

local function run(state, work)
  if state.busy then return state end
  state.busy = true
  kiri.spawn(function()
    work()
    commit_status(read_status(), false)
  end)
  return state
end

local function allow_protected(state)
  return run(state, function()
    kiri.screenshot.check { protected = true }
  end)
end

local function listen_now(state)
  return run(state, function()
    listen(state.event)
  end)
end

local function choose_event(state, event)
  if state.event == event then return state end
  state.event = event
  return run(state, function()
    kiri.prefs.set { key = EVENT_PREF, value = event }
    listen(event)
  end)
end

local function call(act, shot)
  kiri.spawn(function()
    local result = act { names = { shot.name } }
    if not result.ok then kiri.toast(result.error.message) end
    commit_status(read_status(), kiri.state().busy)
  end)
end

local function viewer(state)
  local index = state.viewing and index_of(state.shots, state.viewing)
  if not index then return nil end
  local pictures = {}
  for i, shot in ipairs(state.shots) do
    pictures[i] = { source = shot.uri, title = shot.name }
  end
  return ui.image_viewer {
    id = "viewer",
    pictures = pictures,
    index = index,
    actions = {
      { id = "share", label = t("share"), icon = "outlined.share" },
      { id = "delete", label = t("delete"), icon = "outlined.delete_outline" },
    },
  }
end

-- Only here: the notification's own Delete is for a picture that was just taken, and asks nothing.
local function delete_dialog(state)
  if not state.deleting then return nil end
  return ui.confirm_dialog {
    id = "delete_dialog",
    title = t("delete_title"),
    message = t("delete_message", state.deleting),
    confirm_label = t("delete"),
  }
end

local function stealth_rows(state)
  local rows = {}
  for i, shot in ipairs(state.shots) do
    rows[i] = ui.list_item {
      id = "shot:" .. shot.uri,
      headline = shot.name,
      max_lines = 1,
      icon = "outlined.image",
      thumbnail = shot.uri,
    }
  end
  return rows
end

local function view(state)
  local top_bar = ui.top_bar { title = t("title"), back = true }
  if not state.loaded then return ui.screen { top_bar = top_bar } end
  local ready = state.shizuku_running and not state.busy
  local items = {}
  if not state.shizuku_running then items[#items + 1] = ui.note { text = t("shizuku_stopped") } end
  if ready and not (state.listening and state.always_allowed) then
    items[#items + 1] = ui.note { text = t("always_allow") }
    items[#items + 1] = ui.button { id = "allow", label = t("allow") }
  end

  items[#items + 1] = ui.section_header { text = t("shortcut") }
  local choices = {}
  for i, event in ipairs(EVENT_CHOICES) do
    choices[i] = ui.choice_row {
      id = "event:" .. event,
      label = t(event),
      selected = state.event == event,
      enabled = ready,
    }
  end
  items[#items + 1] = ui.segmented_column { items = choices }
  if state.system_waits then
    items[#items + 1] = ui.note { text = t("system_waits") }
  elseif state.listening and state.event == EVENT.power_volume_down then
    items[#items + 1] = ui.note { text = t("system_too") }
  elseif state.event == EVENT.volume_up_down then
    items[#items + 1] = ui.note { text = t("volume_moves") }
  end

  items[#items + 1] = ui.segmented_card {
    child = ui.switch {
      id = "stealth",
      label = t("stealth"),
      supporting = t("stealth_summary"),
      checked = state.stealth,
    },
  }
  if state.stealth and state.listening and state.event == EVENT.power_volume_down then
    if not state.system_waits then
      items[#items + 1] = ui.note { text = t("stealth_system_too") }
    end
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
  items[#items + 1] = ui.note {
    text = t(state.stealth and "saved_where_stealth" or "saved_where") .. "\n" .. t(
      state.protected_note
    ),
  }
  if state.protected_note == "protected_asks" then
    items[#items + 1] = ui.button {
      id = "allow_protected",
      label = t("allow_protected"),
      quiet = true,
      enabled = ready,
    }
  end

  if state.shots_total > 0 then
    items[#items + 1] = ui.section_header { text = t("stealth_shots", state.shots_total) }
    items[#items + 1] = ui.segmented_column { items = stealth_rows(state) }
  end

  return ui.screen {
    top_bar = top_bar,
    body = ui.list { spacing_dp = 13, items = items },
    viewer = viewer(state),
    dialog = delete_dialog(state),
  }
end

return {
  is_active = function()
    return #(kiri.value(kiri.shortcuts.status(), {}).events or {}) > 0
  end,

  on_shortcut = function(_)
    take()
  end,

  -- The extension's own switch in kirizuku is what turns it off, so opening it is all that it takes.
  init = function()
    local state = {
      busy = true,
      event = pref(EVENT_PREF, EVENT.power_volume_down),
      stealth = pref(STEALTH_PREF, false),
    }
    for _, cue in ipairs(CUES) do
      state[cue] = pref(cue, true)
    end
    note_opened(state)
    kiri.spawn(function()
      local status = read_status()
      if status.shizuku_running and not status.listening then
        commit_status(status, true)
        listen(state.event)
        status = read_status()
      end
      commit_status(status, false)
    end)
    return state
  end,

  update = function(state, event)
    if event.type == "resume" then
      note_opened(state)
      if not state.busy then
        kiri.latest("status", function()
          commit_status(read_status(), kiri.state().busy)
        end)
      end
      return state
    end
    if event.type == "click" then
      if event.id == "take" then return run(state, take) end
      if event.id == "allow" then return listen_now(state) end
      if event.id == "allow_protected" then return allow_protected(state) end
      if event.id == "viewer:close" then
        state.viewing = nil
        return state
      end
      if event.id == "share" and state.viewing then
        call(kiri.storage.share, state.shots[index_of(state.shots, state.viewing)])
        return state
      end
      if event.id == "delete" and state.viewing then
        state.deleting = state.shots[index_of(state.shots, state.viewing)].name
        return state
      end
      if event.id == "delete_dialog:confirm" and state.deleting then
        local name = state.deleting
        state.deleting = nil
        call(kiri.storage.delete, { name = name })
        return state
      end
      if event.id == "delete_dialog:dismiss" then
        state.deleting = nil
        return state
      end
      local shot = string.match(event.id, "^shot:(.+)$")
      if shot then
        state.viewing = shot
        return state
      end
      local chosen = string.match(event.id, "^event:(.+)$")
      if chosen then return choose_event(state, chosen) end
    elseif event.type == "change" and event.id == "viewer" then
      local shot = state.shots[event.value]
      if state.viewing and shot then state.viewing = shot.uri end
    elseif event.type == "change" and (is_cue(event.id) or event.id == STEALTH_PREF) then
      state[event.id] = event.value == true
      kiri.prefs.set { key = event.id, value = state[event.id] }
    end
    return state
  end,

  view = view,
}
