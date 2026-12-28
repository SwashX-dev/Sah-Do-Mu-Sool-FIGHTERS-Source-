import { Events } from 'discord.js';
import { createClient } from './client.js';
import { describe, gameRepo, token } from './config.js';
import { loadGame, requireReleased } from './gamedata.js';

let game, secret;
try {
  game = loadGame(gameRepo());
  requireReleased(game);
  secret = token();
} catch (error) {
  console.error(error.message);
  process.exit(1);
}

const client = createClient(game);
client.once(Events.ClientReady, () => console.log(`Connected. Answering from game version ${game.released}.`));
for (const signal of ['SIGINT', 'SIGTERM']) process.once(signal, () => client.destroy());

try {
  await client.login(secret);
} catch (error) {
  console.error(`Could not sign in: ${describe(error)}`);
  await client.destroy();
  process.exitCode = 1;
}
