/// Discriminator-based polymorphism for saved objects — the Dart stand-in for Newtonsoft
/// `TypeNameHandling.Auto` (06-save §5, §12). Each polymorphic type registers a tag +
/// `toJson`/`fromJson`; encoded objects carry a `$type` discriminator so abstract
/// collections round-trip.
class SaveTypeRegistry {
  SaveTypeRegistry._();
  static final SaveTypeRegistry instance = SaveTypeRegistry._();

  static const String typeKey = r'$type';

  final Map<Type, String> _tagByType = {};
  final Map<String, Map<String, dynamic> Function(Object)> _encoders = {};
  final Map<String, Object Function(Map<String, dynamic>)> _decoders = {};

  void register<T extends Object>(
    String tag, {
    required Map<String, dynamic> Function(T value) toJson,
    required T Function(Map<String, dynamic> json) fromJson,
  }) {
    _tagByType[T] = tag;
    _encoders[tag] = (o) => toJson(o as T);
    _decoders[tag] = (j) => fromJson(j);
  }

  bool get isEmpty => _decoders.isEmpty;
  bool isRegistered(Type t) => _tagByType.containsKey(t);

  Map<String, dynamic> encode(Object value) {
    final tag = _tagByType[value.runtimeType];
    if (tag == null) {
      throw StateError('No SaveTypeRegistry entry for ${value.runtimeType}');
    }
    return {typeKey: tag, ..._encoders[tag]!(value)};
  }

  Object decode(Map<String, dynamic> json) {
    final tag = json[typeKey] as String?;
    final decoder = tag == null ? null : _decoders[tag];
    if (decoder == null) {
      throw StateError('No SaveTypeRegistry decoder for tag "$tag"');
    }
    return decoder(json);
  }

  List<Map<String, dynamic>> encodeList(Iterable<Object> items) =>
      items.map(encode).toList();
  List<Object> decodeList(Iterable<dynamic> items) =>
      items.map((e) => decode((e as Map).cast<String, dynamic>())).toList();

  void clearForTest() {
    _tagByType.clear();
    _encoders.clear();
    _decoders.clear();
  }
}
