local player = {
    x = 400, y = 300, radius = 14, speed = 260, dashSpeed = 840,
    dashTime = 0, graceTime = 0, dashCooldown = 0, baseCooldown = 0.65,
    magnetRadius = 115, shield = 0, dirX = 1, dirY = 0
}

local enemies, coins, sparks, rings, ghosts, popups = {}, {}, {}, {}, {}, {}
local ally, allySpawnTimer, allyTextTimer = nil, 15, 0
local score, highScore, coinCount, combo, comboTimer = 0, 0, 0, 1, 0
local shake, hitstop, spawnTimer, tutorialTimer, upgradeLevel = 0, 0, 1.4, 6, 0
local gameOver = false
local costs = { shield = 5, upgrade = 8, nova = 6 }
local sfx = {}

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
    sfx.buy = makeSound(0.22, function(t, p) return math.sin(2 * math.pi * (p < 0.5 and 523 or 784) * t) * (1 - p) * 0.4 end)
    sfx.shieldBreak = makeSound(0.28, function(t, p) return math.sin(2 * math.pi * (600 - p * 480) * t) * (1 - p) * 0.5 end)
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
    table.insert(popups, { x = x, y = y, text = text, color = color or {1, 1, 1}, life = 0.8 })
end

local function spawnCoin(x, y)
    local a, spd = math.random() * math.pi * 2, math.random(45, 115)
    table.insert(coins, { x = x, y = y, vx = math.cos(a) * spd, vy = math.sin(a) * spd, radius = 7, bob = math.random() * 6 })
end

local function destroyEnemy(index, byAlly)
    local e = enemies[index]
    local basePts = (e.kind == "charger" and 2) or (e.kind == "splitter" and 3) or 1
    local pts = basePts * combo
    score = score + pts
    if score > highScore then highScore = score end

    combo = math.min(10, combo + 1)
    comboTimer = 2.7
    shake = byAlly and 5 or 9

    if not byAlly then
        hitstop = 0.024
        player.dashCooldown = math.min(player.dashCooldown, 0.07)
    end

    playSfx(sfx.kill, 0.9 + (combo * 0.07))

    local burstColor = {1, 0.35, 0.45}
    if e.kind == "charger" then burstColor = {0.85, 0.35, 1}
    elseif e.kind == "splitter" then burstColor = {0.2, 0.95, 0.75}
    elseif e.kind == "mini" then burstColor = {0.4, 1, 0.85} end

    spawnBurst(e.x, e.y, burstColor, 18)
    spawnPopup(e.x, e.y - 10, "+" .. pts, {0.4, 1, 0.9})

    if e.kind == "splitter" then
        for side = -1, 1, 2 do
            local ang = math.atan2(e.y - player.y, e.x - player.x) + (side * 1.1)
            table.insert(enemies, {
                kind = "mini", x = e.x + math.cos(ang) * 14, y = e.y + math.sin(ang) * 14,
                radius = 8, speed = 195 + (score * 0.5)
            })
        end
    end

    local drops = (e.kind == "charger" or e.kind == "splitter") and 2 or 1
    for _ = 1, drops do spawnCoin(e.x, e.y) end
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
    if score >= 25 and roll < 0.20 then
        table.insert(enemies, { kind = "splitter", x = x, y = y, radius = 16, speed = 85 + (score * 0.3), spin = 0 })
    elseif score >= 10 and roll < 0.45 then
        table.insert(enemies, { kind = "charger", x = x, y = y, radius = 13, speed = 110, state = "stalk", timer = math.random() * 1.1 + 0.8, angle = 0 })
    else
        table.insert(enemies, { kind = "chaser", x = x, y = y, radius = 12, speed = math.random(105, 155) + (score * 0.75) })
    end
end

local function spawnAlly()
    ally = { x = player.x + 30, y = player.y, radius = 11, speed = 350, life = 30 }
    allyTextTimer = 3
    playSfx(sfx.ally, 1)
    spawnBurst(ally.x, ally.y, {0.2, 0.6, 1}, 22)
    spawnRing(ally.x, ally.y, 70, {0.2, 0.6, 1})
end

local function triggerNova()
    coinCount = coinCount - costs.nova
    costs.nova = costs.nova + 2
    shake, hitstop = 14, 0.03
    playSfx(sfx.buy, 1.2)
    spawnRing(player.x, player.y, 240, {1, 0.85, 0.2})
    spawnPopup(player.x, player.y - 22, "NOVA BLAST!", {1, 0.9, 0.3})
    for i = #enemies, 1, -1 do
        if distSq(player.x, player.y, enemies[i].x, enemies[i].y) <= 240 * 240 then
            destroyEnemy(i, false)
        end
    end
end

local function resetGame()
    local w, h = love.graphics.getDimensions()
    player.x, player.y = w / 2, h / 2
    player.dashTime, player.graceTime, player.dashCooldown = 0, 0, 0
    player.baseCooldown, player.magnetRadius, player.shield = 0.65, 115, 0
    enemies, coins, sparks, rings, ghosts, popups = {}, {}, {}, {}, {}, {}
    ally, allySpawnTimer, allyTextTimer = nil, 15, 0
    score, coinCount, combo, comboTimer = 0, 0, 1, 0
    shake, hitstop, spawnTimer, tutorialTimer, upgradeLevel = 0, 0, 1.4, 6, 0
    costs = { shield = 5, upgrade = 8, nova = 6 }
    gameOver = false
end

function love.load()
    love.window.setTitle("Pulse Dash")
    math.randomseed(os.time())
    initAudio()
    resetGame()
end

function love.keypressed(key)
    if gameOver then
        if key == "r" then resetGame() end
        return
    end
    if key == "space" and player.dashCooldown <= 0 then
        player.dashTime = 0.16
        player.graceTime = 0.24
        player.dashCooldown = player.baseCooldown
        shake = 4
        playSfx(sfx.dash, 0.95 + math.random() * 0.15)
        spawnBurst(player.x, player.y, {0.4, 0.9, 1}, 10)
    elseif key == "1" and coinCount >= costs.shield and player.shield < 2 then
        coinCount = coinCount - costs.shield
        player.shield = player.shield + 1
        costs.shield = costs.shield + 3
        playSfx(sfx.buy, 1)
        spawnRing(player.x, player.y, 45, {0.3, 0.85, 1})
        spawnPopup(player.x, player.y - 20, "+1 SHIELD", {0.3, 0.9, 1})
    elseif key == "2" and coinCount >= costs.upgrade and upgradeLevel < 4 then
        coinCount = coinCount - costs.upgrade
        upgradeLevel = upgradeLevel + 1
        costs.upgrade = costs.upgrade + 5
        player.baseCooldown = math.max(0.32, player.baseCooldown - 0.08)
        player.magnetRadius = player.magnetRadius + 45
        playSfx(sfx.buy, 1.1)
        spawnRing(player.x, player.y, 55, {0.4, 1, 0.6})
        spawnPopup(player.x, player.y - 20, "DASH & MAGNET UP!", {0.4, 1, 0.6})
    elseif key == "3" and coinCount >= costs.nova then
        triggerNova()
    end
end

function love.update(dt)
    if shake > 0 then shake = math.max(0, shake - dt * 26) end
    if tutorialTimer > 0 then tutorialTimer = math.max(0, tutorialTimer - dt) end
    if allyTextTimer > 0 then allyTextTimer = math.max(0, allyTextTimer - dt) end
    if hitstop > 0 then hitstop = hitstop - dt; return end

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

    if gameOver then return end

    if comboTimer > 0 then
        comboTimer = comboTimer - dt
        if comboTimer <= 0 then combo = 1 end
    end

    local ix, iy = 0, 0
    if love.keyboard.isDown("w", "up") then iy = iy - 1 end
    if love.keyboard.isDown("s", "down") then iy = iy + 1 end
    if love.keyboard.isDown("a", "left") then ix = ix - 1 end
    if love.keyboard.isDown("d", "right") then ix = ix + 1 end
    if ix ~= 0 or iy ~= 0 then
        local len = math.sqrt(ix * ix + iy * iy)
        player.dirX, player.dirY = ix / len, iy / len
    end

    if player.dashCooldown > 0 then player.dashCooldown = player.dashCooldown - dt end
    if player.graceTime > 0 then player.graceTime = player.graceTime - dt end

    local currentSpeed = 0
    if player.dashTime > 0 then
        player.dashTime = player.dashTime - dt
        currentSpeed = player.dashSpeed
        table.insert(ghosts, { x = player.x, y = player.y, alpha = 0.6 })
    elseif ix ~= 0 or iy ~= 0 then
        currentSpeed = player.speed
    end

    local w, h = love.graphics.getDimensions()
    player.x = math.max(player.radius, math.min(w - player.radius, player.x + player.dirX * currentSpeed * dt))
    player.y = math.max(player.radius, math.min(h - player.radius, player.y + player.dirY * currentSpeed * dt))

    local magSq = player.magnetRadius * player.magnetRadius
    for i = #coins, 1, -1 do
        local c = coins[i]
        c.bob = c.bob + dt * 6
        c.x, c.y = c.x + c.vx * dt, c.y + c.vy * dt
        c.vx, c.vy = c.vx * 0.92, c.vy * 0.92
        local dSq = distSq(player.x, player.y, c.x, c.y)
        if dSq < magSq then
            local ang = math.atan2(player.y - c.y, player.x - c.x)
            c.x, c.y = c.x + math.cos(ang) * 360 * dt, c.y + math.sin(ang) * 360 * dt
        end
        local hitR = player.radius + c.radius + 4
        if dSq < hitR * hitR then
            coinCount = coinCount + 1
            playSfx(sfx.coin, 1)
            spawnPopup(c.x, c.y - 8, "+1", {1, 0.85, 0.2})
            table.remove(coins, i)
        end
    end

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

    local maxEnemies = math.min(12, 6 + math.floor(score / 18))
    spawnTimer = spawnTimer - dt
    if spawnTimer <= 0 then
        if #enemies < maxEnemies then spawnEnemy() end
        spawnTimer = math.max(1.1, 2.5 - (score * 0.015))
    end

    for i = #enemies, 1, -1 do
        local e = enemies[i]
        if e.kind == "chaser" or e.kind == "mini" then
            local ang = math.atan2(player.y - e.y, player.x - e.x)
            e.x, e.y = e.x + math.cos(ang) * e.speed * dt, e.y + math.sin(ang) * e.speed * dt
        elseif e.kind == "splitter" then
            e.spin = e.spin + dt * 2.5
            local ang = math.atan2(player.y - e.y, player.x - e.x)
            e.x, e.y = e.x + math.cos(ang) * e.speed * dt, e.y + math.sin(ang) * e.speed * dt
        elseif e.kind == "charger" then
            e.timer = e.timer - dt
            if e.state == "stalk" then
                e.angle = math.atan2(player.y - e.y, player.x - e.x)
                e.x, e.y = e.x + math.cos(e.angle) * e.speed * dt, e.y + math.sin(e.angle) * e.speed * dt
                if e.timer <= 0 then e.state, e.timer = "windup", 0.48 end
            elseif e.state == "windup" then
                e.angle = math.atan2(player.y - e.y, player.x - e.x)
                if e.timer <= 0 then e.state, e.timer = "lunge", 0.35 end
            elseif e.state == "lunge" then
                e.x, e.y = e.x + math.cos(e.angle) * 490 * dt, e.y + math.sin(e.angle) * 490 * dt
                if e.timer <= 0 then e.state, e.timer = "stalk", 1.5 end
            end
        end

        local hitR = player.radius + e.radius
        if distSq(player.x, player.y, e.x, e.y) < hitR * hitR then
            if player.graceTime > 0 then
                destroyEnemy(i, false)
            elseif player.shield > 0 then
                player.shield = player.shield - 1
                player.graceTime = 0.4
                shake = 12
                playSfx(sfx.shieldBreak, 1)
                spawnRing(player.x, player.y, 120, {0.3, 0.85, 1})
                spawnPopup(player.x, player.y - 18, "SHIELD SAVED!", {0.3, 0.9, 1})
                destroyEnemy(i, false)
            else
                gameOver, shake = true, 16
                playSfx(sfx.die, 1)
                spawnBurst(player.x, player.y, {1, 1, 1}, 35)
            end
        end
    end
end

function love.draw()
    love.graphics.clear(0.09, 0.1, 0.13)
    local w, h = love.graphics.getDimensions()
    if shake > 0 then love.graphics.translate(math.random(-shake, shake), math.random(-shake, shake)) end

    love.graphics.setColor(1, 1, 1, 0.03)
    for gx = 0, w, 60 do love.graphics.line(gx, 0, gx, h) end
    for gy = 0, h, 60 do love.graphics.line(0, gy, w, gy) end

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

    for _, c in ipairs(coins) do
        local ws = math.abs(math.cos(c.bob)) * 0.6 + 0.4
        love.graphics.setColor(1, 0.84, 0.15)
        love.graphics.ellipse("fill", c.x, c.y, c.radius * ws, c.radius)
        love.graphics.setColor(1, 0.96, 0.6)
        love.graphics.ellipse("line", c.x, c.y, c.radius * ws, c.radius)
    end

    for _, s in ipairs(sparks) do
        love.graphics.setColor(s.color[1], s.color[2], s.color[3], s.life * 2)
        love.graphics.circle("fill", s.x, s.y, 3)
    end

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

    if ally and not gameOver then
        love.graphics.setColor(0.2, 0.6, 1, 0.25)
        love.graphics.circle("fill", ally.x, ally.y, ally.radius + 5)
        love.graphics.setColor(0.25, 0.7, 1)
        love.graphics.circle("fill", ally.x, ally.y, ally.radius)
        love.graphics.setColor(0.25, 0.7, 1, 0.8)
        love.graphics.rectangle("fill", ally.x - 14, ally.y + 16, (ally.life / 30) * 28, 3)
    end

    if not gameOver then
        love.graphics.setColor(1, 1, 1, 0.45)
        love.graphics.circle("fill", player.x + player.dirX * 21, player.y + player.dirY * 21, 3)
        for s = 1, player.shield do
            love.graphics.setColor(0.3, 0.85, 1, 0.65)
            love.graphics.circle("line", player.x, player.y, player.radius + 4 + (s * 3))
        end
        if player.dashTime > 0 then love.graphics.setColor(0.4, 1, 1)
        elseif player.dashCooldown > 0 then love.graphics.setColor(0.55, 0.65, 0.75)
        else love.graphics.setColor(1, 1, 1) end
        love.graphics.circle("fill", player.x, player.y, player.radius)
    end

    for _, p in ipairs(popups) do
        love.graphics.setColor(p.color[1], p.color[2], p.color[3], math.min(1, p.life * 2))
        love.graphics.print(p.text, p.x - 16, p.y)
    end

    love.graphics.origin()
    love.graphics.setColor(1, 1, 1)
    love.graphics.print("Score: " .. score, 20, 20)
    love.graphics.setColor(0.7, 0.75, 0.85)
    love.graphics.print("Best: " .. highScore, 20, 42)
    love.graphics.setColor(1, 0.85, 0.2)
    love.graphics.print("Coins: " .. coinCount, 20, 64)

    if combo > 1 and not gameOver then
        love.graphics.setColor(0.4, 1, 0.9)
        love.graphics.print("Combo x" .. combo, 20, 90)
        love.graphics.rectangle("fill", 20, 110, (comboTimer / 2.7) * 80, 4)
    end

    if not gameOver then
        local shopX = w - 235
        love.graphics.setColor(1, 1, 1, 0.6)
        love.graphics.print("SHOP (Press 1 / 2 / 3)", shopX, 20)
        love.graphics.setColor((coinCount >= costs.shield and player.shield < 2) and {0.3, 0.9, 1} or {0.45, 0.48, 0.55})
        love.graphics.print(player.shield >= 2 and "[1] Shield (MAX)" or string.format("[1] Shield (%dc)", costs.shield), shopX, 42)
        love.graphics.setColor((coinCount >= costs.upgrade and upgradeLevel < 4) and {0.4, 1, 0.6} or {0.45, 0.48, 0.55})
        love.graphics.print(upgradeLevel >= 4 and "[2] Dash/Mag (MAX)" or string.format("[2] Dash/Mag Lv%d (%dc)", upgradeLevel + 1, costs.upgrade), shopX, 62)
        love.graphics.setColor(coinCount >= costs.nova and {1, 0.85, 0.2} or {0.45, 0.48, 0.55})
        love.graphics.print(string.format("[3] Nova Blast (%dc)", costs.nova), shopX, 82)
    end

    if allyTextTimer > 0 and not gameOver then
        love.graphics.setColor(0.3, 0.75, 1, math.min(1, allyTextTimer))
        love.graphics.printf("A Blue Ally joined to help you for 30s!", 0, 50, w, "center")
    end

    if tutorialTimer > 0 and not gameOver then
        love.graphics.setColor(1, 1, 1, math.min(1, tutorialTimer))
        love.graphics.printf("WASD / Arrows: Move  |  SPACE: Dash & Kill  |  1-3: Spend Coins", 0, h - 50, w, "center")
    end

    if gameOver then
        love.graphics.setColor(0, 0, 0, 0.55)
        love.graphics.rectangle("fill", 0, 0, w, h)
        love.graphics.setColor(1, 1, 1)
        love.graphics.printf("GAME OVER  |  Final Score: " .. score .. "\nPress R to restart", 0, h / 2 - 25, w, "center")
    end
end
