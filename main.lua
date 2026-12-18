local player = {
    x = 400, y = 300, radius = 14, speed = 265, dashSpeed = 880,
    dashTime = 0, graceTime = 0, dashCooldown = 0, baseCooldown = 0.62,
    magnetRadius = 120, shield = 0, dirX = 1, dirY = 0,
    orbs = 0, orbAngle = 0
}

local enemies, bullets, coins, powerups, sparks, rings, ghosts, popups, stars = {}, {}, {}, {}, {}, {}, {}, {}, {}
local boss = nil
local nextBossScore = 50
local ally, allySpawnTimer, allyTextTimer = nil, 15, 0
local score, highScore, coinCount, combo, comboTimer = 0, 0, 0, 1, 0
local streak, streakTimer = 0, 0
local shake, hitstop, flashAlpha, spawnTimer, upgradeLevel = 0, 0, 0, 1.3, 0
local overdriveTimer, slowMoTimer, doubleCoinTimer = 0, 0, 0
local state = "title" -- "title", "play", "pause", "gameover"
local costs = { shield = 5, upgrade = 8, nova = 6, orb = 10 }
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
    sfx.dash = makeSound(0.14, function(t, p) return math.sin(2 * math.pi * (460 - p * 320) * t) * (1 - p) * 0.35 end)
    sfx.kill = makeSound(0.18, function(t, p) return ((math.random() * 2 - 1) * 0.4 + math.sin(2 * math.pi * (200 - p * 140) * t) * 0.6) * (1 - p) * 0.5 end)
    sfx.parry = makeSound(0.16, function(t, p) return math.sin(2 * math.pi * (900 + p * 700) * t) * (1 - p) * 0.45 end)
    sfx.coin = makeSound(0.15, function(t, p) return math.sin(2 * math.pi * (p < 0.4 and 987 or 1318) * t) * (1 - p) * 0.32 end)
    sfx.powerup = makeSound(0.25, function(t, p) return math.sin(2 * math.pi * (520 + p * 660) * t) * (1 - p) * 0.4 end)
    sfx.buy = makeSound(0.22, function(t, p) return math.sin(2 * math.pi * (p < 0.5 and 523 or 784) * t) * (1 - p) * 0.4 end)
    sfx.shieldBreak = makeSound(0.28, function(t, p) return math.sin(2 * math.pi * (600 - p * 480) * t) * (1 - p) * 0.5 end)
    sfx.bossHit = makeSound(0.24, function(t, p) return ((math.random() * 2 - 1) * 0.5 + math.sin(2 * math.pi * (120 - p * 70) * t) * 0.7) * (1 - p) * 0.6 end)
    sfx.ally = makeSound(0.3, function(t, p) return math.sin(2 * math.pi * (440 + p * 440) * t) * (1 - p) * 0.35 end)
    sfx.die = makeSound(0.45, function(t, p) return ((math.random() * 2 - 1) * 0.7 + math.sin(2 * math.pi * (90 - p * 60) * t) * 0.5) * (1 - p) * 0.6 end)
end

local function playSfx(sound, pitch)
    local clone = sound:clone()
    clone:setPitch(pitch or 1)
    clone:play()
end

local function distSq(x1, y1, x2, y2)
    local dx, dy = x2 - x1, y2 - y1
    return dx * dx + dy * dy
end

local function initStars()
    local w, h = love.graphics.getDimensions()
    stars = {}
    for _ = 1, 55 do
        table.insert(stars, {
            x = math.random(0, w),
            y = math.random(0, h),
            spd = math.random(12, 42),
            size = math.random() * 1.8 + 0.6,
            alpha = math.random() * 0.35 + 0.1
        })
    end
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
        local a, spd = math.random() * math.pi * 2, math.random(70, 320)
        table.insert(sparks, {
            x = x, y = y,
            vx = math.cos(a) * spd, vy = math.sin(a) * spd,
            life = math.random() * 0.35 + 0.15,
            maxLife = 0.5,
            color = color
        })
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
        radius = 34, hp = maxHp, maxHp = maxHp,
        speed = 95 + tier * 12, dir = 1,
        fireTimer = 1.5, hitCooldown = 0, angle = 0, phase = 1
    }
    nextBossScore = nextBossScore + 55
    shake = 14
    flashAlpha = 0.35
    playSfx(sfx.ally, 0.65)
    spawnRing(w / 2, 115, 210, {1, 0.25, 0.35})
    spawnPopup(w / 2 - 50, 145, "CORE WARDEN ARRIVES!", {1, 0.3, 0.4})
end

local function destroyEnemy(index, byAlly)
    local e = enemies[index]
    local basePts = (e.kind == "charger" and 2) or (e.kind == "splitter" and 3) or (e.kind == "sniper" and 3) or 1
    local pts = basePts * combo
    addScore(pts)

    combo = math.min(12, combo + 1)
    comboTimer = 2.8
    shake = byAlly and 5 or 9

    if not byAlly then
        streak = streak + 1
        streakTimer = 1.6
        hitstop = 0.024
        player.dashCooldown = math.min(player.dashCooldown, 0.05)

        if streak == 2 then
            addScore(2)
            spawnPopup(e.x, e.y - 28, "DOUBLE! +2", {1, 0.9, 0.3})
        elseif streak == 3 then
            addScore(4)
            spawnPopup(e.x, e.y - 28, "TRIPLE! +4", {1, 0.65, 0.2})
        elseif streak >= 4 then
            addScore(6)
            spawnPopup(e.x, e.y - 28, "RAMPAGE! +6", {1, 0.3, 0.9})
        end
    end

    playSfx(sfx.kill, 0.88 + (combo * 0.06))

    local burstColor = {1, 0.35, 0.45}
    if e.kind == "charger" then burstColor = {0.85, 0.35, 1}
    elseif e.kind == "splitter" then burstColor = {0.2, 0.95, 0.75}
    elseif e.kind == "sniper" then burstColor = {1, 0.6, 0.15}
    elseif e.kind == "mini" then burstColor = {0.4, 1, 0.85} end

    spawnBurst(e.x, e.y, burstColor, 20)
    spawnPopup(e.x, e.y - 10, "+" .. pts, {0.4, 1, 0.9})

    if e.kind == "splitter" then
        for side = -1, 1, 2 do
            local ang = math.atan2(e.y - player.y, e.x - player.x) + (side * 1.1)
            table.insert(enemies, {
                kind = "mini", x = e.x + math.cos(ang) * 14, y = e.y + math.sin(ang) * 14,
                radius = 8, speed = 195 + (score * 0.42)
            })
        end
    end

    local drops = (e.kind == "charger" or e.kind == "splitter" or e.kind == "sniper") and 2 or 1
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
    if score >= 25 and roll < 0.18 then
        table.insert(enemies, { kind = "splitter", x = x, y = y, radius = 16, speed = 85 + (score * 0.25), spin = 0 })
    elseif score >= 15 and roll < 0.34 then
        table.insert(enemies, { kind = "sniper", x = x, y = y, radius = 13, speed = 75, state = "move", timer = 1.6, angle = 0 })
    elseif score >= 8 and roll < 0.54 then
        table.insert(enemies, { kind = "charger", x = x, y = y, radius = 13, speed = 112, state = "stalk", timer = math.random() * 1.1 + 0.8, angle = 0 })
    else
        table.insert(enemies, { kind = "chaser", x = x, y = y, radius = 12, speed = math.random(105, 155) + (score * 0.65) })
    end
end

local function spawnAlly()
    ally = { x = player.x + 30, y = player.y, radius = 11, speed = 360, life = 30 }
    allyTextTimer = 3
    playSfx(sfx.ally, 1)
    spawnBurst(ally.x, ally.y, {0.2, 0.6, 1}, 22)
    spawnRing(ally.x, ally.y, 70, {0.2, 0.6, 1})
end

local function triggerDash()
    if player.dashCooldown > 0 then return end
    player.dashTime = 0.16
    player.graceTime = 0.25
    player.dashCooldown = (overdriveTimer > 0) and 0.08 or player.baseCooldown
    shake = 4.5
    playSfx(sfx.dash, 0.95 + math.random() * 0.15)
    spawnBurst(player.x, player.y, {0.4, 0.9, 1}, 12)
end

local function triggerNova()
    coinCount = coinCount - costs.nova
    costs.nova = costs.nova + 2
    shake, hitstop, flashAlpha = 15, 0.03, 0.45
    playSfx(sfx.buy, 1.2)
    spawnRing(player.x, player.y, 260, {1, 0.85, 0.2})
    spawnPopup(player.x - 20, player.y - 24, "NOVA BLAST!", {1, 0.9, 0.3})
    bullets = {}
    for i = #enemies, 1, -1 do
        if distSq(player.x, player.y, enemies[i].x, enemies[i].y) <= 260 * 260 then
            destroyEnemy(i, false)
        end
    end
end

local function damagePlayer(sourceIndex)
    if player.shield > 0 then
        player.shield = player.shield - 1
        player.graceTime = 0.6
        shake = 12
        flashAlpha = 0.3
        playSfx(sfx.shieldBreak, 1)
        spawnRing(player.x, player.y, 130, {0.3, 0.85, 1})
        spawnPopup(player.x - 20, player.y - 20, "SHIELD SAVED!", {0.3, 0.9, 1})
        if sourceIndex then destroyEnemy(sourceIndex, false) end
    else
        state, shake, flashAlpha = "gameover", 18, 0.55
        playSfx(sfx.die, 1)
        spawnBurst(player.x, player.y, {1, 1, 1}, 40)
    end
end

local function resetGame()
    local w, h = love.graphics.getDimensions()
    player.x, player.y = w / 2, h / 2
    player.dashTime, player.graceTime, player.dashCooldown = 0, 0, 0
    player.baseCooldown, player.magnetRadius, player.shield, player.orbs = 0.62, 120, 0, 0
    enemies, bullets, coins, powerups, sparks, rings, ghosts, popups = {}, {}, {}, {}, {}, {}, {}, {}
    boss, nextBossScore = nil, 50
    ally, allySpawnTimer, allyTextTimer = nil, 15, 0
    score, coinCount, combo, comboTimer, streak, streakTimer = 0, 0, 1, 0, 0, 0
    shake, hitstop, flashAlpha, spawnTimer, upgradeLevel = 0, 0, 0, 1.3, 0
    overdriveTimer, slowMoTimer, doubleCoinTimer = 0, 0, 0
    costs = { shield = 5, upgrade = 8, nova = 6, orb = 10 }
    state = "play"
end

function love.load()
    love.window.setTitle("Pulse Dash — Overcharged")
    math.randomseed(os.time())
    loadSave()
    initAudio()
    initStars()
    local w, h = love.graphics.getDimensions()
    player.x, player.y = w / 2, h / 2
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

    if key == "space" then
        triggerDash()
    elseif key == "1" and coinCount >= costs.shield and player.shield < 2 then
        coinCount = coinCount - costs.shield
        player.shield = player.shield + 1
        costs.shield = costs.shield + 3
        playSfx(sfx.buy, 1)
        spawnRing(player.x, player.y, 45, {0.3, 0.85, 1})
        spawnPopup(player.x - 16, player.y - 20, "+1 SHIELD", {0.3, 0.9, 1})
    elseif key == "2" and coinCount >= costs.upgrade and upgradeLevel < 4 then
        coinCount = coinCount - costs.upgrade
        upgradeLevel = upgradeLevel + 1
        costs.upgrade = costs.upgrade + 5
        player.baseCooldown = math.max(0.28, player.baseCooldown - 0.08)
        player.magnetRadius = player.magnetRadius + 45
        playSfx(sfx.buy, 1.1)
        spawnRing(player.x, player.y, 55, {0.4, 1, 0.6})
        spawnPopup(player.x - 24, player.y - 20, "DASH & MAGNET UP!", {0.4, 1, 0.6})
    elseif key == "3" and coinCount >= costs.nova then
        triggerNova()
    elseif key == "4" and coinCount >= costs.orb and player.orbs < 3 then
        coinCount = coinCount - costs.orb
        player.orbs = player.orbs + 1
        costs.orb = costs.orb + 6
        playSfx(sfx.buy, 1.25)
        spawnRing(player.x, player.y, 60, {1, 0.45, 0.95})
        spawnPopup(player.x - 20, player.y - 20, "+1 BLADE ORB!", {1, 0.45, 0.95})
    end
end

function love.update(dt)
    local w, h = love.graphics.getDimensions()
    for _, st in ipairs(stars) do
        st.y = st.y + st.spd * (slowMoTimer > 0 and 0.4 or 1) * dt
        if st.y > h then st.y = -4; st.x = math.random(0, w) end
    end

    if flashAlpha > 0 then flashAlpha = math.max(0, flashAlpha - dt * 1.8) end
    if state ~= "play" then return end

    if shake > 0 then shake = math.max(0, shake - dt * 26) end
    if allyTextTimer > 0 then allyTextTimer = math.max(0, allyTextTimer - dt) end
    if overdriveTimer > 0 then overdriveTimer = math.max(0, overdriveTimer - dt) end
    if slowMoTimer > 0 then slowMoTimer = math.max(0, slowMoTimer - dt) end
    if doubleCoinTimer > 0 then doubleCoinTimer = math.max(0, doubleCoinTimer - dt) end
    if streakTimer > 0 then
        streakTimer = streakTimer - dt
        if streakTimer <= 0 then streak = 0 end
    end
    if hitstop > 0 then hitstop = hitstop - dt; return end

    local enemyDt = (slowMoTimer > 0) and (dt * 0.45) or dt

    for i = #sparks, 1, -1 do
        local s = sparks[i]
        s.x, s.y, s.life = s.x + s.vx * dt, s.y + s.vy * dt, s.life - dt
        s.vx, s.vy = s.vx * 0.96, s.vy * 0.96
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

    if comboTimer > 0 then
        comboTimer = comboTimer - dt
        if comboTimer <= 0 then combo = 1 end
    end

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

    if player.dashTime > 0 then
        player.dashTime = player.dashTime - dt
        player.x = player.x + player.dirX * player.dashSpeed * dt
        player.y = player.y + player.dirY * player.dashSpeed * dt
        table.insert(ghosts, { x = player.x, y = player.y, alpha = 0.65 })
    elseif moveX ~= 0 or moveY ~= 0 then
        player.x = player.x + moveX * player.speed * dt
        player.y = player.y + moveY * player.speed * dt
    end

    player.x = math.max(player.radius, math.min(w - player.radius, player.x))
    player.y = math.max(player.radius, math.min(h - player.radius, player.y))

    -- Orbiting Plasma Blades
    if player.orbs > 0 then
        player.orbAngle = player.orbAngle + dt * 3.8
        for o = 1, player.orbs do
            local ang = player.orbAngle + (o / player.orbs) * math.pi * 2
            local ox = player.x + math.cos(ang) * 48
            local oy = player.y + math.sin(ang) * 48
            for i = #enemies, 1, -1 do
                if distSq(ox, oy, enemies[i].x, enemies[i].y) < (enemies[i].radius + 9) ^ 2 then
                    destroyEnemy(i, false)
                end
            end
            for i = #bullets, 1, -1 do
                local b = bullets[i]
                if not b.friendly and distSq(ox, oy, b.x, b.y) < (b.radius + 9) ^ 2 then
                    spawnBurst(b.x, b.y, {1, 0.45, 0.95}, 6)
                    table.remove(bullets, i)
                end
            end
        end
    end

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
            c.x, c.y = c.x + math.cos(ang) * 390 * dt, c.y + math.sin(ang) * 390 * dt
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
                spawnPopup(p.x - 16, p.y - 14, "OVERDRIVE! (5s)", {0.3, 0.95, 1})
            elseif p.kind == "slowmo" then
                slowMoTimer = 5
                spawnRing(p.x, p.y, 75, {0.75, 0.45, 1})
                spawnPopup(p.x - 16, p.y - 14, "CHRONO SLOW! (5s)", {0.75, 0.45, 1})
            elseif p.kind == "double" then
                doubleCoinTimer = 8
                spawnRing(p.x, p.y, 75, {1, 0.85, 0.2})
                spawnPopup(p.x - 16, p.y - 14, "2X COINS! (8s)", {1, 0.85, 0.2})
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

    -- Boss Spawn & AI (Phase 2 below 50% HP)
    if not boss and score >= nextBossScore then
        spawnBoss()
    end

    if boss then
        if boss.hp <= boss.maxHp * 0.5 and boss.phase == 1 then
            boss.phase = 2
            boss.speed = boss.speed * 1.35
            flashAlpha = 0.35
            spawnPopup(boss.x - 28, boss.y - 36, "PHASE 2!", {1, 0.2, 0.5})
            spawnRing(boss.x, boss.y, 160, {1, 0.2, 0.5})
        end

        boss.angle = boss.angle + enemyDt * (boss.phase == 2 and 2.5 or 1.4)
        if boss.hitCooldown > 0 then boss.hitCooldown = boss.hitCooldown - dt end
        if boss.y < boss.targetY then
            boss.y = boss.y + 80 * dt
        else
            boss.x = boss.x + boss.dir * boss.speed * enemyDt
            if boss.x > w - 70 then boss.dir = -1 elseif boss.x < 70 then boss.dir = 1 end
        end

        boss.fireTimer = boss.fireTimer - enemyDt
        if boss.fireTimer <= 0 then
            boss.fireTimer = (boss.phase == 2) and 1.45 or 2.0
            local count = (boss.phase == 2) and 12 or 10
            for k = 1, count do
                local a = boss.angle + (k / count) * math.pi * 2
                local spd = (boss.phase == 2) and 215 or 185
                table.insert(bullets, { x = boss.x, y = boss.y, vx = math.cos(a) * spd, vy = math.sin(a) * spd, radius = 6, friendly = false })
            end
        end

        local hitR = player.radius + boss.radius
        if distSq(player.x, player.y, boss.x, boss.y) < hitR * hitR then
            if player.graceTime > 0 and boss.hitCooldown <= 0 then
                boss.hp = boss.hp - 1
                boss.hitCooldown = 0.35
                hitstop = 0.032
                shake = 13
                flashAlpha = 0.25
                player.dashCooldown = 0.08
                playSfx(sfx.bossHit, 1)
                spawnBurst(boss.x, boss.y, {1, 0.3, 0.45}, 24)
                spawnPopup(boss.x, boss.y - 25, "-1 HP", {1, 0.4, 0.4})
                if boss.hp <= 0 then
                    addScore(25)
                    for _ = 1, 9 do spawnCoin(boss.x, boss.y) end
                    spawnRing(boss.x, boss.y, 240, {1, 0.85, 0.2})
                    spawnPopup(boss.x - 45, boss.y, "WARDEN DEFEATED +25!", {1, 0.9, 0.3})
                    bullets = {}
                    boss = nil
                end
            elseif boss.hitCooldown <= 0 and player.graceTime <= 0 then
                damagePlayer(nil)
            end
        end
    end

    -- Projectiles (with Dash Parry / Reflect!)
    for i = #bullets, 1, -1 do
        local b = bullets[i]
        local bDt = b.friendly and dt or enemyDt
        b.x, b.y = b.x + b.vx * bDt, b.y + b.vy * bDt

        if b.friendly then
            if boss and distSq(b.x, b.y, boss.x, boss.y) < (boss.radius + b.radius) ^ 2 then
                boss.hp = boss.hp - 1
                boss.hitCooldown = 0.15
                playSfx(sfx.bossHit, 1.2)
                spawnBurst(b.x, b.y, {0.4, 1, 1}, 12)
                spawnPopup(boss.x, boss.y - 20, "PARRY -1!", {0.4, 1, 1})
                table.remove(bullets, i)
                if boss.hp <= 0 then
                    addScore(25)
                    for _ = 1, 9 do spawnCoin(boss.x, boss.y) end
                    spawnRing(boss.x, boss.y, 240, {1, 0.85, 0.2})
                    bullets = {}
                    boss = nil
                end
            else
                local hitEnemy = false
                for ei = #enemies, 1, -1 do
                    if distSq(b.x, b.y, enemies[ei].x, enemies[ei].y) < (enemies[ei].radius + b.radius) ^ 2 then
                        destroyEnemy(ei, false)
                        hitEnemy = true
                        break
                    end
                end
                if hitEnemy or b.x < -30 or b.x > w + 30 or b.y < -30 or b.y > h + 30 then
                    table.remove(bullets, i)
                end
            end
        else
            local hitR = player.radius + b.radius - 1
            if distSq(player.x, player.y, b.x, b.y) < hitR * hitR then
                if player.graceTime > 0 then
                    b.friendly = true
                    local ang = math.atan2(player.dirY, player.dirX)
                    b.vx, b.vy = math.cos(ang) * 460, math.sin(ang) * 460
                    playSfx(sfx.parry, 1)
                    spawnBurst(b.x, b.y, {0.4, 1, 1}, 10)
                    spawnPopup(player.x - 14, player.y - 18, "PARRY!", {0.4, 1, 1})
                else
                    table.remove(bullets, i)
                    damagePlayer(nil)
                end
            elseif b.x < -30 or b.x > w + 30 or b.y < -30 or b.y > h + 30 then
                table.remove(bullets, i)
            end
        end
    end

    -- Regular Enemy Spawning
    local maxEnemies = boss and 4 or math.min(13, 6 + math.floor(score / 16))
    spawnTimer = spawnTimer - enemyDt
    if spawnTimer <= 0 then
        if #enemies < maxEnemies then spawnEnemy() end
        spawnTimer = math.max(1.0, 2.4 - (score * 0.015))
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
        elseif e.kind == "sniper" then
            e.timer = e.timer - enemyDt
            e.angle = math.atan2(player.y - e.y, player.x - e.x)
            if e.state == "move" then
                local dSq = distSq(e.x, e.y, player.x, player.y)
                if dSq > 260 * 260 then
                    e.x, e.y = e.x + math.cos(e.angle) * e.speed * enemyDt, e.y + math.sin(e.angle) * e.speed * enemyDt
                end
                if e.timer <= 0 then e.state, e.timer = "aim", 0.9 end
            elseif e.state == "aim" then
                if e.timer <= 0 then
                    table.insert(bullets, {
                        x = e.x, y = e.y,
                        vx = math.cos(e.angle) * 340, vy = math.sin(e.angle) * 340,
                        radius = 5.5, friendly = false
                    })
                    e.state, e.timer = "move", 2.2
                end
            end
        elseif e.kind == "charger" then
            e.timer = e.timer - enemyDt
            if e.state == "stalk" then
                e.angle = math.atan2(player.y - e.y, player.x - e.x)
                e.x, e.y = e.x + math.cos(e.angle) * e.speed * enemyDt, e.y + math.sin(e.angle) * e.speed * enemyDt
                if e.timer <= 0 then e.state, e.timer = "windup", 0.48 end
            elseif e.state == "windup" then
                e.angle = math.atan2(player.y - e.y, player.x - e.x)
                if e.timer <= 0 then e.state, e.timer = "lunge", 0.35 end
            elseif e.state == "lunge" then
                e.x, e.y = e.x + math.cos(e.angle) * 510 * enemyDt, e.y + math.sin(e.angle) * 510 * enemyDt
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
    love.graphics.clear(slowMoTimer > 0 and {0.1, 0.07, 0.17} or {0.07, 0.08, 0.12})
    local w, h = love.graphics.getDimensions()
    if shake > 0 and state == "play" then
        love.graphics.translate(math.random(-shake, shake), math.random(-shake, shake))
    end

    -- Drifting Starfield
    for _, st in ipairs(stars) do
        love.graphics.setColor(0.7, 0.85, 1, st.alpha)
        love.graphics.circle("fill", st.x, st.y, st.size)
    end

    -- Arena Grid
    love.graphics.setColor(1, 1, 1, 0.03)
    for gx = 0, w, 60 do love.graphics.line(gx, 0, gx, h) end
    for gy = 0, h, 60 do love.graphics.line(0, gy, w, gy) end

    -- Danger border pulse when no shield
    if state == "play" and player.shield == 0 then
        local pulse = (math.sin(love.timer.getTime() * 4) * 0.5 + 0.5) * 0.12
        love.graphics.setColor(1, 0.2, 0.3, pulse)
        love.graphics.setLineWidth(6)
        love.graphics.rectangle("line", 3, 3, w - 6, h - 6)
        love.graphics.setLineWidth(1)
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
        love.graphics.circle("fill", p.x, p.y, r + 6)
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
        love.graphics.setColor(boss.hitCooldown > 0 and {1, 1, 1} or (boss.phase == 2 and {1, 0.1, 0.45} or {1, 0.2, 0.35}))
        love.graphics.push()
        love.graphics.translate(boss.x, boss.y)
        love.graphics.rotate(boss.angle)
        love.graphics.circle("fill", 0, 0, boss.radius, 8)
        love.graphics.setColor(0.07, 0.08, 0.12)
        love.graphics.circle("fill", 0, 0, boss.radius * 0.45, 8)
        love.graphics.pop()
    end

    for _, b in ipairs(bullets) do
        if b.friendly then
            love.graphics.setColor(0.3, 1, 1)
            love.graphics.circle("fill", b.x, b.y, b.radius + 1)
        else
            love.graphics.setColor(1, 0.45, 0.25)
            love.graphics.circle("fill", b.x, b.y, b.radius)
            love.graphics.setColor(1, 0.9, 0.7)
            love.graphics.circle("line", b.x, b.y, b.radius)
        end
    end

    -- Enemies
    for _, e in ipairs(enemies) do
        if e.kind == "chaser" or e.kind == "mini" then
            love.graphics.setColor(e.kind == "mini" and {0.35, 1, 0.8} or {1, 0.3, 0.4})
            love.graphics.circle("fill", e.x, e.y, e.radius)
        elseif e.kind == "splitter" then
            love.graphics.setColor(0.2, 0.95, 0.75)
            love.graphics.push()
            love.graphics.translate(e.x, e.y)
            love.graphics.rotate(e.spin)
            love.graphics.circle("fill", 0, 0, e.radius, 6)
            love.graphics.setColor(0.07, 0.08, 0.12)
            love.graphics.circle("fill", 0, 0, e.radius * 0.45, 6)
            love.graphics.pop()
        elseif e.kind == "sniper" then
            if e.state == "aim" then
                love.graphics.setColor(1, 0.3, 0.1, 0.55)
                love.graphics.line(e.x, e.y, e.x + math.cos(e.angle) * 700, e.y + math.sin(e.angle) * 700)
            end
            love.graphics.setColor(1, 0.6, 0.15)
            love.graphics.push()
            love.graphics.translate(e.x, e.y)
            love.graphics.rotate(e.angle)
            love.graphics.rectangle("fill", -11, -11, 22, 22)
            love.graphics.setColor(1, 0.95, 0.6)
            love.graphics.circle("fill", 11, 0, 4)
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

    -- Player & Orbiting Blades
    if state ~= "gameover" then
        if player.orbs > 0 then
            for o = 1, player.orbs do
                local ang = player.orbAngle + (o / player.orbs) * math.pi * 2
                local ox = player.x + math.cos(ang) * 48
                local oy = player.y + math.sin(ang) * 48
                love.graphics.setColor(1, 0.45, 0.95, 0.3)
                love.graphics.circle("fill", ox, oy, 13)
                love.graphics.setColor(1, 0.55, 1)
                love.graphics.circle("fill", ox, oy, 7)
            end
        end

        -- Circular Dash Cooldown Gauge
        if player.dashCooldown > 0 then
            local pct = 1 - (player.dashCooldown / player.baseCooldown)
            love.graphics.setColor(0.4, 1, 1, 0.55)
            love.graphics.setLineWidth(2.5)
            love.graphics.arc("line", "open", player.x, player.y, player.radius + 9, -math.pi / 2, -math.pi / 2 + pct * math.pi * 2)
            love.graphics.setLineWidth(1)
        end

        love.graphics.setColor(0.4, 1, 1, 0.8)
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

    -- Impact Flash
    love.graphics.origin()
    if flashAlpha > 0 then
        love.graphics.setColor(1, 1, 1, flashAlpha)
        love.graphics.rectangle("fill", 0, 0, w, h)
    end

    -- HUD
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
        local bw = 280
        love.graphics.setColor(0.2, 0.2, 0.25)
        love.graphics.rectangle("fill", (w - bw) / 2, 20, bw, 12)
        love.graphics.setColor(boss.phase == 2 and {1, 0.1, 0.45} or {1, 0.25, 0.35})
        love.graphics.rectangle("fill", (w - bw) / 2, 20, bw * (boss.hp / boss.maxHp), 12)
        love.graphics.setColor(1, 1, 1)
        love.graphics.printf(boss.phase == 2 and "CORE WARDEN — ENRAGED" or "CORE WARDEN", 0, 36, w, "center")
    end

    -- Shop HUD
    if state == "play" then
        local shopX = w - 245
        love.graphics.setColor(1, 1, 1, 0.6)
        love.graphics.print("SHOP (Press 1 / 2 / 3 / 4)", shopX, 20)
        love.graphics.setColor((coinCount >= costs.shield and player.shield < 2) and {0.3, 0.9, 1} or {0.45, 0.48, 0.55})
        love.graphics.print(player.shield >= 2 and "[1] Shield (MAX)" or string.format("[1] Shield (%dc)", costs.shield), shopX, 42)
        love.graphics.setColor((coinCount >= costs.upgrade and upgradeLevel < 4) and {0.4, 1, 0.6} or {0.45, 0.48, 0.55})
        love.graphics.print(upgradeLevel >= 4 and "[2] Dash/Mag (MAX)" or string.format("[2] Dash/Mag Lv%d (%dc)", upgradeLevel + 1, costs.upgrade), shopX, 62)
        love.graphics.setColor(coinCount >= costs.nova and {1, 0.85, 0.2} or {0.45, 0.48, 0.55})
        love.graphics.print(string.format("[3] Nova Blast (%dc)", costs.nova), shopX, 82)
        love.graphics.setColor((coinCount >= costs.orb and player.orbs < 3) and {1, 0.45, 0.95} or {0.45, 0.48, 0.55})
        love.graphics.print(player.orbs >= 3 and "[4] Blade Orb (MAX)" or string.format("[4] Blade Orb %d/3 (%dc)", player.orbs, costs.orb), shopX, 102)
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
        love.graphics.printf("PULSE DASH: OVERCHARGED", 0, h / 2 - 70, w, "center")
        love.graphics.setColor(1, 1, 1)
        love.graphics.printf("WASD / Arrows: Move   |   SPACE: Dash\nDash into bullets to PARRY them back!\n1 / 2 / 3 / 4: Shop   |   ESC: Pause\n\nPress SPACE or ENTER to Start", 0, h / 2 - 25, w, "center")
    elseif state == "pause" then
        love.graphics.setColor(0, 0, 0, 0.6)
        love.graphics.rectangle("fill", 0, 0, w, h)
        love.graphics.setColor(1, 1, 1)
        love.graphics.printf("PAUSED\nPress ESC to Resume", 0, h / 2 - 20, w, "center")
    elseif state == "gameover" then
        love.graphics.setColor(0, 0, 0, 0.6)
        love.graphics.rectangle("fill", 0, 0, w, h)
        love.graphics.setColor(1, 1, 1)
        love.graphics.printf("GAME OVER  |  Score: " .. score .. "  |  Best: " .. highScore .. "\nPress R or SPACE to Restart", 0, h / 2 - 25, w, "center")
    end
end
