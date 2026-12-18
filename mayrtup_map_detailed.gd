extends Node3D
## Detailed village map builder. Attach to a Node3D in a Godot test scene.
@export_file("*.geojson") var geojson_path := "res://assets/maps/mayrtup.geojson"
@export var center_lat := 43.194565
@export var center_lon := 46.139272
@export var default_house_height := 5.2
@export var show_street_names := true
@export var show_mapped_trees := false

var road_st: SurfaceTool
var house_sts: Array[SurfaceTool] = []
var area_sts: Array[SurfaceTool] = []
var area_mats: Array[StandardMaterial3D] = []
var roof_st: SurfaceTool
var road_mat: StandardMaterial3D
var ground_mat: StandardMaterial3D
var house_mats: Array[StandardMaterial3D] = []
var grass_mat: StandardMaterial3D
var wood_mat: StandardMaterial3D
var water_mat: StandardMaterial3D
var park_mat: StandardMaterial3D
var roof_mat: StandardMaterial3D

func _ready() -> void:
    _materials()
    _ground()
    _load_map()

func _mat(c: Color, rough := 0.9) -> StandardMaterial3D:
    var m := StandardMaterial3D.new()
    m.albedo_color = c
    m.roughness = rough
    return m

func _materials() -> void:
    road_mat = _mat(Color(0.105,0.108,0.11), 0.98)
    ground_mat = _mat(Color(0.31,0.34,0.25), 1.0)
    grass_mat = _mat(Color(0.35,0.43,0.26), 1.0)
    wood_mat = _mat(Color(0.17,0.29,0.15), 1.0)
    water_mat = _mat(Color(0.12,0.31,0.40), 0.25)
    park_mat = _mat(Color(0.29,0.40,0.24), 1.0)
    roof_mat = _mat(Color(0.34,0.19,0.13), 0.95)
    area_mats = [grass_mat, wood_mat, water_mat, park_mat]
    for c in [Color(0.72,0.67,0.57),Color(0.78,0.74,0.66),Color(0.63,0.61,0.54),Color(0.82,0.78,0.69),Color(0.68,0.63,0.55)]:
        house_mats.append(_mat(c, 0.92))

func _ground() -> void:
    var g := MeshInstance3D.new()
    g.name = "Mayrtup ground"
    var p := PlaneMesh.new()
    p.size = Vector2(2600,2600)
    g.mesh = p
    g.position.y = -0.2
    g.material_override = ground_mat
    add_child(g)

func _coord_lon(p) -> float:
    if p is Array:
        return float(p[0])
    return float(p.get("lon", 0.0))

func _coord_lat(p) -> float:
    if p is Array:
        return float(p[1])
    return float(p.get("lat", 0.0))

func _local(lon: float, lat: float) -> Vector3:
    var x := (lon-center_lon)*111320.0*cos(deg_to_rad(center_lat))
    var z := -(lat-center_lat)*110540.0
    return Vector3(x,0.025,z)

func _load_map() -> void:
    if not FileAccess.file_exists(geojson_path):
        push_warning("Download map first: python tools/download_mayrtup_map.py")
        return
    var f := FileAccess.open(geojson_path,FileAccess.READ)
    var data = JSON.parse_string(f.get_as_text())
    if typeof(data) != TYPE_DICTIONARY:
        push_error("Invalid Mayrtup GeoJSON")
        return
    road_st = SurfaceTool.new()
    road_st.begin(Mesh.PRIMITIVE_TRIANGLES)
    house_sts.clear()
    for _i in range(house_mats.size()):
        var house_st := SurfaceTool.new()
        house_st.begin(Mesh.PRIMITIVE_TRIANGLES)
        house_sts.append(house_st)
    roof_st = SurfaceTool.new()
    roof_st.begin(Mesh.PRIMITIVE_TRIANGLES)
    area_sts.clear()
    for _i in range(area_mats.size()):
        var area_st := SurfaceTool.new()
        area_st.begin(Mesh.PRIMITIVE_TRIANGLES)
        area_sts.append(area_st)
    var named_streets: Dictionary = {}
    var nr := 0
    var nb := 0
    var na := 0
    var nt := 0
    var feature_index := 0
    for feature in data.get("features",[]):
        feature_index += 1
        var geom: Dictionary = feature.get("geometry",{})
        var tags: Dictionary = feature.get("properties",{})
        var typ := str(geom.get("type",""))
        var coords = geom.get("coordinates",[])
        if tags.has("highway") and typ == "LineString":
            _road(coords,tags)
            nr += 1
            var street_name := str(tags.get("name", "")).strip_edges()
            if show_street_names and not street_name.is_empty() and not named_streets.has(street_name):
                named_streets[street_name] = true
                _street_label(coords, street_name)
        elif tags.has("building") and typ == "Polygon" and not coords.is_empty():
            _building(coords[0],tags)
            nb += 1
        elif typ == "Polygon":
            _area(coords,tags)
            na += 1
        elif typ == "Point" and show_mapped_trees and str(tags.get("natural","")) == "tree":
            _tree(coords)
            nt += 1
        # Yield periodically so the game can render while the village is being built.
        if feature_index % 40 == 0:
            await get_tree().process_frame
    var rm := road_st.commit()
    if rm != null:
        var roads := MeshInstance3D.new()
        roads.name = "Actual Mayrtup road network"
        roads.mesh = rm
        roads.material_override = road_mat
        add_child(roads)
    for i in range(house_sts.size()):
        var house_mesh := house_sts[i].commit()
        if house_mesh != null:
            var house_batch := MeshInstance3D.new()
            house_batch.name = "Batched building walls %d" % i
            house_batch.mesh = house_mesh
            house_batch.material_override = house_mats[i]
            add_child(house_batch)
    for i in range(area_sts.size()):
        var area_mesh := area_sts[i].commit()
        if area_mesh != null:
            var area_batch := MeshInstance3D.new()
            area_batch.name = "Batched land areas %d" % i
            area_batch.mesh = area_mesh
            area_batch.material_override = area_mats[i]
            add_child(area_batch)
    var roof_mesh := roof_st.commit()
    if roof_mesh != null:
        var roof_batch := MeshInstance3D.new()
        roof_batch.name = "Batched building roofs"
        roof_batch.mesh = roof_mesh
        roof_batch.material_override = roof_mat
        add_child(roof_batch)
    print("Mayrtup optimized: ",nr," road ways, ",nb," buildings, ",na," areas, ",nt," trees")

func _road_width(tags: Dictionary) -> float:
    var w := str(tags.get("width","")).replace("m","").strip_edges()
    if w.is_valid_float(): return clampf(w.to_float(),2.4,12.0)
    match str(tags.get("highway","")):
        "primary","trunk","secondary": return 8.0
        "tertiary": return 6.5
        "residential","unclassified": return 5.8
        "service","living_street": return 4.0
        "track": return 3.0
        "footway","path","pedestrian": return 1.6
        _: return 3.2

func _road(coords: Array,tags: Dictionary) -> void:
    if coords.size()<2: return
    var half := _road_width(tags)*0.5
    for i in range(coords.size()-1):
        var da = coords[i]
        var db = coords[i+1]
        var a := _local(_coord_lon(da),_coord_lat(da))
        var b := _local(_coord_lon(db),_coord_lat(db))
        var d := Vector2(b.x-a.x,b.z-a.z)
        if d.length_squared()<0.01: continue
        d=d.normalized()
        var side := Vector3(-d.y,0,d.x)*half
        _tri(a+side,a-side,b+side)
        _tri(b+side,a-side,b-side)

func _tri(a: Vector3,b: Vector3,c: Vector3) -> void:
    road_st.set_normal(Vector3.UP); road_st.add_vertex(a)
    road_st.set_normal(Vector3.UP); road_st.add_vertex(b)
    road_st.set_normal(Vector3.UP); road_st.add_vertex(c)

func _area(rings: Array,tags: Dictionary) -> void:
    if rings.is_empty():
        return
    var ring: Array = rings[0]
    var poly := PackedVector2Array()
    for p in ring:
        var v := _local(_coord_lon(p),_coord_lat(p))
        poly.append(Vector2(v.x,v.z))
    if poly.size()>2 and poly[0].distance_to(poly[poly.size()-1])<0.1:
        poly.remove_at(poly.size()-1)
    if poly.size()<3:
        return
    var natural := str(tags.get("natural",""))
    var land := str(tags.get("landuse",""))
    var leisure := str(tags.get("leisure",""))
    var material_index := 0
    if natural=="water" or land in ["reservoir","basin"]:
        material_index = 2
    elif natural in ["wood","scrub"] or land=="forest":
        material_index = 1
    elif leisure in ["park","garden","playground"] or land in ["grass","meadow","village_green","allotments"]:
        material_index = 3
    var tris := Geometry2D.triangulate_polygon(poly)
    if tris.is_empty():
        return
    var area_st := area_sts[material_index]
    for i in range(0, tris.size(), 3):
        var a: Vector2 = poly[tris[i]]
        var b: Vector2 = poly[tris[i+1]]
        var c: Vector2 = poly[tris[i+2]]
        area_st.set_normal(Vector3.UP); area_st.add_vertex(Vector3(a.x,0.012,a.y))
        area_st.set_normal(Vector3.UP); area_st.add_vertex(Vector3(b.x,0.012,b.y))
        area_st.set_normal(Vector3.UP); area_st.add_vertex(Vector3(c.x,0.012,c.y))

func _building(ring: Array,tags: Dictionary) -> void:
    if ring.size()<4:
        return
    var poly := PackedVector2Array()
    for p in ring:
        var v := _local(_coord_lon(p),_coord_lat(p))
        poly.append(Vector2(v.x,v.z))
    if poly.size()>2 and poly[0].distance_to(poly[-1])<0.1:
        poly.remove_at(poly.size()-1)
    if poly.size()<3:
        return

    var h := _height(tags)
    var center := Vector2.ZERO
    for p in poly:
        center += p
    center /= float(poly.size())

    # Batch all house walls by material instead of creating two scene nodes per house.
    var material_index := int(tags.get("osm_id",0)) % house_sts.size()
    var wall_st := house_sts[material_index]
    for i in range(poly.size()):
        var a: Vector2 = poly[i]
        var b: Vector2 = poly[(i+1)%poly.size()]
        var n := Vector2(b.y-a.y,a.x-b.x).normalized()
        var normal := Vector3(n.x,0,n.y)
        var a0 := Vector3(a.x,0,a.y)
        var b0 := Vector3(b.x,0,b.y)
        var a1 := Vector3(a.x,h,a.y)
        var b1 := Vector3(b.x,h,b.y)
        wall_st.set_normal(normal); wall_st.add_vertex(a0)
        wall_st.set_normal(normal); wall_st.add_vertex(b0)
        wall_st.set_normal(normal); wall_st.add_vertex(b1)
        wall_st.set_normal(normal); wall_st.add_vertex(a0)
        wall_st.set_normal(normal); wall_st.add_vertex(b1)
        wall_st.set_normal(normal); wall_st.add_vertex(a1)

    # Build a roof cap that follows the actual footprint instead of
    # pulling every edge to one center point (which made pyramid-like objects).
    var roof_tris := Geometry2D.triangulate_polygon(poly)
    var roof_y := h + 0.12
    for ti in range(0, roof_tris.size(), 3):
        var ra: Vector2 = poly[roof_tris[ti]]
        var rb: Vector2 = poly[roof_tris[ti + 1]]
        var rc: Vector2 = poly[roof_tris[ti + 2]]
        var va := Vector3(ra.x, roof_y, ra.y)
        var vb := Vector3(rb.x, roof_y, rb.y)
        var vc := Vector3(rc.x, roof_y, rc.y)
        roof_st.set_normal(Vector3.UP); roof_st.add_vertex(va)
        roof_st.set_normal(Vector3.UP); roof_st.add_vertex(vb)
        roof_st.set_normal(Vector3.UP); roof_st.add_vertex(vc)

func _height(tags: Dictionary) -> float:
    var h:=str(tags.get("height","")).replace("m","").strip_edges()
    if h.is_valid_float(): return clampf(h.to_float(),2.8,18.0)
    var levels:=str(tags.get("building:levels","")).to_float()
    if levels>0: return clampf(levels*2.9,2.8,18.0)
    return default_house_height if str(tags.get("building","")) in ["house","detached","residential","farm","garage"] else default_house_height+1.0

func _tree(coords: Array) -> void:
    if coords.size()<2: return
    var p:=_local(float(coords[0]),float(coords[1]))
    var trunk:=MeshInstance3D.new()
    var tm:=CylinderMesh.new(); tm.top_radius=0.12; tm.bottom_radius=0.20; tm.height=2.4
    trunk.mesh=tm; trunk.position=p+Vector3(0,1.2,0); trunk.material_override=_mat(Color(0.28,0.18,0.10))
    add_child(trunk)
    var crown:=MeshInstance3D.new()
    var sm:=SphereMesh.new(); sm.radius=1.8; sm.height=3.8
    crown.mesh=sm; crown.position=p+Vector3(0,3.1,0); crown.material_override=wood_mat
    add_child(crown)

func _street_label(coords: Array,street: String) -> void:
    if coords.size()<2 or street.strip_edges().is_empty(): return
    var p = coords[floori(float(coords.size()) / 2.0)]
    var pos:=_local(_coord_lon(p),_coord_lat(p))
    var label:=Label3D.new()
    label.text=street; label.font_size=28; label.pixel_size=0.012
    label.billboard=BaseMaterial3D.BILLBOARD_ENABLED
    label.position=pos+Vector3(0,4.5,0)
    add_child(label)
