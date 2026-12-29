# Egg Snatch

An offline creature-stealing game for Android and PC, made with Godot 4.8. Sneak eggs past sleeping
guardians, hatch them in your pen, and train until you can outrun the next one.
No ads, no purchases, no accounts, no servers.

## Play

- **Android 7 or newer:** copy `EggSnatch.apk` to the device and tap it, or `adb install -r EggSnatch.apk`.
- **PC:** open the project in Godot 4.8 and press **F5**.

Uninstalling deletes your progress. Installing a newer version over the top keeps it.

| Touch | PC | Does |
|---|---|---|
| Left thumb | W A S D | Move |
| Drag anywhere else | Mouse | Look |
| Bat | Left click or F | Swing |
| Green hand | E | Grab an egg, use a pad |
| Up arrow / double arrow | Space / Shift | Jump / dash |
| Down arrow | Q | Drop the egg |
| Person | V | First or third person |
| Paw | Z | Show Pen Pets: Full, Compact Icons, Hidden |
| Book / fence / lines | I / P / Esc | Pet Index / pen / menu |

## How it works

1. Grab an egg. Its guardian wakes a moment later. Cross the green line and the egg is yours.
2. Eggs hatch in three incubators. Pets in nests earn cash every second.
3. Stand still on your treadmill to train speed. Speed opens the next of six biomes.
4. Finish a biome's four pets for a permanent bonus. All six together give 2x cash, 2x hatching and
   2x trained speed.
5. Three of a kind fuse into one that is bigger and one mutation better.

Getting caught or bonked only ever costs the egg in your hands.

## LAN co-op

Two to four devices on the same Wi-Fi. One picks **Host LAN**, the others **Join LAN**, and the room appears
in the list. The internet is never used. In solo, no network socket is opened at all.

- UDP 24567 carries the game and UDP 24568 finds rooms. A PC firewall may ask to allow this once.
- If a room doesn't show up, type the address from the host's menu. Guest Wi-Fi networks often block
  devices from seeing each other, and then neither way works. A phone hotspot does.
- Everyone keeps their own cash, pets and upgrades on their own device.
- AI rivals fill whatever is left of the four places.

## Where things are

| File | What it holds |
|---|---|
| `scripts/data_db.gd` | Biomes, eggs, pets, mutations, trails, rivals, bat, prices. Start here |
| `scripts/game.gd` | The rules, guardians, rivals, hatching, cash, milestones |
| `scripts/world.gd` | The map, collision, sky and fog |
| `scripts/mobs.gd` | Creature shapes, pen scaling, menu icons |
| `scripts/player.gd` | Movement, dash, knockback, camera |
| `scripts/net_lan.gd` | Hosting, joining, finding rooms |
| `scripts/hud.gd`, `scripts/menus.gd` | On-screen controls; menus |
| `scripts/save_manager.gd` | `user://save.json`, with a backup |
| `scripts/tile_factory.gd`, `scripts/sfx.gd` | Textures and sounds, made in code |
| `scripts/main.gd` | Start-up, switching screens, automatic 3D resolution |
| `tests/` | Automated checks. Not in the APK |

## Add a pet of your own

Each biome has four rows in `setup()` in `scripts/data_db.gd`. Change one:

    ["dunefox", "Dunefox", "Uncommon", 12.0, 22, "fox", "f0b46a", "fff1d8"],

That is the key, name, rarity, cash per second, seconds to hatch, body shape and two colours. Shapes are in
`_pet()` in `scripts/mobs.gd`. Keep the key the same once people have saves, because saves refer to it.

## Rules worth knowing before you change things

- A pet's `rolled_size` sets its income and badge. `apply_pen_visual()` keeps its body between 0.6 and 1.4.
- After a stun there are 1.2 seconds when you can't be hit again (`recover_sec`). The bat's cooldown is shorter
  than its stun, so without this one player could hold another down for good.
- Nobody can be hit in the safe zone.
- Guardians chase players all the way home, but rivals only to the edge of the biome. A rival carrying an egg is
  slower than a guardian, so it would otherwise never get one home.
- Rivals match the player who has unlocked least, so a new player can still compete in a LAN game.
- Raise `PROTOCOL` in `net_lan.gd` when you change a LAN message, so old and new versions refuse politely.

## Build the APK

1. Set up Android export once: **Editor > Editor Settings > Export > Android**, then **Editor > Manage Export Templates**.
2. **Project > Export > Android**. Under Keystore, set Release to your own keystore.
3. Raise **Version > Code** each release, then export with "Export With Debug" off.

Android only updates an installed game if the new APK has the same signing key. Keep your keystore private.

Godot 4.8 targets Android 16 (SDK 36). If you later target SDK 37, Android 17 also requires the
`ACCESS_LOCAL_NETWORK` permission, asked for while the game runs, or LAN play will stop working.

## Tests

    godot --script res://tests/playtest.gd -- /tmp/shots

The tests delete `user://save.json`. Set `HOME` to an empty folder first, or back up your save.
`tests/lan.gd` needs three copies running on separate machines or network namespaces.

## Licence

Apache License 2.0, see `LICENSE`. Based on the architecture of
[Pocket Isles](https://github.com/jpb896/PocketIsles), and `sfx.gd`, `menus.gd` and `hud.gd` reuse parts of its code.
Godot has its own licence, in `THIRD_PARTY_NOTICES.md`.
