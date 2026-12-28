import 'dart:convert';

/// Keeps what a page was opened with (an invoice draft, an expense…) while
/// the app runs. The router writes its pages down as plain data whenever it
/// re-checks them (a plan check, a staff change); without this, anything
/// that is not plain data came back empty and the open page broke.
class KeptExtras extends Codec<Object?, Object?> {
  KeptExtras({this.limit = 200});

  /// How many to keep; the oldest go first.
  final int limit;

  final _kept = <int, Object>{};
  int _next = 0;

  static const _key = 'kept';

  @override
  Converter<Object?, Object?> get encoder => _Encoder(this);

  @override
  Converter<Object?, Object?> get decoder => _Decoder(this);

  Object? _put(Object? extra) {
    if (extra == null) return null;
    // The same object again (each re-check writes the pages down anew).
    for (final e in _kept.entries) {
      if (identical(e.value, extra)) return {_key: e.key};
    }
    final id = _next++;
    _kept[id] = extra;
    while (_kept.length > limit) {
      _kept.remove(_kept.keys.first);
    }
    return {_key: id};
  }

  Object? _get(Object? encoded) =>
      encoded is Map && encoded[_key] is int ? _kept[encoded[_key]] : null;
}

class _Encoder extends Converter<Object?, Object?> {
  final KeptExtras _codec;
  const _Encoder(this._codec);

  @override
  Object? convert(Object? input) => _codec._put(input);
}

class _Decoder extends Converter<Object?, Object?> {
  final KeptExtras _codec;
  const _Decoder(this._codec);

  @override
  Object? convert(Object? input) => _codec._get(input);
}
