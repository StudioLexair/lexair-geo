import 'dart:async';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../../core/net/api_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/util/labels.dart';
import '../map/workspace_controller.dart';
import 'geocoding_repository.dart';

/// Búsqueda de direcciones en el catálogo local (OSM + alias + datos
/// administrados). Si no hay coincidencias lo dice: nunca inventa puntos.
/// El marcador provisional se describe automáticamente al cambiar de punto.
class AddressSearchPanel extends StatefulWidget {
  const AddressSearchPanel({super.key});

  @override
  State<AddressSearchPanel> createState() => _AddressSearchPanelState();
}

class _AddressSearchPanelState extends State<AddressSearchPanel> {
  final _q = TextEditingController();
  List<GeocodeResult>? _items;
  String? _error;
  bool _loading = false;
  ReverseGeocodeResult? _reverse;
  LatLng? _reverseFor;
  LatLng? _reverseAttemptedFor;
  bool _reverseLoading = false;
  String? _reverseError;
  LatLng? _reverseErrorFor;
  int _reverseSeq = 0;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final text = _q.text.trim();
    if (text.length < 2) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await context.read<WorkspaceController>().geocoding.search(text);
      if (mounted) setState(() => _items = r);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.userMessage);
    }
    if (mounted) setState(() => _loading = false);
  }

  /// Describe un punto con la geocodificación inversa del servidor. Se
  /// llama sola cuando cambia el marcador provisional (y a mano con el
  /// botón de actualizar); el resultado nunca se inventa: si el catálogo
  /// no conoce el punto, se dice.
  Future<void> _describeProvisional(WorkspaceController ws, {bool force = false}) async {
    final p = ws.provisional;
    if (p == null) return;
    if (!force && _reverseAttemptedFor == p) return;
    _reverseAttemptedFor = p;
    final seq = ++_reverseSeq;
    if (mounted) {
      setState(() {
        _reverse = null;
        _reverseFor = null;
        _reverseLoading = true;
        _reverseError = null;
        _reverseErrorFor = null;
      });
    }
    try {
      final r = await ws.geocoding.reverse(p);
      if (!mounted || seq != _reverseSeq || ws.provisional != p) return;
      setState(() {
        _reverse = r;
        _reverseFor = p;
        _reverseLoading = false;
      });
    } on ApiException catch (e) {
      if (!mounted || seq != _reverseSeq || ws.provisional != p) return;
      setState(() {
        _reverseLoading = false;
        _reverseError = e.userMessage;
        _reverseErrorFor = p;
      });
    }
  }

  void _maybeDescribe(LatLng p, WorkspaceController ws) {
    if (_reverseAttemptedFor == p || _reverseFor == p) return;
    _reverseAttemptedFor = p;
    _reverseSeq++; // Invalida una consulta previa aun antes del siguiente frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ws.provisional == p) unawaited(_describeProvisional(ws, force: true));
    });
  }

  @override
  Widget build(BuildContext context) {
    final ws = context.watch<WorkspaceController>();
    final items = _items;
    if (ws.provisional != null) _maybeDescribe(ws.provisional!, ws);
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        TextField(
          key: const Key('address-search'),
          controller: _q,
          onSubmitted: (_) => _search(),
          decoration: InputDecoration(
            hintText: 'Calle, número, localidad o lugar',
            prefixIcon: const Icon(Icons.signpost_outlined),
            isDense: true,
            suffixIcon: IconButton(icon: const Icon(Icons.search), onPressed: _search),
          ),
        ),
        const SizedBox(height: 8),
        Row(children: [
          FilterChip(
            key: const Key('pick-mode'),
            avatar: const Icon(Icons.ads_click, size: 16),
            label: const Text('Elegir en mapa'),
            selected: ws.pickMode,
            onSelected: ws.setPickMode,
          ),
          const Spacer(),
          if (ws.provisional != null)
            TextButton(
                onPressed: () {
                  ws.setProvisional(null);
                  setState(() {
                    _reverse = null;
                    _reverseFor = null;
                    _reverseAttemptedFor = null;
                    _reverseLoading = false;
                    _reverseError = null;
                    _reverseErrorFor = null;
                    _reverseSeq++;
                  });
                },
                child: const Text('Quitar marcador')),
        ]),
        if (ws.provisional != null) _provisionalCard(ws),
        if (_loading) const LinearProgressIndicator(minHeight: 2),
        if (_error != null) Text(_error!, style: const TextStyle(color: Colors.red)),
        if (items != null && items.isEmpty)
          const Padding(
            key: Key('address-not-found'),
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text('Dirección no encontrada en el catálogo local. Puede situarla manualmente '
                'con «Elegir en mapa»; quedará como pendiente de verificar.'),
          ),
        for (final r in items ?? const <GeocodeResult>[])
          Card(
            margin: const EdgeInsets.only(top: 6),
            child: ListTile(
              dense: true,
              leading: CircleAvatar(
                radius: 14,
                backgroundColor: Theme.of(context).colorScheme.primary.withValues(alpha: 0.12),
                child: Icon(Icons.my_location, size: 16,
                    color: Theme.of(context).colorScheme.primary),
              ),
              title: Text(r.label),
              subtitle: Text([
                Labels.of(Labels.granularity, r.granularity),
                if (r.locality != null) r.locality!,
                if (r.municipality != null) r.municipality!,
                'confianza ${(r.confidence * 100).round()} %',
                if (r.isSynthetic) 'DATO SINTÉTICO',
                if (r.note != null) r.note!,
              ].join(' · ')),
              onTap: () {
                ws.setProvisional(r.point, source: r, center: true);
                setState(() {
                  _reverse = null;
                  _reverseFor = null;
                  _reverseAttemptedFor = null;
                  _reverseLoading = false;
                  _reverseError = null;
                  _reverseErrorFor = null;
                  _reverseSeq++;
                });
              },
            ),
          ),
        const SizedBox(height: 12),
        Text('Fuente: catálogo local derivado de © OpenStreetMap contributors (ODbL) y datos administrados.',
            style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }

  Widget _provisionalCard(WorkspaceController ws) {
    final p = ws.provisional!;
    final rev = _reverseFor == p ? _reverse : null;
    final primary = Theme.of(context).colorScheme.primary;
    final detailLines = <String>[
      if (rev != null) ...[
        if (rev.municipality != null) 'Municipio: ${rev.municipality!.name}',
        if (rev.locality != null)
          'Localidad: ${rev.locality!.name}'
              '${rev.locality!.distanceM == null ? '' : ' · a ${Labels.distance(rev.locality!.distanceM!)}'}',
        if (rev.nearestAddress != null)
          'Dirección cercana: ${rev.nearestAddress!.label}'
              '${rev.nearestAddress!.distanceM == null ? '' : ' · a ${Labels.distance(rev.nearestAddress!.distanceM!)}'}',
      ],
    ];
    return Card(
      key: const Key('provisional-address-card'),
      color: primary.withValues(alpha: 0.05),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.add_location_alt_outlined, size: 18, color: primary),
            const SizedBox(width: 6),
            const Expanded(
                child: Text('Sugerencia para este punto',
                    style: TextStyle(fontWeight: FontWeight.w700))),
            if (_reverseLoading)
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
          ]),
          const SizedBox(height: 4),
          Text(
            rev?.displayAddress ??
                (rev == null
                    ? (_reverseErrorFor == p ? 'No se pudo consultar el catálogo.' : 'Buscando en el catálogo…')
                    : 'Sin dirección en el catálogo local para este punto'),
            key: const Key('provisional-address-text'),
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
          if (rev != null)
            const Text('Sugerencia aproximada: la dirección cercana puede ser de otra vivienda. '
                'Compruébela antes de guardarla.',
                key: Key('provisional-address-warning'), style: TextStyle(fontSize: 12)),
          if (_reverseErrorFor == p && _reverseError != null)
            Text('Error de consulta: $_reverseError', key: const Key('provisional-address-error'),
                style: const TextStyle(fontSize: 12, color: LexairColors.danger)),
          Text('${Labels.coord(p.latitude)}, ${Labels.coord(p.longitude)}',
              style: const TextStyle(fontSize: 12, color: LexairColors.muted)),
          if (ws.provisionalSource != null)
            Text('Marcador: ${ws.provisionalSource!.label}',
                style: const TextStyle(fontSize: 12)),
          if (detailLines.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(detailLines.join('\n'),
                  style: const TextStyle(fontSize: 12, color: LexairColors.muted)),
            ),
          Row(children: [
            TextButton.icon(
              key: const Key('provisional-refresh'),
              icon: const Icon(Icons.refresh, size: 16),
              label: const Text('Actualizar'),
              onPressed: () => unawaited(_describeProvisional(ws, force: true)),
            ),
            TextButton.icon(
              icon: const Icon(Icons.center_focus_strong, size: 16),
              label: const Text('Centrar'),
              onPressed: () => ws.centerOn(p),
            ),
          ]),
          Text(ws.selected == null
              ? 'Seleccione una persona y use «Asignar ubicación» para guardarlo.'
              : 'Use «Cambiar ubicación» en la ficha de ${ws.selected!.code} para guardarlo.',
              style: const TextStyle(fontSize: 12, color: LexairColors.muted)),
        ]),
      ),
    );
  }
}
