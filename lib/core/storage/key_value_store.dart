import 'package:get_storage/get_storage.dart';

/// Small persistent key-value API. Reads stay synchronous so the first frame
/// does not wait on disk.
abstract class KeyValueStore {
  String? readString(String key);

  Future<void> writeString(String key, String? value);
}

class MemoryStore implements KeyValueStore {
  MemoryStore([Map<String, String>? initial]) : _data = {...?initial};

  final Map<String, String> _data;

  @override
  String? readString(String key) => _data[key];

  @override
  Future<void> writeString(String key, String? value) async {
    if (value == null || value.isEmpty) {
      _data.remove(key);
    } else {
      _data[key] = value;
    }
  }
}

class GetStorageStore implements KeyValueStore {
  GetStorageStore(this._box);

  final GetStorage _box;

  static Future<GetStorageStore> open({String container = 'hourx'}) async {
    await GetStorage.init(container);
    return GetStorageStore(GetStorage(container));
  }

  @override
  String? readString(String key) {
    final value = _box.read<Object?>(key);
    if (value == null) return null;
    final text = value.toString();
    return text.isEmpty ? null : text;
  }

  @override
  Future<void> writeString(String key, String? value) async {
    if (value == null || value.isEmpty) {
      await _box.remove(key);
      return;
    }
    await _box.write(key, value);
  }
}
