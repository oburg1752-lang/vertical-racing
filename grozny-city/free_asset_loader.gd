extends Node
## Downloads CC0 GLB models once, caches them locally, and emits ready PackedScenes.
signal asset_loaded(asset_name: String, packed_scene: PackedScene)
signal asset_failed(asset_name: String, reason: String)

const ASSET_SOURCES := {
    "traffic_car_a": {
        "url": "https://cdn.mint.gg/owned-artifacts/a60a5a2cef62fb81063937cdadca51d8dce06bd6f2336c466f22bbfd9282a922",
        "file": "traffic_car_a.glb"
    },
    "traffic_car_b": {
        "url": "https://cdn.mint.gg/owned-artifacts/781544459e0c069e93fd903d4bcb32cbbcd73169a61dc66e90f6a8bc2fb5a1e6",
        "file": "traffic_car_b.glb"
    },
    "city_bus": {
        "url": "https://cdn.mint.gg/owned-artifacts/704a7e372776c0ee1899c8702105928e07cea3d96110662196f60fc02c44dd6c",
        "file": "city_bus.glb"
    },
    "pedestrian": {
        "url": "https://cdn.mint.gg/owned-artifacts/2c43441b5f006e9135f6d543a525de9a526974ab46730abe3f29d250473092ed",
        "file": "pedestrian.glb"
    }
}

func start() -> void:
    var absolute_cache_dir := ProjectSettings.globalize_path("user://grozny_assets")
    DirAccess.make_dir_recursive_absolute(absolute_cache_dir)
    for asset_name in ASSET_SOURCES.keys():
        var info: Dictionary = ASSET_SOURCES[asset_name]
        var cache_path := "user://grozny_assets/" + str(info["file"])
        if FileAccess.file_exists(cache_path):
            var cache_file := FileAccess.open(cache_path, FileAccess.READ)
            if cache_file != null:
                var cached_bytes := cache_file.get_buffer(cache_file.get_length())
                cache_file.close()
                if _parse_and_emit(str(asset_name), cached_bytes):
                    continue
        _download_asset(str(asset_name), str(info["url"]), cache_path)


func _download_asset(asset_name: String, url: String, cache_path: String) -> void:
    var request := HTTPRequest.new()
    request.timeout = 90.0
    add_child(request)
    request.request_completed.connect(_on_download_completed.bind(asset_name, cache_path, request))
    var error := request.request(url)
    if error != OK:
        asset_failed.emit(asset_name, "Не удалось начать загрузку: " + str(error))
        request.queue_free()


func _on_download_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray, asset_name: String, cache_path: String, request: HTTPRequest) -> void:
    request.queue_free()
    if result != HTTPRequest.RESULT_SUCCESS or response_code != 200 or body.size() < 10000:
        asset_failed.emit(asset_name, "Источник модели недоступен или вернул пустой файл.")
        return
    var cache_file := FileAccess.open(cache_path, FileAccess.WRITE)
    if cache_file == null:
        asset_failed.emit(asset_name, "Не удалось сохранить модель в памяти телефона.")
        return
    cache_file.store_buffer(body)
    cache_file.close()
    if not _parse_and_emit(asset_name, body):
        asset_failed.emit(asset_name, "Godot не смог разобрать GLB-модель.")


func _parse_and_emit(asset_name: String, bytes: PackedByteArray) -> bool:
    var document := GLTFDocument.new()
    var state := GLTFState.new()
    var parse_error := document.append_from_buffer(bytes, "", state)
    if parse_error != OK:
        return false
    var generated_scene := document.generate_scene(state)
    if generated_scene == null:
        return false
    var packed := PackedScene.new()
    var pack_error := packed.pack(generated_scene)
    generated_scene.free()
    if pack_error != OK:
        return false
    asset_loaded.emit(asset_name, packed)
    return true
