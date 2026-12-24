-- FloatWeb HTML/Text/JSON parser for CC: Tweaked
-- Pure 7-bit ASCII source using escaped UTF-8 byte mappings for Spanish/Unicode sites

local html = {}

local MAX_PARSE_BYTES = 98304

-- UTF-8 multi-byte sequences mapped to clean CC:Tweaked single-byte ASCII
local UTF8_MAP = {
  { "\195\161", "a" }, { "\195\169", "e" }, { "\195\173", "i" }, { "\195\179", "o" }, { "\195\186", "u" },
  { "\195\129", "A" }, { "\195\137", "E" }, { "\195\141", "I" }, { "\195\147", "O" }, { "\195\154", "U" },
  { "\195\177", "n" }, { "\195\145", "N" }, { "\195\188", "u" }, { "\195\156", "U" },
  { "\195\160", "a" }, { "\195\168", "e" }, { "\195\172", "i" }, { "\195\178", "o" }, { "\195\185", "u" },
  { "\195\162", "a" }, { "\195\170", "e" }, { "\195\174", "i" }, { "\195\180", "o" }, { "\195\187", "u" },
  { "\195\164", "a" }, { "\195\171", "e" }, { "\195\175", "i" }, { "\195\182", "o" },
  { "\195\167", "c" }, { "\195\135", "C" },
  { "\194\161", "!" }, { "\194\191", "?" }, { "\194\160", " " },
  { "\194\171", "\"" }, { "\194\187", "\"" }, { "\194\169", "(c)" }, { "\194\174", "(R)" },
  { "\194\183", "." },
  { "\226\128\147", "-" }, { "\226\128\148", "-" }, { "\226\128\149", "-" },
  { "\226\128\152", "'" }, { "\226\128\153", "'" },
  { "\226\128\156", "\"" }, { "\226\128\157", "\"" },
  { "\226\128\162", "*" }, { "\226\128\166", "..." },
  { "\226\134\146", "->" }, { "\226\134\144", "<-" },
  { "\226\130\172", "EUR" },
}

local NAMED_ENTITIES = {
  amp = "&", lt = "<", gt = ">", quot = "\"", apos = "'", nbsp = " ",
  mdash = "-", ndash = "-", hellip = "...", copy = "(c)", reg = "(R)",
  trade = "TM", middot = ".", bull = "*", rsquo = "'", lsquo = "'",
  rdquo = "\"", ldquo = "\"", laquo = "\"", raquo = "\"",
  aacute = "a", eacute = "e", iacute = "i", oacute = "o", uacute = "u",
  Aacute = "A", Eacute = "E", Iacute = "I", Oacute = "O", Uacute = "U",
  ntilde = "n", Ntilde = "N", uuml = "u", Uuml = "U",
  agrave = "a", egrave = "e", igrave = "i", ograve = "o", ugrave = "u",
  iexcl = "!", iquest = "?",
}

local function codepointToAscii(cp)
  if cp >= 32 and cp <= 126 then
    return string.char(cp)
  end
  if cp == 160 then return " " end
  if cp == 161 then return "!" end
  if cp == 191 then return "?" end
  if cp == 169 then return "(c)" end
  if cp == 174 then return "(R)" end
  if cp == 8211 or cp == 8212 then return "-" end
  if cp == 8216 or cp == 8217 then return "'" end
  if cp == 8220 or cp == 8221 then return "\"" end
  if cp == 8226 then return "*" end
  if cp == 8230 then return "..." end
  if cp == 225 or cp == 224 or cp == 226 or cp == 228 then return "a" end
  if cp == 233 or cp == 232 or cp == 234 or cp == 235 then return "e" end
  if cp == 237 or cp == 236 or cp == 238 or cp == 239 then return "i" end
  if cp == 243 or cp == 242 or cp == 244 or cp == 246 then return "o" end
  if cp == 250 or cp == 249 or cp == 251 or cp == 252 then return "u" end
  if cp == 241 then return "n" end
  if cp == 209 then return "N" end
  if cp == 193 then return "A" end
  if cp == 201 then return "E" end
  if cp == 205 then return "I" end
  if cp == 211 then return "O" end
  if cp == 218 then return "U" end
  if cp == 220 then return "U" end
  return ""
end

function html.sanitize(str)
  if type(str) ~= "string" then str = tostring(str or "") end
  for _, pair in ipairs(UTF8_MAP) do
    str = string.gsub(str, pair[1], pair[2])
  end
  local out = {}
  local len = #str
  for i = 1, len do
    local b = string.byte(str, i)
    if (b >= 32 and b <= 126) or b == 10 or b == 9 then
      out[#out + 1] = string.char(b)
    elseif b == 13 then
      -- ignore CR
    elseif b < 32 then
      out[#out + 1] = " "
    end
  end
  return table.concat(out)
end

function html.decodeEntities(str)
  if type(str) ~= "string" then return "" end
  str = string.gsub(str, "&#[xX]([0-9a-fA-F]+);", function(hex)
    local cp = tonumber(hex, 16)
    return cp and codepointToAscii(cp) or ""
  end)
  str = string.gsub(str, "&#(%d+);", function(num)
    local cp = tonumber(num, 10)
    return cp and codepointToAscii(cp) or ""
  end)
  str = string.gsub(str, "&([%a]+);", function(name)
    return NAMED_ENTITIES[name] or ("&" .. name .. ";")
  end)
  return str
end

function html.urlEncode(str)
  str = tostring(str or "")
  str = string.gsub(str, "\n", "\r\n")
  str = string.gsub(str, "([^%w %-%_%.%~])", function(c)
    return string.format("%%%02X", string.byte(c))
  end)
  str = string.gsub(str, " ", "+")
  return str
end

function html.urlDecode(str)
  str = tostring(str or "")
  str = string.gsub(str, "+", " ")
  str = string.gsub(str, "%%([0-9a-fA-F][0-9a-fA-F])", function(h)
    return string.char(tonumber(h, 16))
  end)
  return str
end

local function trim(s)
  return (string.gsub(tostring(s or ""), "^%s*(.-)%s*$", "%1"))
end

local function collapseWS(s)
  s = string.gsub(tostring(s or ""), "[ \t\r\n]+", " ")
  return trim(s)
end

local function stripTags(s)
  return collapseWS(html.sanitize(html.decodeEntities(string.gsub(tostring(s or ""), "<[^>]->", " "))))
end

local function urlOrigin(url)
  local scheme, host = string.match(tostring(url or ""), "^(https?)://([^/]+)")
  if scheme and host then
    return scheme, host, scheme .. "://" .. host
  end
  return "https", "", ""
end

function html.resolveUrl(baseUrl, href)
  href = trim(html.decodeEntities(tostring(href or "")))
  if #href == 0 then return nil end
  if string.sub(href, 1, 1) == "#" then return nil end
  local low = string.lower(href)
  if string.sub(low, 1, 11) == "javascript:" or string.sub(low, 1, 7) == "mailto:" or string.sub(low, 1, 5) == "data:" then
    return nil
  end
  -- Unwrap DuckDuckGo Lite redirect URLs (//duckduckgo.com/l/?uddg=...)
  local uddg = string.match(href, "[?&]uddg=([^&]+)")
  if uddg then
    local decoded = html.urlDecode(uddg)
    if string.match(decoded, "^https?://") then
      return decoded
    end
  end
  if string.match(low, "^https?://") then
    return href
  end
  local scheme, host, origin = urlOrigin(baseUrl)
  if string.sub(href, 1, 2) == "//" then
    return scheme .. ":" .. href
  end
  if string.sub(href, 1, 1) == "/" then
    if origin ~= "" then return origin .. href end
    return href
  end
  if origin == "" then return href end
  local baseNoQuery = string.match(tostring(baseUrl or ""), "^([^?#]+)") or tostring(baseUrl or "")
  local baseDir = string.match(baseNoQuery, "^(https?://.*/)")
  if not baseDir then baseDir = origin .. "/" end
  return baseDir .. href
end

local function isPlainTextPage(raw, url, contentType)
  local ct = string.lower(tostring(contentType or ""))
  if string.find(ct, "text/plain", 1, true) or string.find(ct, "application/json", 1, true) or string.find(ct, "text/markdown", 1, true) then
    return true
  end
  local u = string.lower(tostring(url or ""))
  local pathOnly = string.match(u, "^([^?#]+)") or u
  if string.match(pathOnly, "%.lua$") or string.match(pathOnly, "%.txt$") or string.match(pathOnly, "%.md$") or string.match(pathOnly, "%.json$") or string.match(pathOnly, "%.cfg$") then
    return true
  end
  local sample = string.lower(string.sub(raw, 1, 2000))
  if not string.find(sample, "<html", 1, true) and not string.find(sample, "<body", 1, true) and not string.find(sample, "<div", 1, true) and not string.find(sample, "<p", 1, true) and not string.find(sample, "<!doctype", 1, true) then
    return true
  end
  return false
end

local function extractBalanced(src, startTagPat, maxLen)
  local s, e = string.find(src, startTagPat)
  if not s then return nil end
  local sub = string.sub(src, e + 1, math.min(#src, e + (maxLen or 60000)))
  return sub
end

function html.parsePage(raw, baseUrl, contentType)
  raw = tostring(raw or "")
  if #raw > MAX_PARSE_BYTES then
    raw = string.sub(raw, 1, MAX_PARSE_BYTES)
  end

  if isPlainTextPage(raw, baseUrl, contentType) then
    local blocks = {}
    local clean = html.sanitize(raw)
    local count = 0
    for line in string.gmatch(clean .. "\n", "([^\n]*)\n") do
      count = count + 1
      if count > 400 then
        blocks[#blocks + 1] = { kind = "p", text = "... (truncated for performance)" }
        break
      end
      blocks[#blocks + 1] = { kind = "code", text = line }
    end
    local title = string.match(tostring(baseUrl or ""), "[^/]+$") or tostring(baseUrl or "Text")
    return title, blocks, true
  end

  local title = string.match(raw, "<[tT][iI][tT][lL][eE][^>]*>(.-)</[tT][iI][tT][lL][eE]>")
  if title then
    title = stripTags(title)
  else
    title = string.match(tostring(baseUrl or ""), "^https?://([^/]+)") or tostring(baseUrl or "Page")
  end

  -- Strip non-content sections
  local body = raw
  body = string.gsub(body, "<!%-%-.-%-%->", " ")
  body = string.gsub(body, "<[sS][cC][rR][iI][pP][tT][^>]*>.-</[sS][cC][rR][iI][pP][tT]>", " ")
  body = string.gsub(body, "<[sS][tT][yY][lL][eE][^>]*>.-</[sS][tT][yY][lL][eE]>", " ")
  body = string.gsub(body, "<[nN][oO][sS][cC][rR][iI][pP][tT][^>]*>.-</[nN][oO][sS][cC][rR][iI][pP][tT]>", " ")
  body = string.gsub(body, "<[sS][vV][gG][^>]*>.-</[sS][vV][gG]>", " ")
  body = string.gsub(body, "<[hH][eE][aA][dD][^>]*>.-</[hH][eE][aA][dD]>", " ")
  body = string.gsub(body, "<[nN][aA][vV][^>]*>.-</[nN][aA][vV]>", " ")

  -- Prefer main content region when present and substantial
  local mainSlice = extractBalanced(body, "<div[^>]+id=[\"']mw%-content%-text[\"'][^>]*>", 70000)
    or extractBalanced(body, "<[mM][aA][iI][nN][^>]*>", 70000)
    or extractBalanced(body, "<[aA][rR][tT][iI][cC][lL][eE][^>]*>", 70000)
  if mainSlice and #mainSlice > 400 then
    body = mainSlice
  else
    local bStart = extractBalanced(body, "<[bB][oO][dD][yY][^>]*>", 80000)
    if bStart then body = bStart end
  end

  local blocks = {}
  local pos = 1
  local len = #body
  local textBuf = {}
  local curKind = "p"
  local MAX_BLOCKS = 260

  local function flushBuf(kindOverride)
    if #textBuf == 0 then return end
    local txt = collapseWS(html.sanitize(html.decodeEntities(table.concat(textBuf, " "))))
    textBuf = {}
    if #txt > 0 and #blocks < MAX_BLOCKS then
      blocks[#blocks + 1] = { kind = kindOverride or curKind, text = txt }
    end
  end

  while pos <= len and #blocks < MAX_BLOCKS do
    local lt = string.find(body, "<", pos, true)
    if not lt then
      local tail = string.sub(body, pos)
      if #tail > 0 then textBuf[#textBuf + 1] = tail end
      break
    end
    if lt > pos then
      local seg = string.sub(body, pos, lt - 1)
      if string.find(seg, "%S") then
        textBuf[#textBuf + 1] = seg
      end
    end
    local gt = string.find(body, ">", lt + 1, true)
    if not gt then break end
    local tagInner = string.sub(body, lt + 1, gt - 1)
    local isClose = (string.sub(tagInner, 1, 1) == "/")
    local tagName = string.lower(string.match(tagInner, "^/?([%a%d]+)") or "")

    if tagName == "a" and not isClose then
      local closeS, closeE = string.find(body, "</[aA]%s*>", gt + 1)
      if closeS and (closeS - gt) < 1200 then
        local href = string.match(tagInner, "[hH][rR][eE][fF]%s*=%s*\"([^\"]+)\"")
          or string.match(tagInner, "[hH][rR][eE][fF]%s*=%s*'([^']+)'")
          or string.match(tagInner, "[hH][rR][eE][fF]%s*=%s*([^%s>]+)")
        local linkText = stripTags(string.sub(body, gt + 1, closeS - 1))
        local resolved = href and html.resolveUrl(baseUrl, href) or nil
        if resolved and #linkText > 0 then
          flushBuf()
          if #blocks < MAX_BLOCKS then
            blocks[#blocks + 1] = { kind = "link", text = linkText, href = resolved }
          end
        elseif #linkText > 0 then
          textBuf[#textBuf + 1] = linkText
        end
        pos = closeE + 1
      else
        pos = gt + 1
      end
    elseif tagName == "pre" and not isClose then
      local closeS, closeE = string.find(body, "</[pP][rR][eE]%s*>", gt + 1)
      flushBuf()
      if closeS then
        local codeRaw = html.sanitize(html.decodeEntities(string.gsub(string.sub(body, gt + 1, closeS - 1), "<[^>]->", "")))
        local lc = 0
        for line in string.gmatch(codeRaw .. "\n", "([^\n]*)\n") do
          lc = lc + 1
          if lc <= 40 and #blocks < MAX_BLOCKS then
            blocks[#blocks + 1] = { kind = "code", text = line }
          end
        end
        pos = closeE + 1
      else
        pos = gt + 1
      end
    elseif tagName == "h1" or tagName == "h2" or tagName == "h3" or tagName == "h4" then
      if isClose then
        flushBuf(tagName == "h1" and "h1" or "h2")
        curKind = "p"
      else
        flushBuf()
        curKind = (tagName == "h1") and "h1" or "h2"
      end
      pos = gt + 1
    elseif tagName == "li" then
      if isClose then
        flushBuf("li")
        curKind = "p"
      else
        flushBuf()
        curKind = "li"
      end
      pos = gt + 1
    elseif tagName == "p" or tagName == "div" or tagName == "tr" or tagName == "br" or tagName == "blockquote" or tagName == "section" then
      flushBuf()
      if isClose then curKind = "p" end
      pos = gt + 1
    elseif tagName == "hr" then
      flushBuf()
      if #blocks < MAX_BLOCKS then
        blocks[#blocks + 1] = { kind = "hr", text = "" }
      end
      pos = gt + 1
    else
      pos = gt + 1
    end
  end
  flushBuf()

  if #blocks == 0 then
    blocks[1] = { kind = "p", text = "Page loaded (no readable text extracted)." }
  end
  return title, blocks, false
end

-- Parse Wikipedia OpenSearch JSON array: [query, [titles], [descs], [urls]]
function html.parseWikiOpenSearch(jsonStr)
  local blocks = {}
  local query = ""
  if textutils and textutils.unserializeJSON then
    local ok, data = pcall(textutils.unserializeJSON, jsonStr or "")
    if ok and type(data) == "table" then
      query = tostring(data[1] or "")
      local titles = type(data[2]) == "table" and data[2] or {}
      local descs = type(data[3]) == "table" and data[3] or {}
      local urls = type(data[4]) == "table" and data[4] or {}
      blocks[#blocks + 1] = { kind = "h1", text = "Wikipedia ES: " .. html.sanitize(query) }
      blocks[#blocks + 1] = { kind = "hr", text = "" }
      for i = 1, #titles do
        local u = urls[i]
        local t = html.sanitize(tostring(titles[i] or ""))
        local d = html.sanitize(tostring(descs[i] or ""))
        if u then
          blocks[#blocks + 1] = { kind = "link", text = t, href = u }
          if #d > 0 then
            blocks[#blocks + 1] = { kind = "p", text = d }
          end
        end
      end
      if #titles == 0 then
        blocks[#blocks + 1] = { kind = "p", text = "No Wikipedia results found." }
      end
      return "Wiki: " .. html.sanitize(query), blocks
    end
  end
  -- Minimal fallback JSON extraction for lua without unserializeJSON
  local urls = {}
  for u in string.gmatch(tostring(jsonStr or ""), '"(https://[^"]+)"') do
    urls[#urls + 1] = u
  end
  blocks[#blocks + 1] = { kind = "h1", text = "Wikipedia Search Results" }
  blocks[#blocks + 1] = { kind = "hr", text = "" }
  if #urls == 0 then
    blocks[#blocks + 1] = { kind = "p", text = "No results found." }
  else
    for _, u in ipairs(urls) do
      local label = html.urlDecode(string.match(u, "/wiki/(.+)$") or u)
      label = string.gsub(label, "_", " ")
      blocks[#blocks + 1] = { kind = "link", text = html.sanitize(label), href = u }
    end
  end
  return "Wikipedia Search", blocks
end

return html
