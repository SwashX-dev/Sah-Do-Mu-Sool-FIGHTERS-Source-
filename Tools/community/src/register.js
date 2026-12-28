import { pathToFileURL } from 'node:url';
import { REST, Routes } from 'discord.js';
import { definitions } from './commands.js';
import { GUILD_ID, describe, gameRepo, token } from './config.js';
import { loadGame, requireReleased } from './gamedata.js';

/** Replaces this application's commands in the one allowed server. Commands of other bots are not affected. */
export async function register(rest, game) {
  const application = await rest.get(Routes.currentApplication());
  await rest.put(Routes.applicationGuildCommands(application.id, GUILD_ID), { body: definitions(game) });
}

async function main() {
  let game, rest;
  const apply = process.argv.includes('--apply');
  try {
    game = loadGame(gameRepo());
    if (apply) {
      requireReleased(game);
      rest = new REST().setToken(token());
    }
  } catch (error) {
    console.error(error.message);
    process.exitCode = 1;
    return;
  }
  if (!apply) {
    console.log(JSON.stringify(definitions(game), null, 2));
    console.log(`Preview only, nothing was sent. Add --apply to register these commands in server ${GUILD_ID}.`);
    return;
  }
  try {
    await register(rest, game);
    console.log(`Registered the commands in server ${GUILD_ID}.`);
  } catch (error) {
    console.error(`Could not register the commands: ${describe(error)}`);
    process.exitCode = 1;
  }
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? '').href) await main();
