// Painted water (doc 33, "Voxel presentation"). underground_lighting_common includes this
// when WATER_SURFACE is defined, so water is lit like everything else. WaterMeshBuilder
// says what each quad carries. Everything drawn here sits on the models' 1:16 cell grid
// and runs on the water's own clock, so it stops and speeds up with the game.
// With WATER_CLEAR as well (water_clear.gdshader) the same paint is see-through where the
// water is shallow: doc 33, "Clear water".

uniform float water_time = 0.0;
// One texel a water space: the current WaterSurfaceMotion measured there.
uniform sampler2D water_motion : filter_nearest, repeat_disable;
// The look, from `rendering` in data/world_gen/water.json (WaterPalette).
uniform vec3 water_shallow : source_color = vec3(0.38,0.66,0.70);
uniform vec3 water_mid : source_color = vec3(0.33,0.58,0.64);
uniform vec3 water_deep : source_color = vec3(0.27,0.47,0.56);
uniform vec3 water_abyss : source_color = vec3(0.23,0.39,0.49);
uniform vec3 water_foam : source_color = vec3(0.93,0.97,0.96);
uniform vec3 water_streak : source_color = vec3(0.72,0.88,0.89);
uniform vec3 water_fall : source_color = vec3(0.50,0.74,0.78);
uniform vec3 water_tone_depths = vec3(0.3,1.5,4.0);
uniform vec2 water_shore_bands = vec2(0.75,2.5);
uniform float water_streak_density = 0.6;
uniform float water_shade_keep = 0.45;
// How the mesh packs its distances (WaterMeshBuilder): blocks at a share of one.
uniform vec3 water_reach = vec3(4.0,5.0,4.0);
uniform float water_film_depth = 0.35;
#ifdef WATER_CLEAR
// What the solid world drew behind the water. A material that reads it is drawn among the
// see-through ones, so it stays inside this block: no other material may carry it.
uniform sampler2D water_depth_texture : hint_depth_texture, filter_nearest, repeat_disable;
// From `clear` in the look: how solid a film of water is, the depth of water from which it
// is wholly solid, and how solid a streak or a twinkle is.
uniform float water_film_solid = 0.42;
uniform float water_solid_depth = 4.0;
uniform float water_mark_solid = 0.8;
#endif

varying vec2 water_current;
varying vec4 water_bank;
varying vec4 water_foot;
varying vec4 water_lip;

const int WATER_FALL = 1;
const int WATER_STEP = 2;
const int WATER_EDGE = 3;
const int WATER_CUT = 4;

vec3 water_slot_current(float slot_value, int width) {
    int slot = int(round(slot_value));
    if (slot <= 0) return vec3(0.0);
    return vec3(texelFetch(water_motion,ivec2(slot%width,slot/width),0).rg,1.0);
}

// The current at a corner: the mean over the columns of this water that meet there, so
// it runs smoothly from one column to the next.
vec2 water_corner_current(vec4 slots) {
    int width = textureSize(water_motion,0).x;
    vec3 sum = water_slot_current(slots.x,width)+water_slot_current(slots.y,width)
        +water_slot_current(slots.z,width)+water_slot_current(slots.w,width);
    return sum.z > 0.0 ? sum.xy/sum.z : vec2(0.0);
}

// The current read at the middle of the cell (a sixteenth of a block) the pixel is in, from the
// pixel's own reading and how it changes across the screen. A decision made from it holds for the
// whole cell, so where the way of a current changes, at a bend, the seam is a staircase of whole
// cells. Decided per pixel it cut cells in slivers and flickered with the pace.
vec2 water_current_at_cell(vec2 current, vec2 coord) {
    vec2 across = dFdx(coord);
    vec2 down = dFdy(coord);
    float det = across.x*down.y-across.y*down.x;
    if (abs(det) < 0.0000000001) return current;
    vec2 offset = (floor(coord*16.0)+0.5)/16.0-coord;
    // The pixels to walk, along the screen's two axes, to cover `offset`.
    vec2 walk = vec2(offset.x*down.y-offset.y*down.x,across.x*offset.y-across.y*offset.x)/det;
    return current+dFdx(current)*walk.x+dFdy(current)*walk.y;
}

// A value the mesh gives at a quad's corners a, b, c, d, read at a place inside it.
float water_corners(vec4 corners, vec2 uv) {
    return mix(mix(corners.x,corners.w,uv.x),mix(corners.y,corners.z,uv.x),uv.y);
}

float water_hash(vec2 p) {
    vec3 q = fract(vec3(p.xyx)*0.1031);
    q += dot(q,q.yzx+33.33);
    return fract((q.x+q.y)*q.z);
}

float water_value_noise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f*f*(3.0-2.0*f);
    return mix(mix(water_hash(i),water_hash(i+vec2(1.0,0.0)),f.x),
               mix(water_hash(i+vec2(0.0,1.0)),water_hash(i+vec2(1.0,1.0)),f.x),f.y);
}

// Thin runs of cells lying along the current. `a` is the place across the flow and `s`
// along it, in blocks; lanes are three cells wide and a run sits on one row of its lane.
float water_streak_layer(float a, float s, float seed, float density) {
    float ca = floor(a*16.0);
    float lane = floor(ca/3.0);
    float row = ca-lane*3.0;
    float period = 36.0;
    float sc = s*16.0+water_hash(vec2(lane,seed))*period;
    float seg = floor(sc/period);
    float local = sc-seg*period;
    float len = 8.0+floor(water_hash(vec2(lane+11.0,seg+seed))*18.0);
    float start = floor(water_hash(vec2(seg+5.0,lane))*(period-len));
    float present = step(water_hash(vec2(lane*7.0+seed,seg)),density);
    float body = step(start,local)*step(local,start+len);
    float thick = step(0.7,water_hash(vec2(seg+9.0,lane+seed)));   // three runs in ten are two cells thick
    float on_row = row < 0.5 ? 1.0 : (row < 1.5 ? thick : 0.0);
    return present*body*on_row;
}

// Bits of foam two cells square that ride the current.
float water_fleck_layer(float a, float s, float seed, float density) {
    vec2 g = vec2(floor(a*8.0),floor(s*8.0));
    return step(water_hash(g+seed),density);
}

// Churned foam: clumps in two-cell squares that slide with `slide` and slowly change shape.
float water_foam_field(vec2 p, vec2 slide, float clock) {
    vec2 q = floor((p-slide*clock)*8.0)/8.0;
    return water_value_noise(q*2.3+vec2(0.0,clock*0.11))*0.6+water_value_noise(q*5.1+17.0-slide*clock*0.7)*0.4;
}

// Single cells that light up for a moment on quiet water, each time somewhere new.
float water_twinkle(vec2 p, float clock, float density) {
    vec2 c = floor(p*16.0);
    vec2 g = floor(c/8.0);
    float hg = water_hash(g);
    float turn = clock*(0.11+hg*0.09)+hg*17.0;
    float cycle = floor(turn);
    float life = fract(turn);
    vec2 spot = floor(vec2(water_hash(g+13.0+cycle),water_hash(g+29.0-cycle))*6.0)+1.0;
    vec2 rel = abs(c-g*8.0-spot);
    float on = smoothstep(0.0,0.12,life)*(1.0-smoothstep(0.28,0.45,life));
    float shape = rel.x+rel.y < 0.5 ? 1.0 : ((rel.x+rel.y < 1.5 && on > 0.85 && water_hash(g+cycle) < 0.25) ? 0.6 : 0.0);
    return shape*on*step(water_hash(g+cycle*3.0),density);
}

// White running down a face: columns two cells wide, each a run of dashes at its own pace.
float water_fall_streaks(float across, float height, float clock, float density) {
    float col = floor(across*8.0);
    float pace = 5.0+water_hash(vec2(col,3.0))*3.0;
    float period = 40.0+floor(water_hash(vec2(col,9.0))*24.0);
    float sc = (height+clock*pace)*16.0+water_hash(vec2(col,1.0))*period;
    float seg = floor(sc/period);
    float local = sc-seg*period;
    float len = 14.0+floor(water_hash(vec2(col,seg))*22.0);
    float present = step(water_hash(vec2(col+31.0,seg)),density);
    return present*step(local,len);
}

// The colour of one point of water and how solid it is there. `data` and `colour` are the
// quad's UV2 and COLOR. `under` is the depth of water under the point, which only clear
// water reads; painted water is solid everywhere.
vec4 water_paint(vec3 position, vec3 face_normal, vec2 uv, vec2 data, vec4 colour, vec2 current,
                 vec4 bank_corners, vec4 foot_corners, vec4 lip_corners, float view_distance, float under) {
    int kind = int(round(data.x));
    vec2 coord = position.xz;
    float distant = 1.0-smoothstep(45.0,170.0,view_distance);
    float white = 0.0;    // foam, the brightest thing
    float pale = 0.0;     // streaks and twinkles
    // A fall, the white water of a step and the section at the world's edge are always solid.
    float solid = 1.0;
    vec3 body;
    if (kind == WATER_CUT) {
        // The water in section where the world ends: a tone for each depth under the surface.
        float below = uv.x*data.y;
        body = below < water_tone_depths.x ? water_shallow : (below < water_tone_depths.y ? water_mid : (below < water_tone_depths.z ? water_deep : water_abyss));
    } else if (kind == WATER_FALL || kind == WATER_STEP) {
        // A body of falling water (WaterMeshBuilder._body): upright parts, and a crest that
        // lies flat on top of them and is lit from above.
        // Dashes fade to one even tone before a cell shrinks under a pixel.
        float fine = (1.0-smoothstep(0.045,0.18,max(length(dFdx(position)),length(dFdy(position)))))*distant;
        bool crest = face_normal.y > 0.5;
        // The place across the water's way, which a crest carries itself.
        float across = crest ? uv.y : (abs(face_normal.x) > 0.5 ? position.z : position.x);
        float high = data.y;
        float down = uv.x*high;    // blocks under the brink the water drops from; the crest lies before it, under zero
        // How far the water has come: on over the crest, then down.
        float run = crest ? position.y-down : position.y;
        if (kind == WATER_FALL) {
            // A fall: paler water, white running over its crest and down its faces, white at
            // the brink and at the foot.
            body = water_fall;
            float sheet = water_fall_streaks(across,run,water_time,0.58);
            float thin = water_fall_streaks(across*2.0+7.0,run,water_time*1.2,0.22);
            white = mix(0.5,max(sheet*0.92,thin*0.6),fine);
            white = max(white,step(abs(down),0.125));
            float churn = water_foam_field(vec2(across,position.y),vec2(0.0,-2.2),water_time);
            white = max(white,mix(1.0-smoothstep(0.0,0.8,high-down),step(mix(0.22,0.95,smoothstep(0.0,0.8,high-down)),churn),fine));
        } else {
            // A step the water runs down: white water, broken.
            body = mix(water_mid,water_fall,0.5);
            white = mix(0.55,water_fall_streaks(across,run,water_time*0.6,0.7)*0.9,fine);
        }
    } else {
        float depth = data.y;
        float speed = length(current);
        // The drawn current is a river's steady mean (WaterSurfaceMotion): a slow pool runs
        // near 0.08, a quick reach near 0.25.
        float activity = smoothstep(0.02,0.10,speed);
        float footprint = max(length(dFdx(coord)),length(dFdy(coord)));
        vec2 here = water_current_at_cell(current,coord);   // taken outside any branch: it needs the screen derivatives
        float detail = (1.0-smoothstep(0.045,0.18,footprint))*distant;
        // A corner's number holds two measures (WaterMeshBuilder): the bank's in its low byte and,
        // in the next, the nearest shallower water's of this same water (its shallows).
        vec4 pairs = floor(bank_corners+0.5);
        vec4 shallows_corners = floor(pairs/256.0);
        float bank_away = kind == WATER_EDGE ? 0.0 : water_corners(pairs-shallows_corners*256.0,uv)/255.0*water_reach.x;
        float shallows_away = kind == WATER_EDGE ? water_reach.x : water_corners(shallows_corners,uv)/255.0*water_reach.x;
        float bank = floor(bank_away*16.0)/16.0;
        float shallows = floor(shallows_away*16.0)/16.0;
        // The body of the water: a tone for its depth. Toward shallower water of its own it
        // lightens as toward a bank, a tone within the first band and, for the deepest water,
        // within the second too, so a tone never ends along the square edge of a column.
        float own = depth < water_tone_depths.x ? 0.0 : (depth < water_tone_depths.y ? 1.0 : (depth < water_tone_depths.z ? 2.0 : 3.0));
        float tone = own;
        if (own > 2.5) tone = shallows < water_shore_bands.x ? 1.0 : (shallows < water_shore_bands.y ? 2.0 : 3.0);
        else if (shallows < water_shore_bands.x) tone = max(own-1.0,0.0);
        // Along a bank it is a tone lighter still: shallow where the water is mid or shallower,
        // and round the end of such water, so its light rim has no square end; mid otherwise.
        if (bank < water_shore_bands.x) tone = (own < 1.5 || floor(length(vec2(bank_away,shallows_away))*16.0)/16.0 < water_shore_bands.x) ? 0.0 : 1.0;
        else if (bank < water_shore_bands.y) tone = min(tone,2.0);
        body = tone < 0.5 ? water_shallow : (tone < 1.5 ? water_mid : (tone < 2.5 ? water_deep : water_abyss));
        // A breeze: slow, wide patches a shade lighter, so a big water is never one flat sheet.
        vec2 q = floor(coord*8.0)/8.0;
        float gust = water_value_noise(q*0.11+vec2(water_time*0.035,water_time*0.02))*0.65
            +water_value_noise(q*0.29-vec2(water_time*0.05,0.0))*0.35;
        body *= 1.0+0.07*smoothstep(0.52,0.62,gust)*(1.0-activity);
#ifdef WATER_CLEAR
        // The tones above are the water's own colour; the ground shows through it by how little
        // water lies over it. It turns solid by degrees and the curve ends level, so nothing
        // marks where clear water ends: from `water_solid_depth` down it is painted water.
        float share = clamp(under/water_solid_depth,0.0,1.0);
        solid = mix(water_film_solid,1.0,1.0-(1.0-share)*(1.0-share));
#else
        // A film of water takes some of the colour of the ground under it.
        if (depth < water_film_depth) body = mix(colour.rgb*0.72,body,clamp(0.5+depth*1.5,0.0,1.0));
#endif
        if (kind != WATER_EDGE) {
            float foot_away = water_corners(foot_corners,uv)*water_reach.y;
            float lip_away = water_corners(lip_corners,uv)*water_reach.z;
            bool at_foot = foot_away < water_reach.y-0.05;
            float away = foot_away+0.5;                                   // blocks from the middle of the foot
            float foot = at_foot ? clamp(1.0-away/water_reach.y,0.0,1.0) : 0.0;
            float lip = lip_away < water_reach.z-0.05 ? clamp(1.0-(lip_away+0.5)/water_reach.z,0.0,1.0) : 0.0;
            // Banks: foam a cell or three wide that swells and thins, torn where a current runs.
            int mask = int(round(colour.a*255.0));
            float d = 1.0;
            float along = 0.0;
            float drift = 0.0;
            if ((mask & 1) != 0 && uv.x < d) { d = uv.x; along = coord.y; drift = current.y; }
            if ((mask & 2) != 0 && 1.0-uv.x < d) { d = 1.0-uv.x; along = coord.y; drift = current.y; }
            if ((mask & 4) != 0 && uv.y < d) { d = uv.y; along = coord.x; drift = current.x; }
            if ((mask & 8) != 0 && 1.0-uv.y < d) { d = 1.0-uv.y; along = coord.x; drift = current.x; }
            // A bank that only touches a corner (its two sides are water).
            if ((mask & 21) == 16) d = min(d,max(uv.x,uv.y));
            if ((mask & 38) == 32) d = min(d,max(1.0-uv.x,uv.y));
            if ((mask & 73) == 64) d = min(d,max(uv.x,1.0-uv.y));
            if ((mask & 138) == 128) d = min(d,max(1.0-uv.x,1.0-uv.y));
            float cells_out = floor(d*16.0);
            bool drifting = abs(drift) > 0.05;
            float slid = along-(drifting ? sign(drift)*0.5*water_time : 0.0);
            float dash = floor(slid*8.0);                                  // two-cell dashes
            float stretch = water_hash(vec2(floor(slid*1.6),5.0));          // a swell over a stretch of bank
            float breathe = sin(water_time*0.9+stretch*6.2831853+along*1.7);
            // Quiet water lays a thin line that comes and goes; moving water piles more against a bank.
            float energy = max(activity,foot);
            float reach = mix(step(0.1,breathe),1.0+step(0.5,stretch)+step(0.3,breathe),step(0.5,energy));
            reach = max(reach,footprint*24.0);                             // never thinner than a pixel and a half
            float broken = step(water_hash(vec2(dash,3.0)),drifting ? 0.6 : 0.72);
            white = cells_out < reach ? broken : 0.0;
            // A second, thinner line that walks out from the bank and fades: the water lapping.
            float lap = fract(water_time*0.21+stretch);
            float lap_at = 3.0+floor(lap*5.0);
            if (abs(cells_out-lap_at) < 0.5) white = max(white,0.6*(1.0-lap)*step(water_hash(vec2(dash,11.0)),0.45)*(1.0-activity));
            // Current: runs of cells along the flow. Two sets crossfade as they travel, so a
            // pace that differs from place to place never tears the pattern.
            if (activity > 0.0) {
                // The runs lie along the main axis of the current as it reads in this cell.
                bool along_z = abs(here.y) >= abs(here.x);
                float pace = sign(along_z ? here.y : here.x)*clamp(0.45+speed*4.5,0.5,1.9);
                float travel = pace;
                float phase_a = fract(water_time/4.0);
                float phase_b = fract(water_time/4.0+0.5);
                float weight = 0.5-0.5*cos(phase_a*6.2831853);
                float a_place = along_z ? coord.x : coord.y;
                float s_place = along_z ? coord.y : coord.x;
                float s_a = s_place-travel*(phase_a-0.5)*4.0;
                float s_b = s_place-travel*(phase_b-0.5)*4.0;
                float density = water_streak_density*(0.3+0.7*smoothstep(0.03,0.2,speed))+lip*0.3;
                float runs = water_streak_layer(a_place,s_a,3.0,density)*weight
                    +water_streak_layer(a_place,s_b,41.0,density)*(1.0-weight);
                // Slow water keeps a few runs, at full strength; they fade in over the first of the pace.
                pale = max(pale,runs*detail*smoothstep(0.02,0.035,speed));
                // Fast water runs white, and so do the runs toward a lip, where it quickens.
                white = max(white,runs*detail*max(smoothstep(0.3,0.9,lip),smoothstep(0.3,0.5,speed)*0.6));
                float flecks = water_fleck_layer(a_place,s_a,5.0,0.004+0.008*activity)*weight
                    +water_fleck_layer(a_place,s_b,71.0,0.004+0.008*activity)*(1.0-weight);
                white = max(white,flecks*detail*0.9*smoothstep(0.02,0.035,speed));
            }
            // Quiet water: a few twinkles.
            pale = max(pale,water_twinkle(coord,water_time,0.07)*(1.0-activity)*detail);
            // A fall's foot: churn, then rings that walk out and fade.
            if (at_foot) {
                vec2 downstream = speed < 0.03 ? vec2(0.0) : (abs(current.y) >= abs(current.x) ? vec2(0.0,sign(current.y)) : vec2(sign(current.x),0.0));
                float churn = water_foam_field(coord,downstream*0.9,water_time);
                white = max(white,step(mix(0.2,1.02,smoothstep(0.2,2.1,away)),churn));
                // The rings wander a little, so a wide fall does not send out ruled lines.
                float wander = (water_value_noise(coord*0.9+vec2(0.0,water_time*0.15))-0.5)*0.7;
                float ring = fract((floor((away+wander)*16.0)/16.0-water_time*0.8)/1.5);
                float strength = pow(max(1.0-away/4.4,0.0),1.2);
                white = max(white,step(ring,0.13)*strength*step(1.0,away)*(0.4+0.6*step(water_hash(floor(coord*4.0)),0.75)));
            }
        }
    }
    vec3 painted = mix(body,water_streak,clamp(pale,0.0,1.0)*0.85);
#ifdef WATER_CLEAR
    // The marks ride on top of the water: foam is solid, a streak or a twinkle nearly so.
    solid = mix(solid,1.0,clamp(max(white,pale*water_mark_solid),0.0,1.0));
#endif
    return vec4(mix(painted,water_foam,clamp(white,0.0,1.0)),solid);
}
