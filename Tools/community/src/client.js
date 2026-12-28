import { Client, Events, Options } from 'discord.js';
import { describe } from './config.js';
import { createHandler } from './handler.js';

/** A client that receives slash commands and nothing else: no intents, no presence, no stored users or messages. */
export function createClient(game, { log = console.error, rest } = {}) {
  const client = new Client({
    intents: [],
    allowedMentions: { parse: [] },
    makeCache: Options.cacheWithLimits({ MessageManager: 0, UserManager: 0, GuildMemberManager: 0 }),
    ...(rest && { rest }),
  });
  client.on(Events.InteractionCreate, createHandler(game, log));
  client.on(Events.Error, (error) => log(`Connection error: ${describe(error)}`));
  return client;
}
