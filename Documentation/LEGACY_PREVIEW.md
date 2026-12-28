# The Legacy Update · Development preview

The public game and updater stay on 1.1.2. This branch contains campaign work in progress. Use a separate Godot 4.7.2 test project and a fresh custom user directory to keep development saves separate from release profiles.

## Play through the dojo

Open Story Mode in Fight. My Fighter saves the active student, Dojo Hub opens the training floor and Continue Story advances to the first uncleared mission. Each mission awards one star for clearing, one for keeping every stock and one for its optional challenge. Replays keep the best rating and do not repay coins.

| Chapter | Missions | Final evaluation |
| --- | ---: | --- |
| The New Student | 15 | Kyle |
| The Rivalry | 15 | Kaden |
| The Dojo Championship | 15 | Survive Master George for 90 seconds |

The campaign includes duels, team matches, free-for-alls, gauntlets, weapon matches, recovery exercises, hit, damage and combo targets, survival and teammate protection. The three chapter files contain 151 lines of dialogue. Campaign length and balance still need playtesting.

## Implementation and limits

- Each chapter lives in Source/Data/Story. Stable mission IDs key the saved stars. StoryProgress commits first-clear coins and stars together.
- The creator stores five builds with 44 stars across 11 attributes, including at most one six. StoryBuild compiles the chosen body, moves, ultimate and equipment for local campaign play only. Mixed builds require further animation and collision testing.
- The five instructor records contain design values and temporary sparring configurations. Their bodies, portraits, signature techniques and weapons use existing assets. Master George has a campaign-only seven-star power setting of 130% damage. None of these records unlocks a new roster fighter.
- The daily claim pays 1,000 coins once per UTC day using the device clock. Patch notes are accessible in More.
- This branch retains the published rarity pools. No Master George drop, social or voice service, new music, mastery, new shop weapons or expanded character editor is included yet.

## Regression checks

Run Tests/story/test_campaign.gd and Tests/story/test_mission_start.gd as Godot scripts in an isolated test project. The first exercises progression, payout receipts, failure handling and reloads. The second creates a custom build, tests a daily claim, reloads the profile and advances each encounter for 220 simulation ticks. It checks startup only. Manual playthroughs, platform exports, multiplayer compatibility and upgrades remain open before a release.
