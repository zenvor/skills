local PROXY_HOST = "127.0.0.1"
local PROXY_PORT = 10808
local CLAUDE_BUNDLE_ID = "com.anthropic.claudefordesktop"

local iconDir = hs.configdir .. "/claude-proxy-icons/"
local function loadIcon(file)
    return hs.image.imageFromPath(iconDir .. file):size({ w = 22, h = 22 }):template(true)
end
local iconUp, iconDown = loadIcon("up.png"), loadIcon("down.png")
local proxyDown = true

claudeProxyMenubar = claudeProxyMenubar or hs.menubar.new()

local checkTask

local function refreshState()
    if checkTask and checkTask:isRunning() then return end
    checkTask = hs.task.new("/usr/bin/nc", function(exitCode)
        proxyDown = exitCode ~= 0
        claudeProxyMenubar:setIcon(proxyDown and iconDown or iconUp, true)
        claudeProxyMenubar:setTooltip(proxyDown and "Claude（经代理）：代理未运行" or "Claude（经代理）：点击启动，Option+点击检查更新")
    end, { "-z", PROXY_HOST, tostring(PROXY_PORT) })
    checkTask:start()
end

local PROXY_URL = "http://" .. PROXY_HOST .. ":" .. PROXY_PORT
local LATEST_URL = "https://api.anthropic.com/api/desktop/darwin/universal/dmg/latest/redirect"

local function checkUpdate()
    hs.task.new("/usr/bin/curl", function(exitCode, stdout)
        local url = stdout:gsub("%s+$", "")
        local latest = url:match("/universal/([^/]+)/")
        if exitCode ~= 0 or not latest then
            hs.alert.show("检查更新失败")
            return
        end
        local current = hs.application.infoForBundleID(CLAUDE_BUNDLE_ID).CFBundleShortVersionString
        if latest == current then
            hs.alert.show("Claude 已是最新版 " .. current)
            return
        end
        local button = hs.dialog.blockAlert("Claude 有新版本", current .. " -> " .. latest, "下载", "取消")
        if button ~= "下载" then return end
        local dmg = os.getenv("HOME") .. "/Downloads/Claude-" .. latest .. ".dmg"
        hs.alert.show("开始下载，完成后自动打开")
        hs.task.new("/usr/bin/curl", function(code)
            if code == 0 then hs.execute("/usr/bin/open " .. dmg) else hs.alert.show("下载失败") end
        end, { "-sL", "-x", PROXY_URL, "-o", dmg, url }):start()
    end, { "-s", "-x", PROXY_URL, "-m", "15", "-o", "/dev/null", "-w", "%{redirect_url}", LATEST_URL }):start()
end

claudeProxyMenubar:setClickCallback(function(mods)
    if proxyDown then
        hs.alert.show("代理未运行（" .. PROXY_HOST .. ":" .. PROXY_PORT .. " 未监听），请先启动代理客户端")
        return
    end
    if mods and mods.alt then
        checkUpdate()
        return
    end
    local app = hs.application.get(CLAUDE_BUNDLE_ID)
    if app then
        app:activate()
        return
    end
    hs.task.new("/usr/bin/open", nil, {
        "-a", "Claude", "--args", "--proxy-server=" .. PROXY_URL,
    }):start()
end)

claudeProxyTimer = claudeProxyTimer or hs.timer.doEvery(5, refreshState)
refreshState()
