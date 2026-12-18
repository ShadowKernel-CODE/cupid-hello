local player = {
    x = 400, y = 300, radius = 14, speed = 260, dashSpeed = 840,
    dashTime = 0, graceTime = 0, dashCooldown = 0, baseCooldown = 0.65,
    magnetRadius = 115, shield = 0, dirX = 1, dirY = 0,
    charge = 0, charging = false, maxCharge = 0.75
}

local enemies, bullets, coins, powerups, sparks, rings, ghosts, popups, telegraphs = {}, {}, {}, {}, {}, {}, {}, {}, {}
local boss = nil
local nextBossScore = 50
local ally, allySpawnTimer, allyTextTimer = nil, 15, 0
local score, highScore, coinCount, combo, comboTimer = 0, 0, 0, 1, 0
local shake, hitstop, spawnTimer, upgradeLevel, activeSfx = 0, 0, 1.4, 0, 0
local overdriveTimer, slowMoTimer, doubleCoinTimer = 0, 0, 0
local state = "title" -- "title", "play", "pause", "gameover"
local costs = { shield = 5, upgrade = 8, nova = 6, emp = 7 }
local shopRects = {}
local sfx = {}

local function loadSave()
    if love.filesystem.getInfo("pulsedash_save.txt") then
        local data = love.filesystem.read("pulsedash_save.txt")
        highScore = tonumber(data) or 0
    end
end

local function writeSave()
    love.filesystem.write("pulsedash_save.txt", tostring(highScore))
end

local function makeSound(duration, waveFn)
    local rate = 44100
    local samples = math.floor(rate * duration)
    local data = love.sound.newSoundData(samples, rate, 16, 1)
    for i = 0, samples - 1 do
        local t, p = i / rate, i / samples
        data:setSample(i, math.max(-1, math.min(1, waveFn(t, p))))
    end
    return love.audio.newSource(data, "static")
end

local function initAudio()
    sfx.dash = makeSound(0.14, function(t, p) return math.sin(2 * math.pi * (440 - p * 310) * t) * (1 - p) * 0.35 end)
    sfx.kill = makeSound(0.18, function(t, p) return ((math.random() * 2 - 1) * 0.4 + math.sin(2 * math.pi * (190 - p * 130) * t) * 0.6) * (1 - p) * 0.5 end)
    sfx.coin = makeSound(0.15, function(t, p) return math.sin(2 * math.pi * (p < 0.4 and 987 or 1318) * t) * (1 - p) * 0.32 end)
    sfx.powerup = makeSound(0.25, function(t, p) return math.sin(2 * math.pi * (520 + p * 660) * t) * (1 - p) * 0.4 end)
    sfx.buy = makeSound(0.22, function(t, p) return math.sin(2 * math.pi * (p < 0.5 and 523 or 784) * t) * (1 - p) * 0.4 end)
    sfx.shieldBreak = makeSound(0.28, function(t, p) return math.sin(2 * math.pi * (600 - p * 480) * t) * (1 - p) * 0.5 end)
    sfx.bossHit = makeSound(0.24, function(t, p) return ((math.random() * 2 - 1) * 0.5 + math.sin(2 * math.pi * (120 - p * 70) * t) * 0.7) * (1 - p) * 0.6 end)
    sfx.ally = makeSound(0.3, function(t, p) return math.sin(2 * math.pi * (440 + p * 440) * t) * (1 - p) * 0.35 end)
    sfx.die = makeSound(0.45, function(t, p) return ((math.random() * 2 - 1) * 0.7 + math.sin(2 * math.pi * (90 - p * 60) * t) * 0.5) * (1 - p) * 0.6 end)
end

local function playSfx(sound, pitch)
    if not sound or activeSfx >= 12 then return end
    local ok, clone = pcall(function() return sound:clone() end)
    if not ok or not clone then return end
    activeSfx = activeSfx + 1
    clone:setPitch(pitch or 1)
    clone:play()
    if activeSfx > 8 then activeSfx = activeSfx - 1 end
end

local function distSq(x1, y1, x2, y2)
    local dx, dy = x2 - x1, y2 - y1
    return dx * dx + dy * dy
end

local function addScore(pts)
    score = score + pts
    if score > highScore then
        highScore = score
        writeSave()
    end
end

local function spawnBurst(x, y, color, count)
    for _ = 1, count do
        local a, spd = math.random() * math.pi * 2, math.random(70, 300)
        table.insert(sparks, { x = x, y = y, vx = math.cos(a) * spd, vy = math.sin(a) * spd, life = math.random() * 0.35 + 0.15, color = color })
    end
end

local function spawnRing(x, y, maxRadius, color)
    table.insert(rings, { x = x, y = y, radius = 10, maxRadius = maxRadius, color = color, alpha = 0.9 })
end

local function spawnPopup(x, y, text, color)
    table.insert(popups, { x = x, y = y, text = text, color = color or {1, 1, 1}, life = 0.85 })
end

local function spawnCoin(x, y)
    local a, spd = math.random() * math.pi * 2, math.random(45, 115)
    table.insert(coins, { x = x, y = y, vx = math.cos(a) * spd, vy = math.sin(a) * spd, radius = 7, bob = math.random() * 6 })
end

local function maybeSpawnPowerup(x, y)
    if math.random() > 0.15 then return end
    local kinds = { "overdrive", "slowmo", "double" }
    local kind = kinds[math.random(1, #kinds)]
    table.insert(powerups, { x = x, y = y, kind = kind, radius = 10, life = 9, pulse = 0 })
end

local function spawnBoss()
    local w, _ = love.graphics.getDimensions()
    local tier = math.floor(nextBossScore / 50)
    local maxHp = 5 + tier * 2
    boss = {
        x = w / 2, y = -45, targetY = 115,
        radius = 32, hp = maxHp, maxHp = maxHp,
        speed = 95 + tier * 10, dir = 1,
        fireTimer = 1.6, hitCooldown = 0, angle = 0, enraged = false
    }
    nextBossScore = nextBossScore + 50
    shake = 12
    playSfx(sfx.ally, 0.65)
    spawnRing(w / 2, 115, 180, {1, 0.25, 0.35})
    spawnPopup(w / 2 - 45, 145, "BOSS INCOMING!", {1, 0.3, 0.4})
end

local function damageBoss(amount, radiusBonus)
    if not boss or boss.hitCooldown > 0 then return false end
    boss.hp = boss.hp - (amount or 1)
    boss.hitCooldown = 0.35
    hitstop = 0.035
    shake = 13 + (radiusBonus or 0)
    playSfx(sfx.bossHit, 1)
    spawnBurst(boss.x, boss.y, {1, 0.3, 0.45}, 24)
    spawnPopup(boss.x, boss.y - 25, "-" .. (amount or 1) .. " HP", {1, 0.4, 0.4})
    if boss.hp <= 0 then
        addScore(20)
        for _ = 1, 8 do spawnCoin(boss.x, boss.y) end
        spawnRing(boss.x, boss.y, 220, {1, 0.85, 0.2})
        spawnPopup(boss.x - 35, boss.y, "BOSS DEFEATED +20!", {1, 0.9, 0.3})
        bullets = {}
        boss = nil
        return true
    end
    return false
end

local function destroyEnemy(index, byAlly)
    local e = enemies[index]
    local basePts = (e.kind == "charger" and 2) or (e.kind == "orbiter" and 3) or (e.kind == "splitter" and 3) or 1
    local pts = basePts * combo
    addScore(pts)

    combo = math.min(12, combo + 1)
    comboTimer = 2.8
    shake = byAlly and 5 or 9

    if not byAlly then
        hitstop = 0.024
        player.dashCooldown = math.min(player.dashCooldown, 0.07)
    end

    playSfx(sfx.kill, 0.9 + (combo * 0.06))

    local burstColor = {1, 0.35, 0.45}
    if e.kind == "charger" then burstColor = {0.85, 0.35, 1}
    elseif e.kind == "splitter" then burstColor = {0.2, 0.95, 0.75}
    elseif e.kind == "orbiter" then burstColor = {1, 0.65, 0.15}
    elseif e.kind == "mini" then burstColor = {0.4, 1, 0.85} end

    spawnBurst(e.x, e.y, burstColor, 18)
    spawnPopup(e.x, e.y - 10, "+" .. pts, {0.4, 1, 0.9})

    if e.kind == "splitter" then
        for side = -1, 1, 2 do
            local ang = math.atan2(e.y - player.y, e.x - player.x) + (side * 1.1)
            table.insert(enemies, {
                kind = "mini", x = e.x + math.cos(ang) * 14, y = e.y + math.sin(ang) * 14,
                radius = 8, speed = 195 + (score * 0.45)
            })
        end
    end

    local drops = (e.kind == "charger" or e.kind == "splitter" or e.kind == "orbiter") and 2 or 1
    for _ = 1, drops do spawnCoin(e.x, e.y) end
    maybeSpawnPowerup(e.x, e.y)
    table.remove(enemies, index)
end

local function spawnEnemy()
    local w, h = love.graphics.getDimensions()
    local side = math.random(1, 4)
    local x, y = 0, 0
    if side == 1 then x, y = math.random(0, w), -20
    elseif side == 2 then x, y = w + 20, math.random(0, h)
    elseif side == 3 then x, y = math.random(0, w), h + 20
    else x, y = -20, math.random(0, h) end

    local roll = math.random()
    if score >= 35 and roll < 0.18 then
        local orbitAngle = math.atan2(y - h / 2, x - w / 2)
        table.insert(enemies, {
            kind = "orbiter", x = x, y = y, radius = 14,
            orbitAngle = orbitAngle, orbitRadius = math.random(140, 230),
            orbitSpeed = (math.random() < 0.5 and -1 or 1) * 1.35,
            fireTimer = 1.9, telegraph = 0
        })
    elseif score >= 25 and roll < 0.36 then
        table.insert(enemies, { kind = "splitter", x = x, y = y, radius = 16, speed = 85 + (score * 0.28), spin = 0 })
    elseif score >= 10 and roll < 0.58 then
        table.insert(enemies, { kind = "charger", x = x, y = y, radius = 13, speed = 110, state = "stalk", timer = math.random() * 1.1 + 0.8, angle = 0 })
    else
        table.insert(enemies, { kind = "chaser", x = x, y = y, radius = 12, speed = math.random(105, 155) + (score * 0.7) })
    end
end

local function spawnAlly()
    ally = { x = player.x + 30, y = player.y, radius = 11, speed = 350, life = 30 }
    allyTextTimer = 3
    playSfx(sfx.ally, 1)
    spawnBurst(ally.x, ally.y, {0.2, 0.6, 1}, 22)
    spawnRing(ally.x, ally.y, 70, {0.2, 0.6, 1})
end

local function isCtrlDown()
    return love.keyboard.isDown("lctrl", "rctrl")
end

local function triggerDash(chargeRatio)
    if player.dashCooldown > 0 then return end
    chargeRatio = math.max(0, math.min(1, chargeRatio or 0))
    local isSlam = chargeRatio > 0

    player.dashTime = 0.16 + chargeRatio * 0.08
    player.graceTime = 0.24 + chargeRatio * 0.12
    player.dashCooldown = (overdriveTimer > 0) and 0.08 or player.baseCooldown
    shake = 4 + chargeRatio * 7
    playSfx(sfx.dash, 0.95 + chargeRatio * 0.25)
    spawnBurst(player.x, player.y, {0.4, 0.9, 1}, 10 + math.floor(chargeRatio * 12))

    if isSlam then
        local slamRadius = 95 + chargeRatio * 95
        spawnRing(player.x, player.y, slamRadius, {0.35, 1, 0.95})
        spawnPopup(player.x, player.y - 24, "PULSE SLAM!", {0.35, 1, 0.95})

        local hits = 0
        for i = #enemies, 1, -1 do
            if distSq(player.x, player.y, enemies[i].x, enemies[i].y) <= slamRadius * slamRadius then
                destroyEnemy(i, false)
                hits = hits + 1
            end
        end

        for i = #bullets, 1, -1 do
            local b = bullets[i]
            local br = slamRadius + b.radius
            if distSq(player.x, player.y, b.x, b.y) <= br * br then
                spawnBurst(b.x, b.y, {0.4, 1, 1}, 5)
                table.remove(bullets, i)
            end
        end

        if boss then
            local bossR = slamRadius + boss.radius
            if distSq(player.x, player.y, boss.x, boss.y) <= bossR * bossR then
                local dmg = (chargeRatio >= 0.75) and 2 or 1
                damageBoss(dmg, 4)
                hits = hits + 1
            end
        end

        if hits >= 2 then
            addScore(hits * 2)
            spawnPopup(player.x, player.y - 42, "MULTI x" .. hits .. "!", {1, 0.85, 0.2})
        end
    end
end

local function triggerNova()
    coinCount = coinCount - costs.nova
    costs.nova = costs.nova + 2
    shake, hitstop = 14, 0.03
    playSfx(sfx.buy, 1.2)
    spawnRing(player.x, player.y, 240, {1, 0.85, 0.2})
    spawnPopup(player.x, player.y - 22, "NOVA BLAST!", {1, 0.9, 0.3})
    bullets = {}
    for i = #enemies, 1, -1 do
        if distSq(player.x, player.y, enemies[i].x, enemies[i].y) <= 240 * 240 then
            destroyEnemy(i, false)
        end
    end
    if boss and distSq(player.x, player.y, boss.x, boss.y) <= (240 + boss.radius) ^ 2 then
        damageBoss(2, 6)
    end
end

local function triggerEmp()
    coinCount = coinCount - costs.emp
    costs.emp = costs.emp + 3
    slowMoTimer = math.max(slowMoTimer, 4.5)
    bullets = {}
    shake = 10
    playSfx(sfx.powerup, 0.85)
    spawnRing(player.x, player.y, 260, {0.75, 0.45, 1})
    spawnPopup(player.x, player.y - 22, "EMP CLEAR!", {0.75, 0.45, 1})
end

local function buyUpgrade(slot)
    if slot == 1 and coinCount >= costs.shield and player.shield < 2 then
        coinCount = coinCount - costs.shield
        player.shield = player.shield + 1
        costs.shield = costs.shield + 3
        playSfx(sfx.buy, 1)
        spawnRing(player.x, player.y, 45, {0.3, 0.85, 1})
        spawnPopup(player.x, player.y - 20, "+1 SHIELD", {0.3, 0.9, 1})
    elseif slot == 2 and coinCount >= costs.upgrade and upgradeLevel < 4 then
        coinCount = coinCount - costs.upgrade
        upgradeLevel = upgradeLevel + 1
        costs.upgrade = costs.upgrade + 5
        player.baseCooldown = math.max(0.32, player.baseCooldown - 0.08)
        player.magnetRadius = player.magnetRadius + 45
        playSfx(sfx.buy, 1.1)
        spawnRing(player.x, player.y, 55, {0.4, 1, 0.6})
        spawnPopup(player.x, player.y - 20, "DASH & MAGNET UP!", {0.4, 1, 0.6})
    elseif slot == 3 and coinCount >= costs.nova then
        triggerNova()
    elseif slot == 4 and coinCount >= costs.emp then
        triggerEmp()
    end
end

local function damagePlayer(sourceIndex)
    if player.shield > 0 then
        player.shield = player.shield - 1
        player.graceTime = 0.55
        shake = 12
        playSfx(sfx.shieldBreak, 1)
        spawnRing(player.x, player.y, 120, {0.3, 0.85, 1})
        spawnPopup(player.x, player.y - 18, "SHIELD SAVED!", {0.3, 0.9, 1})
        if sourceIndex then destroyEnemy(sourceIndex, false) end
    else
        state, shake = "gameover", 16
        playSfx(sfx.die, 1)
        spawnBurst(player.x, player.y, {1, 1, 1}, 35)
    end
end

local function resetGame()
    local w, h = love.graphics.getDimensions()
    player.x, player.y = w / 2, h / 2
    player.dirX, player.dirY = 1, 0
    player.dashTime, player.graceTime, player.dashCooldown = 0, 0, 0
    player.charge, player.charging = 0, false
    player.baseCooldown, player.magnetRadius, player.shield = 0.65, 115, 0
    enemies, bullets, coins, powerups, sparks, rings, ghosts, popups, telegraphs = {}, {}, {}, {}, {}, {}, {}, {}, {}
    boss, nextBossScore = nil, 50
    ally, allySpawnTimer, allyTextTimer = nil, 15, 0
    score, coinCount, combo, comboTimer = 0, 0, 1, 0
    shake, hitstop, spawnTimer, upgradeLevel = 0, 0, 1.4, 0
    overdriveTimer, slowMoTimer, doubleCoinTimer = 0, 0, 0
    costs = { shield = 5, upgrade = 8, nova = 6, emp = 7 }
    state = "play"
end

local function pointInRect(x, y, r)
    return r and x >= r.x and x <= r.x + r.w and y >= r.y and y <= r.y + r.h
end

function love.load()
    love.window.setTitle("Pulse Dash")
    math.randomseed(os.time())
    loadSave()
    initAudio()
    local w, h = love.graphics.getDimensions()
    player.x, player.y = w / 2, h / 2
end

function love.mousepressed(x, y, button)
    if button ~= 1 then return end
    if state == "title" or state == "gameover" then
        resetGame()
        return
    end
    if state == "play" then
        for slot = 1, 4 do
            if pointInRect(x, y, shopRects[slot]) then
                buyUpgrade(slot)
                return
            end
        end
    end
end

function love.keypressed(key)
    if state == "title" then
        if key == "space" or key == "return" then resetGame() end
        return
    elseif state == "gameover" then
        if key == "r" or key == "space" then resetGame() end
        return
    elseif key == "escape" or key == "p" then
        state = (state == "play") and "pause" or "play"
        return
    end

    if state ~= "play" then return end

    if key == "space" and player.dashCooldown <= 0 then
        if isCtrlDown() then
            player.charging = true
            player.charge = 0.25
        else
            triggerDash(0)
        end
    elseif key == "1" then buyUpgrade(1)
    elseif key == "2" then buyUpgrade(2)
    elseif key == "3" then buyUpgrade(3)
    elseif key == "4" then buyUpgrade(4)
    end
end

function love.keyreleased(key)
    if key == "space" and state == "play" and player.charging then
        local ratio = math.max(0.35, player.charge / player.maxCharge)
        player.charging = false
        player.charge = 0
        triggerDash(ratio)
    elseif (key == "lctrl" or key == "rctrl") and state == "play" and player.charging then
        local ratio = math.max(0.35, player.charge / player.maxCharge)
        player.charging = false
        player.charge = 0
        triggerDash(ratio)
    end
end

function love.update(dt)
    if state ~= "play" then return end

    if shake > 0 then shake = math.max(0, shake - dt * 26) end
    if allyTextTimer > 0 then allyTextTimer = math.max(0, allyTextTimer - dt) end
    if overdriveTimer > 0 then overdriveTimer = math.max(0, overdriveTimer - dt) end
    if slowMoTimer > 0 then slowMoTimer = math.max(0, slowMoTimer - dt) end
    if doubleCoinTimer > 0 then doubleCoinTimer = math.max(0, doubleCoinTimer - dt) end
    if hitstop > 0 then hitstop = hitstop - dt; return end

    local enemyDt = (slowMoTimer > 0) and (dt * 0.45) or dt

    for i = #sparks, 1, -1 do
        local s = sparks[i]
        s.x, s.y, s.life = s.x + s.vx * dt, s.y + s.vy * dt, s.life - dt
        if s.life <= 0 then table.remove(sparks, i) end
    end
    for i = #rings, 1, -1 do
        local r = rings[i]
        r.radius = r.radius + (r.maxRadius - r.radius) * 10 * dt
        r.alpha = r.alpha - dt * 2.4
        if r.alpha <= 0 then table.remove(rings, i) end
    end
    for i = #ghosts, 1, -1 do
        ghosts[i].alpha = ghosts[i].alpha - dt * 4.5
        if ghosts[i].alpha <= 0 then table.remove(ghosts, i) end
    end
    for i = #popups, 1, -1 do
        local p = popups[i]
        p.y, p.life = p.y - 36 * dt, p.life - dt
        if p.life <= 0 then table.remove(popups, i) end
    end
    for i = #telegraphs, 1, -1 do
        telegraphs[i].life = telegraphs[i].life - dt
        if telegraphs[i].life <= 0 then table.remove(telegraphs, i) end
    end

    if comboTimer > 0 then
        comboTimer = comboTimer - dt
        if comboTimer <= 0 then combo = 1 end
    end

    -- Keyboard Movement & Facing
    local ix, iy = 0, 0
    if love.keyboard.isDown("w", "up") then iy = iy - 1 end
    if love.keyboard.isDown("s", "down") then iy = iy + 1 end
    if love.keyboard.isDown("a", "left") then ix = ix - 1 end
    if love.keyboard.isDown("d", "right") then ix = ix + 1 end

    local moveX, moveY = 0, 0
    if ix ~= 0 or iy ~= 0 then
        local len = math.sqrt(ix * ix + iy * iy)
        moveX, moveY = ix / len, iy / len
        if player.dashTime <= 0 then
            player.dirX, player.dirY = moveX, moveY
        end
    end

    if player.dashCooldown > 0 then player.dashCooldown = player.dashCooldown - dt end
    if player.graceTime > 0 then player.graceTime = player.graceTime - dt end
    if player.charging then
        player.charge = math.min(player.maxCharge, player.charge + dt)
    end

    local w, h = love.graphics.getDimensions()
    local speedMult = player.charging and 0.55 or 1
    if player.dashTime > 0 then
        player.dashTime = player.dashTime - dt
        player.x = player.x + player.dirX * player.dashSpeed * dt
        player.y = player.y + player.dirY * player.dashSpeed * dt
        table.insert(ghosts, { x = player.x, y = player.y, alpha = 0.6 })
    elseif moveX ~= 0 or moveY ~= 0 then
        player.x = player.x + moveX * player.speed * speedMult * dt
        player.y = player.y + moveY * player.speed * speedMult * dt
    end

    player.x = math.max(player.radius, math.min(w - player.radius, player.x))
    player.y = math.max(player.radius, math.min(h - player.radius, player.y))

    -- Coins
    local magSq = player.magnetRadius * player.magnetRadius
    for i = #coins, 1, -1 do
        local c = coins[i]
        c.bob = c.bob + dt * 6
        c.x, c.y = c.x + c.vx * dt, c.y + c.vy * dt
        c.vx, c.vy = c.vx * 0.92, c.vy * 0.92
        local dSq = distSq(player.x, player.y, c.x, c.y)
        if dSq < magSq then
            local ang = math.atan2(player.y - c.y, player.x - c.x)
            c.x, c.y = c.x + math.cos(ang) * 370 * dt, c.y + math.sin(ang) * 370 * dt
        end
        local hitR = player.radius + c.radius + 4
        if dSq < hitR * hitR then
            local gain = (doubleCoinTimer > 0) and 2 or 1
            coinCount = coinCount + gain
            playSfx(sfx.coin, doubleCoinTimer > 0 and 1.25 or 1)
            spawnPopup(c.x, c.y - 8, "+" .. gain, {1, 0.85, 0.2})
            table.remove(coins, i)
        end
    end

    -- Power-up Orbs
    for i = #powerups, 1, -1 do
        local p = powerups[i]
        p.life = p.life - dt
        p.pulse = p.pulse + dt * 6
        local hitR = player.radius + p.radius + 4
        if distSq(player.x, player.y, p.x, p.y) < hitR * hitR then
            playSfx(sfx.powerup, 1)
            if p.kind == "overdrive" then
                overdriveTimer = 5
                player.dashCooldown = 0
                spawnRing(p.x, p.y, 75, {0.3, 0.95, 1})
                spawnPopup(p.x, p.y - 14, "OVERDRIVE! (5s)", {0.3, 0.95, 1})
            elseif p.kind == "slowmo" then
                slowMoTimer = 5
                spawnRing(p.x, p.y, 75, {0.75, 0.45, 1})
                spawnPopup(p.x, p.y - 14, "CHRONO SLOW! (5s)", {0.75, 0.45, 1})
            elseif p.kind == "double" then
                doubleCoinTimer = 8
                spawnRing(p.x, p.y, 75, {1, 0.85, 0.2})
                spawnPopup(p.x, p.y - 14, "2X COINS! (8s)", {1, 0.85, 0.2})
            end
            table.remove(powerups, i)
        elseif p.life <= 0 then
            table.remove(powerups, i)
        end
    end

    -- Ally
    if not ally then
        allySpawnTimer = allySpawnTimer - dt
        if allySpawnTimer <= 0 then spawnAlly() end
    else
        ally.life = ally.life - dt
        if ally.life <= 0 then
            spawnBurst(ally.x, ally.y, {0.2, 0.6, 1}, 16)
            ally, allySpawnTimer = nil, 25
        else
            local target, bestDistSq = nil, math.huge
            for _, e in ipairs(enemies) do
                local dSq = distSq(ally.x, ally.y, e.x, e.y)
                if dSq < bestDistSq then bestDistSq, target = dSq, e end
            end
            if target then
                local ang = math.atan2(target.y - ally.y, target.x - ally.x)
                ally.x, ally.y = ally.x + math.cos(ang) * ally.speed * dt, ally.y + math.sin(ang) * ally.speed * dt
            elseif distSq(ally.x, ally.y, player.x, player.y) > 55 * 55 then
                local ang = math.atan2(player.y - ally.y, player.x - ally.x)
                ally.x, ally.y = ally.x + math.cos(ang) * 230 * dt, ally.y + math.sin(ang) * 230 * dt
            end
            for i = #enemies, 1, -1 do
                local hitR = ally.radius + enemies[i].radius
                if distSq(ally.x, ally.y, enemies[i].x, enemies[i].y) < hitR * hitR then
                    destroyEnemy(i, true)
                end
            end
        end
    end

    -- Boss Spawn & AI
    if not boss and score >= nextBossScore then
        spawnBoss()
    end

    if boss then
        local wasEnraged = boss.enraged
        boss.enraged = boss.hp <= math.ceil(boss.maxHp * 0.5)
        if boss.enraged and not wasEnraged then
            spawnRing(boss.x, boss.y, 190, {1, 0.45, 0.15})
            spawnPopup(boss.x - 40, boss.y - 40, "WARDEN ENRAGED!", {1, 0.5, 0.2})
        end

        local spdMult = boss.enraged and 1.45 or 1
        boss.angle = boss.angle + enemyDt * (boss.enraged and 2.5 or 1.4)
        if boss.hitCooldown > 0 then boss.hitCooldown = boss.hitCooldown - dt end
        if boss.y < boss.targetY then
            boss.y = boss.y + 80 * dt
        else
            boss.x = boss.x + boss.dir * boss.speed * spdMult * enemyDt
            if boss.x > w - 70 then boss.dir = -1 elseif boss.x < 70 then boss.dir = 1 end
        end

        boss.fireTimer = boss.fireTimer - enemyDt
        if boss.fireTimer <= 0 then
            boss.fireTimer = boss.enraged and 1.35 or 2.1
            local count = boss.enraged and 14 or 10
            for k = 1, count do
                local a = boss.angle + (k / count) * math.pi * 2
                table.insert(bullets, { x = boss.x, y = boss.y, vx = math.cos(a) * 195, vy = math.sin(a) * 195, radius = 6 })
            end
            if boss.enraged then
                local aimA = math.atan2(player.y - boss.y, player.x - boss.x)
                table.insert(bullets, { x = boss.x, y = boss.y, vx = math.cos(aimA) * 260, vy = math.sin(aimA) * 260, radius = 7 })
            end
        end

        local hitR = player.radius + boss.radius
        if distSq(player.x, player.y, boss.x, boss.y) < hitR * hitR then
            if player.graceTime > 0 and boss.hitCooldown <= 0 then
                player.dashCooldown = 0.08
                damageBoss(1, 0)
            elseif boss.hitCooldown <= 0 and player.graceTime <= 0 then
                damagePlayer(nil)
            end
        end
    end

    -- Boss Projectiles
    for i = #bullets, 1, -1 do
        local b = bullets[i]
        b.x, b.y = b.x + b.vx * enemyDt, b.y + b.vy * enemyDt
        local hitR = player.radius + b.radius - 2
        if distSq(player.x, player.y, b.x, b.y) < hitR * hitR then
            if player.graceTime > 0 then
                spawnBurst(b.x, b.y, {0.4, 1, 1}, 6)
                table.remove(bullets, i)
            else
                table.remove(bullets, i)
                damagePlayer(nil)
            end
        elseif b.x < -30 or b.x > w + 30 or b.y < -30 or b.y > h + 30 then
            table.remove(bullets, i)
        end
    end

    -- Regular Enemy Spawning
    local maxEnemies = boss and 4 or math.min(13, 6 + math.floor(score / 18))
    spawnTimer = spawnTimer - enemyDt
    if spawnTimer <= 0 then
        if #enemies < maxEnemies then spawnEnemy() end
        spawnTimer = math.max(1.0, 2.5 - (score * 0.015))
    end

    -- Enemy AI & Collisions
    for i = #enemies, 1, -1 do
        local e = enemies[i]
        if e.kind == "chaser" or e.kind == "mini" then
            local ang = math.atan2(player.y - e.y, player.x - e.x)
            e.x, e.y = e.x + math.cos(ang) * e.speed * enemyDt, e.y + math.sin(ang) * e.speed * enemyDt
        elseif e.kind == "splitter" then
            e.spin = e.spin + enemyDt * 2.5
            local ang = math.atan2(player.y - e.y, player.x - e.x)
            e.x, e.y = e.x + math.cos(ang) * e.speed * enemyDt, e.y + math.sin(ang) * e.speed * enemyDt
        elseif e.kind == "orbiter" then
            e.orbitAngle = e.orbitAngle + e.orbitSpeed * enemyDt
            local tx = player.x + math.cos(e.orbitAngle) * e.orbitRadius
            local ty = player.y + math.sin(e.orbitAngle) * e.orbitRadius
            e.x = e.x + (tx - e.x) * math.min(1, enemyDt * 2.2)
            e.y = e.y + (ty - e.y) * math.min(1, enemyDt * 2.2)
            e.fireTimer = e.fireTimer - enemyDt
            if e.fireTimer <= 0.45 and e.fireTimer > 0 then
                table.insert(telegraphs, { x1 = e.x, y1 = e.y, x2 = player.x, y2 = player.y, life = 0.05 })
            elseif e.fireTimer <= 0 then
                e.fireTimer = 2.4
                local ang = math.atan2(player.y - e.y, player.x - e.x)
                table.insert(bullets, { x = e.x, y = e.y, vx = math.cos(ang) * 230, vy = math.sin(ang) * 230, radius = 5 })
            end
        elseif e.kind == "charger" then
            e.timer = e.timer - enemyDt
            if e.state == "stalk" then
                e.angle = math.atan2(player.y - e.y, player.x - e.x)
                e.x, e.y = e.x + math.cos(e.angle) * e.speed * enemyDt, e.y + math.sin(e.angle) * e.speed * enemyDt
                if e.timer <= 0 then e.state, e.timer = "windup", 0.48 end
            elseif e.state == "windup" then
                if e.timer <= 0 then
                    e.angle = math.atan2(player.y - e.y, player.x - e.x)
                    e.state, e.timer = "lunge", 0.35
                end
            elseif e.state == "lunge" then
                e.x, e.y = e.x + math.cos(e.angle) * 490 * enemyDt, e.y + math.sin(e.angle) * 490 * enemyDt
                if e.timer <= 0 then e.state, e.timer = "stalk", 1.5 end
            end
        end

        local hitR = player.radius + e.radius
        if distSq(player.x, player.y, e.x, e.y) < hitR * hitR then
            if player.graceTime > 0 then
                destroyEnemy(i, false)
            else
                damagePlayer(i)
            end
        end
    end
end

function love.draw()
    love.graphics.clear(slowMoTimer > 0 and {0.1, 0.08, 0.16} or {0.09, 0.1, 0.13})
    local w, h = love.graphics.getDimensions()
    if shake > 0 and state == "play" then
        love.graphics.translate(math.random(-shake, shake), math.random(-shake, shake))
    end

    -- Arena Grid
    love.graphics.setColor(1, 1, 1, 0.03)
    for gx = 0, w, 60 do love.graphics.line(gx, 0, gx, h) end
    for gy = 0, h, 60 do love.graphics.line(0, gy, w, gy) end

    -- Telegraph Lines
    for _, t in ipairs(telegraphs) do
        love.graphics.setColor(1, 0.6, 0.2, 0.45)
        love.graphics.line(t.x1, t.y1, t.x2, t.y2)
    end

    -- Rings & Ghosts
    for _, r in ipairs(rings) do
        love.graphics.setColor(r.color[1], r.color[2], r.color[3], r.alpha)
        love.graphics.setLineWidth(2.5)
        love.graphics.circle("line", r.x, r.y, r.radius)
    end
    love.graphics.setLineWidth(1)

    for _, g in ipairs(ghosts) do
        love.graphics.setColor(0.3, 0.85, 1, g.alpha)
        love.graphics.circle("fill", g.x, g.y, player.radius)
    end

    -- Coins
    for _, c in ipairs(coins) do
        local ws = math.abs(math.cos(c.bob)) * 0.6 + 0.4
        love.graphics.setColor(1, 0.84, 0.15)
        love.graphics.ellipse("fill", c.x, c.y, c.radius * ws, c.radius)
        love.graphics.setColor(1, 0.96, 0.6)
        love.graphics.ellipse("line", c.x, c.y, c.radius * ws, c.radius)
    end

    -- Power-ups
    for _, p in ipairs(powerups) do
        local col = (p.kind == "overdrive" and {0.3, 0.95, 1}) or (p.kind == "slowmo" and {0.75, 0.45, 1}) or {1, 0.85, 0.2}
        local r = p.radius + math.sin(p.pulse) * 2
        love.graphics.setColor(col[1], col[2], col[3], 0.3)
        love.graphics.circle("fill", p.x, p.y, r + 5)
        love.graphics.setColor(col)
        love.graphics.circle("fill", p.x, p.y, r)
        love.graphics.setColor(1, 1, 1)
        love.graphics.circle("line", p.x, p.y, r)
    end

    -- Sparks
    for _, s in ipairs(sparks) do
        love.graphics.setColor(s.color[1], s.color[2], s.color[3], s.life * 2)
        love.graphics.circle("fill", s.x, s.y, 3)
    end

    -- Boss & Projectiles
    if boss then
        love.graphics.setColor(boss.hitCooldown > 0 and {1, 1, 1} or (boss.enraged and {1, 0.45, 0.15} or {1, 0.2, 0.35}))
        love.graphics.push()
        love.graphics.translate(boss.x, boss.y)
        love.graphics.rotate(boss.angle)
        love.graphics.circle("fill", 0, 0, boss.radius, 8)
        love.graphics.setColor(0.09, 0.1, 0.13)
        love.graphics.circle("fill", 0, 0, boss.radius * 0.45, 8)
        love.graphics.pop()
    end

    for _, b in ipairs(bullets) do
        love.graphics.setColor(1, 0.45, 0.25)
        love.graphics.circle("fill", b.x, b.y, b.radius)
        love.graphics.setColor(1, 0.9, 0.7)
        love.graphics.circle("line", b.x, b.y, b.radius)
    end

    -- Enemies
    for _, e in ipairs(enemies) do
        if e.kind == "chaser" or e.kind == "mini" then
            love.graphics.setColor(e.kind == "mini" and {0.35, 1, 0.8} or {1, 0.3, 0.4})
            love.graphics.circle("fill", e.x, e.y, e.radius)
        elseif e.kind == "orbiter" then
            love.graphics.setColor(1, 0.65, 0.15)
            love.graphics.polygon("fill", e.x, e.y - e.radius, e.x + e.radius, e.y, e.x, e.y + e.radius, e.x - e.radius, e.y)
        elseif e.kind == "splitter" then
            love.graphics.setColor(0.2, 0.95, 0.75)
            love.graphics.push()
            love.graphics.translate(e.x, e.y)
            love.graphics.rotate(e.spin)
            love.graphics.circle("fill", 0, 0, e.radius, 6)
            love.graphics.setColor(0.09, 0.1, 0.13)
            love.graphics.circle("fill", 0, 0, e.radius * 0.45, 6)
            love.graphics.pop()
        elseif e.kind == "charger" then
            love.graphics.setColor(e.state == "windup" and {1, 0.9, 1} or {0.8, 0.3, 1})
            love.graphics.push()
            love.graphics.translate(e.x, e.y)
            love.graphics.rotate(e.angle)
            love.graphics.polygon("fill", 16, 0, -11, -10, -11, 10)
            love.graphics.pop()
        end
    end

    -- Ally
    if ally and state ~= "gameover" then
        love.graphics.setColor(0.2, 0.6, 1, 0.25)
        love.graphics.circle("fill", ally.x, ally.y, ally.radius + 5)
        love.graphics.setColor(0.25, 0.7, 1)
        love.graphics.circle("fill", ally.x, ally.y, ally.radius)
        love.graphics.setColor(0.25, 0.7, 1, 0.8)
        love.graphics.rectangle("fill", ally.x - 14, ally.y + 16, (ally.life / 30) * 28, 3)
    end

    -- Player & Charge Ring
    if state ~= "gameover" then
        if player.charging then
            local ratio = player.charge / player.maxCharge
            love.graphics.setColor(0.35, 1, 0.95, 0.55)
            love.graphics.circle("line", player.x, player.y, 95 + ratio * 95)
        end

        love.graphics.setColor(0.4, 1, 1, 0.75)
        love.graphics.circle("fill", player.x + player.dirX * 22, player.y + player.dirY * 22, 3.5)

        for s = 1, player.shield do
            love.graphics.setColor(0.3, 0.85, 1, 0.65)
            love.graphics.circle("line", player.x, player.y, player.radius + 4 + (s * 3))
        end

        if player.dashTime > 0 or overdriveTimer > 0 then love.graphics.setColor(0.4, 1, 1)
        elseif player.dashCooldown > 0 then love.graphics.setColor(0.55, 0.65, 0.75)
        else love.graphics.setColor(1, 1, 1) end
        love.graphics.circle("fill", player.x, player.y, player.radius)
    end

    for _, p in ipairs(popups) do
        love.graphics.setColor(p.color[1], p.color[2], p.color[3], math.min(1, p.life * 2))
        love.graphics.print(p.text, p.x - 16, p.y)
    end

    -- HUD
    love.graphics.origin()
    love.graphics.setColor(1, 1, 1)
    love.graphics.print("Score: " .. score, 20, 20)
    love.graphics.setColor(0.7, 0.75, 0.85)
    love.graphics.print("Best: " .. highScore, 20, 42)
    love.graphics.setColor(1, 0.85, 0.2)
    love.graphics.print("Coins: " .. coinCount, 20, 64)

    if combo > 1 and state == "play" then
        love.graphics.setColor(0.4, 1, 0.9)
        love.graphics.print("Combo x" .. combo, 20, 90)
        love.graphics.rectangle("fill", 20, 110, (comboTimer / 2.8) * 80, 4)
    end

    -- Active Powerup Bars
    local buffY = 128
    if overdriveTimer > 0 then
        love.graphics.setColor(0.3, 0.95, 1)
        love.graphics.print("OVERDRIVE", 20, buffY)
        love.graphics.rectangle("fill", 20, buffY + 16, (overdriveTimer / 5) * 80, 3)
        buffY = buffY + 26
    end
    if slowMoTimer > 0 then
        love.graphics.setColor(0.75, 0.45, 1)
        love.graphics.print("CHRONO SLOW", 20, buffY)
        love.graphics.rectangle("fill", 20, buffY + 16, (slowMoTimer / 5) * 80, 3)
        buffY = buffY + 26
    end
    if doubleCoinTimer > 0 then
        love.graphics.setColor(1, 0.85, 0.2)
        love.graphics.print("2X COINS", 20, buffY)
        love.graphics.rectangle("fill", 20, buffY + 16, (doubleCoinTimer / 8) * 80, 3)
    end

    -- Boss Health Bar
    if boss then
        local bw = 260
        love.graphics.setColor(0.2, 0.2, 0.25)
        love.graphics.rectangle("fill", (w - bw) / 2, 20, bw, 12)
        love.graphics.setColor(boss.enraged and {1, 0.45, 0.15} or {1, 0.25, 0.35})
        love.graphics.rectangle("fill", (w - bw) / 2, 20, bw * (boss.hp / boss.maxHp), 12)
        love.graphics.setColor(1, 1, 1)
        love.graphics.printf(boss.enraged and "CORE WARDEN (ENRAGED)" or "CORE WARDEN", 0, 36, w, "center")
    end

    -- Shop HUD (clickable + hotkeys)
    if state == "play" then
        local shopX = w - 235
        love.graphics.setColor(1, 1, 1, 0.6)
        love.graphics.print("SHOP (Click or 1-4)", shopX, 20)
        local items = {
            { slot = 1, can = coinCount >= costs.shield and player.shield < 2, col = {0.3, 0.9, 1}, label = player.shield >= 2 and "[1] Shield (MAX)" or string.format("[1] Shield (%dc)", costs.shield) },
            { slot = 2, can = coinCount >= costs.upgrade and upgradeLevel < 4, col = {0.4, 1, 0.6}, label = upgradeLevel >= 4 and "[2] Dash/Mag (MAX)" or string.format("[2] Dash/Mag Lv%d (%dc)", upgradeLevel + 1, costs.upgrade) },
            { slot = 3, can = coinCount >= costs.nova, col = {1, 0.85, 0.2}, label = string.format("[3] Nova Blast (%dc)", costs.nova) },
            { slot = 4, can = coinCount >= costs.emp, col = {0.75, 0.45, 1}, label = string.format("[4] EMP Clear (%dc)", costs.emp) }
        }
        for idx, it in ipairs(items) do
            local y = 22 + idx * 20
            shopRects[it.slot] = { x = shopX - 4, y = y - 2, w = 225, h = 18 }
            love.graphics.setColor(it.can and it.col or {0.45, 0.48, 0.55})
            love.graphics.print(it.label, shopX, y)
        end
    end

    if allyTextTimer > 0 and state == "play" then
        love.graphics.setColor(0.3, 0.75, 1, math.min(1, allyTextTimer))
        love.graphics.printf("A Blue Ally joined to help you for 30s!", 0, 62, w, "center")
    end

    -- Overlays
    if state == "title" then
        love.graphics.setColor(0, 0, 0, 0.6)
        love.graphics.rectangle("fill", 0, 0, w, h)
        love.graphics.setColor(0.4, 1, 1)
        love.graphics.printf("PULSE DASH", 0, h / 2 - 65, w, "center")
        love.graphics.setColor(1, 1, 1)
        love.graphics.printf("WASD / Arrows: Move   |   SPACE: Dash   |   Hold CTRL+SPACE: Pulse Slam\n1-4 / Click Shop: Upgrades & EMP   |   ESC: Pause\n\nPress SPACE or Click to Start", 0, h / 2 - 20, w, "center")
    elseif state == "pause" then
        love.graphics.setColor(0, 0, 0, 0.6)
        love.graphics.rectangle("fill", 0, 0, w, h)
        love.graphics.setColor(1, 1, 1)
        love.graphics.printf("PAUSED\nPress ESC to Resume", 0, h / 2 - 20, w, "center")
    elseif state == "gameover" then
        love.graphics.setColor(0, 0, 0, 0.6)
        love.graphics.rectangle("fill", 0, 0, w, h)
        love.graphics.setColor(1, 1, 1)
        love.graphics.printf("GAME OVER  |  Score: " .. score .. "  |  Best: " .. highScore .. "\nPress R, SPACE, or Click to Restart", 0, h / 2 - 25, w, "center")
    end
end
