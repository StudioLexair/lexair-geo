import 'package:flutter/material.dart';

import '../persons/person.dart';
import 'quality_repository.dart';

/// Comparación preliminar basada únicamente en los datos ya devueltos por
/// el informe. No consulta ni altera fichas y no es una vista previa de fusión.
class DuplicateComparisonDialog extends StatelessWidget {
  const DuplicateComparisonDialog({super.key, required this.pair});

  final DuplicatePair pair;

  static String _value(String? value) {
    final v = value?.trim() ?? '';
    return v.isEmpty ? 'Sin dato visible' : v;
  }

  static String _groups(Person person) {
    if (person.groups.isEmpty) return 'Sin grupos visibles';
    final groups = [...person.groups]..sort();
    return groups.join(', ');
  }

  Widget _field(String label, String a, String b) {
    final different = a != b;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0xFFE3E9EB))),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(label, style: const TextStyle(fontWeight: FontWeight.bold))),
          if (different)
            const Text('Valores distintos', style: TextStyle(fontSize: 11, color: Color(0xFF925D0C))),
        ]),
        const SizedBox(height: 6),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: SelectableText('A: $a')),
          const SizedBox(width: 16),
          Expanded(child: SelectableText('B: $b')),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final a = pair.a;
    final b = pair.b;
    return AlertDialog(
      key: const Key('quality-compare-dialog'),
      title: const Text('Comparar fichas'),
      content: SizedBox(
        width: 600,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Comparación preliminar y de solo lectura. No modifica ni fusiona fichas.'),
            const SizedBox(height: 8),
            const Text(
              'Muestra solo datos visibles cargados en el informe, que pueden haber cambiado. '
              'No incluye fotos, pases, zonas ni todos los datos. Abra las fichas para revisarlas.',
              key: Key('quality-compare-limitations'),
              style: TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 8),
            _field('Código', _value(a.code), _value(b.code)),
            _field('Nombres', _value(a.givenNames), _value(b.givenNames)),
            _field('Apellidos', _value(a.familyNames), _value(b.familyNames)),
            _field('Teléfono', _value(a.phone), _value(b.phone)),
            _field('Dirección visible', _value(a.location?.addressText), _value(b.location?.addressText)),
            _field('Grupos visibles', _groups(a), _groups(b)),
            _field('Origen', _value(a.dataSource), _value(b.dataSource)),
            _field('Consentimiento', _value(a.consentStatus), _value(b.consentStatus)),
          ]),
        ),
      ),
      actions: [
        TextButton(
          key: const Key('quality-compare-close'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cerrar'),
        ),
      ],
    );
  }
}
