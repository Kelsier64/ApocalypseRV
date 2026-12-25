shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
// The same facade with the bites of MegashelterRuin missing. Only modules that
// a bite reaches use it, because discard costs every pixel its early depth test.
#define RUINED
#include "megashelter_surface.gdshaderinc"
