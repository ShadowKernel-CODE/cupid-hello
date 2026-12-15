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
local sparks = {}
local ghosts = {}

local score = 0
local shake = 0
local spawnTimer = 0
local tutorialTimer = 5 -- Shows instructions for 5 seconds
local gameOver = false

-- Helper to keep math clean
local function dist(x1, y1, x2, y2)
    return math.sqrt((x2 - x1)^2 + (y2 - y1)^2)
end

local function spawnBurst(x, y, color, count)
    for i = 1, count do
        local angle = math.random() * math.pi * 2
        local speed = math.random(60, 260)
        table.insert(sparks, {
            x = x, y = y,
            vx = math.cos(angle) * speed,
            vy = math.sin(angle) * speed,
            life = math.random() * 0.35 + 0.15,
            color = color
        })
    end
end

local function spawnEnemy()
    local w, h = love.graphics.getDimensions()
    local side = math.random(1, 4)
    local x, y = 0, 0

    if side == 1 then x, y = math.random(0, w), -20
    elseif side == 2 then x, y = w + 20, math.random(0, h)
    elseif side == 3 then x, y = math.random(0, w), h + 20
    else x, y = -20, math.random(0, h) end

    table.insert(enemies, {
        x = x, y = y,
        radius = 12,
        speed = math.random(110, 175) + (score * 2) -- gets faster as you score
    })
end

local function resetGame()
    player.x, player.y = 400, 300
    player.dashTime = 0
    player.dashCooldown = 0
    enemies = {}
    sparks = {}
    ghosts = {}
    score = 0
    shake = 0
    tutorialTimer = 5
    gameOver = false
end

function love.load()
    love.window.setTitle("Pulse Dash")
    math.randomseed(os.time())
end

function love.keypressed(key)
    if key == "space" and not gameOver and player.dashCooldown <= 0 then
        player.dashTime = 0.16
        player.dashCooldown = 0.65
        shake = 4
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

    -- Update particles even on game over so explosions finish nicely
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

    if gameOver then return end

    -- Player movement input
    local ix, iy = 0, 0
    if love.keyboard.isDown("w", "up") then iy = iy - 1 end
    if love.keyboard.isDown("s", "down") then iy = iy + 1 end
    if love.keyboard.isDown("a", "left") then ix = ix - 1 end
    if love.keyboard.isDown("d", "right") then ix = ix + 1 end

    -- Normalize diagonal movement so you don't go faster diagonally
    if ix ~= 0 or iy ~= 0 then
        local len = math.sqrt(ix * ix + iy * iy)
        player.dirX = ix / len
        player.dirY = iy / len
    end

    -- Cooldowns and Dash state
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

    -- Keep player inside screen bounds
    local w, h = love.graphics.getDimensions()
    player.x = math.max(player.radius, math.min(w - player.radius, player.x))
    player.y = math.max(player.radius, math.min(h - player.radius, player.y))

    -- Enemy spawning
    spawnTimer = spawnTimer - dt
    if spawnTimer <= 0 then
        spawnEnemy()
        spawnTimer = math.max(0.35, 1.3 - (score * 0.03))
    end

    -- Enemy movement & collisions
    for i = #enemies, 1, -1 do
        local e = enemies[i]
        local angle = math.atan2(player.y - e.y, player.x - e.x)
        e.x = e.x + math.cos(angle) * e.speed * dt
        e.y = e.y + math.sin(angle) * e.speed * dt

        if dist(player.x, player.y, e.x, e.y) < player.radius + e.radius then
            if player.dashTime > 0 then
                -- Smash enemy while dashing!
                score = score + 1
                shake = 8
                player.dashCooldown = 0.1 -- reward aggressive dashes with fast reset
                spawnBurst(e.x, e.y, {1, 0.35, 0.45}, 18)
                table.remove(enemies, i)
            else
                -- Hit while vulnerable
                gameOver = true
                shake = 14
                spawnBurst(player.x, player.y, {1, 1, 1}, 30)
            end
        end
    end
end

function love.draw()
    love.graphics.clear(0.09, 0.1, 0.13)

    -- Apply camera shake
    if shake > 0 then
        love.graphics.translate(math.random(-shake, shake), math.random(-shake, shake))
    end

    -- Draw dash afterimages
    for _, g in ipairs(ghosts) do
        love.graphics.setColor(0.3, 0.85, 1, g.alpha)
        love.graphics.circle("fill", g.x, g.y, player.radius)
    end

    -- Draw sparks
    for _, s in ipairs(sparks) do
        love.graphics.setColor(s.color[1], s.color[2], s.color[3], s.life * 2)
        love.graphics.circle("fill", s.x, s.y, 3)
    end

    -- Draw enemies
    love.graphics.setColor(1, 0.3, 0.4)
    for _, e in ipairs(enemies) do
        love.graphics.circle("fill", e.x, e.y, e.radius)
    end

    -- Draw player (turns bright cyan while dashing, dims when cooling down)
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

    -- UI
    love.graphics.origin()
    love.graphics.setColor(1, 1, 1)
    love.graphics.print("Score: " .. score, 20, 20)

    -- Tutorial controls prompt for the first 5 seconds
    if tutorialTimer > 0 and not gameOver then
        local w, h = love.graphics.getDimensions()
        local alpha = math.min(1, tutorialTimer) -- Fades out smoothly during the final second
        love.graphics.setColor(1, 1, 1, alpha)
        love.graphics.printf("WASD / Arrow Keys to move  |  SPACE to dash & kill", 0, h - 50, w, "center")
    end

    if gameOver then
        local w, h = love.graphics.getDimensions()
        love.graphics.printf("GAME OVER - Press R to restart", 0, h / 2 - 20, w, "center")
    end
end
