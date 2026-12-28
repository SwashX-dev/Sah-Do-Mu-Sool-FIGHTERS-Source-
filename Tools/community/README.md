# Dojo Guardian

An optional Discord bot for the official Sah Do Mu Sool: FIGHTERS server. It answers questions about the game from the files in this repository.

This folder contains source code only. The bot is not deployed and not registered with Discord. The game does not need it.

| Command | Answer | Source |
| --- | --- | --- |
| `/help` | The commands, and what each entry of the main menu does | `Source/UI/Screens/menu.gd` |
| `/characters [fighter]` | The roster, or one fighter's style, stats, special moves and ultimate | `Source/Characters/*/character.json` |
| `/version` | The version that the game's updater offers | `updater.json` |
| `/notes [version]` | Patch notes, up to the version that the updater offers | `Source/Data/patch_notes.json` |
| `/room` | How to create or join an online room | `Source/Networking/protocol.gd` and text in `src/commands.js` |

## Limits and privacy

- **One server.** The bot answers only in server `1587189676068966413`. The ID is fixed in `src/config.js`. Interactions from other servers and private messages get no response.
- **Private answers.** Only the person who used a command sees the answer. The bot never posts in a channel, sends direct messages, mentions anybody or shares invitations.
- **No server permissions.** It needs the `applications.commands` scope and nothing else. It requests no gateway intents, so it cannot read messages or list members.
- **No personal data.** It does not read who used a command, and it stores nothing. Logs contain error types and codes only. Fighter answers leave out body measurements.

It has no moderation, role management, tournaments, leaderboards, bug reports, room list or achievement checks. Those need extra permissions, stored data or a game server that does not exist.

## Test

You need Node.js 22.12 or newer. In this folder:

```sh
npm ci --ignore-scripts
npm test
```

`npm ci` downloads the packages from npm. The tests then run offline, without a token. They send sample commands through the real `discord.js` library and capture its requests.

`npm run register` without `--apply` prints the commands and sends nothing.

## Deploy

The server owner does these steps. The bot answers only while its process runs, so use a computer that stays on. It needs outgoing HTTPS and no open ports.

### 1. Create the application

In the [Discord Developer Portal](https://discord.com/developers/applications):

1. Create an application named **Dojo Guardian**.
2. Under **Installation**, turn off **User Install** and set the install link to **None**.
3. Under **Bot**, turn off **Public Bot** and leave all privileged intents off. Then create a token for step 3 below.
4. Under **General Information**, leave **Interactions Endpoint URL** empty. The bot receives commands over its own connection.

### 2. Get the files

Use a commit where `updater.json` has the same version as the game. The bot refuses to start otherwise, so that it cannot describe an unreleased version. During a release, wait until the new `updater.json` is on `main`. Do not use the release tag, because the manifest is recorded after it.

A normal clone works. To skip the large game assets, fetch only what the bot reads:

```sh
git clone --filter=blob:none --no-checkout REPOSITORY_URL fighters
cd fighters
git sparse-checkout set --no-cone \
  'updater.json' \
  'Source/project.godot' \
  'Source/Data/patch_notes.json' \
  'Source/Networking/protocol.gd' \
  'Source/UI/Screens/menu.gd' \
  'Source/Characters/*/character.json' \
  'Tools/community/'
git checkout main
cd Tools/community
npm ci --omit=dev --ignore-scripts
```

### 3. Add the token

Copy `.env.example` to `.env` and set `DISCORD_TOKEN`. Git ignores `.env`. On Linux, run `chmod 600 .env`.

Anybody with the token controls the bot. Never commit it or paste it into a chat. If it leaks, reset it in the Developer Portal.

### 4. Add the application to the server

Open this address as the server owner, with your application's ID in place of `APPLICATION_ID`:

```text
https://discord.com/oauth2/authorize?client_id=APPLICATION_ID&scope=applications.commands&guild_id=1587189676068966413&disable_guild_select=true
```

Check that Discord shows the official server and asks for no permissions beyond creating commands.

### 5. Register the commands and start

```sh
npm run register -- --apply
npm start
```

The log shows `Connected. Answering from game version …`. Use `/version` in the server to check the answer. To limit the commands to certain channels or roles, open **Server Settings → Integrations → Dojo Guardian**.

### Keep it running on Linux

Save this as `/etc/systemd/system/dojo-guardian.service`. Change the paths, and create the `dojo` user without administrator rights. That user must be able to read `.env`.

```ini
[Unit]
Description=Dojo Guardian
Wants=network-online.target
After=network-online.target

[Service]
User=dojo
WorkingDirectory=/srv/fighters/Tools/community
ExecStart=/usr/bin/node --env-file=.env src/bot.js
Restart=on-failure
RestartSec=30
NoNewPrivileges=true
ProtectSystem=strict
ProtectHome=true
PrivateTmp=true

[Install]
WantedBy=multi-user.target
```

Then run `sudo systemctl enable --now dojo-guardian`. `journalctl -u dojo-guardian` shows the log.

## After a game release

The bot reads the game files once, at startup. When the new `updater.json` is on `main`:

```sh
git pull
npm ci --omit=dev --ignore-scripts
npm run register -- --apply
```

Then restart the bot. Registering again adds new fighters and versions to the choices in Discord.

## Remove it

Stop the process, then remove **Dojo Guardian** under **Server Settings → Integrations**. Delete the application in the Developer Portal to make its token useless.
