Config = {}

Config.Job = 'newspaper'   -- job name in rsg-core Config.Jobs
Config.Grade = 0           -- grade a new rider gets
Config.OpenHiring = true   -- anyone may sign up at the office; false: only staff or a boss can give the job

Config.CounterDistance = 3.0 -- metres from the office to sign up and start or end a shift
Config.UseTarget = true      -- rsg-target at the office; without it a marker and the E key are used
Config.Command = 'papershift' -- starts a shift at the office, ends it anywhere (false for none)
Config.TestCommand = 'paperround' -- staff (Config.Ace), on a shift: /paperround <area> gives a new round there (false for none)
Config.Ace = 'rsg.admin'
Config.Blip = { sprite = 226, colour = 3, scale = 0.8 } -- office blip (false for none)

Config.Bike = { model = 'thrust', plate = 'NEWS', fuel = 100 } -- plate: up to 4 letters, a number is added. Refuelled with every new bundle

Config.Stops = 10            -- papers in a bundle: one for each doorstep of the round
Config.Weapon = 'WEAPON_NEWSPAPER' -- the game's own newspaper to throw. It does no damage
Config.HitRadius = 5.0       -- metres from the doorstep that count, and how much higher or lower
Config.HitHeight = 3.0
Config.ThrowDistance = 50.0  -- the rider must be this close to the doorstep when the paper lands (checked by the server)

-- The clock starts when the rider gets on the bike. The time for a round follows its length (straight lines between the doorsteps):
-- extra seconds, plus the distance at this speed. Part of it is on the clock at the start, the rest is added with every paper.
Config.Clock = { extra = 90, speed = 8.0, start = 0.4 }

-- Pay in dollars, paid when the round or the shift ends. rsg-economy's fare multiplier is applied on top of all of it.
-- What one paper pays is set for each area in shared/locations.lua.
Config.Pay = {
    bonus = 10,              -- every paper of the round delivered
    tip = 20,                -- extra with every paper delivered and TipSeconds or more left; less time gives a smaller part of it
}
Config.TipSeconds = 120
Config.PayTo = 'cash'        -- 'cash' or 'bank'

-- Reputation for honest work (needs rsg-reputation; its daily limits apply). false for none; 0 switches one part off.
Config.Reputation = {
    track = 'citizen',
    half = 2,                -- a round with at least half of the papers delivered
    full = 4,                -- a round with all of them (instead of half)
}

Config.ReturnRadius = 25.0   -- stop the bike this close to the office for the next bundle
Config.RunTimeout = 1500     -- seconds for one round and the way back before the shift ends
Config.IdleSeconds = 300     -- off the bike this long: the shift ends
Config.StartCooldown = 60    -- seconds between the start of two shifts
Config.MaxSpeed = 60.0       -- m/s; papers delivered faster than this allows are refused and reported to rsg-anticheat

Config.PanelPosition = 'right' -- the on-screen panel: 'right', 'left', 'top-left' or 'top'

-- Discord log (rsg-core webhook channel "newspaper").
Config.LogHire = true
Config.LogShift = true   -- one entry when a shift ends: papers and earnings
Config.LogRuns = false   -- one entry for every finished round
