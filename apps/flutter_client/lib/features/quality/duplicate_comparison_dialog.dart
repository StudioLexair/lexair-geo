import 'package:flutter/material.dart';

import '../../core/net/api_exception.dart';
import '../persons/person.dart';
import 'quality_repository.dart';

/// Comparación preliminar; la consulta opcional al servidor no modifica datos
/// y tampoco es una vista previa completa ni autorización de fusión.
class DuplicateComparisonDialog extends StatefulWidget {
  const DuplicateComparisonDialog({super.key, required this.pair, required this.repo});

  final DuplicatePair pair;
  final QualityRepository repo;

  @override
  State<DuplicateComparisonDialog> createState() => _DuplicateComparisonDialogState();
}

class _DuplicateComparisonDialogState extends State<DuplicateComparisonDialog> {
  bool _loading = false;
  String? _reviewError;
  Map<String, dynamic>? _review;

  Future<void> _loadReview() async {
    setState(() { _loading = true; _review = null; _reviewError = null; });
    try {
      final result = await widget.repo.preliminaryReview(widget.pair.a.id, widget.pair.b.id);
      if (mounted) setState(() => _review = result);
    } on ApiException catch (e) {
      if (mounted) setState(() => _reviewError = e.userMessage);
    } catch (_) {
      if (mounted) setState(() => _reviewError = 'No se pudo obtener el diagnóstico.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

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

  Widget _reviewSummary(Map<String, dynamic> data) {
    String describe(String side) {
      final entry = data[side] as Map<String, dynamic>;
      String yes(String key) => entry[key] == true ? 'sí' : 'no';
      return '$side · Foto: ${yes('hasPhoto')} · Ubicación: ${yes('hasLocation')} · '
          'Interno: ${yes('hasInmate')} · Zonas: ${entry['zoneCount']} · '
          'Pases relacionados: ${entry['relatedPassCount']}';
    }
    return Column(key: const Key('quality-server-review-result'),
      crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Diagnóstico parcial del servidor', style: TextStyle(fontWeight: FontWeight.bold)),
        Text(describe('a')),
        Text(describe('b')),
        const Text('No compara el contenido de fotos, ubicaciones, zonas, internos ni pases. '
            'No habilita una fusión y puede quedar desactualizado.', style: TextStyle(fontSize: 12)),
      ]);
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.pair.a;
    final b = widget.pair.b;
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
            OutlinedButton.icon(
              key: const Key('quality-server-review'),
              onPressed: _loading ? null : _loadReview,
              icon: const Icon(Icons.fact_check_outlined),
              label: Text(_loading ? 'Consultando…' : 'Consultar diagnóstico del servidor'),
            ),
            const Text('Solo superadministrador. Consulta parcial y de solo lectura.',
                style: TextStyle(fontSize: 12)),
            if (_reviewError != null)
              Text(_reviewError!, key: const Key('quality-server-review-error'),
                  style: const TextStyle(color: Colors.red)),
            if (_review != null) _reviewSummary(_review!),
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
