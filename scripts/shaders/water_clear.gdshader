shader_type spatial;
render_mode cull_back,blend_mix,depth_draw_always;

// Clear water (doc 33, "Clear water"): the paint and the lighting of water_surface.gdshader,
// drawn after the solid world and blended over it, so the ground under shallow water shows.
// It writes its depth: whatever is see-through and drawn after it lies over the water or
// hides under it, as it did while water was solid. WaterRenderer draws with this shader
// unless a view dims the world.
#define WATER_SURFACE
#define WATER_CLEAR
#include "res://scripts/shaders/underground_lighting_common.gdshaderinc"
