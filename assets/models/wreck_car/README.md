# Shared wreck car

A single bike, double bike, overturned, and starting 28 vehicles share a static appearance; 5,366 triangles, ground center origin, Y up, front of the vehicle +Z.
The vehicle body GLB contains embedded textures. PNG/.import extracted by Godot is the formal resource used as a wrapper material.
The scene should reference wreck_car.tscn: it provides an independent BodyPaint mesh with roadside_paint.tres RoadsidePaint material_override for minor_appearance.gd color adjustment.
Maintain the existing site Model positioning and independent Collision. Editable source is `../../../art_source/wreck_car/`.
