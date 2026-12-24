-- FloatOS theme engine with curated 16-color palettes
-- Safely skips setPaletteColor on monochrome displays

local theme = {}

theme.order = { "midnight", "frost", "cobalt", "amber" }

theme.themes = {
  midnight = {
    id = "midnight",
    name = "Float Midnight",
    palette = {
      [colors.white]     = 0xECF2FF,
      [colors.orange]    = 0xF59E0B,
      [colors.magenta]   = 0xC084FC,
      [colors.lightBlue] = 0x38BDF8,
      [colors.yellow]    = 0xFACC15,
      [colors.lime]      = 0x4ADE80,
      [colors.pink]      = 0xF472B6,
      [colors.gray]      = 0x1E293B,
      [colors.lightGray] = 0x64748B,
      [colors.cyan]      = 0x22D3EE,
      [colors.purple]    = 0x818CF8,
      [colors.blue]      = 0x13203A,
      [colors.brown]     = 0x0B1220,
      [colors.green]     = 0x16A34A,
      [colors.red]       = 0xF43F5E,
      [colors.black]     = 0x070B14,
    },
    roles = {
      bg              = colors.black,
      wallpaperAccent = colors.blue,
      wallpaperDot    = colors.gray,
      surface         = colors.brown,
      surfaceAlt      = colors.gray,
      border          = colors.gray,
      borderActive    = colors.cyan,
      barBg           = colors.brown,
      dockBg          = colors.brown,
      shadow          = colors.black,
      text            = colors.white,
      textMuted       = colors.lightGray,
      accent          = colors.cyan,
      accentAlt       = colors.purple,
      success         = colors.lime,
      warning         = colors.yellow,
      danger          = colors.red,
      badge           = colors.red,
      selBg           = colors.lightBlue,
      selFg           = colors.black,
      btnBg           = colors.blue,
      btnFg           = colors.white,
      inputBg         = colors.black,
      inputFg         = colors.white,
    },
  },

  frost = {
    id = "frost",
    name = "Aero Frost",
    palette = {
      [colors.white]     = 0xF8FAFC,
      [colors.orange]    = 0xEA580C,
      [colors.magenta]   = 0xA855F7,
      [colors.lightBlue] = 0x0EA5E9,
      [colors.yellow]    = 0xEAB308,
      [colors.lime]      = 0x16A34A,
      [colors.pink]      = 0xEC4899,
      [colors.gray]      = 0xCBD5E1,
      [colors.lightGray] = 0x475569,
      [colors.cyan]      = 0x0284C7,
      [colors.purple]    = 0x6366F1,
      [colors.blue]      = 0xDBEAFE,
      [colors.brown]     = 0xE2E8F0,
      [colors.green]     = 0x15803D,
      [colors.red]       = 0xE11D48,
      [colors.black]     = 0x0F172A,
    },
    roles = {
      bg              = colors.blue,
      wallpaperAccent = colors.brown,
      wallpaperDot    = colors.gray,
      surface         = colors.white,
      surfaceAlt      = colors.brown,
      border          = colors.gray,
      borderActive    = colors.cyan,
      barBg           = colors.white,
      dockBg          = colors.white,
      shadow          = colors.lightGray,
      text            = colors.black,
      textMuted       = colors.lightGray,
      accent          = colors.cyan,
      accentAlt       = colors.purple,
      success         = colors.lime,
      warning         = colors.orange,
      danger          = colors.red,
      badge           = colors.red,
      selBg           = colors.lightBlue,
      selFg           = colors.white,
      btnBg           = colors.brown,
      btnFg           = colors.black,
      inputBg         = colors.brown,
      inputFg         = colors.black,
    },
  },

  cobalt = {
    id = "cobalt",
    name = "Cyber Cobalt",
    palette = {
      [colors.white]     = 0xE0F2FE,
      [colors.orange]    = 0xFB923C,
      [colors.magenta]   = 0xE879F9,
      [colors.lightBlue] = 0x60A5FA,
      [colors.yellow]    = 0xFDE047,
      [colors.lime]      = 0x2DD4BF,
      [colors.pink]      = 0xFB7185,
      [colors.gray]      = 0x1E3A5F,
      [colors.lightGray] = 0x7DD3FC,
      [colors.cyan]      = 0x00F5D4,
      [colors.purple]    = 0xA78BFA,
      [colors.blue]      = 0x0F2942,
      [colors.brown]     = 0x0A192F,
      [colors.green]     = 0x10B981,
      [colors.red]       = 0xFF4D6D,
      [colors.black]     = 0x050C18,
    },
    roles = {
      bg              = colors.black,
      wallpaperAccent = colors.blue,
      wallpaperDot    = colors.gray,
      surface         = colors.brown,
      surfaceAlt      = colors.gray,
      border          = colors.gray,
      borderActive    = colors.cyan,
      barBg           = colors.blue,
      dockBg          = colors.blue,
      shadow          = colors.black,
      text            = colors.white,
      textMuted       = colors.lightGray,
      accent          = colors.cyan,
      accentAlt       = colors.magenta,
      success         = colors.lime,
      warning         = colors.yellow,
      danger          = colors.red,
      badge           = colors.pink,
      selBg           = colors.lightBlue,
      selFg           = colors.black,
      btnBg           = colors.blue,
      btnFg           = colors.white,
      inputBg         = colors.black,
      inputFg         = colors.white,
    },
  },

  amber = {
    id = "amber",
    name = "Amber Cockpit",
    palette = {
      [colors.white]     = 0xFEF3C7,
      [colors.orange]    = 0xF59E0B,
      [colors.magenta]   = 0xFB923C,
      [colors.lightBlue] = 0xFBBF24,
      [colors.yellow]    = 0xFDE68A,
      [colors.lime]      = 0x84CC16,
      [colors.pink]      = 0xF87171,
      [colors.gray]      = 0x2E2012,
      [colors.lightGray] = 0xA88860,
      [colors.cyan]      = 0xF59E0B,
      [colors.purple]    = 0xD97706,
      [colors.blue]      = 0x24180C,
      [colors.brown]     = 0x171008,
      [colors.green]     = 0x65A30D,
      [colors.red]       = 0xEF4444,
      [colors.black]     = 0x0C0804,
    },
    roles = {
      bg              = colors.black,
      wallpaperAccent = colors.blue,
      wallpaperDot    = colors.gray,
      surface         = colors.brown,
      surfaceAlt      = colors.gray,
      border          = colors.gray,
      borderActive    = colors.orange,
      barBg           = colors.brown,
      dockBg          = colors.brown,
      shadow          = colors.black,
      text            = colors.white,
      textMuted       = colors.lightGray,
      accent          = colors.orange,
      accentAlt       = colors.yellow,
      success         = colors.lime,
      warning         = colors.yellow,
      danger          = colors.red,
      badge           = colors.red,
      selBg           = colors.orange,
      selFg           = colors.black,
      btnBg           = colors.blue,
      btnFg           = colors.white,
      inputBg         = colors.black,
      inputFg         = colors.white,
    },
  },
}

-- Monochrome fallback mapping so text stays readable on basic monitors
function theme.get(name)
  return theme.themes[name] or theme.themes.midnight
end

function theme.apply(display, name)
  local t = theme.get(name)
  if display and display.isColor and display.isColor() and display.setPaletteColor then
    for col, rgb in pairs(t.palette) do
      pcall(display.setPaletteColor, col, rgb)
    end
  end
  return t.roles
end

function theme.roles(name, isColor)
  local t = theme.get(name)
  if isColor == false then
    return {
      bg              = colors.black,
      wallpaperAccent = colors.black,
      wallpaperDot    = colors.black,
      surface         = colors.black,
      surfaceAlt      = colors.white,
      border          = colors.white,
      borderActive    = colors.white,
      barBg           = colors.white,
      dockBg          = colors.white,
      shadow          = colors.black,
      text            = colors.white,
      textMuted       = colors.white,
      accent          = colors.white,
      accentAlt       = colors.white,
      success         = colors.white,
      warning         = colors.white,
      danger          = colors.white,
      badge           = colors.white,
      selBg           = colors.white,
      selFg           = colors.black,
      btnBg           = colors.black,
      btnFg           = colors.white,
      inputBg         = colors.black,
      inputFg         = colors.white,
    }
  end
  return t.roles
end

return theme
