import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/net/api_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/util/labels.dart';
import '../auth/auth_controller.dart';
import '../auth/user_profile.dart';
import '../map/workspace_controller.dart';
import '../passes/passes_section.dart';
import '../personnel/nearby_personnel_section.dart';
import 'location_dialog.dart';
import 'person.dart';
import 'person_form_dialog.dart';
import 'person_history_panel.dart';
import 'photo_cache.dart';
import 'proximity_section.dart';
import 'verification_queue_panel.dart';

/// Ficha de la persona seleccionada: cabecera con identidad y grupos,
/// datos personales en campos claros (nombres, apellidos, código,
/// teléfono…), ubicación con su procedencia y precisión —la dirección se
/// actualiza sola al mover el pin— y acciones permitidas.
class PersonDetailPanel extends StatefulWidget {
  const PersonDetailPanel({super.key});

  @override
  State<PersonDetailPanel> createState() => _PersonDetailPanelState();
}

class _PersonDetailPanelState extends State<PersonDetailPanel> {
  String _section = 'all';
  String? _shownPersonId;
  bool _acting = false;

  Future<void> _act(BuildContext context, Future<Person> Function() f, String ok) async {
    final ws = context.read<WorkspaceController>();
    final messenger = ScaffoldMessenger.of(context);
    if (_acting) return;
    setState(() => _acting = true);
    try {
      final updated = await f();
      if (!mounted) return;
      final samePerson = ws.selected?.id == updated.id;
      if (samePerson) ws.replaceSelected(updated);
      messenger.showSnackBar(SnackBar(content: Text(samePerson
          ? ok : 'La ficha se actualizó, pero ahora está consultando otra persona.')));
    } on ApiException catch (e) {
      if (mounted) messenger.showSnackBar(SnackBar(content: Text(e.userMessage)));
    } catch (_) {
      if (mounted) {
        messenger.showSnackBar(const SnackBar(
            content: Text('No se pudo confirmar la operación. Revise la ficha antes de reintentar.')));
      }
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ws = context.watch<WorkspaceController>();
    final user = context.watch<AuthController>().user;
    final p = ws.selected!;
    // Si cambia la ficha, no conservar un filtro visual de la persona anterior.
    if (_shownPersonId != p.id) {
      _shownPersonId = p.id;
      _section = 'all';
    }
    final loc = p.location;
    final can = user?.can ?? (_) => false;
    final groupNames = <String, String>{
      if (user != null) 'A': user.groupDisplay('A'),
      if (user != null) 'B': user.groupDisplay('B'),
      for (final g in user?.groups ?? const <GroupInfo>[]) g.code: user?.groupTerms.name(g.code, g.name) ?? g.name,
    };
    final approxLocation = loc != null &&
        (loc.addressGranularity == 'municipality' ||
            loc.addressGranularity == 'locality' ||
            loc.addressGranularity == 'unknown' ||
            loc.precisionLevel == 'general_area' ||
            loc.precisionLevel == 'unverified');
    final streetApprox = loc != null && loc.addressGranularity == 'street' &&
        loc.precisionLevel == 'approximate';
    final canAct = can('persons.write') || can('locations.write') || can('locations.verify');
    final hasRelated = can('audit.read') && can('persons.read') || can('passes.read') ||
        (loc != null && (can('personnel.read') || can('proximity.query')));
    final showPersonal = _section == 'all' || _section == 'personal';
    final showLocation = _section == 'all' || _section == 'location';
    final showActions = _section == 'all' || _section == 'actions';
    final showRelated = _section == 'all' || _section == 'related';
    return ListView(
      key: const Key('person-detail-scroll'),
      padding: const EdgeInsets.all(12),
      children: [
        _header(context, ws, p, groupNames, canEditPhoto: can('persons.write')),
        const SizedBox(height: 12),
        _SectionCard(
          key: const Key('detail-navigation'),
          icon: Icons.view_agenda_outlined,
          title: 'Secciones de la ficha',
          child: Wrap(spacing: 6, runSpacing: 6, children: [
            for (final entry in <(String, String)>[
              ('all', 'Todo'), ('personal', 'Datos'), ('location', 'Ubicación'),
              if (canAct) ('actions', 'Acciones'),
              if (hasRelated) ('related', 'Relaciones e historial'),
            ])
              ChoiceChip(
                key: Key('detail-tab-${entry.$1}'), label: Text(entry.$2),
                selected: _section == entry.$1,
                onSelected: (_) => setState(() => _section = entry.$1),
              ),
          ]),
        ),
        if (showPersonal) ...[
        const SizedBox(height: 12),
        _SectionCard(
          key: const Key('detail-personal-section'),
          icon: Icons.badge_outlined,
          title: 'Datos personales',
          child: Column(children: [
            _Field(
              key: const Key('detail-given-names'),
              icon: Icons.person_outline,
              label: 'Nombres',
              value: p.givenNames,
              emphasis: true,
            ),
            const SizedBox(height: 8),
            _Field(
              key: const Key('detail-family-names'),
              icon: Icons.people_outline,
              label: 'Apellidos',
              value: p.familyNames,
              emphasis: true,
            ),
            const SizedBox(height: 8),
            _ResponsiveFields([
              _Field(key: const Key('detail-code'), icon: Icons.qr_code_2_outlined,
                  label: 'Código', value: p.code),
              _Field(key: const Key('detail-phone'), icon: Icons.call_outlined,
                  label: 'Teléfono', value: can('locations.exact.read') ? (p.phone ?? '') : 'No disponible para su cuenta'),
              if (p.cdr != null && p.cdr!.isNotEmpty)
                _Field(icon: Icons.location_city_outlined, label: 'CDR', value: p.cdr!),
              if (p.defenseZone != null && p.defenseZone!.isNotEmpty)
                _Field(icon: Icons.shield_outlined, label: 'Zona de defensa',
                    value: p.defenseZone!),
              _Field(icon: Icons.verified_user_outlined, label: 'Consentimiento',
                  value: Labels.of(Labels.consent, p.consentStatus)),
              _Field(icon: Icons.source_outlined, label: 'Fuente del dato',
                  value: p.dataSource),
            ]),
            if (p.notes != null && p.notes!.isNotEmpty) ...[
              const SizedBox(height: 8),
              _Field(icon: Icons.notes_outlined, label: 'Notas', value: p.notes!),
            ],
          ]),
        ),
        ],
        if (showLocation) ...[
        const SizedBox(height: 12),
        _SectionCard(
          key: const Key('detail-location-section'),
          icon: Icons.place_outlined,
          title: 'Ubicación',
          child: _locationContent(context, ws, p),
        ),
        if (streetApprox && ws.pinDragPreview == null) ...[
          const SizedBox(height: 12),
          const _LocationNotice(
            key: Key('street-location-warning'),
            message: 'Ubicación aproximada sobre una calle o tramo. No confirma una vivienda ni un número; revise la referencia antes de usarla.',
          ),
        ],
        if (approxLocation && ws.pinDragPreview == null) ...[
          const SizedBox(height: 12),
          const _LocationNotice(
            key: Key('approx-location-warning'),
            message: 'Ubicación general o sin precisión confirmada. El pin no identifica necesariamente la vivienda; verifique la ubicación antes de usarla.',
          ),
        ],
        ],
        if (showActions && canAct) ...[
        const SizedBox(height: 12),
        _SectionCard(
          key: const Key('detail-actions-section'),
          icon: Icons.tune_outlined,
          title: 'Acciones',
          child: Wrap(spacing: 6, runSpacing: 6, children: [
            if (can('persons.write'))
              OutlinedButton.icon(
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: const Text('Editar'),
                onPressed: _acting ? null : () async {
                  final r = await showPersonFormDialog(context, p);
                  if (r != null && ws.selected?.id == r.id) ws.replaceSelected(r);
                },
              ),
            if (can('locations.write'))
              FilledButton.icon(
                key: const Key('set-location'),
                icon: const Icon(Icons.edit_location_alt_outlined, size: 18),
                label: Text(loc == null ? 'Asignar ubicación' : 'Cambiar ubicación'),
                onPressed: _acting ? null : () async {
                  final r = await showLocationDialog(context, p, ws);
                  if (r != null && ws.selected?.id == r.id) ws.replaceSelected(r);
                },
              ),
            if (can('locations.write') && loc?.point != null)
              OutlinedButton.icon(
                key: const Key('move-pin-on-map'),
                icon: const Icon(Icons.open_with, size: 18),
                label: const Text('Mover el pin en el mapa'),
                onPressed: _acting ? null : () {
                  ws.centerOn(loc!.point!, 17);
                  ws.focusSelectedPin();
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                    content: Text('Arrastre el pin al punto que haya comprobado o muévalo con '
                        'las flechas (Mayús 10 m, Ctrl 25 m). La dirección cercana es una '
                        'sugerencia aproximada; Enter guarda y Esc cancela.'),
                  ));
                },
              ),
            if (can('locations.verify') && loc != null && loc.validationStatus != 'validated')
              OutlinedButton.icon(
                icon: const Icon(Icons.verified_outlined, size: 18),
                label: const Text('Verificar'),
                onPressed: _acting ? null : () => _act(context, () => ws.persons.verifyLocation(p.id), 'Ubicación verificada'),
              ),
            if (can('locations.verify') && loc != null && loc.validationStatus != 'rejected')
              TextButton.icon(
                key: const Key('detail-reject-location'),
                icon: const Icon(Icons.cancel_outlined, size: 18),
                label: const Text('Rechazar'),
                onPressed: _acting ? null : () async {
                  final reason = await showVerificationRejectReasonDialog(context);
                  if (reason == null || !context.mounted || ws.selected?.id != p.id) return;
                  await _act(
                      context,
                      () => ws.persons
                          .verifyLocation(p.id, status: 'rejected', reason: reason),
                      'Ubicación rechazada');
                },
              ),
            if (can('persons.write'))
              TextButton(
                key: const Key('detail-toggle-active'),
                onPressed: _acting ? null : () async {
                  final confirmed = await showDialog<bool>(context: context, builder: (dialogContext) => AlertDialog(
                    title: Text(p.isActive ? 'Desactivar ficha' : 'Reactivar ficha'),
                    content: Text('${p.fullName} · ${p.code}\nLa ficha no se elimina. ¿Desea continuar?'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancelar')),
                      FilledButton(key: const Key('detail-confirm-active'),
                        onPressed: () => Navigator.pop(dialogContext, true),
                        child: Text(p.isActive ? 'Desactivar' : 'Reactivar')),
                    ],
                  ));
                  if (confirmed != true || !context.mounted || ws.selected?.id != p.id) return;
                  await _act(context, () => ws.persons.setActive(p.id, !p.isActive),
                      p.isActive ? 'Persona desactivada' : 'Persona reactivada');
                },
                child: Text(p.isActive ? 'Desactivar' : 'Reactivar'),
              ),
          ]),
        ),
        ],
        if (showRelated && can('audit.read') && can('persons.read')) ...[
          const SizedBox(height: 12),
          PersonHistoryPanel(key: ValueKey('history-${p.id}'), personId: p.id, repo: ws.persons),
        ],
        if (showRelated && can('passes.read')) ...[
          const SizedBox(height: 12),
          _Surface(child: PassesSection(key: ValueKey(p.id), person: p)),
        ],
        if (showRelated && can('personnel.read') && loc != null) ...[
          const SizedBox(height: 12),
          _Surface(child: NearbyPersonnelSection(key: ValueKey(p.id), person: p)),
        ],
        if (showRelated && can('proximity.query') && loc != null) ...[
          const SizedBox(height: 12),
          _Surface(child: ProximitySection(key: ValueKey(p.id))),
        ],
      ],
    );
  }

  Widget _header(BuildContext context, WorkspaceController ws, Person p,
      Map<String, String> groupNames, {required bool canEditPhoto}) {
    final theme = Theme.of(context);
    return Container(
      key: const Key('detail-header'),
      padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [theme.colorScheme.primary, LexairColors.sidebar],
        ),
        borderRadius: BorderRadius.circular(14),
        boxShadow: const [BoxShadow(color: Color(0x1F000000), blurRadius: 8, offset: Offset(0, 3))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _PhotoAvatar(
            person: p,
            initials: _initials(p),
            canEdit: canEditPhoto,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                p.fullName,
                key: const Key('detail-full-name'),
                style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 2),
              Text(
                '${p.code} · ${p.isActive ? 'Activa' : 'Inactiva'}',
                style: TextStyle(color: Colors.white.withValues(alpha: 0.75), fontSize: 12),
              ),
            ]),
          ),
          IconButton(
            key: const Key('detail-back'),
            tooltip: 'Volver a resultados',
            icon: const Icon(Icons.arrow_back, color: Colors.white),
            onPressed: ws.clearSelection,
          ),
        ]),
        const SizedBox(height: 10),
        Wrap(spacing: 6, runSpacing: 4, children: [
          for (final g in p.groups)
            Chip(
              label: Text(Labels.groupLabel(g, groupNames),
                  style: const TextStyle(color: Colors.white, fontSize: 12)),
              backgroundColor: Labels.groupColorFor(g),
              visualDensity: VisualDensity.compact,
            ),
          if (p.visibility == 'restricted')
            const Chip(label: Text('Restringida'), visualDensity: VisualDensity.compact),
          if (p.isSynthetic)
            const Chip(label: Text('Dato sintético'), visualDensity: VisualDensity.compact),
        ]),
      ]),
    );
  }

  static String _initials(Person p) {
    final words = p.fullName.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return '?';
    return words.take(2).map((w) => w[0].toUpperCase()).join();
  }

  Widget _locationContent(BuildContext context, WorkspaceController ws, Person p) {
    final loc = p.location;
    final preview = ws.pinDragPreview;
    if (loc == null && preview == null) {
      return const Text('Sin ubicación registrada.');
    }
    if (preview != null) {
      return _livePinAddress(context, ws, p);
    }
    final l = loc!;
    final precisionColor = Labels.precisionColor(l.precisionLevel);
    final address = !l.exact
        ? 'Dirección detallada no disponible para su cuenta'
        : l.addressText ??
            [l.locality, l.municipality].whereType<String>().where((s) => s.isNotEmpty).join(', ');
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 6, runSpacing: 6, children: [
        _StatusChip(
          icon: Icons.circle,
          label: Labels.of(Labels.precision, l.precisionLevel),
          color: precisionColor,
        ),
        _StatusChip(
          icon: l.validationStatus == 'validated' ? Icons.verified : Icons.hourglass_empty,
          label: Labels.of(Labels.validation, l.validationStatus),
          color: l.validationStatus == 'validated' ? LexairColors.ok : LexairColors.muted,
        ),
      ]),
      const SizedBox(height: 8),
      _Field(
        key: const Key('detail-address'),
        icon: Icons.home_outlined,
        label: 'Dirección',
        value: address.isEmpty ? 'Sin dirección textual registrada' : address,
        emphasis: true,
      ),
      const SizedBox(height: 8),
      _ResponsiveFields([
        _Field(icon: Icons.account_balance_outlined, label: 'Municipio',
            value: l.municipality ?? ''),
        _Field(icon: Icons.location_city_outlined, label: 'Localidad',
            value: l.locality ?? ''),
        _Field(
          icon: Icons.my_location,
          label: 'Coordenadas',
          value: l.point != null
              ? '${Labels.coord(l.lat!)}, ${Labels.coord(l.lon!)}'
              : 'Ocultas (sin permiso de ubicación exacta)',
          mono: true,
        ),
        _Field(icon: Icons.zoom_in_outlined, label: 'Granularidad',
            value: Labels.of(Labels.granularity, l.addressGranularity)),
        _Field(icon: Icons.gps_fixed_outlined, label: 'Origen',
            value: Labels.of(Labels.coordSource, l.coordSource)),
        _Field(icon: Icons.update_outlined, label: 'Actualizada',
            value: _fmtDate(l.updatedAt)),
        if (l.geocodeConfidence != null)
          _Field(
            icon: Icons.gps_not_fixed_outlined,
            label: 'Confianza',
            value: '${(l.geocodeConfidence! * 100).round()} % (dirección automática)',
          ),
      ]),
      if (l.verifiedAt != null) ...[
        const SizedBox(height: 8),
        Container(
          key: const Key('detail-verification-info'),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: l.validationStatus == 'validated'
                ? LexairColors.ok.withValues(alpha: 0.08)
                : LexairColors.danger.withValues(alpha: 0.07),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
                color: l.validationStatus == 'validated'
                    ? LexairColors.ok.withValues(alpha: 0.4)
                    : LexairColors.danger.withValues(alpha: 0.4)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(l.validationStatus == 'validated' ? Icons.verified : Icons.cancel_outlined,
                  size: 16,
                  color: l.validationStatus == 'validated'
                      ? LexairColors.ok
                      : LexairColors.danger),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${l.validationStatus == 'validated' ? 'Verificada' : 'Rechazada'} por '
                  '${l.verifiedBy ?? '—'} · ${_fmtDate(l.verifiedAt)}',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
            ]),
            if (l.verificationReason != null && l.verificationReason!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('Motivo: ${l.verificationReason}',
                    key: const Key('detail-verification-reason'),
                    style: const TextStyle(fontSize: 12)),
              ),
          ]),
        ),
      ],
    ]);
  }

  /// Dirección en vivo mientras se arrastra el pin: se recalcula con cada
  /// movimiento (el controlador aplica debounce) y al soltar se guarda.
  Widget _livePinAddress(BuildContext context, WorkspaceController ws, Person p) {
    final preview = ws.pinDragPreview!;
    final rev = ws.pinReverse;
    final fresh = ws.pinReverseIsFresh;
    final saved = _savedAddress(p);
    final primary = Theme.of(context).colorScheme.primary;
    final detailParts = <String>[
      if (fresh && rev != null) ...[
        if (rev.municipality != null) 'Municipio: ${rev.municipality!.name}',
        if (rev.locality != null)
          'Localidad: ${rev.locality!.name}'
              '${rev.locality!.distanceM == null ? '' : ' · a ${Labels.distance(rev.locality!.distanceM!)}'}',
        if (rev.nearestAddress != null)
          'Dirección cercana: ${rev.nearestAddress!.label}'
              '${rev.nearestAddress!.distanceM == null ? '' : ' · a ${Labels.distance(rev.nearestAddress!.distanceM!)}'}',
      ],
    ];
    return Container(
      key: const Key('pin-live-address'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: primary.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: primary.withValues(alpha: 0.4)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.location_searching, size: 18, color: primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              fresh
                  ? (rev?.displayAddress ?? 'Este punto no tiene dirección en el catálogo local')
                  : ws.pinReverseError != null && !ws.pinReverseLoading
                      ? 'No se pudo consultar el catálogo.'
                      : 'Consultando el catálogo…',
              key: const Key('pin-live-address-text'),
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            ),
          ),
          if (!fresh && ws.pinReverseLoading)
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
        ]),
        const SizedBox(height: 6),
        SelectableText(
          '${Labels.coord(preview.latitude)}, ${Labels.coord(preview.longitude)}',
          style: const TextStyle(fontSize: 12, color: LexairColors.muted),
        ),
        if (detailParts.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(detailParts.join('\n'),
                style: const TextStyle(fontSize: 12, color: LexairColors.muted)),
          ),
        if (!fresh && ws.pinReverseError != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Sin dirección automática: ${ws.pinReverseError}',
              key: const Key('pin-live-address-error'),
              style: const TextStyle(fontSize: 12, color: LexairColors.danger),
            ),
          ),
        if (saved.isNotEmpty && saved != rev?.displayAddress)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('Dirección guardada ahora: $saved',
                style: const TextStyle(fontSize: 12, color: LexairColors.muted)),
          ),
        const Padding(
          padding: EdgeInsets.only(top: 4),
          child: Text('La dirección cercana es una sugerencia aproximada y puede ser de otra vivienda. '
              'Al soltar o pulsar Enter se guarda la ubicación pendiente de verificar.',
              key: Key('pin-live-address-warning'),
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        ),
      ]),
    );
  }

  static String _savedAddress(Person p) {
    final loc = p.location;
    if (loc == null) return '';
    return loc.addressText ??
        [loc.locality, loc.municipality].whereType<String>().where((s) => s.isNotEmpty).join(', ');
  }

  static String _fmtDate(String? iso) {
    if (iso == null || iso.isEmpty) return '';
    final d = DateTime.tryParse(iso);
    return d == null ? iso : Labels.dateTime(d);
  }
}

/// Avatar de la ficha: foto de la persona si el servidor la entrega al
/// usuario actual; si no hay foto o no hay permiso, iniciales. Con
/// `persons.write` ofrece cambiar la imagen (jpeg/png/webp ≤3 MB).
class _PhotoAvatar extends StatefulWidget {
  const _PhotoAvatar({required this.person, required this.initials, required this.canEdit});
  final Person person;
  final String initials;
  final bool canEdit;

  @override
  State<_PhotoAvatar> createState() => _PhotoAvatarState();
}

class _PhotoAvatarState extends State<_PhotoAvatar> {
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_PhotoAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.person.id != widget.person.id) {
      _bytes = null;
      _load();
    }
  }

  Future<void> _load() async {
    final id = widget.person.id;
    final bytes = await PhotoCache.I.get(id);
    if (!mounted || widget.person.id != id) return;
    setState(() => _bytes = bytes);
  }

  Future<void> _changePhoto() async {
    final ws = context.read<WorkspaceController>();
    final messenger = ScaffoldMessenger.of(context);
    final f = await FilePicker.pickFile(type: FileType.image);
    if (f == null || !mounted) return;
    try {
      final bytes = await f.readAsBytes();
      if (bytes.length > 3 * 1024 * 1024) {
        messenger.showSnackBar(const SnackBar(content: Text('La imagen supera 3 MB')));
        return;
      }
      final path = (f.path ?? '').toLowerCase();
      final mime = path.endsWith('.png')
          ? 'image/png'
          : path.endsWith('.webp')
              ? 'image/webp'
              : 'image/jpeg';
      await ws.persons.uploadPhoto(widget.person.id, bytes, mime);
      if (!mounted) return;
      setState(() => _bytes = bytes);
      messenger.showSnackBar(const SnackBar(content: Text('Foto actualizada')));
    } on ApiException catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(e.userMessage)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    final hasPhoto = bytes != null && bytes.isNotEmpty;
    return Stack(clipBehavior: Clip.none, children: [
      CircleAvatar(
        radius: 24,
        backgroundColor: Colors.white.withValues(alpha: 0.22),
        child: hasPhoto
            ? ClipOval(
                child: Image.memory(
                  bytes,
                  width: 48,
                  height: 48,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => Text(
                    widget.initials,
                    style: const TextStyle(
                        color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                ),
              )
            : Text(
                widget.initials,
                style: const TextStyle(
                    color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700),
              ),
      ),
      if (widget.canEdit)
        Positioned(
          right: -3,
          bottom: -3,
          child: Tooltip(
            message: 'Cambiar foto',
            child: Material(
              color: Theme.of(context).colorScheme.secondary,
              shape: const CircleBorder(),
              child: InkWell(
                key: const Key('detail-change-photo'),
                customBorder: const CircleBorder(),
                onTap: _changePhoto,
                child: const Padding(
                  padding: EdgeInsets.all(3),
                  child: Icon(Icons.photo_camera_outlined, size: 12, color: Colors.white),
                ),
              ),
            ),
          ),
        ),
    ]);
  }
}

/// Aviso textual: el color no es la única forma de distinguir precisión.
class _LocationNotice extends StatelessWidget {
  const _LocationNotice({super.key, required this.message});
  final String message;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: const Color(0xFFFFF3E0), borderRadius: BorderRadius.circular(12),
      border: Border.all(color: LexairColors.warn),
    ),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Icon(Icons.info_outline, size: 18, color: LexairColors.warn),
      const SizedBox(width: 8), Expanded(child: Text(message, style: const TextStyle(fontSize: 12))),
    ]),
  );
}

/// Tarjeta de sección de la ficha (fondo blanco, borde suave, título icono).
class _SectionCard extends StatelessWidget {
  const _SectionCard({super.key, required this.icon, required this.title, required this.child});
  final IconData icon;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: LexairColors.border),
        boxShadow: const [BoxShadow(color: Color(0x0A000000), blurRadius: 6, offset: Offset(0, 2))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icon, size: 17, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 6),
          Expanded(child: Text(title, style: Theme.of(context).textTheme.titleSmall)),
        ]),
        const SizedBox(height: 10),
        child,
      ]),
    );
  }
}

/// Superficie blanca sencilla para las secciones embebidas (pases, personal
/// cercano, proximidad), que ya traen su propio título.
class _Surface extends StatelessWidget {
  const _Surface({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: LexairColors.border),
      ),
      child: child,
    );
  }
}

/// Campo de la ficha: etiqueta pequeña en mayúsculas y valor seleccionable.
class _Field extends StatelessWidget {
  const _Field({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.emphasis = false,
    this.mono = false,
  });

  final IconData icon;
  final String label;
  final String value;
  final bool emphasis;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: LexairColors.field,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: LexairColors.border.withValues(alpha: 0.7)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min,
          children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 12, color: LexairColors.muted),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label.toUpperCase(),
                  style: const TextStyle(
                      fontSize: 10, fontWeight: FontWeight.w600, color: LexairColors.muted,
                      letterSpacing: 0.4),
                ),
              ),
            ]),
            const SizedBox(height: 3),
            SelectableText(
              value.isEmpty ? '—' : value,
              style: TextStyle(
                fontSize: 13,
                fontFamily: mono ? 'NotoSansMono' : null,
                fontWeight: emphasis ? FontWeight.w600 : FontWeight.w500,
                color: LexairColors.ink,
              ),
            ),
          ]),
    );
  }
}

/// Coloca los campos de dos en dos cuando el panel tiene ancho suficiente;
/// en panel estrecho van uno por línea para que nada se corte.
class _ResponsiveFields extends StatelessWidget {
  const _ResponsiveFields(this.children);
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxWidth < 330 || children.length < 2) {
        return Column(children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            children[i],
          ],
        ]);
      }
      final rows = <Widget>[];
      for (var i = 0; i < children.length; i += 2) {
        if (rows.isNotEmpty) rows.add(const SizedBox(height: 8));
        final second = i + 1 < children.length ? children[i + 1] : null;
        rows.add(Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: children[i]),
          const SizedBox(width: 8),
          Expanded(child: second ?? const SizedBox.shrink()),
        ]));
      }
      return Column(children: rows);
    });
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.icon, required this.label, required this.color});
  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 11, color: color),
        const SizedBox(width: 4),
        Text(label,
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color)),
      ]),
    );
  }
}
