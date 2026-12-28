/** Runs real interaction payloads through discord.js. Requests are captured and nothing reaches the network. */
import assert from 'node:assert/strict';
import { after, beforeEach, test } from 'node:test';
import { REST } from 'discord.js';
import { createClient } from '../src/client.js';
import { definitions } from '../src/commands.js';
import { GUILD_ID, gameRepo } from '../src/config.js';
import { createHandler } from '../src/handler.js';
import { loadGame } from '../src/gamedata.js';
import { register } from '../src/register.js';

const EPHEMERAL = 64;
const OTHER_GUILD = '100000000000000009';
const game = loadGame(gameRepo());
globalThis.fetch = () => assert.fail('a test tried to use the network');

let requests = [], logs = [], status = 204;
async function makeRequest(url, init) {
  requests.push({ url: String(url), method: init.method, body: init.body && JSON.parse(init.body) });
  return status === 204 ? new Response(null, { status })
    : new Response(JSON.stringify({ code: 10062, message: 'Unknown interaction' }), { status, headers: { 'content-type': 'application/json' } });
}
const client = createClient(game, { log: (line) => logs.push(line), rest: { makeRequest, retries: 0 } });
after(() => client.destroy());
beforeEach(() => { requests = []; logs = []; status = 204; });

function payload({ guild = GUILD_ID, type = 2, data }) {
  const user = { id: '100000000000000004', username: 'private-name', discriminator: '0', avatar: null, global_name: null };
  return {
    id: '100000000000000001', application_id: '100000000000000002', type, token: 'interaction-token', version: 1,
    channel_id: '100000000000000003', channel: { id: '100000000000000003', type: guild ? 0 : 1 },
    ...(guild ? { guild_id: guild, member: { user, roles: [], permissions: '0', joined_at: '2026-01-01T00:00:00Z', flags: 0 } } : { user }),
    locale: 'en-US', app_permissions: '0', entitlements: [], authorizing_integration_owners: {}, context: guild ? 0 : 1,
    attachment_size_limit: 1, data,
  };
}
const slash = (name, options = []) => ({ id: '100000000000000005', type: 1, name, options });
const OPTION = { characters: 'fighter', notes: 'version' };

async function send(raw) {
  client.actions.InteractionCreate.handle(raw);
  await new Promise((resolve) => setTimeout(resolve, 30));
}

test('the client asks for no intents', () => assert.equal(client.options.intents.bitfield, 0));

test('every registered command and choice answers privately', async () => {
  for (const { name, options } of definitions(game)) {
    const values = [null, ...options.flatMap((o) => o.choices.map((c) => c.value))];
    for (const value of values) {
      requests = [];
      await send(payload({ data: slash(name, value === null ? [] : [{ name: OPTION[name], type: 3, value }]) }));
      assert.equal(requests.length, 1, `${name} ${value}`);
      const [{ url, method, body }] = requests;
      assert.equal(method, 'POST');
      assert.match(url, /\/interactions\/100000000000000001\/interaction-token\/callback/);
      assert.equal(body.type, 4);
      assert.equal(body.data.flags, EPHEMERAL);
      assert.deepEqual(body.data.allowed_mentions.parse, []);
      assert.equal(body.data.embeds.length, 1);
      assert.doesNotMatch(JSON.stringify(body), /private-name|100000000000000004/);
    }
  }
  assert.deepEqual(logs, []);
  assert.equal(client.users.cache.size, 0);
});

test('other servers and private messages get no response', async () => {
  for (const guild of [OTHER_GUILD, null]) {
    for (const { name } of definitions(game)) await send(payload({ guild, data: slash(name) }));
    await send(payload({ guild, type: 4, data: slash('notes', [{ name: 'version', type: 3, value: '', focused: true }]) }));
  }
  assert.deepEqual([requests, logs], [[], []]);
});

test('buttons, forms, autocomplete and unknown commands get no response', async () => {
  await send(payload({ type: 4, data: slash('notes', [{ name: 'version', type: 3, value: '', focused: true }]) }));
  await send(payload({ type: 5, data: { custom_id: 'x', components: [] } }));
  await send(payload({ data: slash('leaderboard') }));
  const button = payload({ type: 3, data: { custom_id: 'x', component_type: 2 } });
  button.message = { id: '100000000000000006', channel_id: button.channel_id, author: button.member.user, content: '', components: [], embeds: [], attachments: [], mentions: [], mention_roles: [], type: 0, timestamp: '2026-01-01T00:00:00Z' };
  await send(button);
  assert.deepEqual([requests, logs], [[], []]);
});

test('the handler reads nothing about the member, channel or message', async () => {
  const allowed = new Set(['guildId', 'isChatInputCommand', 'commandName', 'options', 'reply']);
  const replies = [], read = new Set();
  const interaction = new Proxy({
    guildId: GUILD_ID, commandName: 'characters', isChatInputCommand: () => true,
    options: { getString: () => 'kyle' }, reply: async (message) => replies.push(message),
  }, { get(target, key) { read.add(key); return target[key]; } });
  await createHandler(game, assert.fail)(interaction);
  assert.equal(replies.length, 1);
  assert.deepEqual([...read].filter((key) => !allowed.has(key)), []);
});

test('a failed reply is logged without its token or content', async () => {
  status = 404;
  await send(payload({ data: slash('version') }));
  assert.equal(requests.length, 1);
  assert.deepEqual(logs, ['A command failed: DiscordAPIError[10062] 10062 404']);
});

test('registration touches the commands of the allowed server only', async () => {
  const sent = [];
  const rest = new REST({ retries: 0, makeRequest: async (url, init) => {
    sent.push({ url: new URL(url).pathname, method: init.method, body: init.body && JSON.parse(init.body) });
    return new Response(JSON.stringify({ id: '100000000000000002' }), { status: 200, headers: { 'content-type': 'application/json' } });
  } }).setToken('not-a-real-token');
  await register(rest, game);
  assert.deepEqual(sent.map(({ url, method }) => [method, url]), [
    ['GET', '/api/v10/applications/@me'],
    ['PUT', `/api/v10/applications/100000000000000002/guilds/${GUILD_ID}/commands`],
  ]);
  assert.deepEqual(sent[1].body, definitions(game));
});
