# Tank Trouble

A turn-based 2D artillery game for Roblox: players drive, aim and fire across ground that every blast changes.

<!-- GIF: a shell flies in the wind, the blast digs a crater, a tank slides into it, the next turn starts -->

Short paths start in `src/ServerScriptService` (`Server/Services/...`, `Modules/...`), `src/ReplicatedStorage/Shared` (`Shared/...`) or `src/StarterPlayerScripts/Client/Controllers` (`Arena/...`).

## Features

- **Ground that can be destroyed.** A seed builds hills, caves and overhangs, the same on server and client. Every column of the ground is a list of solid parts, so a blast can also cut a tunnel (`Shared/Util/Match/Terrain.luau`, `TerrainShapes/TerrainLand.luau`).
- **The ground as a mesh.** `Arena/View/GroundMesh.luau` draws earth, burnt edges and grass with editable meshes and moves only the points near a crater.
- **Shots planned by the server.** The server works out the whole shot as a timeline of projectiles and blasts, the clients draw it (`Modules/Weapons/ShotPlan.luau`). 36 weapons use 29 behaviours, one file each.
- **Bots that try before they shoot.** A bot plans about 58 shots with the real weapon and picks the best, within a time limit per frame (`Server/Services/Match/Round/BotService.luau`).
- **A queue for all servers.** Parties from every lobby are matched together and sent to a reserved server (`Server/Services/Match/Queue/GlobalQueueService.luau`).
- **Modes.** Free for all, duels and teams up to 5 against 5, parties, private rooms, sudden death with airdrops. A campaign is built, but closed for now.
- **Also here:** a first match with an aim coach, weapon levels and mastery, crates with visible chances, daily challenges, gamepad support.

## Built with

| Technology | What it does here | Where |
|---|---|---|
| [Luau](https://luau.org) | the same flight and ground code on server and client | `Shared/Util/Match/Ballistics.luau` |
| [EditableMesh](https://create.roblox.com/docs/reference/engine/classes/EditableMesh) | the ground that changes with every blast | `Arena/View/GroundMesh.luau`, `Arena/View/GroundRock.luau` |
| [MemoryStoreService](https://create.roblox.com/docs/reference/engine/classes/MemoryStoreService) | queue, locks and match lists shared by all servers | `Modules/Match/QueueStore.luau` |
| [TeleportService](https://create.roblox.com/docs/reference/engine/classes/TeleportService) | reserved match servers | `Modules/Match/Teleporter.luau` |
| [PolicyService](https://create.roblox.com/docs/reference/engine/classes/PolicyService) | no paid crates where they are not allowed | `Modules/Economy/RandomItemPolicy.luau` |
| [SoundGroup](https://create.roblox.com/docs/reference/engine/classes/SoundGroup) | mix, limiter, music that steps back for big booms | `Shared/Config/Core/SoundMixConfig.luau` |
| [Python](https://www.python.org) | turns coloured art into images that can be tinted | `tools/scripts/tintable_image.py` |
| [ProfileService](https://github.com/MadStudioRoblox/ProfileService), [Packet](https://devforum.roblox.com/t/packet-networking-library/3573907) | saves with a session lock, network messages in buffers | `Server/Services/Core/DataManager.luau`, `Shared/PacketSync.luau` |
| [Argon](https://argon.wiki), [StyLua](https://github.com/JohnnyMorganz/StyLua), [selene](https://github.com/Kampfkarren/selene) | sync into Studio, format, lint | `default.project.json`, `selene.toml` |

[docs/TECHNOLOGY.md](docs/TECHNOLOGY.md) explains each part with code.

## Work shown here

82 commits from September 30 to October 22, 2026. 453 Luau files with about 115,000 lines, without the libraries (counted on December 31, 2026).

| Work | In the history | Open first |
|---|---|---|
| Arena, turns, ballistics, first weapons | September 30 | `Server/Services/Match/Round/TurnService.luau` |
| Ground as a mesh, caves | October 2 to 13 | `Arena/View/GroundMesh.luau` |
| Weapon behaviours and upgrades | October 9 to 14 | `Modules/Weapons/PlanCore.luau` |
| Queue for all servers, match servers | October 10 | `Server/Services/Match/Queue/GlobalQueueService.luau` |
| Tutorial with aim coach, gamepad | October 11 to 14 | `Server/Services/Match/Modes/FirstMatchService.luau` |
| Teams, spectating, rematch, co-op against bots | October 8 to 16 | `Server/Services/Match/Round/RoundService.luau` |

## Documentation

[GAME_PLAN](docs/GAME_PLAN.md) (rules), [WEAPONS](docs/WEAPONS.md), [TERRAIN](docs/TERRAIN.md), [BALANCE](docs/BALANCE.md) (every number with its reason), [UI](docs/UI.md), [WORLD](docs/WORLD.md) (what the place file must contain).

## Running it

Run `argon serve` in this folder and connect from Roblox Studio. The lobby, the interface objects and the tank art are in the place file, not in this repo.

## Credits

- Made by SlabDot: scripting, systems and interface.
- Weapons, skins, crates and prices follow a designer's lists. The feel is inspired by ShellShock Live.
- The first commit imports the framework of an earlier project (a co-op horror game).
- ProfileService by loleris, Packet by Suphi Kaner, Janitor by Validark and howmanysmall, Promise by evaera, TopbarPlus by ForeverHD, GoodSignal by stravant
- [ContextActionUtility](https://devforum.roblox.com/t/easy-mobile-buttons-contextactionutility/804219) by PseudoPerson, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0)

All rights reserved for the game's own code. The libraries keep the licences of their authors.
