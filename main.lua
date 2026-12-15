local player = {
    x = 400, y = 300,
    radius = 14,
    speed = 260,
    dashSpeed = 820,
    dashTime = 0,
    dashCooldown = 0,
    dirX = 1, dirY = 0
}

local enemies = {}
local coins = {}
local sparks = {}
local ghosts = {}
local popups = {}

local ally = nil
local allySpawnTimer = 15 -- Spawns after 15 seconds
local allyTextTimer = 0   -- Shows "ally" message for 3 seconds

local score = 0
local highScore = 0
local coinCount = 0
local combo = 1
local comboTimer = 0
local shake = 0
local hitstop = 0
local spawnTimer = 1.5
local tutorialTimer = 5
local gameOver = false

local sfx = {}

local function makeSound(duration, waveFn)
    local rate = 44100
    local samples = math.floor(rate * duration)
    local data = love.sound.newSoundData(samples, rate, 16, 1)
    for i = 0, samples - 1 do
        local t = i / rate
        local p = i / samples
        data:setSample(i, math.max(-1, math.min(1, waveFn(t, p))))
    end
    return love.audio.newSource(data, "static")
end

local function initAudio()
    sfx.dash = makeSound(0.14, function(t, p)
        local freq = 420 - (p * 300)
        return math.sin(2 * math.pi * freq * t) * (1 - p) * 0.35
    end)
    sfx.kill = makeSound(0.18, function(t, p)
        local noise = (math.random() * 2 - 1) * 0.4
        local tone = math.sin(2 * math.pi * (180 - p * 120) * t) * 0.6
        return (noise + tone) * (1 - p) * 0.5
    end)
    sfx.coin = makeSound(0.16, function(t, p)
        local freq = p < 0.4 and 987 or 1318
        return math.sin(2 * math.pi * freq * t) * (1 - p) * 0.35
    end)
    sfx.ally = makeSound(0.3, function(t, p)
        local freq = 440 + (p * 440)
        return math.sin(2 * math.pi * freq * t) * (1 - p) * 0.35
    end)
    sfx.die = makeSound(0.45, function(t, p)
        local noise = (math.random() * 2 - 1) * 0.7
        local bass = math.sin(2 * math.pi * (90 - p * 60) * t) * 0.5
        return (noise + bass) * (1 - p) * 0.6
    end)
end

local function playSfx(sound, pitch)
    local clone = sound:clone()
    clone:setPitch(pitch or 1)
    clone:play()
end

local function dist(x1, y1, x2, y2)
    return math.sqrt((x2 - x1)^2 + (y2 - y1)^2)
end

local function spawnBurst(x, y, color, count)
    for i = 1, count do
        local angle = math.random() * math.pi * 2
        local speed = math.random(70, 290)
        table.insert(sparks, {
            x = x, y = y,
            vx = math.cos(angle) * speed,
            vy = math.sin(angle) * speed,
            life = math.random() * 0.35 + 0.15,
            color = color
        })
    end
end

local function spawnPopup(x, y, text, color)
    table.insert(popups, {
        x = x, y = y,
        text = text,
        color = color or {1, 1, 1},
        life = 0.75
    })
end

local function spawnCoin(x, y)
    local angle = math.random() * math.pi * 2
    local popSpeed = math.random(40, 110)
    table.insert(coins, {
        x = x, y = y,
        vx = math.cos(angle) * popSpeed,
        vy = math.sin(angle) * popSpeed,
        radius = 7,
        bob = math.random() * 6
    })
end

local function destroyEnemy(index, byAlly)
    local e = enemies[index]
    local pts = (e.kind == "charger" and 2 or 1) * combo
    score = score + pts
    if score > highScore then highScore = score end

    combo = math.min(8, combo + 1)
    comboTimer = 2.6
    shake = byAlly and 5 or 9
    if not byAlly then
        hitstop = 0.025
        player.dashCooldown = 0.08
    end

    playSfx(sfx.kill, 0.9 + (combo * 0.08))
    local burstColor = e.kind == "charger" and {0.85, 0.35, 1} or {1, 0.35, 0.45}
    spawnBurst(e.x, e.y, burstColor, 18)
    spawnPopup(e.x, e.y - 10, "+" .. pts, {0.4, 1, 0.9})

    -- Drop 1 gold coin per kill
    spawnCoin(e.x, e.y)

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

    local isCharger = (score >= 10) and (math.random() < 0.25)

    if isCharger then
        table.insert(enemies, {
            kind = "charger",
            x = x, y = y,
            radius = 13,
            speed = 105,
            state = "stalk",
            timer = math.random() * 1.2 + 0.9,
            angle = 0
        })
    else
        table.insert(enemies, {
            kind = "chaser",
            x = x, y = y,
            radius = 12,
            speed = math.random(100, 150) + (score * 0.8)
        })
    end
end

local function spawnAlly()
    local w, h = love.graphics.getDimensions()
    ally = {
        x = player.x + 30,
        y = player.y,
        radius = 11,
        speed = 340,
        life = 30 -- Lasts for 30 seconds
    }
    allyTextTimer = 3 -- Show message for 3 seconds
    playSfx(sfx.ally, 1)
    spawnBurst(ally.x, ally.y, {0.2, 0.6, 1}, 22)
end

local function resetGame()
    local w, h = love.graphics.getDimensions()
    player.x, player.y = w / 2, h / 2
    player.dashTime = 0
    player.dashCooldown = 0
    enemies = {}
    coins = {}
    sparks = {}
    ghosts = {}
    popups = {}
    ally = nil
    allySpawnTimer = 15
    allyTextTimer = 0
    score = 0
    coinCount = 0
    combo = 1
    comboTimer = 0
    shake = 0
    hitstop = 0
    spawnTimer = 1.5
    tutorialTimer = 5
    gameOver = false
end

function love.load()
    love.window.setTitle("Pulse Dash")
    math.randomseed(os.time())
    initAudio()
end

function love.keypressed(key)
    if key == "space" and not gameOver and player.dashCooldown <= 0 then
        player.dashTime = 0.16
        player.dashCooldown = 0.65
        shake = 4
        playSfx(sfx.dash, 0.95 + math.random() * 0.15)
        spawnBurst(player.x, player.y, {0.4, 0.9, 1}, 10)
    elseif key == "r" and gameOver then
        resetGame()
    end
end

function love.update(dt)
    if shake > 0 then
        shake = math.max(0, shake - dt * 25)
    end

    if tutorialTimer > 0 then
        tutorialTimer = math.max(0, tutorialTimer - dt)
    end

    if allyTextTimer > 0 then
        allyTextTimer = math.max(0, allyTextTimer - dt)
    end

    if hitstop > 0 then
        hitstop = hitstop - dt
        return
    end

    -- Particles and popups
    for i = #sparks, 1, -1 do
        local s = sparks[i]
        s.x = s.x + s.vx * dt
        s.y = s.y + s.vy * dt
        s.life = s.life - dt
        if s.life <= 0 then table.remove(sparks, i) end
    end

    for i = #ghosts, 1, -1 do
        ghosts[i].alpha = ghosts[i].alpha - dt * 4
        if ghosts[i].alpha <= 0 then table.remove(ghosts, i) end
    end

    for i = #popups, 1, -1 do
        local p = popups[i]
        p.y = p.y - 35 * dt
        p.life = p.life - dt
        if p.life <= 0 then table.remove(popups, i) end
    end

    if gameOver then return end

    -- Combo decay
    if comboTimer > 0 then
        comboTimer = comboTimer - dt
        if comboTimer <= 0 then
            combo = 1
        end
    end

    -- Player movement
    local ix, iy = 0, 0
    if love.keyboard.isDown("w", "up") then iy = iy - 1 end
    if love.keyboard.isDown("s", "down") then iy = iy + 1 end
    if love.keyboard.isDown("a", "left") then ix = ix - 1 end
    if love.keyboard.isDown("d", "right") then ix = ix + 1 end

    if ix ~= 0 or iy ~= 0 then
        local len = math.sqrt(ix * ix + iy * iy)
        player.dirX = ix / len
        player.dirY = iy / len
    end

    if player.dashCooldown > 0 then player.dashCooldown = player.dashCooldown - dt end

    local currentSpeed = 0
    if player.dashTime > 0 then
        player.dashTime = player.dashTime - dt
        currentSpeed = player.dashSpeed
        table.insert(ghosts, {x = player.x, y = player.y, alpha = 0.6})
    elseif ix ~= 0 or iy ~= 0 then
        currentSpeed = player.speed
    end

    player.x = player.x + player.dirX * currentSpeed * dt
    player.y = player.y + player.dirY * currentSpeed * dt

    local w, h = love.graphics.getDimensions()
    player.x = math.max(player.radius, math.min(w - player.radius, player.x))
    player.y = math.max(player.radius, math.min(h - player.radius, player.y))

    -- Gold coin updates & pickup
    for i = #coins, 1, -1 do
        local c = coins[i]
        c.bob = c.bob + dt * 6
        c.x = c.x + c.vx * dt
        c.y = c.y + c.vy * dt
        c.vx = c.vx * 0.92
        c.vy = c.vy * 0.92

        -- Magnetic pull when player gets close
        local d = dist(player.x, player.y, c.x, c.y)
        if d < 110 then
            local pullAngle = math.atan2(player.y - c.y, player.x - c.x)
            c.x = c.x + math.cos(pullAngle) * 320 * dt
            c.y = c.y + math.sin(pullAngle) * 320 * dt
        end

        if d < player.radius + c.radius + 4 then
            coinCount = coinCount + 1
            playSfx(sfx.coin, 1)
            spawnPopup(c.x, c.y - 8, "+1 Coin", {1, 0.85, 0.2})
            table.remove(coins, i)
        end
    end

    -- Ally spawn timer & behavior
    if not ally then
        allySpawnTimer = allySpawnTimer - dt
        if allySpawnTimer <= 0 then
            spawnAlly()
        end
    else
        ally.life = ally.life - dt
        if ally.life <= 0 then
            spawnBurst(ally.x, ally.y, {0.2, 0.6, 1}, 16)
            ally = nil
            allySpawnTimer = 25 -- Cooldown before another ally can arrive
        else
            -- Find nearest enemy to attack, otherwise orbit near player
            local target = nil
            local bestDist = math.huge
            for _, e in ipairs(enemies) do
                local d = dist(ally.x, ally.y, e.x, e.y)
                if d < bestDist then
                    bestDist = d
                    target = e
                end
            end

            if target then
                local angle = math.atan2(target.y - ally.y, target.x - ally.x)
ally.x = ally.x + math.cos(angle) * ally.speed * dt
ally.y = ally.y + math.sin(angle) * ally.speed * dt
else
local angle = math.atan2(player.y - ally.y, player.x - ally.x)
if dist(ally.x, ally.y, player.x, player.y) > 55 then
ally.x = ally.x + math.cos(angle) * 220 * dt
ally.y = ally.y + math.sin(angle) * 220 * dt
end
end
-- Ally destroys enemies on contact
for i = #enemies, 1, -1 do
local e = enemies[i]
if dist(ally.x, ally.y, e.x, e.y) < ally.radius + e.radius then
destroyEnemy(i, true)
end
end
end
end
-- Slower enemy spawning in small quantities (max 6 on screen)
spawnTimer = spawnTimer - dt
if spawnTimer <= 0 then
if #enemies < 6 then
spawnEnemy()
end
spawnTimer = math.max(1.6, 2.8 - (score * 0.015))
end
-- Enemy AI & player collisions
for i = #enemies, 1, -1 do
local e = enemies[i]
if e.kind == "chaser" then
local angle = math.atan2(player.y - e.y, player.x - e.x)
e.x = e.x + math.cos(angle) * e.speed * dt
e.y = e.y + math.sin(angle) * e.speed * dt
elseif e.kind == "charger" then
e.timer = e.timer - dt
if e.state == "stalk" then
e.angle = math.atan2(player.y - e.y, player.x - e.x)
e.x = e.x + math.cos(e.angle) * e.speed * dt
e.y = e.y + math.sin(e.angle) * e.speed * dt
if e.timer <= 0 then
e.state = "windup"
e.timer = 0.5
end
elseif e.state == "windup" then
e.angle = math.atan2(player.y - e.y, player.x - e.x)
if e.timer <= 0 then
e.state = "lunge"
e.timer = 0.35
end
elseif e.state == "lunge" then
e.x = e.x + math.cos(e.angle) * 480 * dt
e.y = e.y + math.sin(e.angle) * 480 * dt
if e.timer <= 0 then
e.state = "stalk"
e.timer = 1.6
end
end
end
if dist(player.x, player.y, e.x, e.y) < player.radius + e.radius then
if player.dashTime > 0 then
destroyEnemy(i, false)
else
gameOver = true
shake = 15
playSfx(sfx.die, 1)
spawnBurst(player.x, player.y, {1, 1, 1}, 35)
end
end
end
end
function love.draw()
love.graphics.clear(0.09, 0.1, 0.13)
if shake > 0 then
love.graphics.translate(math.random(-shake, shake), math.random(-shake, shake))
end
-- Dash afterimages
for _, g in ipairs(ghosts) do
love.graphics.setColor(0.3, 0.85, 1, g.alpha)
love.graphics.circle("fill", g.x, g.y, player.radius)
end
-- Gold Coins
for _, c in ipairs(coins) do
local widthScale = math.abs(math.cos(c.bob)) * 0.6 + 0.4
love.graphics.setColor(1, 0.84, 0.15)
love.graphics.ellipse("fill", c.x, c.y, c.radius * widthScale, c.radius)
love.graphics.setColor(1, 0.96, 0.6)
love.graphics.ellipse("line", c.x, c.y, c.radius * widthScale, c.radius)
end
-- Sparks
for _, s in ipairs(sparks) do
love.graphics.setColor(s.color[1], s.color[2], s.color[3], s.life * 2)
love.graphics.circle("fill", s.x, s.y, 3)
end
-- Enemies
for _, e in ipairs(enemies) do
if e.kind == "chaser" then
love.graphics.setColor(1, 0.3, 0.4)
love.graphics.circle("fill", e.x, e.y, e.radius)
elseif e.kind == "charger" then
if e.state == "windup" then
love.graphics.setColor(1, 0.9, 1)
else
love.graphics.setColor(0.8, 0.3, 1)
end
love.graphics.push()
love.graphics.translate(e.x, e.y)
love.graphics.rotate(e.angle)
love.graphics.polygon("fill", 16, 0, -11, -10, -11, 10)
love.graphics.pop()
end
end
-- Blue Ally Dot
if ally and not gameOver then
love.graphics.setColor(0.2, 0.6, 1, 0.3)
love.graphics.circle("fill", ally.x, ally.y, ally.radius + 5)
love.graphics.setColor(0.25, 0.7, 1)
love.graphics.circle("fill", ally.x, ally.y, ally.radius)
-- Mini duration bar under ally
love.graphics.setColor(0.25, 0.7, 1, 0.8)
love.graphics.rectangle("fill", ally.x - 14, ally.y + 16, (ally.life / 30) * 28, 3)
end
-- Player
if not gameOver then
if player.dashTime > 0 then
love.graphics.setColor(0.4, 1, 1)
elseif player.dashCooldown > 0 then
love.graphics.setColor(0.5, 0.6, 0.7)
else
love.graphics.setColor(1, 1, 1)
end
love.graphics.circle("fill", player.x, player.y, player.radius)
end
-- Floating score & coin popups
for _, p in ipairs(popups) do
love.graphics.setColor(p.color[1], p.color[2], p.color[3], math.min(1, p.life * 2))
love.graphics.print(p.text, p.x - 14, p.y)
end
-- UI
love.graphics.origin()
local w, h = love.graphics.getDimensions()
love.graphics.setColor(1, 1, 1)
love.graphics.print("Score: " .. score, 20, 20)
love.graphics.setColor(0.7, 0.75, 0.85)
love.graphics.print("Best: " .. highScore, 20, 42)
love.graphics.setColor(1, 0.85, 0.2)
love.graphics.print("Coins: " .. coinCount, 20, 64)
if combo > 1 and not gameOver then
love.graphics.setColor(0.4, 1, 0.9)
love.graphics.print("Combo x" .. combo, 20, 90)
love.graphics.rectangle("fill", 20, 110, (comboTimer / 2.6) * 80, 4)
end
-- 3-second ally arrival announcement
if allyTextTimer > 0 and not gameOver then
local alpha = math.min(1, allyTextTimer)
love.graphics.setColor(0.3, 0.75, 1, alpha)
love.graphics.printf("A Blue Ally joined to help you for 30s!", 0, 50, w, "center")
end
if tutorialTimer > 0 and not gameOver then
local alpha = math.min(1, tutorialTimer)
love.graphics.setColor(1, 1, 1, alpha)
love.graphics.printf("WASD / Arrow Keys to move  |  SPACE to dash & kill", 0, h - 50, w, "center")
end
if gameOver then
love.graphics.setColor(1, 1, 1)
love.graphics.printf("GAME OVER - Press R to restart", 0, h / 2 - 20, w, "center")
end
end
