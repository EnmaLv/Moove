/// Shared defensive JSON and error-formatting helpers for the Bus module.
class JsonParse {
  JsonParse._();

  /// Parses [value] as an `int`, returning [fallback] if parsing fails.
  static int toInt(dynamic value, {int fallback = 0}) {
    return toIntOrNull(value) ?? fallback;
  }

  /// Parses [value] as a nullable `int`, returning `null` if missing or invalid.
  static int? toIntOrNull(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) {
      final trimmed = value.trim();
      if (trimmed.isEmpty) return null;
      return int.tryParse(trimmed) ?? double.tryParse(trimmed)?.toInt();
    }
    return null;
  }

  /// Parses [value] as a `double`, returning [fallback] if parsing fails.
  static double toDouble(dynamic value, {double fallback = 0.0}) {
    if (value == null) return fallback;
    if (value is num) return value.toDouble();
    if (value is String) {
      final trimmed = value.trim().replaceAll(',', '.');
      if (trimmed.isEmpty) return fallback;
      return double.tryParse(trimmed) ?? fallback;
    }
    return fallback;
  }

  /// Parses [value] as a `bool` supporting booleans, `1`/`0`, and `'true'`/`'1'`.
  static bool toBool(dynamic value) {
    if (value is bool) return value;
    if (value is num) return value == 1;
    if (value is String) {
      final normalized = value.trim().toLowerCase();
      return normalized == 'true' || normalized == '1';
    }
    return false;
  }

  /// Safely converts a dynamic map into `Map<String, dynamic>`, or returns `{}`.
  static Map<String, dynamic> asMap(dynamic value) {
    if (value is Map<String, dynamic>) return Map<String, dynamic>.from(value);
    if (value is Map) return Map<String, dynamic>.from(value);
    return <String, dynamic>{};
  }

  /// Strips the default `Exception: ` prefix from thrown exceptions for UI display.
  static String formatError(Object error) {
    return error.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
  }
}
