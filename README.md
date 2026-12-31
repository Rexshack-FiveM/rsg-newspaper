# rsg-newspaper

> **For FiveM for GTA V Enhanced only.** Not tested on a live server.

A newspaper round, as an easy starter job. Players sign up at the Los Santos Meteor, get a motorbike with a bundle of papers and throw one onto each of ten doorsteps before the clock runs out. It follows the game's own newspaper round from A Safehouse in the Hills: the same office, the same newspaper to throw and the same rule that every paper adds time.

1. Go to the **Los Santos Meteor** (motorbike icon on the map, in Strawberry) and sign up. This makes newspaper rider your working job; switch between jobs with `/jobs`.
2. Choose **Start shift** at the door. A Dinka Thrust with a full tank appears outside.
3. Get on, and the clock starts. All ten doorsteps are on your map, with the route to the nearest one that is left.
4. Near a doorstep: hold **aim**, look at the blue ring and press **attack**. You can throw from the bike or on foot, and a miss costs nothing but time.
5. When all papers are delivered or the time is up you are paid. Stop at the Meteor for the next bundle, in another part of the city.
6. End the shift at the door, or anywhere with `/papershift`.

## Install
1. Requires rsg-core 2.21.0 or newer (it adds the `newspaper` job). Add `ensure rsg-newspaper` to server.cfg after it.
2. With rsg-inventory, version 2.18.0 or newer is needed to hold the game's newspaper. With an older one the paper is thrown with **E** instead.
3. rsg-target, rsg-fuel, rsg-economy (1.6.0 adds the wage), rsg-reputation, rsg-jobcentre and rsg-anticheat are used when they run.
4. No database tables and nothing to import.
5. If you keep your own rsg-core config, add this to `Config.Jobs`: `newspaper = { label = 'Newspaper Rider', grades = { [0] = 'Junior Rider', [1] = 'Rider', [2] = 'Senior Rider' } },`

Settings: `shared/config.lua` (pay, clock, distances) and `shared/locations.lua` (office, areas and doorsteps). Language: `setr rsg_locale "en"` (en, de, el, es, fr, ja, nl, pl, pt-br, ro).

See DOCS.md for details and for what to check in game.

## Discord log
Uses the shared webhook system of rsg-core, channel `newspaper`. Set `set rsg_webhook_newspaper "https://discord.com/api/webhooks/..."` (or the default `set rsg_webhook`) in server.cfg. Nothing is sent until a webhook is set.
Logged: new riders (`Config.LogHire`), the end of every shift with papers and earnings (`Config.LogShift`), rounds given by staff and, off by default, every finished round (`Config.LogRuns`).

## Support
- https://buymeacoffee.com/rexshack
- https://rexshack.tebex.store

## License
Copyright (C) 2026 RexShack. Released under the [GNU General Public License v3.0](LICENSE) (GPLv3).
