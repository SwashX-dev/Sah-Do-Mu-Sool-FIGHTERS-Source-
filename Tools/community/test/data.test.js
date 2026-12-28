import assert from 'node:assert/strict';
import { cpSync, mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { after, test } from 'node:test';
import { answer, definitions } from '../src/commands.js';
import { describe, gameRepo, token } from '../src/config.js';
import { compare, loadGame, requireReleased } from '../src/gamedata.js';

const repo = gameRepo();
const read = (file) => readFileSync(path.join(repo, file), 'utf8');
const game = loadGame(repo);
const temporary = [];
after(() => temporary.forEach((folder) => rmSync(folder, { recursive: true })));

function checkEmbed(embed) {
  assert.ok(embed.title.length <= 256);
  assert.ok(embed.description.length > 0 && embed.description.length <= 4096);
  let total = embed.title.length + embed.description.length + (embed.footer?.text.length ?? 0);
  for (const field of embed.fields ?? []) {
    assert.ok(field.name.length > 0 && field.name.length <= 256);
    assert.ok(field.value.length > 0 && field.value.length <= 1024, field.name);
    total += field.name.length + field.value.length;
  }
  assert.ok(total <= 6000);
  assert.doesNotMatch(JSON.stringify(embed), /undefined|NaN|\[object|discord\.gg|discord\.com\/invite|@everyone|@here/i);
}

test('commands follow the limits of the Discord API', () => {
  const commands = definitions(game);
  assert.deepEqual(commands.map((c) => c.name), ['help', 'characters', 'version', 'notes', 'room']);
  for (const c of commands) {
    assert.match(c.name, /^[a-z]{1,32}$/);
    assert.ok(c.description.length <= 100, c.name);
    for (const o of c.options) {
      assert.ok(o.description.length <= 100);
      assert.ok(o.choices.length > 0 && o.choices.length <= 25);
      assert.equal(new Set(o.choices.map((choice) => choice.value)).size, o.choices.length);
    }
  }
  assert.ok(game.fighters.length <= 25, 'more fighters than Discord allows as choices, use autocomplete');
});

test('every answer fits into an embed', () => {
  for (const name of ['help', 'characters', 'version', 'notes', 'room']) checkEmbed(answer(game, name, null));
  for (const f of game.fighters) checkEmbed(answer(game, 'characters', f.id));
  for (const r of game.notes) checkEmbed(answer(game, 'notes', r.version));
  checkEmbed(answer(game, 'characters', 'nobody'));
  checkEmbed(answer(game, 'notes', '0.0.0'));
  assert.equal(answer(game, 'leaderboard', null), null);
});

test('fighters show the data of the game without body measurements', () => {
  const kyle = JSON.parse(read('Source/Characters/Kyle/character.json'));
  const shown = JSON.stringify(answer(game, 'characters', 'kyle'));
  for (const text of [kyle.name, kyle.weapon, kyle.ultimate, kyle.moves.special_n.name, `Speed **${kyle.stats.speed}**`]) {
    assert.ok(shown.includes(text), text);
  }
  for (const f of game.fighters) {
    assert.doesNotMatch(JSON.stringify(answer(game, 'characters', f.id)), /height|\d+ ?cm\b/i, f.name);
  }
});

test('notes stop at the version that the updater offers', () => {
  const all = JSON.parse(read('Source/Data/patch_notes.json')).releases;
  assert.equal(game.released, JSON.parse(read('updater.json')).version);
  assert.equal(game.notes[0].version, game.released);
  for (const r of all.filter((one) => compare(one.version, game.released) > 0 || !one.published)) {
    assert.match(answer(game, 'notes', r.version).title, /not found/);
  }
  assert.ok(compare('2.10.0', '2.9.9') > 0);
});

test('long notes are cut at the end of a line', () => {
  const line = 'x'.repeat(200);
  const release = { version: '9.0.0', name: 'Long', new_features: Array(40).fill(line) };
  const { description } = answer({ ...game, notes: [release] }, 'notes', null);
  assert.ok(description.length <= 4096);
  assert.ok(description.endsWith(`- ${line}\n\nThe complete text is in the game.`));
});

test('lines about a button on the game screen are left out', () => {
  const release = { version: '9.0.0', name: 'Test', community: ['Use the Discord button above to join.', 'Send gold.'] };
  const { description } = answer({ ...game, notes: [release] }, 'notes', null);
  assert.ok(description.includes('Send gold.') && !description.includes('button above'));
});

test('room guidance uses the names on the game screens', () => {
  const screens = read('Source/UI/Screens/online.gd') + read('Source/UI/Screens/lobby.gd');
  const { description } = answer(game, 'room', null);
  for (const name of ['Create Room', 'Join Room', 'Ready', 'Add CPU']) {
    assert.ok(screens.includes(`"${name}"`) && description.includes(`**${name}**`), name);
  }
  assert.ok(game.menu.find((m) => m.tab === 'Play').entries.some((e) => e.title === 'Play Online'));
  assert.ok(description.includes(`${game.room.codeLength}-character`));
  assert.ok(description.includes(`up to ${game.room.maxPlayers - 1} friends`));
});

test('the bot refuses files of an unreleased version', () => {
  assert.throws(() => requireReleased({ source: '2.1.0', released: '2.0.0' }), /2\.1\.0.*2\.0\.0/);
  assert.doesNotThrow(() => requireReleased({ source: '2.1.0', released: '2.1.0' }));
});

test('the files listed in the README are enough to run', () => {
  const readme = readFileSync(new URL('../README.md', import.meta.url), 'utf8');
  const folder = mkdtempSync(path.join(tmpdir(), 'dojo-guardian-'));
  temporary.push(folder);
  const patterns = [...readme.matchAll(/^ {2}'(.+?)'/gm)].map((m) => m[1]).filter((p) => p !== 'Tools/community/');
  assert.equal(patterns.length, 6);
  for (const pattern of patterns) {
    const files = pattern.includes('*') ? game.fighters.length && charactersOf(pattern) : [pattern];
    for (const file of files) cpSync(path.join(repo, file), path.join(folder, file));
  }
  assert.deepEqual(loadGame(folder), game);
});

function charactersOf(pattern) {
  assert.equal(pattern, 'Source/Characters/*/character.json');
  const names = game.fighters.map((f) => f.name.replaceAll(' ', ''));
  return names.map((name) => pattern.replace('*', name));
}

test('settings and errors never reveal a secret', () => {
  assert.throws(() => token({}), /DISCORD_TOKEN is not set/);
  assert.equal(token({ DISCORD_TOKEN: ' abc ' }), 'abc');
  const error = Object.assign(new Error('secret body'), { name: 'DiscordAPIError', code: 10062, status: 404, url: '/interactions/1/secret/callback' });
  assert.equal(describe(error), 'DiscordAPIError 10062 404');
  assert.match(readFileSync(new URL('../.env.example', import.meta.url), 'utf8'), /^DISCORD_TOKEN=\r?$/m);
});
