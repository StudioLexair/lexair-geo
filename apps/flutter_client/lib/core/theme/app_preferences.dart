import 'package:flutter/material.dart';

import '../config/config_store.dart';

/// Color de acento de la interfaz (personalización local del cliente).
enum LexairAccent {
  petrol('Petrol Lexair', Color(0xFF0F6C81)),
  azul('Azul', Color(0xFF1565C0)),
  verde('Verde bosque', Color(0xFF2E7D32)),
  cobre('Cobre', Color(0xFFB26A21)),
  purpura('Púrpura', Color(0xFF6A1B9A));

  const LexairAccent(this.label, this.color);
  final String label;
  final Color color;
}

/// Densidad visual de botones y controles.
enum UiDensity {
  compact('Compacta'),
  comfortable('Cómoda');

  const UiDensity(this.label);
  final String label;
}

/// Ancho preferido del panel lateral de herramientas.
enum PanelWidthMode {
  compact('Estrecho', 320),
  normal('Normal', 380),
  wide('Amplio', 440);

  const PanelWidthMode(this.label, this.width);
  final String label;
  final double width;
}

/// Preferencias de apariencia del cliente. Se guardan en este dispositivo
/// (SharedPreferences vía [ConfigStore]); no viajan al servidor ni afectan
/// a otros usuarios.
class AppPreferences extends ChangeNotifier {
  AppPreferences(this._store);

  final ConfigStore _store;

  LexairAccent accent = LexairAccent.petrol;
  UiDensity density = UiDensity.compact;
  PanelWidthMode panelWidth = PanelWidthMode.normal;

  T _byName<T extends Enum>(List<T> values, String? name, T fallback) {
    for (final v in values) {
      if (v.name == name) return v;
    }
    return fallback;
  }

  Future<void> load() async {
    try {
      accent = _byName(LexairAccent.values, await _store.getText('uiAccent'), accent);
      density = _byName(UiDensity.values, await _store.getText('uiDensity'), density);
      panelWidth = _byName(PanelWidthMode.values, await _store.getText('panelWidth'), panelWidth);
    } catch (_) {
      // Sin almacenamiento local disponible: quedan los valores por defecto.
    }
    notifyListeners();
  }

  Future<void> setAccent(LexairAccent value) async {
    if (accent == value) return;
    accent = value;
    notifyListeners();
    await _store.setText('uiAccent', value.name);
  }

  Future<void> setDensity(UiDensity value) async {
    if (density == value) return;
    density = value;
    notifyListeners();
    await _store.setText('uiDensity', value.name);
  }

  Future<void> setPanelWidth(PanelWidthMode value) async {
    if (panelWidth == value) return;
    panelWidth = value;
    notifyListeners();
    await _store.setText('panelWidth', value.name);
  }
}
