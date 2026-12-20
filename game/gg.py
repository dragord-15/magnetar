import bpy

CLIP_START = 0.5
CLIP_END = 10000.0

# Update all active 3D Viewport spaces
for window in bpy.context.window_manager.windows:
    screen = window.screen
    for area in screen.areas:
        if area.type == 'VIEW_3D':
            for space in area.spaces:
                if space.type == 'VIEW_3D':
                    space.clip_start = CLIP_START
                    space.clip_end = CLIP_END

# Update any Camera objects in the scene
for obj in bpy.data.objects:
    if obj.type == 'CAMERA':
        obj.data.clip_start = CLIP_START
        obj.data.clip_end = CLIP_END

print("Updated Clip Start/End to:", CLIP_START, CLIP_END)
