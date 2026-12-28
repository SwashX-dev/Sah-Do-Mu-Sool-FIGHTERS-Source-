import { readFileSync, readdirSync } from 'node:fs';
import path from 'node:path';

const SPECIALS = ['special_n', 'special_s', 'special_u', 'special_d'];

/** Reads every fact the bot can state. Throws when a file is missing or no longer has the expected shape. */
export function loadGame(repo) {
  const text = (file) => readFileSync(path.join(repo, file), 'utf8');
  const json = (file) => JSON.parse(text(file));

  const updater = json('updater.json');
  const released = version(updater.version, 'updater.json');
  const project = text('Source/project.godot');
  const protocol = text('Source/Networking/protocol.gd');

  return {
    released,
    title: required(updater.title, 'title in updater.json'),
    source: version(match(project, /^config\/version="(.+)"/m, 'config/version in project.godot'), 'project.godot'),
    notes: json('Source/Data/patch_notes.json').releases
      .filter((r) => r.published === true && compare(r.version, released) <= 0)
      .sort((a, b) => compare(b.version, a.version)),
    fighters: fighters(repo, json),
    menu: menu(text('Source/UI/Screens/menu.gd')),
    room: {
      codeLength: Number(match(protocol, /^const CODE_LENGTH := (\d+)/m, 'CODE_LENGTH in protocol.gd')),
      maxPlayers: Number(match(protocol, /^const MAX_PLAYERS := (\d+)/m, 'MAX_PLAYERS in protocol.gd')),
    },
  };
}

/** Keeps the bot from describing a version that players cannot download yet. */
export function requireReleased(game) {
  if (game.source !== game.released) {
    throw new Error(`These files are version ${game.source}, but updater.json offers players ${game.released}. ` +
      'Use a checkout where both match.');
  }
}

export function compare(a, b) {
  const [x, y] = [a, b].map((v) => v.split('.').map(Number));
  return x[0] - y[0] || x[1] - y[1] || x[2] - y[2];
}

/** Copies chosen fields only, so that new fields in character.json stay private until somebody adds them here. */
function fighters(repo, json) {
  const root = 'Source/Characters';
  const all = readdirSync(path.join(repo, root), { withFileTypes: true })
    .filter((entry) => entry.isDirectory())
    .map((entry) => json(`${root}/${entry.name}/character.json`))
    .sort((a, b) => a.order - b.order)
    .map((c) => ({
      id: c.id,
      name: c.name,
      rank: c.rank,
      style: c.style,
      weapon: c.weapon,
      description: c.description,
      signature: { name: c.signature.name, text: c.signature.text },
      ultimate: { name: c.ultimate, text: c.ultimate_description },
      stats: { ...c.stats },
      specials: SPECIALS.map((move) => c.moves[move].name),
      color: parseInt(c.theme.primary.slice(1), 16),
    }));
  return required(all.length && all, 'fighters in Source/Characters');
}

/** The tabs of the main menu with the title and description of each entry. */
function menu(script) {
  const tabs = JSON.parse(match(script, /^const SECTIONS := (\[.*\])$/m, 'SECTIONS in menu.gd'));
  const entries = [...script.matchAll(/^\t_entry\((\d+), "([^"]+)", "([^"]+)"/gm)];
  required(entries.length, 'entries in menu.gd');
  return tabs.map((tab, index) => ({
    tab,
    entries: entries.filter((e) => Number(e[1]) === index).map((e) => ({ title: e[2], text: e[3] })),
  }));
}

function match(text, pattern, what) {
  return required(pattern.exec(text)?.[1], what);
}

function version(value, where) {
  if (!/^\d+\.\d+\.\d+$/.test(value ?? '')) throw new Error(`No valid version in ${where}`);
  return value;
}

function required(value, what) {
  if (!value) throw new Error(`Could not read ${what}`);
  return value;
}
