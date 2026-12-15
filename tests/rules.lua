-- Repo rules that used to be prose. Run from the repo root: lua5.2 tests/rules.lua [root]
-- Reads the files git tracks under root (staged changes count). Exit code 1 on any failure.
local root = arg and arg[1] or "."
local LOCAL_LIMIT = 190 -- CC refuses a script near 200 top-level locals; luac does not

local function lines(cmd)
  local out, p = {}, assert(io.popen(cmd, "r"))
  for l in p:lines() do out[#out + 1] = l end
  assert(p:close(), cmd)
  return out
end
local function read(path)
  local f = io.open(root .. "/" .. path, "rb")
  if not f then return nil end
  local s = f:read("*a")
  f:close()
  return s
end

local tracked = lines('git -C "' .. root .. '" ls-files')
local failures = 0
local function fail(rule, text)
  failures = failures + 1
  print("FAIL " .. rule .. ": " .. text)
end
local function rule(name, fn)
  local before = failures
  fn()
  if failures == before then print("PASS " .. name) end
end

-- A script that does not compile bricks every machine that updates to it.
rule("every tracked .lua script compiles", function()
  for _, path in ipairs(tracked) do
    if path:match("%.lua$") then
      local _, err = loadfile(root .. "/" .. path, "t")
      if err then fail("compile", path .. ": " .. err) end
    end
  end
end)

-- Names declared by column-0 `local` statements. CC counts them across enclosing functions.
local function topLevelLocals(code)
  local n = 0
  for l in code:gmatch("[^\n]+") do
    if l:match("^local%s+function%s") then n = n + 1
    else
      local names = l:match("^local%s+([%w_,%s]-)%s*=") or l:match("^local%s+([%w_,%s]-)%s*$")
      if names then for _ in names:gmatch("[%a_][%w_]*") do n = n + 1 end end
    end
  end
  return n
end
rule("no script has more than " .. LOCAL_LIMIT .. " top-level locals", function()
  for _, path in ipairs(tracked) do
    if path:match("^[^/]+%.lua$") then
      local count = topLevelLocals(read(path) or "")
      if count > LOCAL_LIMIT then
        fail("locals", path .. " declares " .. count .. " top-level locals (limit " .. LOCAL_LIMIT
          .. "); move values into a table")
      end
    end
  end
end)

-- Secrets and server addresses never go into the repo.
rule("no secret files, server addresses or private keys are tracked", function()
  local gitignore = read(".gitignore") or ""
  if not gitignore:find("^api%.key%s*$") and not gitignore:find("\napi%.key%s*\n") then
    fail("secrets", ".gitignore must list api.key")
  end
  for _, path in ipairs(tracked) do
    local name = path:match("[^/]+$")
    if name:match("%.key$") or name:match("%.pem$") or name == "dev.key" or name == "api.key" then
      fail("secrets", path .. " is a key file; keep it untracked")
    end
    local text = not path:match("%.png$") and read(path)
    if text then
      for a, b, c, d in text:gmatch("%f[%d.](%d+)%.(%d+)%.(%d+)%.(%d+)%f[^%d.]") do
        local ip = a .. "." .. b .. "." .. c .. "." .. d
        if ip ~= "127.0.0.1" and ip ~= "0.0.0.0" and tonumber(a) < 256 and tonumber(b) < 256
          and tonumber(c) < 256 and tonumber(d) < 256 then
          fail("secrets", path .. " contains the address " .. ip .. "; keep addresses in untracked local config")
        end
      end
      if text:find("BEGIN [%u ]*PRIVATE KEY") then fail("secrets", path .. " contains a private key") end
      if text:lower():find("rcon[%._%-]?password%s*[=:]") then
        fail("secrets", path .. " assigns an RCON password; keep it in untracked local config")
      end
    end
  end
end)

-- Prose that names a path must name one that exists.
rule("AGENTS.md and the verify skill cite only existing repo paths", function()
  for _, doc in ipairs({ "AGENTS.md", ".claude/skills/verify/SKILL.md" }) do
    local text = read(doc)
    if text then
      for ref in text:gmatch("`([^`\n]+)`") do
        local path = ref:gsub("\\", "/")
        if not path:find("[%s:*<>]") and path:find("/") and path:match("%.%w+$") then
          local f = io.open(root .. "/" .. path, "rb")
          if f then f:close() else fail("prose-paths", doc .. " cites " .. path .. ", which does not exist") end
        end
      end
    end
  end
end)

print(failures == 0 and "rules PASS" or ("rules FAIL: " .. failures))
os.exit(failures == 0 and 0 or 1)
