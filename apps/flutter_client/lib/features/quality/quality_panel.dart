import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_services.dart';
import '../../core/net/api_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/util/labels.dart';
import '../map/workspace_controller.dart';
import '../persons/person.dart';
import 'duplicate_comparison_dialog.dart';
import 'quality_repository.dart';

enum _View { summary, list, duplicates }

/// Tablero de calidad de datos (VIG-31): cada cifra enlaza a la lista de
/// personas afectadas. Incluye el informe de duplicados probables
/// (VIG-09 en modo informe: señala parejas; aún no fusiona fichas).
class QualityPanel extends StatefulWidget {
  const QualityPanel({super.key});

  @override
  State<QualityPanel> createState() => _QualityPanelState();
}

class _QualityPanelState extends State<QualityPanel> {
  _View _view = _View.summary;
  String _kind = 'missing-phone';
  QualitySummary? _summary;
  String? _error;
  bool _loading = false;

  List<Person> _items = const [];
  int _itemsTotal = 0;
  int _itemsPage = 0;

  List<DuplicatePair> _pairs = const [];
  int _pairsTotal = 0;
  int _pairsPage = 0;

  QualityRepository get _repo =>
      QualityRepository(context.read<AppServices>().api);

  static const _kindTitles = {
    'missing-phone': 'Sin teléfono',
    'missing-address': 'Sin dirección textual',
    'missing-photo': 'Sin foto',
    'no-location': 'Sin ubicación',
  };

  static const _reasonLabels = {
    'same-phone': 'Mismo teléfono',
    'similar-name': 'Nombre parecido',
    'similar-address': 'Dirección parecida',
    'similar-code': 'Código parecido',
    'same-municipality': 'Mismo municipio',
  };

  @override
  void initState() {
    super.initState();
    unawaited(_loadSummary());
  }

  Future<void> _loadSummary() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final s = await _repo.summary();
      if (mounted) setState(() => _summary = s);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.userMessage);
    } catch (_) {
      if (mounted) setState(() => _error = 'No se pudo cargar el tablero de calidad.');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadList({required bool reset}) async {
    final page = reset ? 1 : _itemsPage + 1;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await _repo.personsByKind(_kind, page: page);
      if (!mounted) return;
      setState(() {
        _items = reset ? r.items : [..._items, ...r.items];
        _itemsTotal = r.total;
        _itemsPage = page;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.userMessage);
    } catch (_) {
      if (mounted) setState(() => _error = 'No se pudo cargar la lista.');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadDuplicates({required bool reset}) async {
    final page = reset ? 1 : _pairsPage + 1;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await _repo.duplicates(page: page);
      if (!mounted) return;
      setState(() {
        _pairs = reset ? r.items : [..._pairs, ...r.items];
        _pairsTotal = r.total;
        _pairsPage = page;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.userMessage);
    } catch (_) {
      if (mounted) setState(() => _error = 'No se pudo cargar el informe de duplicados.');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _openPerson(Person p) async {
    final ws = context.read<WorkspaceController>();
    await ws.select(p);
    ws.setTab(ToolTab.persons);
  }

  void _openList(String kind) {
    setState(() {
      _kind = kind;
      _view = _View.list;
      _items = const [];
    });
    unawaited(_loadList(reset: true));
  }

  void _openDuplicates() {
    setState(() {
      _view = _View.duplicates;
      _pairs = const [];
    });
    unawaited(_loadDuplicates(reset: true));
  }

  @override
  Widget build(BuildContext context) {
    return switch (_view) {
      _View.summary => _summaryView(),
      _View.list => _listView(),
      _View.duplicates => _duplicatesView(),
    };
  }

  Widget _header(String title, {bool showBack = false}) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
        child: Row(children: [
          if (showBack)
            IconButton(
              key: const Key('quality-back'),
              tooltip: 'Volver al resumen',
              icon: const Icon(Icons.arrow_back),
              onPressed: () => setState(() => _view = _View.summary),
            ),
          Expanded(
            child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          ),
          IconButton(
            key: const Key('quality-refresh'),
            tooltip: 'Recargar',
            onPressed: _loading
                ? null
                : () => unawaited(switch (_view) {
                      _View.summary => _loadSummary(),
                      _View.list => _loadList(reset: true),
                      _View.duplicates => _loadDuplicates(reset: true),
                    }),
            icon: const Icon(Icons.refresh),
          ),
        ]),
      );

  Widget _errorBanner() => _error == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: Text(_error!, style: const TextStyle(color: LexairColors.danger)),
        );

  Widget _card({
    required Key key,
    required IconData icon,
    required String title,
    required String subtitle,
    required String count,
    VoidCallback? onTap,
  }) =>
      Card(
        key: key,
        margin: const EdgeInsets.only(bottom: 8),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(children: [
              Icon(icon, color: LexairColors.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text(subtitle, style: const TextStyle(fontSize: 12, color: LexairColors.muted)),
                ]),
              ),
              Text(count, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              if (onTap != null) const Icon(Icons.chevron_right, color: LexairColors.muted),
            ]),
          ),
        ),
      );

  Widget _breakdown(String title, List<Widget> rows) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          ...rows,
        ]),
      );

  Widget _countRow(String label, int n) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Expanded(child: Text(label, style: const TextStyle(fontSize: 12))),
          Text('$n', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
        ]),
      );

  Widget _summaryView() {
    final s = _summary;
    final ws = context.read<WorkspaceController>();
    if (s == null) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _header('Calidad de datos'),
        _errorBanner(),
        if (_loading) const Expanded(child: Center(child: CircularProgressIndicator())),
      ]);
    }
    final verifiedPct = s.withLocation == 0
        ? '—'
        : '${(s.validated * 100 / s.withLocation).round()} %';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _header('Calidad de datos'),
      _errorBanner(),
      Expanded(
        child: ListView(
          key: const Key('quality-summary'),
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
          children: [
            const Text('Solo personas activas que su cuenta puede consultar.',
                style: TextStyle(fontSize: 12, color: LexairColors.muted)),
            const SizedBox(height: 8),
            _card(
              key: const Key('quality-card-verified'),
              icon: Icons.verified_outlined,
              title: 'Ubicaciones verificadas',
              subtitle: '${s.validated} de ${s.withLocation} con ubicación ($verifiedPct)',
              count: verifiedPct,
              onTap: () => ws.setTab(ToolTab.verification),
            ),
            _card(
              key: const Key('quality-card-pending'),
              icon: Icons.hourglass_empty,
              title: 'Pendientes de verificar',
              subtitle: 'Ir a la cola de verificación',
              count: s.pending.toString(),
              onTap: () => ws.setTab(ToolTab.verification),
            ),
            _card(
              key: const Key('quality-card-rejected'),
              icon: Icons.cancel_outlined,
              title: 'Rechazadas',
              subtitle: 'Revisar en la cola de verificación',
              count: s.rejected.toString(),
              onTap: () => ws.setTab(ToolTab.verification),
            ),
            _card(
              key: const Key('quality-card-duplicates'),
              icon: Icons.copy_all_outlined,
              title: 'Duplicados probables',
              subtitle: 'Parejas con alta coincidencia (informe)',
              count: s.duplicatePairs.toString(),
              onTap: _openDuplicates,
            ),
            _card(
              key: const Key('quality-card-missing-phone'),
              icon: Icons.phone_disabled_outlined,
              title: 'Sin teléfono',
              subtitle: 'Ver la lista',
              count: s.missingPhone.toString(),
              onTap: () => _openList('missing-phone'),
            ),
            _card(
              key: const Key('quality-card-missing-address'),
              icon: Icons.home_outlined,
              title: 'Sin dirección textual',
              subtitle: 'Con ubicación pero sin texto de dirección',
              count: s.missingAddress.toString(),
              onTap: () => _openList('missing-address'),
            ),
            _card(
              key: const Key('quality-card-missing-photo'),
              icon: Icons.image_not_supported_outlined,
              title: 'Sin foto',
              subtitle: 'Ver la lista',
              count: s.missingPhoto.toString(),
              onTap: () => _openList('missing-photo'),
            ),
            _card(
              key: const Key('quality-card-no-location'),
              icon: Icons.location_off_outlined,
              title: 'Sin ubicación',
              subtitle: 'Asignarles un punto en el mapa',
              count: s.noLocation.toString(),
              onTap: () => _openList('no-location'),
            ),
            if (s.failedImportJobs30d != null && s.failedImportJobs30d! > 0)
              _card(
                key: const Key('quality-card-imports'),
                icon: Icons.upload_file_outlined,
                title: 'Importaciones con errores (30 días)',
                subtitle: '${s.failedImportJobs30d} trabajos · ${s.importErrorRows30d} filas con error',
                count: s.failedImportJobs30d.toString(),
              ),
            if (s.pendingByMunicipality.isNotEmpty)
              _breakdown('Pendientes por municipio', [
                for (final c in s.pendingByMunicipality) _countRow(c.name, c.n),
              ]),
            if (s.pendingBySource.isNotEmpty)
              _breakdown('Pendientes por origen', [
                for (final c in s.pendingBySource)
                  _countRow(Labels.of(Labels.coordSource, c.name), c.n),
              ]),
            _breakdown('Pendientes por antigüedad', [
              _countRow('Menos de 8 días', s.pendingByAgeLt8),
              _countRow('De 8 a 30 días', s.pendingByAge8to30),
              _countRow('Más de 30 días', s.pendingByAgeGt30),
            ]),
          ],
        ),
      ),
      if (_loading) const LinearProgressIndicator(),
    ]);
  }

  Widget _personCard(Person p) {
    final loc = p.location;
    final address = loc?.addressText ??
        [loc?.locality, loc?.municipality].whereType<String>().where((s) => s.isNotEmpty).join(', ');
    return Card(
      key: Key('quality-person-${p.id}'),
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(p.fullName, style: const TextStyle(fontWeight: FontWeight.w700)),
          Text('${p.code}${address.isEmpty ? '' : ' · $address'}',
              style: const TextStyle(fontSize: 12, color: LexairColors.muted)),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            TextButton.icon(
              key: Key('quality-open-${p.id}'),
              icon: const Icon(Icons.person_search_outlined, size: 18),
              label: const Text('Abrir ficha'),
              onPressed: () => unawaited(_openPerson(p)),
            ),
          ]),
        ]),
      ),
    );
  }

  Widget _listView() {
    final hasMore = _items.length < _itemsTotal;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _header(_kindTitles[_kind] ?? _kind, showBack: true),
      _errorBanner(),
      Expanded(
        child: _items.isEmpty && !_loading
            ? const Center(child: Text('Sin elementos con este filtro.', key: Key('quality-list-empty')))
            : ListView.builder(
                key: const Key('quality-list'),
                padding: const EdgeInsets.all(12),
                itemCount: _items.length + (hasMore ? 1 : 0),
                itemBuilder: (context, i) {
                  if (i == _items.length) {
                    return OutlinedButton.icon(
                      key: const Key('quality-load-more'),
                      icon: const Icon(Icons.expand_more),
                      label: Text('Cargar más (${_items.length} de $_itemsTotal)'),
                      onPressed: _loading ? null : () => unawaited(_loadList(reset: false)),
                    );
                  }
                  return _personCard(_items[i]);
                },
              ),
      ),
      if (_loading) const LinearProgressIndicator(),
    ]);
  }

  Widget _duplicatesView() {
    final hasMore = _pairs.length < _pairsTotal;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _header('Duplicados probables', showBack: true),
      _errorBanner(),
      const Padding(
        padding: EdgeInsets.fromLTRB(12, 0, 12, 8),
        child: Text(
          'Informe de coincidencias: revise ambas fichas. La fusión '
          'asistida queda para una siguiente tanda.',
          key: Key('quality-duplicates-note'),
          style: TextStyle(fontSize: 12, color: LexairColors.muted),
        ),
      ),
      Expanded(
        child: _pairs.isEmpty && !_loading
            ? const Center(child: Text('Sin parejas probables con este umbral.', key: Key('quality-duplicates-empty')))
            : ListView.builder(
                key: const Key('quality-duplicates-list'),
                padding: const EdgeInsets.all(12),
                itemCount: _pairs.length + (hasMore ? 1 : 0),
                itemBuilder: (context, i) {
                  if (i == _pairs.length) {
                    return OutlinedButton.icon(
                      key: const Key('quality-duplicates-load-more'),
                      icon: const Icon(Icons.expand_more),
                      label: Text('Cargar más (${_pairs.length} de $_pairsTotal)'),
                      onPressed: _loading ? null : () => unawaited(_loadDuplicates(reset: false)),
                    );
                  }
                  return _pairCard(_pairs[i]);
                },
              ),
      ),
      if (_loading) const LinearProgressIndicator(),
    ]);
  }

  Widget _pairCard(DuplicatePair pair) {
    Widget personRow(Person p, String slot) {
      final loc = p.location;
      final address = loc?.addressText ??
          [loc?.locality, loc?.municipality].whereType<String>().where((s) => s.isNotEmpty).join(', ');
      return Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(p.fullName, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
            Text('${p.code}${address.isEmpty ? '' : ' · $address'}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: LexairColors.muted)),
          ]),
        ),
        TextButton(
          key: Key('quality-pair-open-$slot-${p.id}'),
          onPressed: () => unawaited(_openPerson(p)),
          child: const Text('Abrir'),
        ),
      ]);
    }

    return Card(
      key: Key('quality-pair-${pair.a.code}-${pair.b.code}'),
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Chip(
              visualDensity: VisualDensity.compact,
              avatar: const Icon(Icons.copy_all_outlined, size: 14),
              label: Text('${pair.score} % coincidencia'),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Wrap(spacing: 4, children: [
                for (final r in pair.reasons)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(_reasonLabels[r] ?? r, style: const TextStyle(fontSize: 11)),
                  ),
              ]),
            ),
          ]),
          const SizedBox(height: 8),
          personRow(pair.a, 'a'),
          const Divider(height: 12),
          personRow(pair.b, 'b'),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              key: Key('quality-pair-compare-${pair.a.code}-${pair.b.code}'),
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => DuplicateComparisonDialog(pair: pair, repo: _repo),
              ),
              icon: const Icon(Icons.compare_arrows, size: 18),
              label: const Text('Comparar fichas'),
            ),
          ),
        ]),
      ),
    );
  }
}
