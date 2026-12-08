# eternal-sparks

A Godot roguelike.

| Location | Contents |
| --- | --- |
| `scenes/levels/` | Standalone rooms and the procedural dungeon |
| `scenes/actors/` | Player, enemies, and bosses |
| `scenes/practice/` | Enemy Playground and Weapon Range |
| `scenes/ui/`, `scenes/shop/` | Interface and shop scenes |
| `scenes/combat/`, `scenes/effects/`, `scenes/items/`, `scenes/props/` | Reusable gameplay scenes |
| `scripts/` | Gameplay code grouped by feature |
| `sprites/`, `sounds/`, `fonts/`, `Shaders/` | Runtime art, audio, fonts, and shaders |
| `resources/` | Loot, currency, and status-effect resources |
| `enemies_webp/`, `player_characters/` | Source sprites |
| `tools/`, `tests/`, `docs/` | Generators, regression checks, and project notes |

Open [Enemy Playground](scenes/practice/Enemy_Playground.tscn) or [Weapon Range](scenes/practice/Weapon_Range.tscn) and press **F6** to run that scene.

Right-click for a short, mana-free strike with any weapon equipped. When an enemy crowds the muzzle, strike to push it back and make room to fire.

**New Game** starts a three-floor run through Forest, Ice, and Frozen Ruins. Choose a Pistol, Spear, or Ember Staff, then pick a starting buff. Defeat the Dark Knight, Goblin Giant, and Zombie Man in order. The first two bosses award a buff and open a floor summary with **Descend** and **Save & Menu**. Victory shows the totals for the whole run.

Weapons, buffs, coins, and health carry between floors. Shield and mana refill when you descend. Clear combat rooms for weapons, optional branches for buffs, and the final room before each boss for a visit to the trader. Each floor's trader also offers a small selection of pacts.

**Continue** restores the current floor, layout, cleared rooms, rewards, loadout, and stats from the latest safe checkpoint. Quitting during a fight resumes from the checkpoint before combat. **Save & Menu** on a floor summary resumes at that summary.

Settings saves separate Master, Music, Effects, and UI volumes. Each floor and boss encounter has its own music. The new loops and cues can be regenerated with `node tools/generate_audio.mjs`.
