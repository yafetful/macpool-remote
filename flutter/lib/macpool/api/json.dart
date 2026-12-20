// Small helpers for reading decoded JSON.
//
// Every helper throws a FormatException when a field has the wrong type or a
// required field is missing. Unknown fields are never looked at, so they are
// ignored. The client turns a FormatException into
// MacPoolApiException(kind: ApiFailureKind.unexpected).

typedef JsonMap = Map<String, dynamic>;

JsonMap asJsonMap(Object? value, String what) {
  if (value is Map) {
    return value.map((k, v) => MapEntry(k.toString(), v));
  }
  throw FormatException('$what: expected an object');
}

List<Object?> asJsonList(Object? value, String what) {
  if (value is List) return value;
  throw FormatException('$what: expected an array');
}

String reqString(JsonMap json, String key) {
  final v = json[key];
  if (v is String) return v;
  throw FormatException('"$key": expected a string');
}

String? optString(JsonMap json, String key) {
  final v = json[key];
  if (v == null || v is String) return v as String?;
  throw FormatException('"$key": expected a string or null');
}

int _toInt(Object? v, String key) {
  if (v is int) return v;
  if (v is double && v == v.truncateToDouble() && v.isFinite) {
    return v.toInt();
  }
  throw FormatException('"$key": expected an integer');
}

int reqInt(JsonMap json, String key) => _toInt(json[key], key);

int? optInt(JsonMap json, String key) {
  final v = json[key];
  return v == null ? null : _toInt(v, key);
}

bool reqBool(JsonMap json, String key) {
  final v = json[key];
  if (v is bool) return v;
  throw FormatException('"$key": expected a boolean');
}

DateTime _toTime(Object? v, String key) {
  if (v is String) {
    final t = DateTime.tryParse(v);
    if (t != null) return t.toUtc();
  }
  throw FormatException('"$key": expected an ISO 8601 time');
}

DateTime reqTime(JsonMap json, String key) => _toTime(json[key], key);

DateTime? optTime(JsonMap json, String key) {
  final v = json[key];
  return v == null ? null : _toTime(v, key);
}

JsonMap? optMap(JsonMap json, String key) {
  final v = json[key];
  return v == null ? null : asJsonMap(v, '"$key"');
}

/// Reads a field that may be a JSON integer or string and returns it as a
/// string. Used for identifiers, so that a number where a string is
/// documented does not fail the whole response.
String reqId(JsonMap json, String key) {
  final v = json[key];
  if (v is String) return v;
  if (v is int) return v.toString();
  throw FormatException('"$key": expected a string or integer id');
}

/// Maps a wire value to an enum member by [wire], falling back to [other] for
/// unknown values and for values of the wrong type.
T enumFromWire<T>(
    Object? value, List<T> members, String Function(T) wire, T other) {
  if (value is String) {
    for (final m in members) {
      if (m != other && wire(m) == value) return m;
    }
  }
  return other;
}
