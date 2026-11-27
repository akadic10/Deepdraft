
#include "res://scripts/shaders/terrain_appearance.gdshaderinc"
#include "res://scripts/shaders/sky_atmosphere.gdshaderinc"

uniform vec4 tint : source_color = vec4(1.0);
uniform bool vertex_color = true;
// Opt-in item gloss; ordinary world materials keep their matte response.
uniform float surface_roughness = 1.0;
uniform float surface_specular = 0.0;
uniform float readability_floor = 0.008;
// Hearthblock lighting (SkyController): a tint for the sealed-air readability
// floor, and a camera-facing fill for actors and props underground. The
// defaults reproduce the previous look exactly.
uniform vec3 readability_tint : source_color = vec3(1.0);
uniform float view_fill = 0.0;
// Live actors share one body sample, including attached tools/carried meshes.
// Negative means ordinary world-space terrain/prop sampling.
instance uniform float actor_sky_access = -1.0;
// Installed doors seal a one-block-deep column, but their wood is thinner.
// Keep this plane fixed to the doorway while individual leaves swing.
// xyz = world depth axis, w = signed distance of the doorway centre.
instance uniform vec4 doorway_light_plane = vec4(0.0);
// Lateral centre and half-span of the clear air cells inside the jambs.
instance uniform vec2 doorway_light_span = vec2(0.0);
// SceneAtmosphereData owns this 20-texel float packet. Colours are already
// linear; source_color here would also incorrectly convert numeric fields.
uniform sampler2D atmosphere_data : filter_nearest, repeat_disable;
uniform sampler2D sky_table : filter_nearest, repeat_disable;
uniform sampler2DArray sky_page_0 : filter_nearest, repeat_disable;
uniform sampler2DArray sky_page_1 : filter_nearest, repeat_disable;
uniform sampler2DArray sky_page_2 : filter_nearest, repeat_disable;
uniform sampler2DArray sky_page_3 : filter_nearest, repeat_disable;
varying vec3 world_position;
varying vec3 world_normal;
varying float sky_access;

// Water is this same lighting with its own paint (water_surface.gdshader, and
// water_clear.gdshader for see-through water).
#ifdef WATER_SURFACE
#include "res://scripts/shaders/water_surface.gdshaderinc"
#endif

vec2 cell_light(ivec3 cell) {
    if (any(lessThan(cell,ivec3(0))) || any(greaterThanEqual(cell,ivec3(1024,128,1024)))) return vec2(1.0,0.0);
    ivec3 tile = cell / 32;
    int index = int(texelFetch(sky_table,ivec2(tile.x,tile.z*4+tile.y),0).r)-1;
    if (index < 0) return vec2(1.0,0.0);
    ivec3 local_cell = cell % 32;
    ivec3 texel = ivec3(local_cell.x,local_cell.y*32+local_cell.z,index%1024);
    int page = index/1024;
    if (page == 0) return texelFetch(sky_page_0,texel,0).rg;
    if (page == 1) return texelFetch(sky_page_1,texel,0).rg;
    if (page == 2) return texelFetch(sky_page_2,texel,0).rg;
    return texelFetch(sky_page_3,texel,0).rg;
}

float exposure(vec3 position) {
    vec2 centre = cell_light(ivec3(floor(position)));
    if (centre.g < 0.5 || centre.r == 0.0) return centre.r;
    // Interpolate air only. Solid rock must not leak its cut-plate daylight
    // into a tunnel, and adjacent floors must remain independent.
    vec3 coord = position-vec3(0.5);
    ivec3 base = ivec3(floor(coord));
    vec3 f = fract(coord);
    float sum = 0.0;
    float weights = 0.0;
    for (int x=0;x<2;x++) for (int y=0;y<2;y++) for (int z=0;z<2;z++) {
        vec2 value = cell_light(base+ivec3(x,y,z));
        vec3 w = mix(vec3(1.0)-f,f,vec3(float(x),float(y),float(z)));
        float weight = w.x*w.y*w.z*value.g;
        sum += value.r*weight;
        weights += weight;
    }
    return weights > 0.0001 ? sum/weights : centre.r;
}

vec4 atmosphere(vec3 view_position, vec3 world_view_direction) {
    vec4 settings = texelFetch(atmosphere_data,ivec2(0,0),0);
    if (settings.x < 0.5 || sky_access <= 0.0) return vec4(0.0);
    float fog_density = settings.y;
    bool fog_depth_mode = settings.z > 0.5;
    float fog_aerial = settings.w;
    vec4 depth_sun = texelFetch(atmosphere_data,ivec2(1,0),0);
    vec3 fog_depth = depth_sun.xyz;
    int fog_sun_count = int(depth_sun.w);
    vec2 fog_height = texelFetch(atmosphere_data,ivec2(2,0),0).xy;
    vec3 fog_color = texelFetch(atmosphere_data,ivec2(3,0),0).rgb;
    vec3 fog_sky_top = texelFetch(atmosphere_data,ivec2(4,0),0).rgb;
    vec3 fog_sky_horizon = texelFetch(atmosphere_data,ivec2(5,0),0).rgb;
    vec3 fog_ground_bottom = texelFetch(atmosphere_data,ivec2(6,0),0).rgb;
    vec3 fog_ground_horizon = texelFetch(atmosphere_data,ivec2(7,0),0).rgb;
    vec2 fog_sky_curves = texelFetch(atmosphere_data,ivec2(8,0),0).xy;
    mat3 fog_sky_rotation = mat3(texelFetch(atmosphere_data,ivec2(9,0),0).xyz,
        texelFetch(atmosphere_data,ivec2(10,0),0).xyz,
        texelFetch(atmosphere_data,ivec2(11,0),0).xyz);
    float distance_to_camera = length(view_position);
    float amount;
    if (fog_depth_mode) {
        float depth = smoothstep(fog_depth.x,max(fog_depth.x+0.001,fog_depth.y),distance_to_camera);
        amount = pow(depth,fog_depth.z)*fog_density;
    } else {
        amount = 1.0-exp(-distance_to_camera*fog_density);
    }
    if (abs(fog_height.y) >= 0.0001) {
        amount = max(amount,1.0-exp(min(0.0,(world_position.y-fog_height.x)*fog_height.y)));
    }
    vec3 direction = fog_sky_rotation * world_view_direction;
    vec3 horizon = direction.y >= 0.0 ? fog_sky_horizon.rgb : fog_ground_horizon.rgb;
    vec3 sky = diorama_atmosphere(direction, fog_sky_top.rgb, horizon, fog_ground_bottom.rgb, fog_sky_curves);
    vec3 color = mix(fog_color.rgb, sky, fog_aerial);
    for (int i=0;i<fog_sun_count;i++) {
        vec3 sun_direction = texelFetch(atmosphere_data,ivec2(12+i,0),0).xyz;
        vec3 sun_color = texelFetch(atmosphere_data,ivec2(16+i,0),0).rgb;
        color += sun_color*pow(max(dot(world_view_direction,sun_direction),0.0),8.0);
    }
    return vec4(color,clamp(amount,0.0,1.0)*sky_access);
}

void vertex() {
    world_position = (MODEL_MATRIX*vec4(VERTEX,1.0)).xyz;
    world_normal = normalize(MODEL_NORMAL_MATRIX*NORMAL);
#ifdef WATER_SURFACE
    water_current = water_corner_current(CUSTOM0);
    water_bank = CUSTOM1;
    water_foot = CUSTOM2;
    water_lip = CUSTOM3;
#endif
}

void fragment() {
    vec3 sample_position = world_position+world_normal*0.04;
    if (dot(doorway_light_plane.xyz,doorway_light_plane.xyz) > 0.5) {
        vec3 axis = doorway_light_plane.xyz;
        float depth = dot(sample_position,axis)-doorway_light_plane.w;
        if (abs(depth) < 0.5) {
            // Sample the air on the face's side, beyond the virtual seal.
            // Use the adjacent cell centre so interpolation cannot mix the
            // dark seal back in. Edge faces follow their physical side.
            float facing = dot(world_normal,axis);
            float side = abs(facing) > 0.001 ? sign(facing) : sign(depth);
            sample_position += axis*(side-depth);
        }
        // Open leaves and outer frame faces can touch the solid jambs. Their
        // cut-plate daylight must not brighten the room side of the wood.
        vec3 lateral = cross(vec3(0.0,1.0,0.0),axis);
        float along = dot(sample_position,lateral)-doorway_light_span.x;
        sample_position += lateral*(clamp(along,-doorway_light_span.y,doorway_light_span.y)-along);
    }
    sky_access = actor_sky_access >= 0.0 ? actor_sky_access : exposure(sample_position);
    ALBEDO = tint.rgb*(vertex_color ? COLOR.rgb : vec3(1.0));
    terrain_appearance(world_position,world_normal,COLOR.a,length(VERTEX),mat3(VIEW_MATRIX),ALBEDO,NORMAL);
#ifdef WATER_SURFACE
    float water_under = 0.0;
#ifdef WATER_CLEAR
    // How deep the solid world lies under this point of the water: the point behind it, rebuilt
    // from the depth the solid pass drew. It is the depth, not the length of the eye's line
    // through the water, so a river looks the same however the camera is tilted.
    vec4 behind = INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.0-1.0,texture(water_depth_texture,SCREEN_UV).r,1.0);
    water_under = max(world_position.y-(INV_VIEW_MATRIX*vec4(behind.xyz/behind.w,1.0)).y,0.0);
#endif
    vec4 water = water_paint(world_position,world_normal,UV,UV2,COLOR,water_current,water_bank,water_foot,water_lip,length(VERTEX),water_under);
    ALBEDO = water.rgb;
#ifdef WATER_CLEAR
    ALPHA = water.a;
#endif
#endif
    ROUGHNESS = 1.0;
    SPECULAR = 0.0;
    AO = sky_access;
    AO_LIGHT_AFFECT = 0.0;
    EMISSION = ALBEDO*readability_floor*readability_tint*(1.0-sky_access)*(0.7+0.3*max(world_normal.y,0.0));
    // Faces turned toward the player stay readable where only torches reach.
    EMISSION += ALBEDO*view_fill*(1.0-sky_access)*max(dot(NORMAL,VIEW),0.0);
    // Automatic scene fog ignores roofs and doors. Keep its distance/height
    // falloff outside, but never introduce sky-coloured haze into sealed air.
    FOG = atmosphere(VERTEX,normalize((INV_VIEW_MATRIX*vec4(VERTEX,0.0)).xyz));
}

void light() {
    // Godot's rough diffuse (Burley) response; directional lights obey sky
    // access while installed omni lights keep their usual range and shadows.
    float ndl = max(dot(NORMAL,LIGHT),0.0);
    float ndv = max(dot(NORMAL,VIEW),0.0);
    vec3 halfway = normalize(LIGHT+VIEW);
    float ldh = max(dot(LIGHT,halfway),0.0);
    float fd90 = 0.5+2.0*ldh*ldh;
    float fdv = 1.0+(fd90-1.0)*pow(1.0-ndv,5.0);
    float fdl = 1.0+(fd90-1.0)*pow(1.0-ndl,5.0);
    float access = LIGHT_IS_DIRECTIONAL ? sky_access : 1.0;
#ifdef WATER_SURFACE
    // Water keeps part of its sunlight in a cast shadow, so a river in a gorge still
    // shows its foam and its current.
    vec3 shade = LIGHT_IS_DIRECTIONAL ? mix(vec3(water_shade_keep),vec3(1.0),ATTENUATION) : vec3(ATTENUATION);
#else
    vec3 shade = vec3(ATTENUATION);
#endif
    DIFFUSE_LIGHT += LIGHT_COLOR*shade*ndl*fdv*fdl*access/PI;
    if (surface_specular > 0.0 && ndl > 0.0) {
        // A bounded, sharp white facet reflection. Use the same sky gate as
        // diffuse light: no sunshine through roofs or independent gem glow.
        float exponent = mix(256.0,8.0,surface_roughness);
        float highlight = pow(max(dot(NORMAL,halfway),0.0),exponent);
        SPECULAR_LIGHT += LIGHT_COLOR*ATTENUATION*access*ndl*highlight*surface_specular;
    }
}
