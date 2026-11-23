shader_type spatial;
render_mode cull_back;

// Water is lit like everything else in the world; WATER_SURFACE adds its paint
// (water_surface.gdshaderinc) to the shared lighting.
#define WATER_SURFACE
#include "res://scripts/shaders/underground_lighting_common.gdshaderinc"
