import path from 'node:path';
import { fileURLToPath } from 'node:url';

/** The only server this bot answers in. Fixed in code so that a setting cannot widen it. */
export const GUILD_ID = '1587189676068966413';

export const REPO = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../..');

export function gameRepo(env = process.env) {
  return path.resolve(env.GAME_REPO || REPO);
}

export function token(env = process.env) {
  const value = (env.DISCORD_TOKEN ?? '').trim();
  if (!value) throw new Error('DISCORD_TOKEN is not set. See README.md.');
  return value;
}

/**
 * What may be logged about an error. Discord's request errors carry the URL and body of the request,
 * and the URL of a reply contains the interaction's token, so the error itself is never printed.
 */
export function describe(error) {
  return [error?.name ?? 'Error', error?.code, error?.status].filter((part) => part !== undefined).join(' ');
}
