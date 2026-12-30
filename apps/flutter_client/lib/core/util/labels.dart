import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Etiquetas en español para los valores codificados del API.
class Labels {
  static const precision = {
    'exact_verified': 'Exacta verificada',
    'high': 'Alta precisión',
    'approximate': 'Aproximada',
    'general_area': 'Zona general',
    'unverified': 'Pendiente de verificar',
  };
  static const validation = {
    'pending': 'Pendiente',
    'validated': 'Validada',
    'rejected': 'Rechazada',
  };
  static const coordSource = {
    'manual_coordinates': 'Coordenada manual',
    'map_pick': 'Selección en mapa',
    'geocoded_address': 'Dirección geocodificada',
    'gps_once': 'GPS puntual autorizado',
    'admin_correction': 'Corrección administrativa',
    'synthetic': 'Sintética (pruebas)',
  };
  static const granularity = {
    'dwelling': 'Vivienda',
    'street': 'Calle (no vivienda)',
    'locality': 'Localidad',
    'municipality': 'Municipio',
    'poi': 'Punto de interés',
    'unknown': 'Desconocida',
  };
  static const consent = {
    'granted': 'Otorgado',
    'not_required': 'No requerido',
    'pending': 'Pendiente',
    'revoked': 'Revocado',
  };

  static String of(Map<String, String> map, String? key) =>
      key == null ? '—' : (map[key] ?? key);

  static Color precisionColor(String? p) => switch (p) {
    'exact_verified' => LexairColors.ok,
    'high' => const Color(0xFF558B2F),
    'approximate' => LexairColors.warn,
    'general_area' => const Color(0xFF8D6E63),
    _ => LexairColors.muted,
  };

  static Color groupColor(List<String> groups) {
    if (groups.isEmpty) return LexairColors.muted;
    if (groups.contains('A') && groups.contains('B')) return LexairColors.groupAB;
    if (groups.contains('B') && groups.length == 1) return LexairColors.groupB;
    if (groups.contains('A') && groups.length == 1) return LexairColors.groupA;
    // Grupos con nombre libre (p. ej. ESTUDIANTES): color estable del código.
    for (final g in groups) {
      if (g != 'A' && g != 'B') return groupColorFor(g);
    }
    if (groups.contains('B')) return LexairColors.groupB;
    return LexairColors.groupA;
  }

  /// Color estable para cualquier código de grupo, incluidos los creados
  /// con nombre («ESTUDIANTES», «PROFESORES»…). A y B conservan su color.
  static Color groupColorFor(String code) {
    if (code == 'A') return LexairColors.groupA;
    if (code == 'B') return LexairColors.groupB;
    const palette = [
      Color(0xFF6A1B9A), Color(0xFFEF6C00), Color(0xFF2E7D32),
      Color(0xFF00838F), Color(0xFFAD1457), Color(0xFF4527A0),
      Color(0xFF00695C), Color(0xFF8D6E00),
    ];
    var h = 0;
    for (final u in code.codeUnits) {
      h = (h * 31 + u) & 0x7fffffff;
    }
    return palette[h % palette.length];
  }

  /// Nombre visible de un grupo: el del servidor si se conoce, «Grupo A/B»
  /// para los de origen y el propio código en otro caso.
  static String groupLabel(String code, [Map<String, String> names = const {}]) {
    final known = names[code];
    if (known != null && known.isNotEmpty) return known;
    if (code == 'A') return 'Grupo A';
    if (code == 'B') return 'Grupo B';
    return code;
  }

  static String distance(num meters) =>
      meters >= 1000 ? '${(meters / 1000).toStringAsFixed(2)} km' : '${meters.round()} m';

  static String coord(double v) => v.toStringAsFixed(6);

  /// Fecha y hora local legible (formularios y listas de pases).
  static String dateTime(DateTime d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }

  static String date(DateTime d) => d.toString().substring(0, 10);

  /// Antigüedad legible («hace 3 d», «hace 5 h», «hace 12 min», «ahora»)
  /// para colas de trabajo ordenadas de lo más viejo a lo más nuevo.
  static String ageOf(DateTime? d, {DateTime? now}) {
    if (d == null) return 'sin fecha';
    final diff = (now ?? DateTime.now()).difference(d);
    if (diff.inMinutes < 1) return 'ahora';
    if (diff.inMinutes < 60) return 'hace ${diff.inMinutes} min';
    if (diff.inHours < 24) return 'hace ${diff.inHours} h';
    if (diff.inDays < 30) return 'hace ${diff.inDays} d';
    if (diff.inDays < 365) return 'hace ${(diff.inDays / 30).floor()} meses';
    return 'hace ${(diff.inDays / 365).floor()} años';
  }
}
