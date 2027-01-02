shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
// The same facade with the bites of MegashelterRuin and the rooms of StationLayout
// missing. Only modules that one of them reaches use it, because discard costs every pixel its early depth test.
#define RUINED
#include "res://world/megashelter/megashelter_surface.gdshaderinc"
