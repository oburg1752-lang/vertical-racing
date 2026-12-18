extends Control
## GTA-style live top-down map for the Mayrtup OSM road/building data.

var car: Node3D
var geojson_path := "res://assets/maps/mayrtup.geojson"
var center_lat := 43.194565
var center_lon := 46.139272
var full_map := false
var map_range := 260.0
var roads: Array = []
var buildings: Array = []
var parks: Array = []
var water: Array = []
var points_of_interest: Array = []
var redraw_accumulator := 0.0

func _ready() -> void:
    mouse_filter = Control.MOUSE_FILTER_STOP
    clip_contents = true
    _load_features()
    queue_redraw()

func _process(delta: float) -> void:
    if not is_instance_valid(car):
        return
    # Redraw navigation at 8 FPS instead of rebuilding every map polygon every frame.
    redraw_accumulator += delta
    if redraw_accumulator >= 0.12:
        redraw_accumulator = 0.0
        queue_redraw()

func _load_features() -> void:
    if not FileAccess.file_exists(geojson_path):
        push_warning("Navigation map: GeoJSON file not found")
        return
    var file := FileAccess.open(geojson_path, FileAccess.READ)
    if file == null:
        return
    var data = JSON.parse_string(file.get_as_text())
    if not data is Dictionary:
        return
    var feature_index := 0
    for feature in data.get("features", []):
        feature_index += 1
        if not feature is Dictionary:
            continue
        var geometry: Dictionary = feature.get("geometry", {})
        var props: Dictionary = feature.get("properties", {})
        var kind := str(geometry.get("type", ""))
        var coords = geometry.get("coordinates", [])
        if props.has("highway") and kind == "LineString":
            roads.append({"coords": coords, "type": str(props.get("highway", "")), "name": str(props.get("name", ""))})
        elif props.has("building") and kind == "Polygon" and not coords.is_empty():
            buildings.append(coords[0])
        elif kind == "Polygon" and not coords.is_empty():
            var natural := str(props.get("natural", ""))
            var land := str(props.get("landuse", ""))
            var leisure := str(props.get("leisure", ""))
            if natural == "water" or land in ["reservoir", "basin"]:
                water.append(coords[0])
            elif natural in ["wood", "scrub"] or land in ["forest", "grass", "meadow", "village_green"] or leisure in ["park", "garden", "playground"]:
                parks.append(coords[0])
            if _is_poi(props):
                var center := _ring_center(coords[0])
                points_of_interest.append({"point": center, "kind": _poi_kind(props), "name": str(props.get("name", ""))})
        elif kind == "Point" and _is_poi(props):
            points_of_interest.append({"point": coords, "kind": _poi_kind(props), "name": str(props.get("name", ""))})
        if feature_index % 100 == 0:
            await get_tree().process_frame

func _is_poi(props: Dictionary) -> bool:
    for key in ["amenity", "shop", "tourism", "public_transport", "historic", "healthcare", "emergency", "office", "craft", "sport"]:
        if props.has(key):
            return true
    return str(props.get("highway", "")) in ["bus_stop", "services", "rest_area"] or str(props.get("railway", "")) == "station"

func _poi_kind(props: Dictionary) -> String:
    if props.has("amenity"):
        return str(props["amenity"])
    if props.has("shop"):
        return "shop"
    if props.has("tourism"):
        return str(props["tourism"])
    if props.has("public_transport") or str(props.get("highway", "")) == "bus_stop":
        return "bus_stop"
    if props.has("healthcare"):
        return "healthcare"
    if props.has("historic"):
        return "historic"
    if props.has("emergency"):
        return "emergency"
    if props.has("sport"):
        return "sport"
    return "place"

func _ring_center(ring: Array) -> Array:
    var lon_sum := 0.0
    var lat_sum := 0.0
    var count := 0
    for p in ring:
        if p is Array and p.size() >= 2:
            lon_sum += float(p[0])
            lat_sum += float(p[1])
            count += 1
    if count == 0:
        return [center_lon, center_lat]
    return [lon_sum / count, lat_sum / count]

func _poi_symbol(kind: String) -> String:
    match kind:
        "school", "kindergarten", "college", "university": return "S"
        "place_of_worship": return "M"
        "hospital", "clinic", "doctors", "pharmacy", "healthcare": return "+"
        "fire_station", "police": return "!"
        "shop", "convenience", "supermarket": return "$"
        "bus_stop": return "B"
        "fuel": return "F"
        "restaurant", "cafe", "fast_food": return "R"
        "playground", "sports_centre", "sport": return "P"
        "town", "village", "hamlet": return "T"
        _: return "•"

func _poi_color(kind: String) -> Color:
    if kind in ["school", "kindergarten", "college", "university"]: return Color(1.0, 0.78, 0.25)
    if kind == "place_of_worship": return Color(0.65, 0.78, 1.0)
    if kind in ["hospital", "clinic", "doctors", "pharmacy", "healthcare", "fire_station", "police", "emergency"]: return Color(1.0, 0.35, 0.32)
    if kind in ["shop", "convenience", "supermarket"]: return Color(0.3, 0.9, 0.62)
    return Color(0.4, 0.82, 1.0)

func _world_point(point) -> Vector3:
    var lon := float(point[0])
    var lat := float(point[1])
    var x := (lon - center_lon) * 111320.0 * cos(deg_to_rad(center_lat))
    var z := -(lat - center_lat) * 110540.0
    return Vector3(x, 0.0, z)

func _is_point_near(point) -> bool:
    if not is_instance_valid(car):
        return false
    var world := _world_point(point)
    var dx := world.x - car.global_position.x
    var dz := world.z - car.global_position.z
    var limit := map_range * 1.35
    return dx * dx + dz * dz <= limit * limit

func _screen_point(point) -> Vector2:
    var world := _world_point(point)
    var local := car.to_local(world)
    var scale := minf(size.x, size.y) * 0.43 / map_range
    var center := size * 0.5
    return center + Vector2(local.x, local.z) * scale

func _draw_ring(ring: Array, color: Color) -> void:
    if ring.size() < 3 or not is_instance_valid(car):
        return
    if not _is_point_near(_ring_center(ring)):
        return
    var points := PackedVector2Array()
    for point in ring:
        points.append(_screen_point(point))
    draw_colored_polygon(points, color)

func _draw() -> void:
    var bounds := Rect2(Vector2.ZERO, size)
    draw_rect(bounds, Color(0.018, 0.035, 0.045, 0.96), true)
    if not is_instance_valid(car):
        draw_string(ThemeDB.fallback_font, Vector2(18, 30), "MAP LOADING", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color.WHITE)
        return

    # Background land parcels and water, then building footprints.
    for ring in parks:
        _draw_ring(ring, Color(0.13, 0.25, 0.17, 0.95))
    for ring in water:
        _draw_ring(ring, Color(0.08, 0.27, 0.37, 0.98))
    for ring in buildings:
        _draw_ring(ring, Color(0.55, 0.58, 0.56, 0.95))

    # Main roads are drawn wider/brighter than minor paths.
    for road in roads:
        var coords: Array = road["coords"]
        if coords.size() < 2:
            continue
        var visible := false
        for point in coords:
            if _is_point_near(point):
                visible = true
                break
        if not visible:
            continue
        var points := PackedVector2Array()
        for point in coords:
            points.append(_screen_point(point))
        var road_type: String = road["type"]
        var line_color := Color(0.29, 0.34, 0.37, 1.0)
        var line_width := 2.0
        if road_type in ["primary", "trunk", "secondary"]:
            line_color = Color(0.88, 0.73, 0.43, 1.0)
            line_width = 4.0
        elif road_type in ["tertiary", "residential", "unclassified"]:
            line_color = Color(0.72, 0.76, 0.74, 1.0)
            line_width = 2.8
        draw_polyline(points, line_color, line_width, true)

    # Named real-world map features and services.
    for poi in points_of_interest:
        var p := _screen_point(poi["point"])
        if p.x < -18 or p.y < -18 or p.x > size.x + 18 or p.y > size.y + 18:
            continue
        var kind := str(poi["kind"])
        var symbol := _poi_symbol(kind)
        var color := _poi_color(kind)
        draw_circle(p, 8.0, Color(0.015, 0.025, 0.035, 0.96))
        draw_circle(p, 6.0, color)
        draw_string(ThemeDB.fallback_font, p + Vector2(-4, 4), symbol, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.02, 0.04, 0.05))
        var poi_name := str(poi["name"])
        if full_map and not poi_name.is_empty():
            draw_string(ThemeDB.fallback_font, p + Vector2(10, 4), poi_name, HORIZONTAL_ALIGNMENT_LEFT, 180, 10, Color(0.94, 0.97, 1.0))

    # Car position and heading indicator.
    var c := size * 0.5
    draw_circle(c, 9.0, Color(0.02, 0.08, 0.12, 0.9))
    var arrow := PackedVector2Array([
        c + Vector2(0, -13),
        c + Vector2(9, 10),
        c,
        c + Vector2(-9, 10)
    ])
    draw_colored_polygon(arrow, Color(0.15, 0.82, 1.0, 1.0))
    draw_polyline(PackedVector2Array([arrow[0], arrow[1], arrow[2], arrow[3], arrow[0]]), Color.WHITE, 1.5, true)

    draw_rect(Rect2(Vector2.ZERO, size), Color(0.25, 0.68, 0.82, 0.95), false, 3.0)
    draw_rect(Rect2(Vector2(7, 7), Vector2(size.x - 14, 25)), Color(0.015, 0.025, 0.035, 0.82), true)
    draw_string(ThemeDB.fallback_font, Vector2(15, 25), "DAVLETMURZAEVA  •  NAV", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.9, 0.96, 1.0))
    var hint := "TAP TO CLOSE" if full_map else "TAP TO EXPAND"
    draw_string(ThemeDB.fallback_font, Vector2(12, size.y - 10), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.65, 0.82, 0.88))

func _gui_input(event: InputEvent) -> void:
    var tapped := false
    if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
        tapped = true
    elif event is InputEventScreenTouch and event.pressed:
        tapped = true
    if tapped:
        _toggle_map()
        accept_event()

func _toggle_map() -> void:
    full_map = not full_map
    if full_map:
        anchor_left = 0.04
        anchor_top = 0.08
        anchor_right = 0.96
        anchor_bottom = 0.92
        offset_left = 0
        offset_top = 0
        offset_right = 0
        offset_bottom = 0
        map_range = 1000.0
    else:
        anchor_left = 1.0
        anchor_top = 0.0
        anchor_right = 1.0
        anchor_bottom = 0.0
        offset_left = -226
        offset_top = 18
        offset_right = -18
        offset_bottom = 226
        map_range = 260.0
    queue_redraw()
