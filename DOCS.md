# rsg-newspaper documentation

> **For FiveM for GTA V Enhanced only.** Not tested on a live server.

## Overview
A newspaper round for players. The server picks the doorsteps, runs the clock, checks positions and pays. The client shows the route, puts the papers in the rider's hand and sees where a paper lands.

## Requirements
rsg-core 2.21.0 or newer (job `newspaper`, Discord channel `newspaper`). Optional: rsg-inventory 2.18.0 (export `LendWeapon`), rsg-target (without it a marker and the E key are used), rsg-fuel, rsg-economy, rsg-reputation, rsg-jobcentre, rsg-anticheat.

## A shift
| Stage | What happens |
|---|---|
| `mount` | The bike is loaded. The clock starts when the rider gets on |
| `deliver` | The doorsteps can be served in any order. The route always goes to the nearest one |
| `return` | All papers are delivered or the time is up. The round is paid, and stopping the bike within `ReturnRadius` of the office loads the next bundle and refills the tank |

A shift ends when the rider ends it, changes job, is knocked out, wrecks the bike, stays off it for `IdleSeconds` or needs longer than `RunTimeout` for a round or the way back. Papers delivered so far are paid, except after a logout: a round that is broken off that way pays nothing. The bike is removed 6 seconds later (at once on logout).

## Areas and doorsteps
Seven areas: Davis, El Burro Heights, Mirror Park, Vespucci, Rockford Hills, Richman and Vinewood Hills. The first round of a shift is always the first area in the list, the closest one. After that it is a random other area, never the same twice in a row. Each round picks `Stops` random doorsteps of the area.

## The clock
The server measures the round (straight lines, always to the nearest doorstep) and gives `Clock.extra` seconds plus that distance at `Clock.speed` metres a second. `Clock.start` of it (40%), plus the way to the first doorstep, is on the clock at the start. The rest is divided over the papers, so every paper adds time. A Davis round has about 5 minutes in all, a Mirror Park round about 10.

## Throwing
- The rider holds the game's own newspaper (`WEAPON_NEWSPAPER`). It does no damage and never runs out. rsg-inventory normally removes every weapon that is not an item, so it is lent with its export `LendWeapon`.
- A rider who takes out a weapon of their own keeps it. The papers come back when that weapon is put away.
- A paper counts when it lies within `HitRadius` metres of the doorstep, and no more than `HitHeight` metres above or below it. It stays there until the next bundle.
- When the newspaper cannot be used (older rsg-inventory, or a game build without it), the rider looks at the doorstep and presses E, and a bundle of papers is thrown as an object.
- Papers can also be thrown on foot within `ThrowDistance`, for houses behind a gate.

## Pay
- Every paper: the `pay` of the area, $5 in Davis to $11 in the hills.
- All papers delivered: `Pay.bonus` ($10) and a tip of up to `Pay.tip` ($20). The tip is full with `TipSeconds` left on the clock, and smaller with less.
- rsg-economy's fare multiplier is applied to all of it. Ledger reason: `job:newspaper`.
- A full round pays $60 to $80 in Davis and up to $140 in the hills. The wage per payday is set in rsg-economy `Config.Payroll.Wages.newspaper`.

## Reputation
Needs rsg-reputation (optional). The points go to its Citizen track: 2 for a round with at least half of the papers delivered, 4 with all of them. Change them in `Config.Reputation`, or set it to `false` for none.

## Configuration
`shared/config.lua`:
| Option | Purpose |
|---|---|
| `Job`, `Grade`, `OpenHiring` | Job name in rsg-core, grade for new riders, and whether anyone may sign up |
| `CounterDistance`, `UseTarget`, `Command`, `Blip` | The office door, rsg-target, shift command and map icon |
| `TestCommand`, `Ace` | Staff command and the permission for it |
| `Bike` | Model, plate letters and fuel |
| `Stops`, `Weapon`, `HitRadius`, `HitHeight`, `ThrowDistance` | Papers in a bundle, and what counts as a hit |
| `Clock` | Time for a round (see above) |
| `Pay`, `TipSeconds`, `PayTo` | Pay (see above) and the account it goes to |
| `Reputation` | Reputation points (see above) |
| `ReturnRadius`, `RunTimeout`, `IdleSeconds`, `StartCooldown` | Where new papers are loaded, and timers in seconds |
| `MaxSpeed` | Fastest believable speed between two doorsteps in m/s |
| `PanelPosition` | `right`, `left`, `top-left` or `top` |
| `LogHire`, `LogShift`, `LogRuns` | Discord log switches |

`shared/locations.lua` holds the office, the parking bays (a bay with a vehicle within 2.5 m is skipped) and `Config.Areas`. A new area needs a text `area_<id>` in every locale file.

## Commands
- `/papershift` starts a shift at the office and ends it anywhere (`Config.Command`).
- `/paperround <area>` (staff, on a shift) gives a new round in that area at once: `davis`, `burro`, `mirror`, `vespucci`, `rockford`, `richman` or `vinewood` (`Config.TestCommand`). The round it replaces is not paid.

## Exports
Client: `IsOnShift()`. Server: `IsOnShift(src)`, and `GetRiders()` with the server ids of everyone on a shift.

## Database
None. Nothing to import. A shift is not kept after a logout or restart.

## Security
Position, job, stage and clock are checked on the server for every paper. The client only says which doorstep of the round a paper landed on; it sends no positions or amounts. The server cannot see where a paper lands, so a modified client could claim a hit while it is within `ThrowDistance` of the doorstep: it still has to ride the whole round. A doorstep is closed before it is paid. A paper that is faster than `MaxSpeed` allows is refused and reported to rsg-anticheat (`newspaper_round`).

## Check in game
- The office door and the parking bays. Both come from the game's own script.
- Throwing from the bike: whether the paper reaches the porch, and whether a landed paper is always counted.
- The doorsteps, most of all in the hills. The game loads the porches of its own round from its servers, so these are the doorsteps where the game puts pumpkins at Halloween. Some may be behind a gate; those can be done on foot.
- Whether the time for each area feels right (`Clock`).

Languages: en, de, el, es, fr, ja, nl, pl, pt-br, ro.

## Discord log
Uses the shared webhook system of rsg-core, channel `newspaper`. Set `set rsg_webhook_newspaper "https://discord.com/api/webhooks/..."` (or the default `set rsg_webhook`) in server.cfg. Nothing is sent until a webhook is set.
Events: `hire`, `shift`, `round` (`Config.LogHire`, `LogShift`, `LogRuns`) and `test`. Use `/webhooktest newspaper` to check it.

## Support
https://buymeacoffee.com/rexshack · https://rexshack.tebex.store
