-- FloatWeb: Async HTTP Internet Browser for FloatOS (CC: Tweaked)
-- Supports DuckDuckGo Lite search, Wikipedia ES fallback, HTML links, bookmarks & file saving

local html = require("floatos.lib.html")
local ui = require("floatos.lib.ui")

local browser = {}

local BOOKMARKS_PATH = "/floatos/data/bookmarks.cfg"
local DOWNLOADS_DIR = "/floatos/downloads"
local HOME_URL = "float://home"

local DEFAULT_BOOKMARKS = {
  { title = "Wikipedia ES",    url = "https://es.wikipedia.org/wiki/Minecraft" },
  { title = "CC:Tweaked Docs", url = "https://tweaked.cc/" },
  { title = "DuckDuckGo Lite", url = "https://lite.duckduckgo.com/lite/" },
  { title = "Hacker News",     url = "https://news.ycombinator.com/" },
  { title = "Example.com",     url = "https://example.com/" },
  { title = "FloatOS README",  url = "https://raw.githubusercontent.com/pepitoelinsano13-bot/floatos-cc/main/README.md" },
}

local function loadBookmarks()
  if fs.exists(BOOKMARKS_PATH) and not fs.isDir(BOOKMARKS_PATH) then
    local f = fs.open(BOOKMARKS_PATH, "r")
    if f then
      local raw = f.readAll()
      f.close()
      local ok, data = pcall(textutils.unserialize, raw or "")
      if ok and type(data) == "table" and #data > 0 then
        return data
      end
    end
  end
  local copy = {}
  for _, bm in ipairs(DEFAULT_BOOKMARKS) do
    copy[#copy + 1] = { title = bm.title, url = bm.url }
  end
  return copy
end

local function saveBookmarks(list)
  if not fs.exists("/floatos/data") then
    fs.makeDir("/floatos/data")
  end
  local ok, raw = pcall(textutils.serialize, list)
  if ok and raw then
    local f = fs.open(BOOKMARKS_PATH, "w")
    if f then
      f.write(raw)
      f.close()
    end
  end
end

local function isBookmarked(st, url)
  for i, bm in ipairs(st.bookmarks) do
    if bm.url == url then return i end
  end
  return nil
end

local function normalizeAddress(input)
  local s = tostring(input or "")
  s = string.gsub(s, "^%s*(.-)%s*$", "%1")
  if #s == 0 or s == HOME_URL then
    return HOME_URL, nil
  end
  if string.match(s, "^https?://") then
    return s, nil
  end
  local wikiQ = string.match(s, "^[wW][iI][kK][iI][: ](.+)$")
  if wikiQ then
    return "https://es.wikipedia.org/w/api.php?action=opensearch&format=json&limit=10&search=" .. html.urlEncode(wikiQ), wikiQ
  end
  -- Treat strings with spaces or without a dot as web searches
  if string.find(s, " ", 1, true) or not string.find(s, ".", 1, true) then
    return "https://lite.duckduckgo.com/lite/?q=" .. html.urlEncode(s), s
  end
  return "https://" .. s, nil
end

local function buildHomeBlocks(st)
  local blocks = {
    { kind = "h1", text = "\4 FloatWeb Browser" },
    { kind = "p", text = "Type a URL (tweaked.cc), a search query, or 'wiki minecraft'." },
    { kind = "hr", text = "" },
    { kind = "h2", text = "Speed Dial & Bookmarks" },
  }
  for _, bm in ipairs(st.bookmarks) do
    blocks[#blocks + 1] = { kind = "link", text = bm.title .. " - " .. ui.truncate(bm.url, 40), href = bm.url }
  end
  blocks[#blocks + 1] = { kind = "hr", text = "" }
  blocks[#blocks + 1] = { kind = "h2", text = "Quick Searches" }
  blocks[#blocks + 1] = { kind = "link", text = "Search: CC Tweaked Lua API", href = "https://lite.duckduckgo.com/lite/?q=cc+tweaked+lua+api" }
  blocks[#blocks + 1] = { kind = "link", text = "Wiki ES: Minecraft", href = "https://es.wikipedia.org/w/api.php?action=opensearch&format=json&limit=10&search=Minecraft" }
  blocks[#blocks + 1] = { kind = "p", text = "Tip: Tap [*] to bookmark any page, [Save] to download raw text/code." }
  return blocks
end

local function layoutBlocks(blocks, maxW)
  local lines = {}
  maxW = math.max(10, math.floor(maxW or 40))
  for _, b in ipairs(blocks or {}) do
    local k = b.kind or "p"
    if k == "hr" then
      lines[#lines + 1] = { kind = "hr", text = string.rep("\140", maxW) }
    elseif k == "h1" then
      lines[#lines + 1] = { kind = "blank", text = "" }
      for _, wl in ipairs(ui.wrapText(b.text, maxW)) do
        lines[#lines + 1] = { kind = "h1", text = wl }
      end
      lines[#lines + 1] = { kind = "hr", text = string.rep("\140", math.min(maxW, math.max(4, #b.text))) }
    elseif k == "h2" then
      lines[#lines + 1] = { kind = "blank", text = "" }
      for _, wl in ipairs(ui.wrapText(b.text, maxW)) do
        lines[#lines + 1] = { kind = "h2", text = wl }
      end
    elseif k == "li" then
      local first = true
      for _, wl in ipairs(ui.wrapText(b.text, math.max(6, maxW - 3))) do
        lines[#lines + 1] = { kind = "li", text = (first and " \7 " or "   ") .. wl }
        first = false
      end
    elseif k == "link" then
      for _, wl in ipairs(ui.wrapText("[" .. b.text .. "]", maxW)) do
        lines[#lines + 1] = { kind = "link", text = wl, href = b.href }
      end
    elseif k == "code" then
      local t = tostring(b.text or "")
      if #t == 0 then
        lines[#lines + 1] = { kind = "code", text = "" }
      else
        for _, wl in ipairs(ui.wrapText(t, maxW)) do
          lines[#lines + 1] = { kind = "code", text = wl }
        end
      end
    else
      for _, wl in ipairs(ui.wrapText(b.text, maxW)) do
        lines[#lines + 1] = { kind = "p", text = wl }
      end
    end
  end
  if #lines == 0 then
    lines[1] = { kind = "p", text = "Empty page." }
  end
  return lines
end

local function navigate(win, rawInput, opts, sys)
  opts = opts or {}
  local st = win.state
  local targetUrl, searchQuery = normalizeAddress(rawInput)

  if not opts.skipHistory then
    if st.url and st.url ~= "" and st.url ~= targetUrl then
      st.back[#st.back + 1] = st.url
      if #st.back > 30 then table.remove(st.back, 1) end
    end
    st.forward = {}
  end

  st.url = targetUrl
  st.addrInput = targetUrl
  st.editingAddr = false
  st.scroll = 0
  st.rawBody = nil
  st.isPlain = false
  st.fallbackQuery = searchQuery
  st.triedWikiFallback = false

  if targetUrl == HOME_URL then
    st.loading = false
    st.pendingUrl = nil
    st.pageTitle = "FloatWeb Home"
    st.blocks = buildHomeBlocks(st)
    st.layoutW = 0
    return
  end

  if not http or not http.request then
    st.loading = false
    st.pageTitle = "HTTP Disabled"
    st.blocks = {
      { kind = "h1", text = "HTTP API Disabled" },
      { kind = "p", text = "Enable http.enabled = true in CC: Tweaked config." },
    }
    st.layoutW = 0
    return
  end

  st.loading = true
  st.pendingUrl = targetUrl
  st.pageTitle = "Loading..."
  st.blocks = {
    { kind = "p", text = "Requesting: " .. targetUrl },
    { kind = "p", text = "Waiting for server response..." },
  }
  st.layoutW = 0

  local ok, err = pcall(http.request, {
    url = targetUrl,
    headers = { ["User-Agent"] = "Mozilla/5.0 (compatible; FloatWeb/1.1; CC:Tweaked)" },
  })
  if not ok then
    st.loading = false
    st.pendingUrl = nil
    st.pageTitle = "Request Error"
    st.blocks = {
      { kind = "h1", text = "Failed to open URL" },
      { kind = "p", text = tostring(err) },
      { kind = "link", text = "Back to Home", href = HOME_URL },
    }
    st.layoutW = 0
  end
  if sys and sys.requestRedraw then sys.requestRedraw() end
end

local function handleHttpSuccess(win, url, handle, sys)
  local st = win.state
  if not st.loading or not st.pendingUrl then return end
  if url ~= st.pendingUrl then
    -- Allow redirects if same request is active only if URL prefix matches or no other pending
    -- Still accept final URL returned by CC:Tweaked redirect!
  end

  local raw = ""
  local contentType = ""
  if handle then
    if handle.getResponseHeaders then
      local okH, hdrs = pcall(handle.getResponseHeaders)
      if okH and type(hdrs) == "table" then
        contentType = hdrs["Content-Type"] or hdrs["content-type"] or ""
      end
    end
    if handle.readAll then
      local okR, body = pcall(handle.readAll)
      if okR and body then raw = body end
    end
    if handle.close then pcall(handle.close) end
  end

  st.loading = false
  st.pendingUrl = nil
  st.rawBody = raw

  if string.find(url, "wikipedia.org/w/api.php", 1, true) then
    local title, blocks = html.parseWikiOpenSearch(raw)
    st.pageTitle = title
    st.blocks = blocks
    st.isPlain = false
  else
    local title, blocks, isPlain = html.parsePage(raw, url, contentType)
    st.pageTitle = title
    st.blocks = blocks
    st.isPlain = isPlain
  end
  st.layoutW = 0
  st.scroll = 0
  if sys and sys.requestRedraw then sys.requestRedraw() end
end

local function handleHttpFailure(win, url, errMsg, sys)
  local st = win.state
  if not st.loading then return end

  -- Auto-fallback to Wikipedia ES OpenSearch if DuckDuckGo Lite fails
  if st.fallbackQuery and not st.triedWikiFallback and string.find(st.pendingUrl or "", "duckduckgo.com", 1, true) then
    st.triedWikiFallback = true
    local wikiUrl = "https://es.wikipedia.org/w/api.php?action=opensearch&format=json&limit=10&search=" .. html.urlEncode(st.fallbackQuery)
    st.pendingUrl = wikiUrl
    st.url = wikiUrl
    st.addrInput = wikiUrl
    st.pageTitle = "Searching Wikipedia ES..."
    local ok = pcall(http.request, {
      url = wikiUrl,
      headers = { ["User-Agent"] = "FloatWeb/1.1 (CC:Tweaked)" },
    })
    if ok then
      if sys and sys.requestRedraw then sys.requestRedraw() end
      return
    end
  end

  st.loading = false
  st.pendingUrl = nil
  st.pageTitle = "Error"
  st.blocks = {
    { kind = "h1", text = "Connection Failed" },
    { kind = "p", text = "URL: " .. tostring(url) },
    { kind = "p", text = "Error: " .. tostring(errMsg or "network error") },
    { kind = "link", text = "Try Wikipedia ES", href = st.fallbackQuery and ("https://es.wikipedia.org/w/api.php?action=opensearch&format=json&limit=10&search=" .. html.urlEncode(st.fallbackQuery)) or "https://es.wikipedia.org/wiki/Minecraft" },
    { kind = "link", text = "Back to Home", href = HOME_URL },
  }
  st.layoutW = 0
  if sys and sys.requestRedraw then sys.requestRedraw() end
end

function browser.init(win, sys, args)
  local bookmarks = loadBookmarks()
  win.state = {
    url = HOME_URL,
    addrInput = HOME_URL,
    editingAddr = false,
    pageTitle = "FloatWeb Home",
    blocks = {},
    lines = {},
    layoutW = 0,
    scroll = 0,
    loading = false,
    pendingUrl = nil,
    rawBody = nil,
    isPlain = false,
    back = {},
    forward = {},
    bookmarks = bookmarks,
    fallbackQuery = nil,
    triedWikiFallback = false,
  }
  local initial = (args and args.url) or HOME_URL
  navigate(win, initial, { skipHistory = true }, sys)
end

function browser.onOpenArgs(win, args, sys)
  if args and args.url then
    navigate(win, args.url, {}, sys)
  end
end

function browser.onBackgroundEvent(win, ev, sys)
  if ev.type == "http_success" then
    handleHttpSuccess(win, ev.url, ev.handle, sys)
  elseif ev.type == "http_failure" then
    handleHttpFailure(win, ev.url, ev.err, sys)
  end
end

function browser.onResize(win)
  win.state.layoutW = 0
end

local function saveCurrentPage(win, sys)
  local st = win.state
  if not st.rawBody or #st.rawBody == 0 then
    sys.notify.push("FloatWeb", "Nothing to save on this page", { kind = "warn", duration = 3 })
    return
  end
  if not fs.exists(DOWNLOADS_DIR) then fs.makeDir(DOWNLOADS_DIR) end
  local name = string.match(tostring(st.url or ""), "([^/?#]+)$") or "page.txt"
  name = string.gsub(name, "[^%w%.%-%_]", "_")
  if #name == 0 then name = "page.txt" end
  local path = fs.combine(DOWNLOADS_DIR, name)
  local f = fs.open(path, "w")
  if not f then
    sys.notify.push("FloatWeb", "Failed to write " .. path, { kind = "error", duration = 4 })
    return
  end
  f.write(st.rawBody)
  f.close()
  sys.notify.push("Saved Page", path, { kind = "msg", appId = "files", appArgs = { path = DOWNLOADS_DIR }, duration = 5 })
end

function browser.draw(win, comp, roles)
  local st = win.state
  local x, y, w, h = win.cx, win.cy, win.cw, win.ch

  -- Row 1: Navigation bar
  comp.fillRect(x, y, w, 1, roles.barBg, roles.text, " ")
  local bx = x
  local canBack = #st.back > 0
  local canFwd = #st.forward > 0
  ui.drawButton(comp, win.hm, "web_back", bx, y, 2, "\17", canBack and roles.text or roles.textMuted, roles.btnBg); bx = bx + 2
  ui.drawButton(comp, win.hm, "web_fwd", bx, y, 2, "\16", canFwd and roles.text or roles.textMuted, roles.btnBg); bx = bx + 2
  ui.drawButton(comp, win.hm, "web_rel", bx, y, 3, "R", roles.accent, roles.btnBg); bx = bx + 3
  ui.drawButton(comp, win.hm, "web_home", bx, y, 3, "H", roles.text, roles.btnBg); bx = bx + 4

  local goW = 4
  local addrW = math.max(6, (x + w) - bx - goW - 1)
  ui.drawInput(comp, win.hm, "web_addr", bx, y, addrW, st.addrInput, "Search or URL...", st.editingAddr, roles)
  ui.drawButton(comp, win.hm, "web_go", bx + addrW + 1, y, goW, "Go", roles.selFg, roles.accent)

  -- Row 2: Title + Print + Bookmark + Save
  comp.fillRect(x, y + 1, w, 1, roles.surfaceAlt, roles.text, " ")
  local bmIdx = isBookmarked(st, st.url)
  local titleColor = st.loading and roles.warning or roles.accent
  local titleW = math.max(4, w - 17)
  comp.drawText(x + 1, y + 1, ui.truncate(st.pageTitle or "", titleW), titleColor, roles.surfaceAlt, titleW)
  ui.drawButton(comp, win.hm, "web_prt", x + w - 15, y + 1, 4, "Prt", colors.black, colors.white)
  ui.drawButton(comp, win.hm, "web_bm", x + w - 10, y + 1, 3, bmIdx and "*" or "+", bmIdx and colors.black or roles.text, bmIdx and roles.warning or roles.btnBg)
  ui.drawButton(comp, win.hm, "web_save", x + w - 6, y + 1, 6, "Save", roles.text, st.rawBody and roles.btnBg or roles.surfaceAlt)

  -- Viewport
  local viewY = y + 2
  local viewH = math.max(1, h - 2)
  local contentW = math.max(8, w - 2)
  if st.layoutW ~= contentW then
    st.lines = layoutBlocks(st.blocks, contentW)
    st.layoutW = contentW
  end

  local maxScroll = math.max(0, #st.lines - viewH)
  if st.scroll > maxScroll then st.scroll = maxScroll end
  if st.scroll < 0 then st.scroll = 0 end

  comp.fillRect(x, viewY, w, viewH, roles.surface, roles.text, " ")
  for row = 0, viewH - 1 do
    local ln = st.lines[st.scroll + row + 1]
    if ln then
      local sy = viewY + row
      local fg = roles.text
      if ln.kind == "h1" then fg = roles.accent
      elseif ln.kind == "h2" then fg = roles.accentAlt
      elseif ln.kind == "hr" then fg = roles.border
      elseif ln.kind == "li" then fg = roles.text
      elseif ln.kind == "code" then fg = roles.success
      elseif ln.kind == "link" then fg = colors.lightBlue
      end
      comp.drawText(x + 1, sy, ui.truncate(ln.text, contentW), fg, roles.surface, contentW)
      if ln.kind == "link" and ln.href then
        win.hm.add("web_link", x + 1, sy, contentW, 1, { href = ln.href })
      end
    end
  end

  -- Right edge scroll buttons
  if viewH >= 2 then
    ui.drawButton(comp, win.hm, "web_up", x + w - 1, viewY, 1, "\30", roles.text, roles.surfaceAlt)
    ui.drawButton(comp, win.hm, "web_dn", x + w - 1, viewY + viewH - 1, 1, "\31", roles.text, roles.surfaceAlt)
  end
end

local function openOSKForAddr(win, sys)
  local st = win.state
  st.editingAddr = true
  sys.osk.open({
    label = "URL / Search",
    value = st.addrInput == HOME_URL and "" or st.addrInput,
    winId = win.id,
    onChar = function(ch)
      if st.addrInput == HOME_URL then st.addrInput = "" end
      st.addrInput = st.addrInput .. ch
      sys.requestRedraw()
    end,
    onKey = function(k)
      if k == keys.backspace then
        st.addrInput = string.sub(st.addrInput, 1, math.max(0, #st.addrInput - 1))
      elseif k == keys.enter then
        navigate(win, st.addrInput, {}, sys)
      end
      sys.requestRedraw()
    end,
    onDone = function()
      st.editingAddr = false
      sys.requestRedraw()
    end,
  })
end

function browser.onEvent(win, ev, sys)
  local st = win.state
  if ev.type == "scroll" then
    st.scroll = math.max(0, st.scroll + (ev.param or 0) * 3)
    return
  elseif ev.type == "char" then
    if not st.editingAddr then
      st.editingAddr = true
      st.addrInput = ""
    end
    if st.addrInput == HOME_URL then st.addrInput = "" end
    st.addrInput = st.addrInput .. ev.char
    return
  elseif ev.type == "paste" then
    if st.editingAddr then
      if st.addrInput == HOME_URL then st.addrInput = "" end
      st.addrInput = st.addrInput .. tostring(ev.text or "")
    end
    return
  elseif ev.type == "key" then
    if st.editingAddr then
      if ev.key == keys.backspace then
        st.addrInput = string.sub(st.addrInput, 1, math.max(0, #st.addrInput - 1))
      elseif ev.key == keys.enter then
        navigate(win, st.addrInput, {}, sys)
      elseif ev.key == keys.escape then
        st.editingAddr = false
        st.addrInput = st.url
      end
    else
      if ev.key == keys.down then st.scroll = st.scroll + 2
      elseif ev.key == keys.up then st.scroll = math.max(0, st.scroll - 2)
      elseif ev.key == keys.pageDown then st.scroll = st.scroll + math.max(3, win.ch - 4)
      elseif ev.key == keys.pageUp then st.scroll = math.max(0, st.scroll - math.max(3, win.ch - 4))
      end
    end
    return
  end

  if (ev.type == "touch" or ev.type == "click") and ev.hit then
    local id = ev.hit.id
    if id == "web_back" and #st.back > 0 then
      local prev = table.remove(st.back)
      st.forward[#st.forward + 1] = st.url
      navigate(win, prev, { skipHistory = true }, sys)
    elseif id == "web_fwd" and #st.forward > 0 then
      local nxt = table.remove(st.forward)
      st.back[#st.back + 1] = st.url
      navigate(win, nxt, { skipHistory = true }, sys)
    elseif id == "web_rel" then
      navigate(win, st.url, { skipHistory = true }, sys)
    elseif id == "web_home" then
      navigate(win, HOME_URL, {}, sys)
    elseif id == "web_addr" then
      st.editingAddr = true
      if ev.type == "touch" then
        openOSKForAddr(win, sys)
      end
    elseif id == "web_go" then
      navigate(win, st.addrInput, {}, sys)
    elseif id == "web_link" and ev.hit.data and ev.hit.data.href then
      navigate(win, ev.hit.data.href, {}, sys)
    elseif id == "web_up" then
      st.scroll = math.max(0, st.scroll - 4)
    elseif id == "web_dn" then
      st.scroll = st.scroll + 4
    elseif id == "web_bm" then
      if st.url == HOME_URL then return end
      local idx = isBookmarked(st, st.url)
      if idx then
        table.remove(st.bookmarks, idx)
        sys.notify.push("FloatWeb", "Bookmark removed", { kind = "info", duration = 2 })
      else
        st.bookmarks[#st.bookmarks + 1] = {
          title = ui.truncate(st.pageTitle or st.url, 24),
          url = st.url,
        }
        sys.notify.push("FloatWeb", "Bookmark saved!", { kind = "msg", duration = 2 })
      end
      saveBookmarks(st.bookmarks)
    elseif id == "web_prt" then
      local parts = {}
      for _, b in ipairs(st.blocks or {}) do
        if b.kind ~= "hr" and b.text and #b.text > 0 then
          parts[#parts + 1] = b.text
        end
      end
      sys.launchApp("printer", { title = st.pageTitle or "WebPage", text = table.concat(parts, "\n\n") })
    elseif id == "web_save" then
      saveCurrentPage(win, sys)
    end
  end
end

return browser
