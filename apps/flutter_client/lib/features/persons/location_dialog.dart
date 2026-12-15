import 'dart:async';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../../core/net/api_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/util/labels.dart';
import '../geocoding/geocoding_repository.dart';
import '../map/workspace_controller.dart';
import 'person.dart';

/// Asigna la ubicación fija desde el marcador provisional (dirección
/// geocodificada o clic en el mapa) o desde coordenadas tecleadas. La
/// precisión «exacta verificada» solo se obtiene con la acción Verificar.
/// Sin una dirección buscada, el texto de dirección se rellena solo desde
/// el catálogo local al cambiar las coordenadas (salvo que el usuario
/// escriba su propio texto, que nunca se pisa).
Future<Person?> showLocationDialog(BuildContext context, Person p, WorkspaceController ws) =>
    showDialog<Person>(context: context, builder: (_) => _LocationDialog(person: p, ws: ws));

class _LocationDialog extends StatefulWidget {
  const _LocationDialog({required this.person, required this.ws});
  final Person person;
  final WorkspaceController ws;

  @override
  State<_LocationDialog> createState() => _LocationDialogState();
}

class _LocationDialogState extends State<_LocationDialog> {
  static const _apiGranularities = ['dwelling', 'poi', 'street', 'locality', 'municipality', 'unknown'];
  late final _src = widget.ws.provisionalSource;
  late final _lat = TextEditingController(text: widget.ws.provisional?.latitude.toStringAsFixed(6) ?? '');
  late final _lon = TextEditingController(text: widget.ws.provisional?.longitude.toStringAsFixed(6) ?? '');
  late final _address = TextEditingController(text: _src?.label ?? widget.person.location?.addressText ?? '');
  final _contentScroll = ScrollController();
  late String _precision = _src?.suggestedPrecision ?? 'unverified';
  late String _granularity =
      _apiGranularities.contains(_src?.granularity) ? _src!.granularity : 'unknown';
  String? _error;

  Timer? _reverseTimer;
  int _reverseSeq = 0;
  ReverseGeocodeResult? _autoReverse;
  bool _reverseLoading = false;
  String? _reverseError;
  bool _addressTouched = false;
  bool _settingAddress = false;

  String get _coordSource => _src != null
      ? 'geocoded_address'
      : widget.ws.provisional != null
      ? 'map_pick'
      : 'manual_coordinates';

  @override
  void initState() {
    super.initState();
    _lat.addListener(_scheduleReverse);
    _lon.addListener(_scheduleReverse);
    _address.addListener(() {
      if (!_settingAddress) _addressTouched = true;
    });
    if (_src == null) _scheduleReverse();
  }

  @override
  void dispose() {
    _reverseTimer?.cancel();
    _lat.removeListener(_scheduleReverse);
    _lon.removeListener(_scheduleReverse);
    _lat.dispose();
    _lon.dispose();
    _address.dispose();
    _contentScroll.dispose();
    super.dispose();
  }

  LatLng? _parsedPoint() {
    final lat = double.tryParse(_lat.text.trim().replaceAll(',', '.'));
    final lon = double.tryParse(_lon.text.trim().replaceAll(',', '.'));
    if (lat == null || lon == null || !lat.isFinite || !lon.isFinite ||
        lat < 19.5 || lat > 23.6 || lon < -85.2 || lon > -74.0) {
      return null;
    }
    return LatLng(lat, lon);
  }

  void _scheduleReverse() {
    _reverseTimer?.cancel();
    _reverseSeq++;
    // Con una dirección explícitamente seleccionada, no sustituir su texto
    // por otra sugerencia mientras el usuario edita coordenadas. _save impide
    // guardar coordenadas que ya no coinciden con esa selección.
    if (_src != null) return;
    final p = _parsedPoint();
    if (p == null) {
      if (_autoReverse != null && mounted) {
        setState(() {
          _autoReverse = null;
          _reverseLoading = false;
          _reverseError = null;
        });
      }
      return;
    }
    _autoReverse = null;
    _reverseTimer = Timer(const Duration(milliseconds: 400), () => unawaited(_refreshReverse(p)));
  }

  Future<void> _refreshReverse(LatLng p) async {
    final seq = ++_reverseSeq;
    if (!mounted) return;
    setState(() {
      _reverseLoading = true;
      _reverseError = null;
    });
    try {
      final rev = await widget.ws.geocoding.reverse(p);
      if (!mounted || seq != _reverseSeq || _parsedPoint() != p) return;
      setState(() {
        _autoReverse = rev;
        _reverseLoading = false;
        if (!_addressTouched) {
          _settingAddress = true;
          _address.text = rev.displayAddress ?? '';
          _settingAddress = false;
          final g = rev.nearestAddress?.granularity;
          if (g != null && _apiGranularities.contains(g)) _granularity = g;
        }
      });
    } on ApiException catch (e) {
      if (!mounted || seq != _reverseSeq || _parsedPoint() != p) return;
      setState(() {
        _reverseLoading = false;
        _reverseError = e.userMessage;
      });
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    setState(() => _error = message);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _contentScroll.hasClients) {
        _contentScroll.jumpTo(_contentScroll.position.maxScrollExtent);
      }
    });
  }

  Future<void> _save() async {
    final lat = double.tryParse(_lat.text.trim().replaceAll(',', '.'));
    final lon = double.tryParse(_lon.text.trim().replaceAll(',', '.'));
    if (lat == null || lon == null || !lat.isFinite || !lon.isFinite ||
        lat < 19.5 || lat > 23.6 || lon < -85.2 || lon > -74.0) {
      _showError('Coordenadas fuera de Cuba o no válidas');
      return;
    }
    // La fuente seleccionada contiene ids y precisión del punto original. No
    // aplicarlos a coordenadas editadas: exigir elegir el nuevo punto sin esa
    // fuente hasta que el flujo de selección pueda revalidarla por completo.
    final source = _src;
    if (source != null && (lat.toStringAsFixed(6) != source.point.latitude.toStringAsFixed(6) ||
        lon.toStringAsFixed(6) != source.point.longitude.toStringAsFixed(6))) {
      _showError('Las coordenadas no coinciden con la dirección seleccionada. '
          'Cancele y elija el nuevo punto en el mapa o introduzca coordenadas sin una dirección seleccionada.');
      return;
    }
    final auto = _autoReverse != null &&
            _autoReverse!.point.latitude == lat &&
            _autoReverse!.point.longitude == lon
        ? _autoReverse
        : null;
    try {
      final r = await widget.ws.persons.setLocation(widget.person.id, {
        'lat': lat,
        'lon': lon,
        'coordSource': _coordSource,
        'precisionLevel': _precision,
        'addressGranularity': _granularity,
        'addressText': _address.text.trim().isEmpty ? null : _address.text.trim(),
        'municipalityId': _src?.municipalityId ?? auto?.municipality?.id,
        'localityId': _src?.localityId ?? auto?.locality?.id,
        'geocodeConfidence': _src?.confidence ?? auto?.confidence,
      });
      widget.ws.setProvisional(null);
      if (mounted) Navigator.of(context).pop(r);
    } on ApiException catch (e) {
      _showError(e.userMessage);
    }
  }

  @override
  Widget build(BuildContext context) {
    final precisions = Labels.precision.entries.where((e) => e.key != 'exact_verified');
    return AlertDialog(
      title: Text('Ubicación de ${widget.person.code}'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(controller: _contentScroll, child: Column(
          mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
            widget.ws.provisional == null
                ? 'Sin marcador provisional: busque una dirección o use «Elegir en mapa», o teclee coordenadas.'
                : 'Origen: ${Labels.of(Labels.coordSource, _coordSource)}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (_src?.note != null) Text(_src!.note!, style: const TextStyle(color: Colors.orange, fontSize: 12)),
          Row(children: [
            Expanded(child: TextField(key: const Key('loc-lat'), controller: _lat,
                decoration: const InputDecoration(labelText: 'Latitud'))),
            const SizedBox(width: 12),
            Expanded(child: TextField(key: const Key('loc-lon'), controller: _lon,
                decoration: const InputDecoration(labelText: 'Longitud'))),
          ]),
          TextField(
            key: const Key('loc-address'),
            controller: _address,
            decoration: const InputDecoration(labelText: 'Dirección (texto)'),
          ),
          if (_reverseLoading)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Row(children: [
                SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2)),
                SizedBox(width: 8),
                Text('Buscando la dirección de estas coordenadas…',
                    style: TextStyle(fontSize: 12, color: LexairColors.muted)),
              ]),
            )
          else if (_autoReverse != null && !_addressTouched)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                _autoReverse!.displayAddress == null
                    ? 'El catálogo local no conoce este punto; puede escribir la dirección a mano.'
                    : 'Sugerencia aproximada del catálogo'
                        '${_autoReverse!.nearestAddress?.distanceM == null ? '' : ' · a ${Labels.distance(_autoReverse!.nearestAddress!.distanceM!)}'}. '
                        'Puede ser de otra vivienda: compruébela antes de guardar.',
                style: const TextStyle(fontSize: 12, color: LexairColors.muted),
              ),
            )
          else if (_reverseError != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('Sin dirección automática: $_reverseError',
                  style: const TextStyle(fontSize: 12, color: LexairColors.danger)),
            ),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _precision,
            decoration: const InputDecoration(labelText: 'Nivel de precisión'),
            items: [for (final e in precisions) DropdownMenuItem(value: e.key, child: Text(e.value))],
            onChanged: (v) => setState(() => _precision = v ?? _precision),
          ),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _granularity,
            decoration: const InputDecoration(labelText: 'Granularidad'),
            items: [
              for (final g in _apiGranularities)
                DropdownMenuItem(value: g, child: Text(Labels.of(Labels.granularity, g))),
            ],
            onChanged: (v) => setState(() => _granularity = v ?? _granularity),
          ),
          if (_error != null)
            Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!,
                key: const Key('loc-error'), style: const TextStyle(color: Colors.red))),
        ])),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar')),
        FilledButton(key: const Key('loc-save'), onPressed: _save, child: const Text('Guardar ubicación')),
      ],
    );
  }
}
