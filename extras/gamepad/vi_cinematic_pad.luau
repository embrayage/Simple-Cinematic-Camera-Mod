-- Optional gamepad shortcuts for Simple Cinematic Camera Mod (Vise Luau script).
-- Optional addon: copy this file next to the generated
-- scripts/vi_cinematic.luau in the runner's Vise "scripts" folder. Vise
-- hot-reloads it. To remove it, delete the file.
--
-- Hold the MODIFIER button, then TAP one of:
--   NEXT_BUTTON  -> next plan in the catalog (and hold it)
--   PREV_BUTTON  -> previous plan (and hold it)
--   LOCK_BUTTON  -> hold the current shot (never releases; safe to tap twice)
--
-- Optional: a short tap of RELEASE_BUTTON (without the modifier) releases the
-- manual hold so the game's own camera logic takes over again. Disabled by default.
--
-- Limits:
--  * Vise scripts can read pad buttons but cannot consume them, so every button
--    here also reaches the game. Choose buttons that do nothing useful for you
--    while in vehicle-cinematic mode (see the game's own controls).
--  * The default modifier is LB. R3 is deliberately avoided because it switches
--    cinematic cameras in the game. LB is not consumed either; change the
--    modifier below if it conflicts with your preferred game controls.
--  * Every request replaces the previous one that is still being prepared, so
--    wait for the plan to become active (about a second) before the next tap.
--    COOLDOWN_SECONDS enforces a minimum gap.
--  * Requires the updated main UI with vi_cinematic.step and vi_cinematic.hold
--    support. Steps are relative to the engine's active plan, including changes
--    made by keyboard.

-- ===== CONFIGURATION =====
local MODIFIER_BUTTON = "LB"          -- hold (left shoulder). Names: see vise.input pad button names.
local NEXT_BUTTON = "DPAD_RIGHT"
local PREV_BUTTON = "DPAD_LEFT"
local LOCK_BUTTON = "DPAD_DOWN"
local RELEASE_BUTTON = ""             -- e.g. "R3": a short tap releases the hold. "" disables it.
local TAP_MAX_SECONDS = 0.45          -- a press longer than this is not a tap (R3 held looks behind)
local COOLDOWN_SECONDS = 1.5
local DEBUG_LOG = false               -- true: log every button seen (diagnosis)
-- =========================

local elapsed = 0
local lastFire = -100
local releaseDown = false
local releaseStart = 0
local releaseWithModifier = false

local function dbg(text)
    if DEBUG_LOG then
        vise.log("[VI-Cam-Pad] " .. text)
    end
end

local function ready()
    return (elapsed - lastFire) >= COOLDOWN_SECONDS
end

local function step(delta)
    if not ready() then
        dbg("ignored (cooldown)")
        return
    end
    lastFire = elapsed
    vise.events.emit("vi_cinematic.step", delta)
    vise.log("[VI-Cam-Pad] " .. (if delta > 0 then "next plan" else "previous plan"))
end

local function lock()
    if not ready() then
        dbg("ignored (cooldown)")
        return
    end
    lastFire = elapsed
    vise.events.emit("vi_cinematic.hold")
    vise.log("[VI-Cam-Pad] hold current shot")
end

vise.log("[VI-Cam-Pad] ready: hold " .. MODIFIER_BUTTON .. " and tap " .. NEXT_BUTTON .. " / " .. PREV_BUTTON .. " / " .. LOCK_BUTTON)

vise.on_tick(function(dt)
    if type(dt) == "number" and dt > 0 and dt < 1 then
        elapsed += dt
    end
    -- Read every edge each tick so none is missed.
    local nextTap = vise.input.pad_just_pressed(NEXT_BUTTON)
    local prevTap = vise.input.pad_just_pressed(PREV_BUTTON)
    local lockTap = vise.input.pad_just_pressed(LOCK_BUTTON)
    local modifierDown = vise.input.pad_is_down(MODIFIER_BUTTON)
    if modifierDown then
        if nextTap then
            dbg(MODIFIER_BUTTON .. " + " .. NEXT_BUTTON)
            step(1)
        elseif prevTap then
            dbg(MODIFIER_BUTTON .. " + " .. PREV_BUTTON)
            step(-1)
        elseif lockTap then
            dbg(MODIFIER_BUTTON .. " + " .. LOCK_BUTTON)
            lock()
        end
    end
    -- Optional release: a short tap of RELEASE_BUTTON on its own hands control back to the game.
    if RELEASE_BUTTON ~= "" then
        local down = vise.input.pad_is_down(RELEASE_BUTTON)
        if down and not releaseDown then
            releaseStart = elapsed
            releaseWithModifier = modifierDown
        end
        if down and modifierDown then
            releaseWithModifier = true
        end
        if releaseDown and not down then
            if (not releaseWithModifier) and (elapsed - releaseStart) <= TAP_MAX_SECONDS then
                vise.events.emit("vi_cinematic.release")
                vise.log("[VI-Cam-Pad] release hold")
            else
                dbg(RELEASE_BUTTON .. " ignored (held or used with the modifier)")
            end
        end
        releaseDown = down
    end
end)
