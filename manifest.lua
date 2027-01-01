return {
  id = "fxckmiui-screenshot",
  name = "Screenshot",
  version = "1.5.0",
  repo = "kasimeka/kiri-screenshot",
  description = "Lossless PNG screenshots with the phone's own buttons, instead of MIUI's JPEGs",
  translations = {
    ["zh-Hans"] = {
      name = "截图",
      description = "用手机自带的按键截取无损 PNG，代替 MIUI 的 JPEG",
    },
  },
  icon = "outlined.image",
  api = 6,
  min_sdk = 30,
  entry = "init.lua",
  capabilities = {
    "app",
    "gallery",
    "notifications",
    "prefs",
    "screenshot",
    "screenshot.secure",
    "shortcuts",
    "storage",
  },
  hooks = {
    is_active = true,
    on_shortcut = true,
  },
}
