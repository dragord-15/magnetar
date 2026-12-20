# 6. Atmosphere and Visuals

## Overview
The atmosphere system adds a day/night cycle that affects ambient lighting, fog density, and overall mood. The cycle runs independently of gameplay and creates a dynamic environment over time.

### Day/Night Cycle
- **Cycle duration**: 24 "units" of game time, where each unit represents approximately equal gameplay segments
- **Time progression**: `timeOfDay` increments by `dt` each frame, wrapping around at 24.0 using `fmodf`
- **Time of day index**: `t = timeOfDay / 12.0f` ranges from 0.0 (night) to 1.0 (day) over a 12-hour span

### Ambient Lighting
- **Night** (t ≈ 0.0): Dark blue ambient, low intensity (0.05), sparse fog
- **Day** (t ≈ 1.0): Light blue ambient, higher intensity (0.15), slightly denser fog
- **Interpolation**: `ambientIntensity = 0.05 + t * 0.10` smoothly transitions between extremes
- The ambient intensity affects the overall brightness of the scene without modifying direct lighting sources

### Fog
- **Base density**: 0.002 (nearly transparent)
- **Day increase**: +0.0005 during daylight hours, creating a subtle atmospheric haze
- **Fog density**: `fogDensity = 0.002 + t * 0.0005`
- Fog colors transition matching the ambient blue shift from night to day

### Static State
- The `timeOfDay` variable uses static persistence to maintain cycle state across `game_update()` calls
- The cycle is independent of `game->time` and runs solely based on accumulation within the update function
- Resetting the game (e.g., via F11/P or escape) does not reset the atmosphere cycle, creating a persistent world feel

### Integration
- The atmosphere values (`ambientIntensity`, `fogDensity`) are computed in `game_update()` and available for use by the renderer
- The ray Marching and shading code can incorporate `ambientIntensity` into final pixel coloring
- Fog can be applied using `fogDensity` in the fragment shader or render pipeline
- The cycle starts at `timeOfDay = 0.0` (midnight) when the game first launches

### Design Rationale
- **Performance**: Minimal computational cost - only a few float operations per frame
- **Subtlety**: The changes are faint enough not to disrupt gameplay or combat readability
- **Immersion**: A living world feeling where the environment evolves during a play session
- **Compatibility**: Fully additive - does not modify existing gameplay mechanics, weapon behavior, or collision logic