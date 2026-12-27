local ext = require("init")

local SHOT = { stream = 1, name = "a.png", width_px = 1080, height_px = 2400 }
local SAVED = { uri = "content://media/1", name = "a.png" }
local STORED = { uri = "content://kiri/a.png", name = "a.png" }

-- Mounts the extension over a phone that remembers its shortcut and settings.
local function with_phone(t, overrides, fn)
  local phone =
    { events = {}, prefs = {}, shown = {}, taken = 0, always_allowed = true, stored = {} }
  t.with_host(function(namespace, name, args)
    local path = namespace .. "." .. name
    if overrides[path] then return overrides[path](phone, args) end
    if path == "shortcuts.status" then
      return {
        events = phone.events,
        shizuku_running = true,
        system_action_waits = phone.events[1] == "power_volume_down",
      }
    elseif path == "shortcuts.set" then
      phone.events = args.events
    elseif path == "shortcuts.clear" then
      phone.events = {}
    elseif path == "screenshot.status" then
      return { shizuku_running = true, always_allowed = phone.always_allowed }
    elseif path == "screenshot.take" then
      phone.taken = phone.taken + 1
      phone.cues = args
      return SHOT
    elseif path == "gallery.save" then
      phone.saved = args
      return SAVED
    elseif path == "storage.write" then
      phone.kept = args
      return STORED
    elseif path == "storage.list" then
      return t.page(phone.stored)
    elseif path == "storage.delete" then
      for i = #phone.stored, 1, -1 do
        if phone.stored[i].name == args.names[1] then table.remove(phone.stored, i) end
      end
    elseif path == "storage.share" then
      phone.shared = args.names[1]
    elseif path == "notifications.status" then
      return { allowed = true }
    elseif path == "notifications.show" then
      phone.shown[#phone.shown + 1] = args
    elseif path == "prefs.get" then
      return phone.prefs[args.key]
    elseif path == "prefs.set" then
      phone.prefs[args.key] = args.value
    end
    return nil
  end, function(host)
    host.mount(ext)
    fn(host, phone)
  end)
end

local function change(host, id, value)
  host.send(ext, { type = "change", id = id, value = value })
end

local function shows(host, text)
  local function find(node)
    if type(node) ~= "table" then return node == text end
    for _, child in pairs(node) do
      if find(child) then return true end
    end
    return false
  end
  return find(host.view(ext))
end

local strings = require("src.strings.en")

return {
  ["the switch takes the buttons and gives them back"] = function(t)
    with_phone(t, {}, function(host, phone)
      t.eq(ext.is_active(), false)
      change(host, "enabled", true)
      t.eq(phone.events[1], "power_volume_down")
      t.eq(ext.is_active(), true)
      t.eq(shows(host, strings.system_waits), true)
      change(host, "enabled", false)
      t.eq(#phone.events, 0)
      t.eq(host.get_state().busy, false)
    end)
  end,

  ["says so when the phone takes its own screenshot too"] = function(t)
    with_phone(t, {
      ["shortcuts.status"] = function(phone)
        return { events = phone.events, shizuku_running = true, system_action_waits = false }
      end,
    }, function(host)
      t.eq(shows(host, strings.system_too), false)
      change(host, "enabled", true)
      t.eq(shows(host, strings.system_too), true)
      host.send(ext, { type = "click", id = "event:volume_up_down" })
      t.eq(shows(host, strings.system_too), false)
    end)
  end,

  ["a refused permission leaves the buttons alone"] = function(t)
    with_phone(t, {
      ["screenshot.check"] = function()
        return t.fail("denied")
      end,
    }, function(host, phone)
      change(host, "enabled", true)
      t.eq(#phone.events, 0)
      t.eq(host.get_state().enabled, false)
      t.eq(#host.toasts, 0)
    end)
  end,

  ["says when a press will not be allowed to take one"] = function(t)
    with_phone(t, {}, function(host, phone)
      phone.always_allowed = false
      change(host, "enabled", true)
      t.eq(shows(host, strings.always_allow), true)
    end)
  end,

  ["only where it is kept and the editor tell a stealth screenshot from another"] = function(t)
    with_phone(t, {}, function(host, phone)
      ext.on_shortcut { event = "power_volume_down" }
      t.deep_eq(phone.saved, { name = "a.png", folder = "DCIM/Screenshots", stream = 1 })
      t.eq(phone.kept, nil)
      phone.saved = nil
      change(host, "stealth", true)
      ext.on_shortcut { event = "power_volume_down" }
      t.deep_eq(phone.kept, { name = "a.png", stream = 1 })
      t.eq(phone.saved, nil)
      t.eq(phone.shown[2].title, strings.saved_stealth)
      t.eq(phone.shown[2].edit_uri, nil)
      t.eq(phone.shown[2].share_uri, STORED.uri)
    end)
  end,

  ["one that could not be saved says why and shows no notification"] = function(t)
    with_phone(t, {
      ["gallery.save"] = function()
        return t.fail("failed", "no room")
      end,
    }, function(host, phone)
      ext.on_shortcut { event = "power_volume_down" }
      t.eq(host.toasts[1], "Screenshot failed: no room")
      t.eq(#phone.shown, 0)
    end)
  end,

  ["stealth screenshots are looked through, shared and deleted"] = function(t)
    with_phone(t, {
      ["app.opened"] = function(phone)
        return phone.opened
      end,
    }, function(host, phone)
      phone.stored = { { uri = "u:2", name = "b.png" }, { uri = "u:1", name = "a.png" } }
      phone.opened = { action = "view", files = { { uri = "u:2", name = "b.png" } }, refused = {} }
      host.send(ext, { type = "resume" })
      t.eq(host.view(ext).viewer.index, 1)
      change(host, "viewer", 2)
      host.send(ext, { type = "click", id = "share" })
      t.eq(phone.shared, "a.png")
      phone.opened = nil
      host.send(ext, { type = "click", id = "delete" })
      t.eq(#phone.stored, 1)
      t.eq(host.view(ext).viewer, nil)
      host.send(ext, { type = "click", id = "shot:u:2" })
      t.eq(host.view(ext).viewer.index, 1)
      host.send(ext, { type = "click", id = "viewer:close" })
      t.eq(host.view(ext).viewer, nil)
    end)
  end,

  ["other buttons are kept while off, and used at once while on"] = function(t)
    with_phone(t, {}, function(host, phone)
      host.send(ext, { type = "click", id = "event:volume_up_down" })
      t.eq(#phone.events, 0)
      change(host, "enabled", true)
      t.eq(phone.events[1], "volume_up_down")
      host.send(ext, { type = "click", id = "event:power_volume_down" })
      t.eq(phone.events[1], "power_volume_down")
    end)
  end,

  ["a press takes a screenshot and shows it, unless notifications are off"] = function(t)
    with_phone(t, {}, function(host, phone)
      ext.on_shortcut { event = "power_volume_down" }
      t.eq(phone.taken, 1)
      t.eq(phone.shown[1].image_uri, SAVED.uri)
      t.eq(phone.shown[1].open_uri, SAVED.uri)
      t.eq(phone.shown[1].share_uri, SAVED.uri)
      t.eq(phone.shown[1].edit_uri, SAVED.uri)
      t.eq(phone.shown[1].delete_uri, SAVED.uri)
      change(host, "notify", false)
      ext.on_shortcut { event = "power_volume_down" }
      t.eq(phone.taken, 2)
      t.eq(#phone.shown, 1)
    end)
  end,

  ["each screenshot has a notification of its own"] = function(t)
    local count = 0
    with_phone(t, {
      ["screenshot.take"] = function()
        count = count + 1
        return { stream = count, name = count .. ".png", width_px = 1, height_px = 2 }
      end,
    }, function(_, phone)
      ext.on_shortcut { event = "power_volume_down" }
      ext.on_shortcut { event = "power_volume_down" }
      t.eq(phone.shown[1].id ~= phone.shown[2].id, true)
    end)
  end,

  ["the sound is on until switched off"] = function(t)
    with_phone(t, {}, function(host, phone)
      ext.on_shortcut { event = "power_volume_down" }
      t.eq(phone.cues.sound, true)
      change(host, "sound", false)
      ext.on_shortcut { event = "power_volume_down" }
      t.eq(phone.cues.sound, false)
    end)
  end,

  ["a failed screenshot says why and shows no notification"] = function(t)
    with_phone(t, {
      ["screenshot.take"] = function()
        return t.fail("failed", "the disk is full")
      end,
    }, function(host, phone)
      host.send(ext, { type = "click", id = "take" })
      t.eq(host.toasts[1], "Screenshot failed: the disk is full")
      t.eq(#phone.shown, 0)
      t.eq(host.get_state().busy, false)
    end)
  end,
}
