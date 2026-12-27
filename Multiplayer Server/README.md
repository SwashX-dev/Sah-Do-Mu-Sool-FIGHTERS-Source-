# Multiplayer Server (optional)

The game works online without anything in this folder. Players find each other through public MQTT brokers and
then connect directly. Host these parts only if you want your own infrastructure or need the relay fallback.

| Part | What it does | When you need it |
| --- | --- | --- |
| Public MQTT brokers (built in) | Carry a few encrypted messages while two players connect | Default. Nothing to host |
| Public STUN servers (built in) | Tell each player their own public address | Default. Nothing to host |
| `server.js` | Replaces the public brokers, and hands out short-lived relay credentials | You do not want to depend on public brokers, or you run a relay |
| TURN relay (coturn) | Carries the match when a direct connection is impossible | Players on strict networks: some mobile, school, office and carrier-grade NAT connections |

The server sees a derived room id and encrypted data. It never sees room codes, names or player addresses inside the
messages. Like any server it sees the address each connection comes from. It does not log it.

## Run the signaling server

```
npm ci
npm start          # port 8787
npm test
```

With Docker:

```
docker build -t sdms-signaling .
docker run -p 8787:8787 sdms-signaling
```

`GET /health` returns the number of rooms and clients.

| Variable | Default | Meaning |
| --- | --- | --- |
| `PORT` | 8787 | Listening port |
| `TRUST_PROXY` | off | Set to `1` only behind a reverse proxy, so limits use the real address from `X-Forwarded-For` |
| `TURN_URLS` | none | Comma separated, for example `turn:relay.example.org:3478` |
| `TURN_SECRET` | none | Shared secret, the same as `static-auth-secret` in coturn |
| `MAX_ROOMS` | 2000 | Rooms at the same time |
| `MAX_PER_ADDRESS` | 20 | Open connections per address |
| `MAX_CONNECTS_PER_MINUTE` | 60 | New connections per address |
| `ROOM_TTL_MINUTES` | 240 | A room is closed after this time |
| `IDLE_SECONDS` | 90 | Silent connections are dropped |

The server speaks plain WebSocket. Put it behind something that adds TLS (a hosting platform, Caddy or nginx) and use a
`wss://` address in the game.

## Point the game at it

Edit `Source/Networking/network_config.json` before building, or place a file with the same keys at
`user://network_config.json` on a player's machine:

```json
{ "signaling_url": "wss://signal.example.org" }
```

The own server is tried first. The public brokers join in after 2.5 seconds, so both players still meet if the server is
down. Set `"mqtt_brokers": []` to use only your server.

## Relay (TURN)

1. Install coturn on a machine with a public address and use `turnserver.example.conf` as the starting point.
2. Open UDP 3478 and UDP 49160 to 49260.
3. Start the signaling server with `TURN_URLS` and `TURN_SECRET`. Players get a login that expires after four hours, so
   no credentials are stored in the game or in this repository.

Without the signaling server, a relay can be listed directly:
`"turn": [{"urls": ["turn:relay.example.org:3478"], "username": "..", "credential": ".."}]`. Anything placed in the game
files can be read by every player. Never commit it.

`"force_relay": true` sends all traffic through the relay, which is the quickest way to test one.

Only TURN over UDP is supported. A network that blocks all UDP cannot play online.

## Where to host

Check the current terms before you choose, free plans change often.

- **Signaling:** any host that runs a small Node process and allows WebSockets, such as Fly.io, Render, Railway or a small
  virtual server. Plans that put idle apps to sleep add a delay to the first connection. The public brokers cover that gap.
- **Relay:** a small virtual server with a public address and open UDP ports. Platforms that only offer HTTP cannot run
  it. Managed TURN services work too: use the `turn` entry above.
