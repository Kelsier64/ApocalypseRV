shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, cull_disabled;
// A room the sky looks into: its walls end where the bites do.
#define RUINED
#include "res://world/megashelter/megashelter_surface.gdshaderinc"
