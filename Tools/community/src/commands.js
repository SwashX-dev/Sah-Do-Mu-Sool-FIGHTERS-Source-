import { ApplicationCommandOptionType, ApplicationCommandType } from 'discord.js';

const GOLD = 0xf5c451;
const DESCRIPTION_MAX = 4096;
const CHOICES_MAX = 25;

/** The game's own headings for the parts of a release (Source/UI/Screens/patch_notes.gd). */
const SECTIONS = {
  story: 'Story Mode',
  event: 'OG Founders Event',
  minigames: 'Minigames',
  new_characters: 'New characters',
  new_features: 'New features',
  balance_changes: 'Balance changes',
  rewards: 'Grandmaster Trial & achievements',
  community: 'Gifts, codes & community',
  bug_fixes: 'Bug fixes',
  performance: 'Performance',
  known_issues: 'Known issues',
};

/** The slash commands in the form that Discord's API registers. */
export function definitions(game) {
  return [
    command('help', 'What this bot can answer, and where to find things in the game'),
    command('characters', 'See the roster, or the style, stats and moves of one fighter',
      option('fighter', 'The fighter to look up', game.fighters.map((f) => ({ name: f.name, value: f.id })))),
    command('version', 'The version that the game\'s updater offers right now'),
    command('notes', 'Read the patch notes of a release',
      option('version', 'Leave this empty for the newest release', game.notes.map((r) => ({ name: r.version, value: r.version })))),
    command('room', 'How to create or join an online room'),
  ];
}

/** The embed that answers a command, or null for a command this version does not know. */
export function answer(game, name, value) {
  switch (name) {
    case 'help': return help(game);
    case 'characters': return value === null ? roster(game) : fighter(game, value);
    case 'version': return release(game);
    case 'notes': return notes(game, value);
    case 'room': return room(game);
    default: return null;
  }
}

function help(game) {
  const commands = definitions(game).map((c) => `\`/${c.name}\` ${c.description}`);
  const tabs = game.menu.map(({ tab, entries }) =>
    [`**${tab}**`, ...entries.map((e) => `${e.title}: ${e.text}`)].join('\n'));
  return embed('Game help', [...commands, '', 'Only you can see the answers.', '', '__Main menu__', tabs.join('\n\n')].join('\n'));
}

function roster(game) {
  return embed('Fighters', [
    ...game.fighters.map((f) => `**${f.name}** · ${f.rank} · ${f.weapon} · ${f.ultimate.name}`),
    '', 'Pick a name in `/characters` for stats and moves.',
  ].join('\n'));
}

function fighter(game, id) {
  const f = game.fighters.find((one) => one.id === id);
  if (!f) return embed('Fighter not found', 'Use `/characters` without a name to see the roster.');
  const stats = Object.entries(f.stats).map(([key, stars]) => `${label(key)} **${stars}**`).join(' · ');
  return {
    ...embed(f.name, f.description, f.color),
    fields: [
      field('Rank', f.rank, true),
      field('Style', f.style, true),
      field('Weapon', f.weapon, true),
      field(`Signature: ${f.signature.name}`, f.signature.text),
      field(`Ultimate: ${f.ultimate.name}`, f.ultimate.text),
      field('Special moves', f.specials.join(' · ')),
      field('Stats in stars', stats),
    ],
    footer: { text: `Version ${game.released}` },
  };
}

function release(game) {
  return embed(`Version ${game.released}`, [
    game.title, '',
    'This is the version the game\'s updater offers. Everyone in an online room needs the same version.',
    'Use `/notes` to see what changed.',
  ].join('\n'));
}

function notes(game, version) {
  const entry = version === null ? game.notes[0] : game.notes.find((r) => r.version === version);
  if (!entry) return embed('Patch notes not found', 'Use `/notes` without a version for the newest release.');
  const lines = [];
  for (const [key, items] of Object.entries(entry)) {
    if (!Array.isArray(items)) continue;
    // Some lines describe a button next to them on the game's screen, which does not exist here.
    const shown = items.filter((item) => !/\bbutton (above|below)\b/i.test(item));
    if (shown.length) lines.push('', `**${SECTIONS[key] ?? label(key)}**`, ...shown.map((item) => `- ${item}`));
  }
  return embed(`${entry.display_version ?? entry.version}: ${entry.name}`, lines.join('\n').trim());
}

function room(game) {
  const { codeLength, maxPlayers } = game.room;
  return embed('Play online', [
    `**Host:** open **Play**, then **Play Online**, and choose **Create Room**. Send the ${codeLength}-character code to up to ${maxPlayers - 1} friends.`,
    '**Friends:** choose **Join Room** in the same menu and enter the code.',
    '**Everyone:** select **Ready**. The match starts when all players are ready.', '',
    '- **Add CPU** fills an open slot.',
    `- Everyone needs the same game version. The current one is ${game.released}.`,
    '- The room closes when the host leaves.',
    '- Players in a room connect directly and can see each other\'s IP address. Share codes only with people you trust.', '',
    'This bot cannot see, create or join rooms.',
  ].join('\n'));
}

function embed(title, description, color = GOLD) {
  return { title, description: clip(description), color };
}

function field(name, value, inline = false) {
  return { name, value, inline };
}

/** Cuts at the end of a line, so that no sentence is shown in half. */
function clip(text) {
  if (text.length <= DESCRIPTION_MAX) return text;
  const more = '\n\nThe complete text is in the game.';
  const room = DESCRIPTION_MAX - more.length;
  return text.slice(0, text.lastIndexOf('\n', room)).trimEnd() + more;
}

function label(key) {
  const words = key.replaceAll('_', ' ');
  return words[0].toUpperCase() + words.slice(1);
}

function command(name, description, ...options) {
  return { type: ApplicationCommandType.ChatInput, name, description, options };
}

function option(name, description, choices) {
  return { type: ApplicationCommandOptionType.String, name, description, required: false, choices: choices.slice(0, CHOICES_MAX) };
}
