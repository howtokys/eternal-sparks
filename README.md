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

**New Game** starts the Forest run. Choose a buff, open the entrance chest for a spear, then fight through the generated rooms to the Dark Knight. **Continue** restores the entrance checkpoint and the same layout. Encounters and loot reset to their starting state.
