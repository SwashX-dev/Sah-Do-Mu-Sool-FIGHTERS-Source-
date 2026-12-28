import { MessageFlags } from 'discord.js';
import { answer } from './commands.js';
import { GUILD_ID, describe } from './config.js';

const OPTIONS = { characters: 'fighter', notes: 'version' };

/**
 * Handles every kind of interaction. Anything from another server or a private message is dropped without a
 * reply. Only the server, the command and its option are read: never the member, the channel or a message.
 */
export function createHandler(game, log = console.error) {
  return async (interaction) => {
    if (interaction.guildId !== GUILD_ID) return;
    if (!interaction.isChatInputCommand()) return;
    try {
      const name = interaction.commandName;
      const value = OPTIONS[name] ? interaction.options.getString(OPTIONS[name]) : null;
      const embed = answer(game, name, value);
      if (!embed) return;
      await interaction.reply({ embeds: [embed], flags: MessageFlags.Ephemeral, allowedMentions: { parse: [] } });
    } catch (error) {
      log(`A command failed: ${describe(error)}`);
    }
  };
}
