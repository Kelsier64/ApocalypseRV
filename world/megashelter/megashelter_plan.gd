extends RefCounted
class_name MegashelterPlan
## One of five silhouette families, then seeded growth inside it; no stored
## building footprints. The stepped family grows here, the others' massing is
## in MegashelterFamilies. All share these cassettes, details and collision.
const PROFILE = preload("res://world/megashelter/megashelter_profile.gd")
const KINDS := ["wall", "rib_wall", "corner", "pier", "beam", "vent", "entrance", "roof", "roof_plant", "drain", "service_spine", "buttress", "service_cabinet", "pipe_manifold", "intake_hood", "wall_salvage", "portal_canopy", "service_fan",
	"drum", "polygon", "collar", "nest", "soffit", "haunch", "fin", "strut", "silo_chute", "silo_hatch", "silo_riser"]
const FAMILIES := MegashelterFamilies.NAMES

## The seed carries the family, so every caller that knows it gets the same building.
static func family_of(seed_value: int) -> int:
	return posmod(seed_value, FAMILIES.size())

static func seed_for(seed_value: int, family: int) -> int:
	return seed_value + posmod(family - seed_value, FAMILIES.size())

## `family` overrides the seed's own; the profile sizes the stepped family only.
## A `ruined` building has the same masses, broken open by MegashelterRuin.
static func generate(seed_value: int, profile: MegashelterProfile = null, family := -1, ruined := false) -> Dictionary:
	var kind := family if family >= 0 else family_of(seed_value)
	return _stepped(seed_value, profile, ruined) if kind == 0 else _massed(seed_value, kind, ruined)

## The road planner only needs the entrance wall, even for an unloaded station.
static func door(seed_value: int) -> Vector2:
	if family_of(seed_value) != 0: return Vector2(_entry(seed_value, family_of(seed_value)), MegashelterFamilies.FRONT)
	var layout := _stepped_layout(seed_value, MegashelterProfile.new())
	return Vector2(layout.entry_x, layout.depth * 0.5)

## The entrance of silos. At 0 and 4 they stand on both sides of its block, otherwise in one battery.
static func _entry(seed_value: int, family: int) -> float:
	if FAMILIES[family] != &"silo": return 0.0
	return [0.0,4.0,16.0,-12.0][_rng(seed_value,"entry").randi_range(0,3)]

const ENTRY_EDGE := 10.0 ## From the door of stepped blocks to the near edge of their front block.
const HOUSE := 12.0 ## Side of the stair house on a roof.

static func _stepped_layout(seed_value: int, settings: MegashelterProfile) -> Dictionary:
	var dimensions := _rng(seed_value,"massing")
	dimensions.randi_range(0,2) # Preserve dimension choices of existing seeds.
	var width := float(settings.widths[dimensions.randi_range(0,settings.widths.size()-1)])
	var depth := float(settings.depths[dimensions.randi_range(0,settings.depths.size()-1)])
	var height := float(settings.heights[dimensions.randi_range(0,settings.heights.size()-1)])
	var nx := int(width/4)
	var nz := int(depth/4)
	# The door keeps to one side, so the other corner of the front block can break.
	var left := _rng(seed_value,"entry").randf() < 0.5
	var growth := _grow(nx,nz,height,left,_rng(seed_value,"growth"))
	var core: Rect2i = growth.steps[0].rect
	growth.entry_x = (core.position.x if left else core.end.x)*4-width/2+(ENTRY_EDGE if left else -ENTRY_EDGE)
	growth.width = width
	growth.height = height
	growth.depth = depth
	return growth

static func _stepped(seed_value: int, profile: MegashelterProfile, ruined: bool) -> Dictionary:
	var settings := profile if profile != null else MegashelterProfile.new()
	if not settings.validate().is_empty(): return {}
	var growth := _stepped_layout(seed_value, settings)
	var width: float = growth.width
	var height: float = growth.height
	var depth: float = growth.depth
	var nx := int(width/4)
	var nz := int(depth/4)
	var grid: PackedFloat32Array = growth.grid
	# The front block, the tower behind it, what grew from them, and the stair house on the tower.
	var volumes: Array[AABB] = []
	for step: Dictionary in growth.steps:
		var rect: Rect2i = step.rect
		volumes.append(AABB(Vector3(rect.position.x*4-width/2,0,rect.position.y*4-depth/2),Vector3(rect.size.x*4,step.height,rect.size.y*4)))
	var tower := volumes[1]
	var rng := _rng(seed_value,"architecture")
	# Its stairs come down behind the hall, so it stands near enough to the door.
	var spots: Array[float] = []
	for cell in range(0,roundi((tower.size.x-HOUSE)/4)+1):
		var x := tower.position.x+cell*4
		if x < volumes[0].position.x or x+HOUSE > volumes[0].end.x: continue
		if x+7 <= growth.entry_x+14 and x+5 >= growth.entry_x-17: spots.append(x)
	var house := AABB(Vector3(spots[rng.randi_range(0,spots.size()-1)],height,tower.position.z),Vector3(HOUSE,PROFILE.FLOOR,HOUSE))
	volumes.append(house)
	var plan := _begin(seed_value,0,Vector3(width,height,depth),growth.entry_x,volumes,rng)
	plan.growth_steps = growth.steps
	for volume in volumes: plan.floor_area += volume.size.x*volume.size.z if volume != house else 0.0
	# Trace the exposed boundary at each band, including courtyard returns.
	var y := 0.0
	while y < height-0.01:
		var band_height := minf(PROFILE.BAND,height-y)
		for volume: AABB in volumes:
			if volume.end.y > y+0.01: band_height = minf(band_height,volume.end.y-y)
		for side in range(4):
			var across := nx if side < 2 else nz
			var rows := nz if side < 2 else nx
			for row in range(rows):
				var column := 0
				while column < across:
					if not _exposed(grid,nx,nz,side,row,column,y): column += 1; continue
					var first := column
					while column < across and _exposed(grid,nx,nz,side,row,column,y): column += 1
					var angle: float = [0.0,PI,PI*0.5,-PI*0.5][side]
					var origin: Vector3
					match side:
						0: origin = Vector3(first*4-width/2,y,(row+1)*4-depth/2)
						1: origin = Vector3(column*4-width/2,y,row*4-depth/2)
						2: origin = Vector3((row+1)*4-width/2,y,column*4-depth/2)
						_: origin = Vector3(row*4-width/2,y,first*4-depth/2)
					_facade_run(plan,origin,angle,(column-first)*4.0,band_height,y,rng)
		# Close convex corners where the two outward-offset facade runs stop.
		for gz in range(nz+1):
			for gx in range(nx+1):
				var occupied: Array[Vector2i] = []
				for offset: Vector2i in [Vector2i(-1,-1),Vector2i(0,-1),Vector2i(-1,0),Vector2i(0,0)]:
					var cell := Vector2i(gx,gz)+offset
					if cell.x >= 0 and cell.y >= 0 and cell.x < nx and cell.y < nz and grid[cell.y*nx+cell.x] > y:
						occupied.append(offset)
				if occupied.size() == 1:
					var direction := Vector2(1 if occupied[0].x < 0 else -1,1 if occupied[0].y < 0 else -1)
					_add(plan,"pier",Vector3(gx*4-width/2+direction.x*1.05,y,gz*4-depth/2+direction.y*1.05+1.1),Vector3(2.2,band_height,2.2),0,0,true)
		y += band_height
	_faces(plan,house,rng)
	for volume: AABB in volumes:
		_add(plan,"roof",Vector3(volume.get_center().x,volume.end.y,volume.end.z),Vector3(volume.size.x,0.75,volume.size.z),0,0)
	_roof_plants(plan,rng)
	return _finish(plan,ruined)

static func _begin(seed_value: int, family: int, size: Vector3, entry_x: float, volumes: Array[AABB], rng: RandomNumberGenerator) -> Dictionary:
	var ground: Array[Rect2] = []
	for volume in volumes:
		if volume.position.y < 0.01: ground.append(Rect2(volume.position.x,volume.position.z,volume.size.x,volume.size.z))
	# `turned_boxes` are colliders rotated about Y: {transform, size}. `rounds` are
	# ground footprints as (x, z, radius); `overhead` are masses clear of the ground.
	return {"version":PROFILE.CONTENT_VERSION,"seed":seed_value,"family":family,"growth_steps":[],
		"width":size.x,"depth":size.z,"height":size.y,"style":rng.randi_range(0,2),
		"structure":rng.randi_range(0,4),"rhythm":rng.randi_range(2,4),
		"volumes":volumes,"modules":[],"collision_boxes":volumes.duplicate(),"turned_boxes":[],
		"footprint":ground,"rounds":[],"overhead":[],"floor_area":0.0,
		"code_point":Vector3(entry_x,PROFILE.BAND+MegashelterFamilies.CODE,size.z/2+1.0),
		"code_sill":0.0,"ruin":{},"access_point":Vector3(entry_x,0.05,size.z/2+10)}

## Silo, flak, topheavy and twin: boxes on the grid, round and polygonal bodies,
## and the family's own parts.
static func _massed(seed_value: int, family: int, ruined: bool) -> Dictionary:
	var entry := _entry(seed_value,family)
	var massing := MegashelterFamilies.new(family,_rng(seed_value,"family"),entry)
	var rng := _rng(seed_value,"architecture")
	var top := 0.0
	for volume in massing.volumes: top = maxf(top,volume.end.y)
	var plan := _begin(seed_value,family,Vector3(64,top,MegashelterFamilies.FRONT*2.0),entry,massing.volumes,rng)
	plan.growth_steps = massing.annexes
	plan.floor_area = clampf(massing.floor_area,900.0,2600.0) # The interior was built for this range.
	plan.code_point = massing.code_at+Vector3(0,0,1.0)
	# Seen from below, a code on an overhang needs more bare wall under it.
	if massing.code_at.z > MegashelterFamilies.FRONT: plan.code_sill = 3.0
	for volume in massing.volumes: _faces(plan,volume,rng)
	for prism in massing.prisms: _polygon(plan,prism,rng)
	for drum in massing.drums:
		var size := Vector3(drum.radius*2.0,drum.height+2.4,drum.radius*2.0)
		_add(plan,"drum",Vector3(drum.center.x,0,drum.center.y+drum.radius),size,0,0)
		_round_collision(plan,drum.center,drum.radius*0.985,12,0.0,drum.height)
		for index in range(1,7): plan.turned_boxes[-index].drum = plan.rounds.size()
		plan.rounds.append(Vector3(drum.center.x,drum.center.y,drum.radius))
	for strut in massing.struts: _strut(plan,strut)
	for part in massing.fittings:
		_add(plan,part.kind,part.at,part.size,part.angle,part.variant if part.kind == "pier" else _wear(plan),part.solid)
		if part.kind == "fin":
			var foot := module_bounds(plan.modules.back())
			plan.footprint.append(Rect2(foot.position.x,foot.position.z,foot.size.x,foot.size.z))
	for volume in massing.volumes:
		if not _covered(massing.volumes,volume):
			_add(plan,"roof",Vector3(volume.get_center().x,volume.end.y,volume.end.z),Vector3(volume.size.x,0.75,volume.size.z),0,0)
		if volume.position.y > 0.01:
			plan.overhead.append(Rect2(volume.position.x,volume.position.z,volume.size.x,volume.size.z))
			if not _carried(massing.volumes,volume):
				var skirt := volume.grow(2.1)
				_add(plan,"soffit",Vector3(skirt.get_center().x,volume.position.y-1.1,skirt.end.z),Vector3(skirt.size.x,1.1,skirt.size.z),0,_wear(plan),true)
	_silo_plant(plan)
	return _finish(plan,ruined)

## The box faces nothing else covers. A side breaks its bands only where a
## neighbour against that side ends, so the entrance wall keeps whole ones.
static func _faces(plan: Dictionary, volume: AABB, rng: RandomNumberGenerator) -> void:
	var others: Array[AABB] = []
	for other: AABB in plan.volumes:
		if other != volume and other.grow(0.1).intersects(volume): others.append(other)
	var middle := volume.get_center()
	for side in range(4):
		var angle: float = [0.0,PI,PI*0.5,-PI*0.5][side]
		var basis := Basis(Vector3.UP,angle)
		var half: float = (volume.size.x if side < 2 else volume.size.z)*0.5
		var face := middle+basis*Vector3(0,0,(volume.size.z if side < 2 else volume.size.x)*0.5)
		var strip: AABB = Transform3D(basis,face)*AABB(Vector3(0.1-half,-volume.size.y*0.5,0.1),Vector3(half*2.0-0.2,volume.size.y,1.0))
		var beside: Array[AABB] = others.filter(func(other: AABB) -> bool: return other.intersects(strip))
		var y := volume.position.y
		while y < volume.end.y-0.01:
			var h := _band(volume,beside,y)
			var first := -1
			var count := roundi(half*0.5)
			for column in range(count+1):
				var probe := face+basis*Vector3(column*4.0+2.0-half,0,1.0)
				var open := column < count and not _fills(beside,Vector2(probe.x,probe.z),y,h)
				if open and first < 0: first = column
				if not open and first >= 0:
					var edge := face+basis*Vector3(first*4.0-half,0,0)
					_facade_run(plan,Vector3(edge.x,y,edge.z),angle,(column-first)*4.0,h,y,rng)
					first = -1
			y += h
	for direction: Vector2 in [Vector2(-1,-1),Vector2(1,-1),Vector2(-1,1),Vector2(1,1)]:
		var corner := Vector2(middle.x+direction.x*volume.size.x*0.5,middle.z+direction.y*volume.size.z*0.5)
		var y := volume.position.y
		while y < volume.end.y-0.01:
			var h := _band(volume,others,y)
			if not [Vector2.ONE,Vector2(1,-1),Vector2(-1,1)].any(func(turn: Vector2) -> bool: return _fills(others,corner+direction*turn,y,h)):
				_add(plan,"pier",Vector3(corner.x+direction.x*1.05,y,corner.y+direction.y*1.05+1.1),Vector3(2.2,h,2.2),0,0,true)
			y += h

static func _band(volume: AABB, others: Array[AABB], y: float) -> float:
	var h := minf(PROFILE.BAND,volume.end.y-y)
	for other in others:
		for edge: float in [other.position.y,other.end.y]:
			if edge > y+0.01: h = minf(h,edge-y)
	return h

static func _fills(others: Array[AABB], at: Vector2, y: float, h: float) -> bool:
	return others.any(func(other: AABB) -> bool:
		return other.position.y < y+0.01 and other.end.y > y+h-0.01 and Rect2(other.position.x,other.position.z,other.size.x,other.size.z).has_point(at))

## A polygonal body: whole cassettes on every facet, or a plain cast deck.
static func _polygon(plan: Dictionary, prism: Dictionary, rng: RandomNumberGenerator) -> void:
	var center: Vector2 = prism.center
	var sides: int = prism.sides
	var high: float = prism.high
	var across: float = prism.apothem*2.0
	if not prism.faced:
		_add(plan,"polygon",Vector3(center.x,prism.low,center.y+prism.apothem),Vector3(across,high-prism.low,across),0,sides)
		_add(plan,"collar",Vector3(center.x,prism.low-3.0,center.y+prism.apothem),Vector3(across,3.0,across),0,sides)
		_round_collision(plan,center,prism.apothem,sides,prism.low,high)
		plan.overhead.append(Rect2(center-Vector2.ONE*prism.apothem,Vector2.ONE*across))
		return
	_add(plan,"polygon",Vector3(center.x,prism.low,center.y+prism.apothem),Vector3(across,high-prism.low,across),0,sides)
	_round_collision(plan,center,prism.apothem,sides,prism.low,high)
	plan.rounds.append(Vector3(center.x,center.y,prism.apothem/cos(PI/sides)))
	var y: float = prism.low
	while y < high-0.01:
		var h := minf(PROFILE.BAND,high-y)
		for index in range(sides):
			var angle := TAU*index/sides
			var basis := Basis(Vector3.UP,angle)
			_facade_run(plan,Vector3(center.x,y,center.y)+basis*Vector3(-prism.facet*0.5,0,prism.apothem),angle,prism.facet,h,y,rng)
			# A pier on the vertex closes the wedge between two facades.
			var corner := Basis(Vector3.UP,angle+PI/sides)
			_add(plan,"pier",Vector3(center.x,y,center.y)+corner*Vector3(0,0,prism.apothem/cos(PI/sides)+2.5),Vector3(2.4,h,2.9),angle+PI/sides,0,true)
		y += h

## A part's own wear, so two brackets of one station break differently.
static func _wear(plan: Dictionary) -> int:
	return posmod(("wear:%d:%d" % [plan.seed,plan.modules.size()]).hash(),997)

## Hoppers, service doors and risers at the drums' feet, wherever a drum still
## stands free. The ladder keeps the front, and the entrance keeps the court.
static func _silo_plant(plan: Dictionary) -> void:
	const KINDS_HERE := ["silo_chute","silo_hatch","silo_riser"]
	const SEAT := 0.7 # Sunk into the staves, whose face curves away from a flat back.
	var rng := _rng(plan.seed,"silo_plant")
	var placed := rng.randi_range(0,1)
	for index in range(plan.rounds.size() if plan.family == FAMILIES.find(&"silo") else 0):
		var drum: Vector3 = plan.rounds[index]
		var outward := signf(drum.x) if absf(drum.x) > 0.1 else 1.0
		var taken: Array[float] = []
		for angle: float in [35.0,60.0,-35.0,90.0,-60.0,120.0,-90.0,150.0,180.0]:
			if taken.size() >= 3: break
			if taken.any(func(other: float) -> bool: return absf(other-angle) < 40.0 or absf(other-angle) > 320.0): continue
			var kind: String = KINDS_HERE[placed%3]
			var size: Vector3 = {"silo_chute":Vector3(4.0,6.4,3.4),"silo_hatch":Vector3(3.0,4.2,1.9),"silo_riser":Vector3(1.8,18.0,1.5)}[kind]
			var turn := deg_to_rad(angle*outward)
			var way := Vector3(sin(turn),0,cos(turn))
			var pose := Transform3D(Basis(Vector3.UP,turn),Vector3(drum.x,0,drum.y)+way*(drum.z+size.z-SEAT))
			var body := pose*AABB(Vector3(-size.x*0.5,0,-size.z),size)
			# Room to stand in front of it.
			var room := body.merge(pose*AABB(Vector3(-size.x*0.5,0,0),Vector3(size.x,3.0,2.0)))
			var free: bool = plan.volumes.all(func(volume: AABB) -> bool: return volume.position.y > size.y or not volume.grow(3.4).intersects(room))
			for other in range(plan.rounds.size()):
				var near: Vector3 = plan.rounds[other]
				if other != index and Vector2(room.get_center().x,room.get_center().z).distance_to(Vector2(near.x,near.y)) < near.z+size.x*0.5+0.6: free = false
			if not free: continue
			_add(plan,kind,pose.origin,size,turn,_wear(plan),true)
			if kind != "silo_riser": plan.footprint.append(Rect2(body.position.x,body.position.z,body.size.x,body.size.z))
			taken.append(angle)
			placed += 1

static func _strut(plan: Dictionary, strut: Dictionary) -> void:
	var from: Vector2 = strut.from
	var to: Vector2 = strut.to
	var thick: float = strut.thick
	var turned := to.x < from.x
	var size := Vector3(absf(to.x-from.x)+thick,strut.height,thick)
	_add(plan,"strut",Vector3((from.x+to.x)*0.5,0,from.y+(-thick if turned else thick)*0.5),size,PI if turned else 0.0,_wear(plan))
	# Its box would block the ground the leg leans over, so it collides in steps.
	const STEPS := 6
	for step in range(STEPS):
		var x := lerpf(from.x,to.x,(step+0.5)/STEPS)
		plan.collision_boxes.append(AABB(Vector3(x-thick*0.5,size.y*step/STEPS,from.y-thick*0.5),Vector3(thick,size.y/STEPS,thick)))
	plan.footprint.append(Rect2(from.x-thick*0.5,from.y-thick*0.5,thick,thick))

## Boxes through opposite facets fill a regular polygon exactly.
static func _round_collision(plan: Dictionary, center: Vector2, apothem: float, sides: int, low: float, high: float) -> void:
	for index in range(sides/2):
		var pose := Transform3D(Basis(Vector3.UP,TAU*index/sides),Vector3(center.x,(low+high)*0.5,center.y))
		plan.turned_boxes.append({"transform":pose,"size":Vector3(2.0*apothem*tan(PI/sides),high-low,apothem*2.0)})

static func _covered(volumes: Array[AABB], volume: AABB) -> bool:
	return volumes.any(func(other: AABB) -> bool:
		return absf(other.position.y-volume.end.y) < 0.01 and other.grow(0.01).encloses(AABB(Vector3(volume.position.x,other.position.y,volume.position.z),Vector3(volume.size.x,0.1,volume.size.z))))

static func _carried(volumes: Array[AABB], volume: AABB) -> bool:
	return volumes.any(func(other: AABB) -> bool:
		return absf(other.end.y-volume.position.y) < 0.01 and other.grow(0.01).encloses(AABB(Vector3(volume.position.x,other.end.y-0.1,volume.position.z),Vector3(volume.size.x,0.1,volume.size.z))))

## Air handlers on the roofs that stay clear of everything rising beside them.
static func _roof_plants(plan: Dictionary, rng: RandomNumberGenerator) -> void:
	var placed := 0
	for volume: AABB in plan.volumes:
		if placed >= 4: break
		if volume.size.x < 16 or volume.size.z < 12: continue
		var equipment := rng.randi_range(0,1) if volume.size.x >= 20 and volume.size.z >= 16 else 0
		var size := Vector3(6.6,2.5,4.6) if equipment == 0 else Vector3(9.6,2,5.6)
		for slot: Vector2 in [Vector2.ZERO,Vector2(0,-1),Vector2(-1,0),Vector2(1,0),Vector2(-1,-1),Vector2(1,-1)]:
			var room := Vector2(volume.size.x-size.x,volume.size.z-size.z)*0.5-Vector2.ONE*1.5
			var at := Vector2(volume.get_center().x,volume.get_center().z)+slot*room
			var body := AABB(Vector3(at.x-size.x*0.5,volume.end.y+0.27,at.y-size.z*0.5),size)
			var clear := true
			for other: AABB in plan.volumes:
				if other.end.y > body.position.y and other.position.y < body.end.y+1.0 and other.grow(3.3).intersects(body): clear = false
			for box: AABB in plan.collision_boxes.filter(func(box: AABB) -> bool: return box != volume)+plan.turned_boxes.map(func(turned: Dictionary) -> AABB: return _turned_bounds(turned)):
				if box.grow(0.6).intersects(body.grow(-0.01)): clear = false
			if not clear: continue
			_add(plan,"roof_plant",Vector3(at.x,body.position.y,at.y+size.z*0.5),size,0,equipment,true)
			placed += 1
			break

static func _turned_bounds(turned: Dictionary) -> AABB:
	return turned.transform*AABB(-turned.size*0.5,turned.size)

## Upright colliders, axis-aligned where the pose allows it.
static func _collide(plan: Dictionary, pose: Transform3D, box: AABB) -> void:
	if absf(pose.basis.z.x*pose.basis.z.z) < 0.001: plan.collision_boxes.append(pose*box)
	else: plan.turned_boxes.append({"transform":pose*Transform3D(Basis.IDENTITY,box.get_center()),"size":box.size})

## Everything around the entrance and at the walls' feet, then the bounds.
static func _finish(plan: Dictionary, ruined: bool) -> Dictionary:
	var seed_value: int = plan.seed
	var width: float = plan.width
	var depth: float = plan.depth
	var volumes: Array = plan.volumes
	var entry_x: float = plan.access_point.x
	var front := depth/2+2.2
	_add(plan,"entrance",Vector3(entry_x,0,front+3),Vector3(12,9,3),0,int(plan.style))
	var boxes: Array = plan.collision_boxes
	for box: AABB in [AABB(Vector3(-6.09,0,-0.06),Vector3(1.18,9,3.12)),AABB(Vector3(4.91,0,-0.06),Vector3(1.18,9,3.12)),AABB(Vector3(-5,7.45,-0.06),Vector3(10,1.55,3.12)),AABB(Vector3(-5,0,-2.25),Vector3(10,7.45,3.25))]:
		boxes.append(AABB(box.position+Vector3(entry_x,0,front),box.size))
	for x: float in [-7.0,7.0]:
		_add(plan,"drain",Vector3(entry_x+x,0,front+0.1),Vector3(0.4,12,0.4),0,0,true)
	if ruined: MegashelterRuin.wreck(plan)
	_ground_details(plan)
	_repair_details(plan)
	var bounds: AABB = volumes[0]
	for volume: AABB in volumes: bounds = bounds.merge(volume)
	for module: Dictionary in plan.modules:
		var extent := module_bounds(module)
		bounds = bounds.merge(extent)
		if module.get("solid",false):
			if absf(module.transform.basis.z.x*module.transform.basis.z.z) < 0.001: boxes.append(extent)
			else: _collide(plan,module.transform,_local_bounds(module))
	for turned: Dictionary in plan.turned_boxes: bounds = bounds.merge(_turned_bounds(turned))
	for heap: Dictionary in plan.ruin.get("heaps",[]):
		var loose: Rect2 = heap.foot.grow(1.6) # Stones around the colliders.
		bounds = bounds.merge(AABB(Vector3(loose.position.x,0,loose.position.y),Vector3(loose.size.x,1,loose.size.y)))
	var forecourt_pose := Transform3D(Basis.IDENTITY,Vector3(entry_x,0,depth/2+5.2))
	for piece: Dictionary in MegashelterDetails.forecourt(seed_value):
		var pose := forecourt_pose*Transform3D(piece.get("basis",Basis.IDENTITY),piece.center)
		bounds = bounds.merge(pose*AABB(-piece.size/2,piece.size))
	plan.building_bounds = bounds.grow(0.3)
	var physical: AABB = plan.building_bounds
	plan.site_bounds = AABB(Vector3(-width/2-12,-1,-depth/2-12),Vector3(width+24,physical.end.y+1,depth+42)).merge(physical)
	return plan

static func _grow(nx: int,nz: int,height: float,left: bool,rng: RandomNumberGenerator) -> Dictionary:
	# A low block carries the entrance, and the tower stands right behind it. Inside, the
	# stairs climb the tower and come out on the roof of the block on their way.
	var core_size := Vector2i(rng.randi_range(7,8),4)
	var core := Rect2i(rng.randi_range(0,nx-core_size.x),nz-core_size.y,core_size.x,core_size.y)
	# It stands behind the door as well as near the other corner, so one hall can reach both.
	var towers: Array[Rect2i] = []
	for wide in range(6,9):
		for x in range(nx-wide+1):
			var behind := x <= core.position.x if left else x+wide >= core.end.x
			var far := x+wide-core.end.x if left else core.position.x-x
			if behind and far >= -1 and far <= 2: towers.append(Rect2i(x,core.position.y-6,wide,6))
	var tower := towers[rng.randi_range(0,towers.size()-1)]
	var low := rng.randi_range(6,8)*PROFILE.FLOOR
	var steps: Array[Dictionary] = [{"rect":core,"parent":-1,"height":0.0},{"rect":tower,"parent":0,"height":0.0}]
	var area := core.get_area()+tower.get_area()
	var target_area := roundi(nx*nz*rng.randf_range(0.48,0.78))
	var target_count := rng.randi_range(4,10)
	# New rooms/wing sections attach to a random existing face. Their offsets,
	# aspect ratios and branching order are sampled; no complete plan is stored.
	for attempt in range(240):
		if steps.size() >= target_count or area >= target_area: break
		var parent := rng.randi_range(0,steps.size()-1)
		var anchor: Rect2i = steps[parent].rect
		var size := Vector2i(rng.randi_range(3,6),rng.randi_range(2,5))
		var candidate := Rect2i(Vector2i.ZERO,size)
		match rng.randi_range(0,3):
			0: candidate.position = Vector2i(anchor.end.x,rng.randi_range(anchor.position.y-size.y+2,anchor.end.y-2))
			1: candidate.position = Vector2i(anchor.position.x-size.x,rng.randi_range(anchor.position.y-size.y+2,anchor.end.y-2))
			2: candidate.position = Vector2i(rng.randi_range(anchor.position.x-size.x+2,anchor.end.x-2),anchor.position.y-size.y)
			3: candidate.position = Vector2i(rng.randi_range(anchor.position.x-size.x+2,anchor.end.x-2),anchor.end.y)
		if not Rect2i(0,0,nx,nz-2).encloses(candidate): continue # The front block stands out, with its corners free.
		if area+candidate.get_area() > nx*nz*0.85: continue
		var fits := true
		for step: Dictionary in steps:
			if candidate.intersects(step.rect): fits = false; break
		if not fits or not _clear_growth(steps,candidate,nx,nz): continue
		steps.append({"rect":candidate,"parent":parent,"height":0.0})
		area += candidate.get_area()
	# Masses have individual roof heights; every addition remains ground-supported. None is
	# lower than the front block, whose roof people walk on: nobody gets back from there.
	var grid := PackedFloat32Array()
	grid.resize(nx*nz)
	for index in range(steps.size()):
		var step: Dictionary = steps[index]
		match index:
			0: step.height = low
			1: step.height = height
			_: step.height = clampf(float(steps[step.parent].height)+rng.randi_range(-2,1)*PROFILE.BAND,low,maxf(low,height-PROFILE.BAND))
		var rect: Rect2i = step.rect
		for z in range(rect.position.y,rect.end.y):
			for x in range(rect.position.x,rect.end.x): grid[z*nx+x] = step.height
	return {"grid":grid,"steps":steps}

static func _clear_growth(steps: Array[Dictionary],candidate: Rect2i,nx: int,nz: int) -> bool:
	var mask := PackedByteArray()
	mask.resize(nx*nz)
	var rectangles: Array[Rect2i] = [candidate]
	for step: Dictionary in steps: rectangles.append(step.rect)
	for rect: Rect2i in rectangles:
		for z in range(rect.position.y,rect.end.y):
			for x in range(rect.position.x,rect.end.x): mask[z*nx+x] = 1
	for z in range(nz):
		for x in range(nx):
			if mask[z*nx+x]: continue
			# A 4m slit cannot fit two projecting facades; retain >=8m recesses.
			if x > 0 and x < nx-1 and mask[z*nx+x-1] and mask[z*nx+x+1]: return false
			if z > 0 and z < nz-1 and mask[(z-1)*nx+x] and mask[(z+1)*nx+x]: return false
			# Point-only corner contacts would leave ambiguous contour junctions.
			if x < nx-1 and z < nz-1 and mask[(z+1)*nx+x+1] == 0 and mask[z*nx+x+1] and mask[(z+1)*nx+x]: return false
			if x > 0 and z < nz-1 and mask[(z+1)*nx+x-1] == 0 and mask[z*nx+x-1] and mask[(z+1)*nx+x]: return false
	return true

static func _exposed(grid: PackedFloat32Array,nx: int,nz: int,side: int,row: int,column: int,y: float) -> bool:
	var x := column if side < 2 else row
	var z := row if side < 2 else column
	if grid[z*nx+x] <= y: return false
	var neighbor: Vector2i = [Vector2i(0,1),Vector2i(0,-1),Vector2i(1,0),Vector2i(-1,0)][side]
	x += neighbor.x
	z += neighbor.y
	return x < 0 or z < 0 or x >= nx or z >= nz or grid[z*nx+x] <= y

static func _facade_run(plan: Dictionary,edge: Vector3,angle: float,run: float,h: float,y: float,rng: RandomNumberGenerator) -> void:
	var basis := Basis(Vector3.UP,angle)
	var origin := edge+basis*Vector3(0,0,2.15)
	var recess := 1.4 if y > 0 else 0.0
	var rhythm := int(plan.rhythm)
	for column in range(roundi(run/4)):
		var position := origin+basis*Vector3((column+0.5)*4,recess,0)
		_add(plan,"rib_wall" if column%rhythm == 0 else "wall",position,Vector3(4,h-recess,2.2),angle,rng.randi_range(0,7))
		if recess > 0 and column%2 == 0:
			_add(plan,"vent",origin+basis*Vector3((column+0.5)*4,0.1,-1.35),Vector3(3,1.2,0.4),angle,int(plan.style))
	_add(plan,"beam",origin+basis*Vector3(run/2,0,-1.6),Vector3(run,maxf(recess,0.2),0.55),angle,2)
	_add(plan,"beam",origin+basis*Vector3(run/2,h-0.4,0.15),Vector3(run,0.4,2.4),angle,0)
	# A thin exterior collision strip covers facade thickness without filling courts.
	_collide(plan,Transform3D(basis,origin),AABB(Vector3(0,0,-2.2),Vector3(run,h,2.4)))
	var structure := int(plan.structure)
	if structure == 3:
		for level: float in [3.0,8.5]:
			if level < h: _reinforcement_beam(plan,Transform3D(basis,origin+basis*Vector3(0,level,0.9)),run,angle)
	for column in range(roundi(run/4)):
		if column%rhythm != 0: continue
		var p := origin+basis*Vector3((column+0.5)*4,0,0.8)
		if absf(p.x-plan.access_point.x) < 7.5 and p.z > float(plan.depth)/2-1: continue
		match structure:
			0: _add(plan,"pier",p,Vector3(2.4,h+0.35,3),angle,0,true)
			1: _add(plan,"buttress",p,Vector3(2.8,h,3.2),angle,0,true)
			2:
				for offset: float in [-1.0,1.0]: _add(plan,"pier",p+basis*Vector3(offset,0,0),Vector3(0.65,h,1.5),angle,1,true)
			3:
				_add(plan,"pier",p,Vector3(1.1,h,1.8),angle,2,true)
			4:
				_add(plan,"service_spine",p,Vector3(2.6,h,1),angle,int(plan.style)%2,true)
				_add(plan,"drain",p+basis*Vector3(1.5,0,0),Vector3(0.4,h,0.4),angle,0,true)

static func _reinforcement_beam(plan: Dictionary, pose: Transform3D, run: float, angle: float) -> void:
	# Reserve the whole authored 12m x 9m portal, including its frame, rather
	# than only the access marker. Work in facade coordinates for every facing.
	# The station code keeps its wall too: a beam below it hides it from the road.
	var portal := AABB(Vector3(plan.access_point.x-6.2,-0.1,float(plan.depth)/2+2.1),Vector3(12.4,9.2,3.2))
	var code := AABB(plan.code_point+Vector3(-5.5,-1.9-plan.code_sill,0.5),Vector3(11,3.8+plan.code_sill,4))
	var sections: Array[Vector2] = [Vector2(0,run)]
	for reserved: AABB in [portal,code]:
		var local: AABB = pose.affine_inverse() * reserved
		if AABB(Vector3(0,0,-3),Vector3(run,1.3,3)).intersects(local):
			sections = [Vector2(0,clampf(local.position.x-0.05,0,run)),
				Vector2(clampf(local.end.x+0.05,0,run),run)]
	for section: Vector2 in sections:
		var length := section.y-section.x
		if length <= 0.01: continue
		# Each remaining segment owns matching visual geometry and solid bounds.
		_add(plan,"beam",pose*Vector3((section.x+section.y)/2,0,0),Vector3(length,1.3,3),angle,0,true)

static func _add(plan: Dictionary,kind: String,position: Vector3,size: Vector3,angle: float,variant: int,solid: bool = false) -> void:
	plan.modules.append({"id":"%s_%04d" % [kind,plan.modules.size()],"kind":kind,"transform":Transform3D(Basis(Vector3.UP,angle),position),"size":size,"variant":variant,"solid":solid})

static func _ground_details(plan: Dictionary) -> void:
	var rng := _rng(plan.seed,"ground_details")
	var obstacles: Array[AABB] = []
	for bounds: AABB in plan.collision_boxes:
		if bounds.position.y < 8.0: obstacles.append(bounds)
	for turned: Dictionary in plan.turned_boxes:
		if _turned_bounds(turned).position.y < 8.0: obstacles.append(_turned_bounds(turned))
	var anchors: Array[Dictionary] = []
	for module: Dictionary in plan.modules:
		if module.get("solid",false) and module.transform.origin.y < 8.0: obstacles.append(module_bounds(module))
		# Fixtures keep axis-aligned clearances, so slanted facets carry none.
		if module.kind in ["wall","rib_wall"] and module.transform.origin.y < 0.01 and absf(module.transform.basis.z.x*module.transform.basis.z.z) < 0.001:
			anchors.append(module)
	# Shuffle ties, then favour the entrance-facing facade and its visible returns.
	for index in range(anchors.size()-1,0,-1):
		var other := rng.randi_range(0,index)
		var swap := anchors[index]
		anchors[index] = anchors[other]
		anchors[other] = swap
	anchors.sort_custom(func(a: Dictionary,b: Dictionary) -> bool:
		return a.transform.origin.distance_squared_to(plan.access_point) < b.transform.origin.distance_squared_to(plan.access_point))
	var portal := AABB(Vector3(plan.access_point.x-6.5,0,float(plan.depth)/2+1.9),Vector3(13,9.1,8.1))
	var placements: Array[Vector3] = []
	var reserved_approaches: Array[AABB] = []
	var kinds := ["service_cabinet","pipe_manifold","intake_hood","wall_salvage"]
	var sizes := [Vector3(3.2,6.0,1.3),Vector3(3.0,7.1,1.2),Vector3(3.5,5.7,1.4),Vector3(2.8,3.2,1.6)]
	if plan.structure == 3: sizes[0].y = 2.7
	var offset := rng.randi_range(0,kinds.size()-1)
	for anchor: Dictionary in anchors:
		if placements.size() >= 10: break
		var nearby := false
		for placed: Vector3 in placements:
			if placed.distance_to(anchor.transform.origin) < 7.5: nearby = true; break
		if nearby: continue
		# Try another assembly if a deep unit cannot fit a concave return.
		for attempt in range(kinds.size()):
			var choice := (offset+placements.size()+attempt)%kinds.size()
			var size: Vector3 = sizes[choice]
			var pose: Transform3D = anchor.transform * Transform3D(Basis.IDENTITY,Vector3(0,0,size.z+0.02))
			var candidate := {"id":"%s_%04d" % [kinds[choice],plan.modules.size()],"kind":kinds[choice],"transform":pose,"size":size,"variant":rng.randi_range(0,3),"solid":true,"decoration_anchor":anchor.id}
			var bounds := module_bounds(candidate)
			if bounds.intersects(portal): continue
			# Mounting plates may meet the facade skin. All projecting geometry
			# beyond its first 36cm must clear columns, returns and earlier fixtures.
			var local_bounds: AABB = pose.affine_inverse()*bounds
			var far_end := local_bounds.end.z
			local_bounds.position.z = maxf(local_bounds.position.z,-size.z+0.36)
			local_bounds.size.z = far_end-local_bounds.position.z
			var clearance: AABB = pose*local_bounds
			# Keep a visible, walk-up maintenance apron in front of each group.
			# This also avoids hiding focal machines deep in narrow courtyards.
			var approach: AABB = pose*AABB(Vector3(-size.x/2,0,0.2),Vector3(size.x,3.0,7.0))
			var blocked := false
			for reserved: AABB in reserved_approaches:
				if reserved.intersects(bounds): blocked = true; break
			for obstacle: AABB in obstacles:
				if clearance.grow(0.12).intersects(obstacle) or approach.intersects(obstacle): blocked = true; break
			if blocked: continue
			candidate["clearance_bounds"] = clearance
			candidate["approach_bounds"] = approach
			plan.modules.append(candidate)
			obstacles.append(bounds)
			reserved_approaches.append(approach)
			placements.append(anchor.transform.origin)
			# The dedicated service group replaces the old isolated cover below it.
			if anchor.variant >= 4 and anchor.variant != 7: anchor.variant = 0
			break
	# The portal itself carries a broad, ribbed rain canopy with dead downlights.
	_add(plan,"portal_canopy",Vector3(plan.access_point.x,9.02,float(plan.depth)/2+6.5),Vector3(11.8,0.9,4.5),0,0,true)

## Keep the original per-bay repair slots; choose new models independently.
static func _repair_details(plan: Dictionary) -> void:
	var obstacles: Array[AABB] = []
	obstacles.assign(plan.collision_boxes)
	for module: Dictionary in plan.modules:
		if module.get("solid",false): obstacles.append(module_bounds(module))
	for module: Dictionary in plan.modules:
		if module.kind not in ["wall","rib_wall"] or module.variant not in [4,5,6]: continue
		var code := posmod(("repair-model:%d:%s" % [plan.seed,module.id]).hash(),65521)
		var repair_variant := 8+code%1536
		var blocked := false
		var inverse: Transform3D = module.transform.affine_inverse()
		for piece: Dictionary in MegashelterDetails.wall_panels(module.size,repair_variant,module.variant):
			var pose: Transform3D = module.transform*Transform3D(piece.get("basis",Basis.IDENTITY),piece.center)
			var bounds: AABB = pose*AABB(-piece.size/2,piece.size)
			for obstacle: AABB in obstacles:
				if not bounds.grow(0.015).intersects(obstacle): continue
				# Flush fittings can occupy the backing wall's collision skin.
				var local: AABB = inverse*obstacle
				if absf(local.position.z+2.2) < 0.005 and absf(local.end.z-0.2) < 0.005 and local.has_point(Vector3(0,module.size.y/2,0)): continue
				blocked = true
				break
			if blocked: break
		# Retain the small original cover where a larger assembly cannot fit.
		if not blocked: module["repair_variant"] = repair_variant

static func module_bounds(module: Dictionary) -> AABB:
	return _bounds(module,module.transform)

static func _local_bounds(module: Dictionary) -> AABB:
	return _bounds(module,Transform3D.IDENTITY)

static func _bounds(module: Dictionary, root: Transform3D) -> AABB:
	var result := AABB()
	var first := true
	for piece: Dictionary in MegashelterKit.pieces(module.kind,module.size,module.variant,module.get("repair_variant",-1)):
		var pose := root*Transform3D(piece.get("basis",Basis.IDENTITY),piece.center)
		var bounds := pose*AABB(-piece.size*0.5,piece.size)
		result = bounds if first else result.merge(bounds)
		first = false
	return result

static func _rng(seed_value: int,domain: String) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	# Dressing revisions never reroll approved silhouettes or roof layouts.
	var version := 1 if domain == "massing" else (5 if domain in ["growth","architecture"] else PROFILE.CONTENT_VERSION)
	rng.seed = ("megashelter:%d:%d:%s" % [version,seed_value,domain]).hash()
	return rng
