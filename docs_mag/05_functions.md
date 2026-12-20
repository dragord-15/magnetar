# 5. Multi-weapons

## Overview
The weapon system allows switching between different weapon types with distinct statistics and behavior.

### Weapon Types
- **Rifle (0)**: Balanced weapon, 12-round magazine, 34 damage per shot, 0.115s fire interval, 220m range, low recoil (0.020), moderate shake (0.045), minimal spread (0.0015), non-piercing, cyan tracer
- **SMG (1)**: Fast-fire weapon, 30-round magazine, 15 damage per shot, 0.072s fire interval, 140m range, low recoil (0.012), low shake (0.030), moderate spread (0.012), non-piercing, orange tracer
- **Rail (2)**: High-damage weapon, 4-round magazine, 110 damage per shot, 0.75s fire interval, 300m range, high recoil (0.075), high shake (0.18), no spread, piercing, cyan tracer

### Weapon Switching
- **Number keys**: Press 1, 2, or 3 to switch to the corresponding weapon
- **Mouse wheel**: Scroll up/down to cycle weapons forward/backward
- **Auto-reload**: Weapon automatically reloads when empty (if not already reloading)
- **Reload manual**: Press R to reload current weapon (if not full magazine)

### HUD Display
- Current weapon and ammo shown at bottom-left: `WEAPON 1 AMMO 12/12`
- Reload bar shown when reloading
- Weapon name displayed in HUD with `game_weapon_name()`

### Fire Logic
- Left-click fires current weapon
- Ammo decremented per shot
- Fire cooldown per weapon type (`WEAPONS[weapon].fireInterval`)
- Recoil accumulation per weapon type (`WEAPONS[weapon].recoil`)
- Screen shake per weapon type (`WEAPONS[weapon].shake`)
- Tracer color per weapon type (`WEAPONS[weapon].tracerColor`)
- Spread applied to shot direction (SMG has noticeable spread 0.012, Rifle/Rail are accurate with 0.0015/0.0)
- Piercing (Rail only): shots can hit multiple enemies within range (`WEAPONS[weapon].pierce`)

### Per-Weapon Ammo
- Each weapon has independent ammo count (`game->ammo`)
- Magazine size per weapon from `WEAPONS[weapon].magSize`
- Reload refills to current weapon's magSize
- R key checks `ammo < WEAPONS[weapon].magSize` before starting reload

### Selftest Checks
- `game_weapon_capacity(0)==12` (rifle magazine)
- `game_weapon_capacity(1)==30` (SMG magazine)
- `game_weapon_capacity(2)==4` (Rail magazine)
- Rifle can kill enemy in one shot (hp 80→0)
- SMG requires multiple shots (hp 80→55→20→0)
- Rail can one-shot tank (hp 240→0)
- Weapon switching resets reload timer and ammo to new weapon's capacity