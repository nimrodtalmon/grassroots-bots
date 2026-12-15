# Grassroots Bots

Scripted persons on the Grassroots network, to befriend and play with from the
Grassroots App (Android test build: https://talmonlab.bgu.ac.il/demos/grassroots-app/).
A bot is an ordinary person's agent of the app (GLP, Udi Shapiro's
[GLP](https://github.com/EShapiro2/GLP)), whose person is a script: it accepts
whoever opens its link, befriends them, takes the apps it is offered, and plays.

| bot | where | page (key and current invitation link) |
|---|---|---|
| the cloud bot | a GitHub machine, a run of up to six hours, each starting the next under a new key | https://raw.githubusercontent.com/nimrodtalmon/grassroots-bots/cloud/bot.txt |
| the studio bot | Nimrod's studio PC, one key that stays | https://raw.githubusercontent.com/nimrodtalmon/grassroots-bots/studio/bot.txt |

To play: in the app, Settings, Accept a device, and paste the bot's key; then
Add someone, Open a link you got, and paste its link; befriend it, and start a
game.  A link admits one person and lasts an hour; the bot makes a new one
after each new friend and every 45 minutes.

The bot also gives its apps to each new friend (Chess, Tic-Tac-Toe): the
program itself, with its developer's warranty, travels to you over the
friend channel (GPD:3, Offer), and your Home asks whether to install it
(GPD:4).  No store and no server is involved: apps pass from friend to
friend.

## How it is built

The bot's code lives here, beside the GLP code it runs on, which it does not
copy: each run checks out GLP (Nimrod's fork, `nimrodtalmon/GLP-nimrod`,
branch `gpm-integration` by default) and lays this repository's `overlay/` on
it, then runs `servers/gbot`.

- `overlay/glp_multiagent/lib/grassroots_bot.dart` --- the script: a person
  who accepts, befriends, installs and plays (Chess, Tic-Tac-Toe), its moves
  picked by the logic packages.
- `overlay/servers/gbot/bin/gbot.dart` --- the bot on a machine: a headless
  agent on the real network, its page on port 6001 (`status.json`,
  `/newlink`), its state saved every three minutes.
- `overlay/servers/gbot/bin/e2e.dart` --- a local check: a rendezvous server,
  the bot and a person on one machine (`--restart-bot`, `--wait N`, `--save`).
- `overlay/servers/gbot/bin/probe.dart` --- a person on the real network:
  accepts the bot, opens its link, befriends it, and with `--play` plays.
- `.github/workflows/cloud-bot.yml` --- the cloud bot; publishes its page on
  the branch `cloud`.
- `.github/workflows/probe.yml` --- the probe: a person on another GitHub
  machine plays a whole game with a bot (input `page`: `cloud` or `studio`;
  `wait`, seconds before it opens the link; `reuse`, the same key as before).
  A headless person has no attestation, so it sends its key to the branch
  `accept`, whose keys both bots accept.
- `studio/` --- the studio bot: `update.ps1` brings GLP and this repository up
  to date and builds the apps; `run.ps1` runs the bot (started at login);
  `publish.ps1` publishes its page on the branch `studio`.

## Run locally

```bash
git clone -b gpm-integration https://github.com/nimrodtalmon/GLP-nimrod glp
cp -r overlay/. glp/
cd glp/glp_runtime && dart pub get && for p in chess/chess tictactoe/tictactoe; do printf ':artefact ../programs/gce/%s ../programs/social/graph/core\n:quit\n' $p | dart run bin/glp_repl.dart; done
cd ../servers/gbot && dart pub get && dart run bin/e2e.dart --programs ../../programs   # --tictactoe: a game of Tic-Tac-Toe after the chess move
```
