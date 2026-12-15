import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/net/api_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/util/labels.dart';
import '../auth/auth_controller.dart';
import '../geocoding/geocoding_repository.dart';
import '../map/workspace_controller.dart';
import 'person.dart';

/// Diálogo de motivo para rechazar una ubicación (individual o en lote).
/// Devuelve el texto tecleado o null si se cancela.
Future<String?> showVerificationRejectReasonDialog(BuildContext context,
    {int count = 1}) {
  final controller = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setLocal) => AlertDialog(
        title: Text(count == 1 ? 'Rechazar ubicación' : 'Rechazar $count ubicaciones'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('El motivo queda guardado en la ficha y sirve para '
              'explicar al siguiente operador por qué se rechazó.'),
          const SizedBox(height: 12),
          TextField(
            key: const Key('verification-reject-reason-field'),
            controller: controller,
            autofocus: true,
            maxLength: 300,
            decoration: const InputDecoration(
              labelText: 'Motivo del rechazo',
              hintText: 'p. ej. «El pin quedó en la manzana vecina»',
            ),
            onChanged: (_) => setLocal(() {}),
          ),
        ]),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            key: const Key('verification-reject-confirm'),
            onPressed: controller.text.trim().isEmpty
                ? null
                : () => Navigator.of(dialogContext).pop(controller.text.trim()),
            child: const Text('Rechazar'),
          ),
        ],
      ),
    ),
  );
}

/// Cola de verificación de ubicaciones (VIG-10): pendientes y rechazadas
/// ordenadas de lo más antiguo a lo más nuevo, con filtros por municipio,
/// origen y confianza, y verificación/rechazo individual o en bloque.
class VerificationQueuePanel extends StatefulWidget {
  const VerificationQueuePanel({super.key});

  @override
  State<VerificationQueuePanel> createState() => _VerificationQueuePanelState();
}

class _VerificationQueuePanelState extends State<VerificationQueuePanel> {
  final _q = TextEditingController();
  Timer? _debounce;
  String _status = 'pending';
  int? _municipalityId;
  String? _coordSource;
  double? _maxConfidence;
  final List<Person> _items = [];
  int _total = 0;
  int _pendingCount = 0;
  int _rejectedCount = 0;
  int _page = 0;
  bool _loading = false;
  bool _busy = false;
  bool _loadedOnce = false;
  String? _error;
  final Set<String> _selectedIds = {};
  List<Municipality> _municipalities = const [];

  bool get _canVerify =>
      context.read<AuthController>().user?.can('locations.verify') ?? false;

  @override
  void initState() {
    super.initState();
    _q.addListener(() {
      if (mounted) setState(() {});
    });
    unawaited(_loadMunicipalities());
    unawaited(_run(reset: true));
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  Future<void> _loadMunicipalities() async {
    try {
      final list = await context.read<WorkspaceController>().geocoding.municipalities();
      if (mounted) setState(() => _municipalities = list);
    } catch (_) {
      // Sin el listado solo queda «Todos los municipios»: la cola funciona igual.
    }
  }

  Future<void> _run({required bool reset}) async {
    if (!mounted || !_canVerify) return;
    final ws = context.read<WorkspaceController>();
    final page = reset ? 1 : _page + 1;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await ws.persons.verificationQueue(
        status: _status,
        municipalityId: _municipalityId,
        coordSource: _coordSource,
        maxConfidence: _maxConfidence,
        q: _q.text.trim().isEmpty ? null : _q.text.trim(),
        page: page,
      );
      if (!mounted) return;
      setState(() {
        if (reset) {
          _items
            ..clear()
            ..addAll(r.page.items);
        } else {
          _items.addAll(r.page.items);
        }
        _page = page;
        _total = r.page.total;
        _pendingCount = r.pending;
        _rejectedCount = r.rejected;
        _loadedOnce = true;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.userMessage);
    } catch (_) {
      if (mounted) setState(() => _error = 'No se pudo cargar la cola. Intente de nuevo.');
    }
    if (mounted) setState(() => _loading = false);
  }

  void _filtersChanged() {
    setState(() => _selectedIds.clear());
    unawaited(_run(reset: true));
  }

  void _onQueryChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), _filtersChanged);
  }

  Future<void> _open(Person p) async {
    final ws = context.read<WorkspaceController>();
    await ws.select(p);
    ws.setTab(ToolTab.persons);
  }

  Future<void> _verifyOne(Person p) async {
    final ws = context.read<WorkspaceController>();
    final messenger = ScaffoldMessenger.of(context);
    try {
      final updated = await ws.persons.verifyLocation(p.id);
      if (ws.selected?.id == p.id) ws.replaceSelected(updated);
      messenger.showSnackBar(SnackBar(content: Text('Ubicación de ${p.fullName} verificada')));
      setState(() => _selectedIds.remove(p.id));
      await _run(reset: true);
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.userMessage)));
    }
  }

  Future<void> _rejectOne(Person p) async {
    final reason = await showVerificationRejectReasonDialog(context);
    if (reason == null || !mounted) return;
    final ws = context.read<WorkspaceController>();
    final messenger = ScaffoldMessenger.of(context);
    try {
      final updated =
          await ws.persons.verifyLocation(p.id, status: 'rejected', reason: reason);
      if (ws.selected?.id == p.id) ws.replaceSelected(updated);
      messenger.showSnackBar(SnackBar(content: Text('Ubicación de ${p.fullName} rechazada')));
      setState(() => _selectedIds.remove(p.id));
      await _run(reset: true);
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.userMessage)));
    }
  }

  Future<void> _batch(String status) async {
    if (_selectedIds.isEmpty || _busy) return;
    final ws = context.read<WorkspaceController>();
    final messenger = ScaffoldMessenger.of(context);
    final ids = _selectedIds.toList();
    String? reason;
    if (status == 'rejected') {
      reason = await showVerificationRejectReasonDialog(context, count: ids.length);
      if (reason == null || !mounted) return;
    } else {
      final ok = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('Verificar ${ids.length} ubicaciones'),
          content: Text('Se marcarán como verificadas las ${ids.length} ubicaciones '
              'seleccionadas. Las que ya no estén en la cola se omitirán.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              key: const Key('verification-batch-confirm'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Verificar'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      final r = await ws.persons.verifyBatch(ids, status: status, reason: reason);
      final selectedId = ws.selected?.id;
      setState(() => _selectedIds.clear());
      if (selectedId != null && ids.contains(selectedId)) {
        try {
          ws.replaceSelected(await ws.persons.get(selectedId));
        } catch (_) {
          // La ficha se refrescará al reabrirla; no es un error del lote.
        }
      }
      messenger.showSnackBar(SnackBar(content: Text(status == 'validated'
          ? '${r.updated} verificadas${r.skipped > 0 ? ', ${r.skipped} omitidas' : ''}'
          : '${r.updated} rechazadas${r.skipped > 0 ? ', ${r.skipped} omitidas' : ''}')));
      await _run(reset: true);
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.userMessage)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_canVerify) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text('Su rol no permite verificar ubicaciones '
              '(permiso locations.verify).'),
        ),
      );
    }
    final hasMore = _items.length < _total;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
        child: Row(children: [
          const Expanded(
            child: Text('Cola de verificación',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          ),
          IconButton(
            key: const Key('verification-refresh'),
            tooltip: 'Recargar la cola',
            icon: const Icon(Icons.refresh),
            onPressed: _loading ? null : () => unawaited(_run(reset: true)),
          ),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 2, 12, 0),
        child: Text(
          'Pendientes: $_pendingCount · Rechazadas: $_rejectedCount',
          key: const Key('verification-counts'),
          style: const TextStyle(fontSize: 12, color: LexairColors.muted),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: SegmentedButton<String>(
          key: const Key('verification-status-filter'),
          style: SegmentedButton.styleFrom(visualDensity: VisualDensity.compact),
          segments: const [
            ButtonSegment(value: 'pending', label: Text('Pendientes')),
            ButtonSegment(value: 'rejected', label: Text('Rechazadas')),
          ],
          selected: {_status},
          onSelectionChanged: (s) {
            setState(() => _status = s.first);
            _filtersChanged();
          },
          showSelectedIcon: false,
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: TextField(
          key: const Key('verification-search'),
          controller: _q,
          onChanged: _onQueryChanged,
          decoration: InputDecoration(
            hintText: 'Nombre, código o dirección…',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _q.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Limpiar búsqueda',
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () {
                      _q.clear();
                      _filtersChanged();
                    },
                  ),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
        child: DropdownButtonFormField<int?>(
          key: const Key('verification-municipality-filter'),
          value: _municipalityId,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Municipio'),
          items: [
            const DropdownMenuItem<int?>(value: null, child: Text('Todos los municipios')),
            for (final m in _municipalities)
              DropdownMenuItem<int?>(value: m.id, child: Text(m.name)),
          ],
          onChanged: (v) {
            setState(() => _municipalityId = v);
            _filtersChanged();
          },
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
        child: Row(children: [
          Expanded(
            child: DropdownButtonFormField<String?>(
              key: const Key('verification-source-filter'),
              value: _coordSource,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Origen'),
              items: [
                const DropdownMenuItem<String?>(value: null, child: Text('Todos')),
                for (final e in Labels.coordSource.entries)
                  DropdownMenuItem<String?>(value: e.key, child: Text(e.value)),
              ],
              onChanged: (v) {
                setState(() => _coordSource = v);
                _filtersChanged();
              },
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: DropdownButtonFormField<double?>(
              key: const Key('verification-confidence-filter'),
              value: _maxConfidence,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Confianza'),
              items: const [
                DropdownMenuItem<double?>(value: null, child: Text('Cualquiera')),
                DropdownMenuItem<double?>(value: 0.5, child: Text('Hasta 0,5')),
                DropdownMenuItem<double?>(value: 0.9, child: Text('Hasta 0,9')),
              ],
              onChanged: (v) {
                setState(() => _maxConfidence = v);
                _filtersChanged();
              },
            ),
          ),
        ]),
      ),
      if (_error != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
          child: Text(_error!, style: const TextStyle(color: LexairColors.danger)),
        ),
      Expanded(
        child: _loadedOnce && _items.isEmpty && !_loading
            ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('No quedan ubicaciones con estos filtros.',
                      key: Key('verification-empty')),
                ),
              )
            : ListView.builder(
                key: const Key('verification-list'),
                padding: const EdgeInsets.all(12),
                itemCount: _items.length + (hasMore ? 1 : 0),
                itemBuilder: (context, i) {
                  if (i == _items.length) {
                    return Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: OutlinedButton.icon(
                        key: const Key('verification-load-more'),
                        icon: const Icon(Icons.expand_more),
                        label: Text('Cargar más (${_items.length} de $_total)'),
                        onPressed: _loading ? null : () => unawaited(_run(reset: false)),
                      ),
                    );
                  }
                  return _row(_items[i]);
                },
              ),
      ),
      if (_loading) const LinearProgressIndicator(),
      if (_selectedIds.isNotEmpty)
        Container(
          key: const Key('verification-batch-bar'),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: LexairColors.border)),
            color: LexairColors.panel,
          ),
          child: Row(children: [
            Expanded(
              child: Text('${_selectedIds.length} seleccionada(s)',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
            TextButton(
              onPressed: _busy ? null : () => setState(() => _selectedIds.clear()),
              child: const Text('Limpiar'),
            ),
            OutlinedButton.icon(
              key: const Key('verification-batch-reject'),
              icon: const Icon(Icons.cancel_outlined, size: 18),
              label: const Text('Rechazar'),
              onPressed: _busy ? null : () => unawaited(_batch('rejected')),
            ),
            const SizedBox(width: 6),
            FilledButton.icon(
              key: const Key('verification-batch-verify'),
              icon: const Icon(Icons.verified_outlined, size: 18),
              label: const Text('Verificar'),
              onPressed: _busy ? null : () => unawaited(_batch('validated')),
            ),
          ]),
        ),
    ]);
  }

  Widget _row(Person p) {
    final loc = p.location;
    final address = loc?.addressText ??
        [loc?.locality, loc?.municipality].whereType<String>().where((s) => s.isNotEmpty).join(', ');
    final updated = loc?.updatedAt == null ? null : DateTime.tryParse(loc!.updatedAt!);
    final checked = _selectedIds.contains(p.id);
    return Card(
      key: Key('verification-row-${p.id}'),
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 8, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Checkbox(
              key: Key('verification-select-${p.id}'),
              value: checked,
              onChanged: (v) => setState(() {
                if (v == true) {
                  _selectedIds.add(p.id);
                } else {
                  _selectedIds.remove(p.id);
                }
              }),
            ),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p.fullName, style: const TextStyle(fontWeight: FontWeight.w700)),
                Text('${p.code}${address.isEmpty ? '' : ' · $address'}',
                    style: const TextStyle(fontSize: 12, color: LexairColors.muted)),
                const SizedBox(height: 4),
                Wrap(spacing: 4, runSpacing: 4, children: [
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(Labels.of(Labels.coordSource, loc?.coordSource),
                        style: const TextStyle(fontSize: 11)),
                  ),
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(Labels.of(Labels.granularity, loc?.addressGranularity),
                        style: const TextStyle(fontSize: 11)),
                  ),
                  if (loc?.geocodeConfidence != null)
                    Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text(
                          'Confianza ${(loc!.geocodeConfidence! * 100).round()} %',
                          style: const TextStyle(fontSize: 11)),
                    ),
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text('En cola ${Labels.ageOf(updated)}',
                        style: const TextStyle(fontSize: 11)),
                  ),
                ]),
                if (loc?.validationStatus == 'rejected' && loc?.verifiedBy != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Rechazada por ${loc!.verifiedBy} · ${Labels.ageOf(DateTime.tryParse(loc.verifiedAt ?? ''))}',
                    style: const TextStyle(fontSize: 12, color: LexairColors.danger),
                  ),
                  if (loc.verificationReason != null && loc.verificationReason!.isNotEmpty)
                    Text('Motivo: ${loc.verificationReason}',
                        style: const TextStyle(fontSize: 12)),
                ],
              ]),
            ),
          ]),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            TextButton.icon(
              key: Key('verification-open-${p.id}'),
              icon: const Icon(Icons.person_search_outlined, size: 18),
              label: const Text('Abrir ficha'),
              onPressed: () => unawaited(_open(p)),
            ),
            IconButton(
              key: Key('verification-verify-${p.id}'),
              tooltip: 'Verificar ubicación',
              icon: const Icon(Icons.verified_outlined, color: LexairColors.ok),
              onPressed: _busy ? null : () => unawaited(_verifyOne(p)),
            ),
            IconButton(
              key: Key('verification-reject-${p.id}'),
              tooltip: 'Rechazar ubicación',
              icon: const Icon(Icons.cancel_outlined, color: LexairColors.danger),
              onPressed: _busy ? null : () => unawaited(_rejectOne(p)),
            ),
          ]),
        ]),
      ),
    );
  }
}
