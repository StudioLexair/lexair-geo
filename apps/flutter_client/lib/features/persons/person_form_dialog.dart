import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/net/api_exception.dart';
import '../../core/util/labels.dart';
import '../auth/auth_controller.dart';
import '../auth/user_profile.dart';
import '../map/workspace_controller.dart';
import 'person.dart';
import 'persons_repository.dart';

/// Alta o edición de una persona. Los grupos se gestionan como
/// pertenencias (una persona conserva su grupo de origen A/B y puede
/// pertenecer además a grupos con nombre, sin duplicarse).
/// [initialName] precarga nombre/apellidos (p. ej. el texto buscado en la
/// búsqueda global que no encontró a nadie).
Future<Person?> showPersonFormDialog(BuildContext context, Person? existing, {String? initialName}) {
  // El navegador raíz está por encima del proveedor creado por sesión. Capturar
  // la dependencia antes de abrir el diálogo evita buscarla fuera de su árbol.
  final persons = context.read<WorkspaceController>().persons;
  return showDialog<Person>(context: context, barrierDismissible: false,
      builder: (_) => _PersonFormDialog(persons: persons, existing: existing, initialName: initialName));
}

String _initialGiven(String? name) {
  final parts = (name ?? '').trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
  return parts.length > 1 ? parts.sublist(0, parts.length - 1).join(' ') : (parts.isEmpty ? '' : parts.first);
}

String _initialFamily(String? name) {
  final parts = (name ?? '').trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
  return parts.length > 1 ? parts.last : '';
}

class _PersonFormDialog extends StatefulWidget {
  const _PersonFormDialog({required this.persons, this.existing, this.initialName});
  final PersonsRepository persons;
  final Person? existing;
  final String? initialName;

  @override
  State<_PersonFormDialog> createState() => _PersonFormDialogState();
}

class _PersonFormDialogState extends State<_PersonFormDialog> {
  final _form = GlobalKey<FormState>();
  late final _code = TextEditingController(text: widget.existing?.code);
  late final _given = TextEditingController(
      text: widget.existing?.givenNames ?? _initialGiven(widget.initialName));
  late final _family = TextEditingController(
      text: widget.existing?.familyNames ?? _initialFamily(widget.initialName));
  late final _phone = TextEditingController(text: widget.existing?.phone);
  late final _notes = TextEditingController(text: widget.existing?.notes);
  late final _source = TextEditingController(text: widget.existing?.dataSource ?? 'registro_manual');
  late Set<String> _groups = {...?widget.existing?.groups};
  final _newGroupName = TextEditingController();
  List<GroupInfo> _availableGroups = const [];
  late String _consent = widget.existing?.consentStatus ?? 'pending';
  late String _visibility = widget.existing?.visibility ?? 'normal';
  String? _error;
  bool _busy = false;

  bool get _isNew => widget.existing == null;

  @override
  void initState() {
    super.initState();
    _availableGroups = context.read<AuthController>().user?.groups ?? const [];
    unawaited(_loadGroups());
  }

  Future<void> _loadGroups() async {
    try {
      final groups = await widget.persons.listGroups();
      if (!mounted) return;
      setState(() => _availableGroups = groups);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = 'No se pudo actualizar la lista de grupos: ${e.userMessage}. Se muestran los datos de la sesión, que pueden estar desactualizados.');
    } catch (_) {
      if (mounted) setState(() => _error = 'No se pudo actualizar la lista de grupos. Se muestran los datos de la sesión, que pueden estar desactualizados.');
    }
    if (mounted && _isNew && _groups.isEmpty && _availableGroups.isNotEmpty) {
      final origin = _availableGroups.where((g) => g.code == 'B' || g.code == 'A');
      if (origin.isNotEmpty) setState(() => _groups = {origin.any((g) => g.code == 'B') ? 'B' : origin.first.code});
    }
  }

  @override
  void dispose() {
    for (final c in [_code, _given, _family, _phone, _notes, _source, _newGroupName]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _opt(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

  Future<bool> _confirmSuggestions(List<PersonSuggestion>? items) async {
    final allowed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: Text(items == null ? 'No se pueden revisar duplicados' : 'Posibles coincidencias'),
        content: SizedBox(width: 440, child: SingleChildScrollView(child: Column(
          mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(items == null
                ? 'Su cuenta no tiene permiso para buscar fichas. No se puede comprobar si ya existe una persona parecida.'
                : 'Estos nombres son parecidos, pero eso no confirma que sean la misma persona. Revise antes de crear.'),
            if (items != null) ...[
              const SizedBox(height: 8),
              for (final item in items) ListTile(
                dense: true,
                title: Text('${item.givenNames} ${item.familyNames}'),
                subtitle: Text('${item.code} · ${item.isActive ? 'Activa' : 'Inactiva'}'),
              ),
              const Text('Solo se muestran hasta 10 fichas visibles para su cuenta.'),
            ],
          ],
        ))),
        actions: [
          TextButton(key: const Key('pf-suggest-cancel'),
            onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Volver y revisar')),
          FilledButton(key: const Key('pf-suggest-continue'),
            onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Continuar de todos modos')),
        ],
      ),
    );
    return allowed == true;
  }

  Future<void> _save() async {
    if (!(_form.currentState?.validate() ?? false)) {
      setState(() => _error = 'Revise los campos obligatorios o con formato incorrecto. Desplace el formulario para verlos.');
      return;
    }
    if (!_groups.contains('A') && !_groups.contains('B')) {
      setState(() => _error = 'Seleccione al menos un ${context.read<AuthController>().user?.groupTerms.lowerSingular ?? 'grupo'} de origen (A o B)');
      return;
    }
    final repo = widget.persons;
    final canGroups = context.read<AuthController>().user?.can('groups.manage') ?? false;
    final canCreateGroup = canGroups;
    final body = <String, dynamic>{
      'givenNames': _given.text.trim(),
      'familyNames': _family.text.trim(),
      'phone': _opt(_phone),
      'notes': _opt(_notes),
      'consentStatus': _consent,
      'visibility': _visibility,
      'dataSource': _source.text.trim(),
    };
    setState(() { _busy = true; _error = null; });
    try {
      if (_isNew) {
        final given = _given.text.trim();
        final family = _family.text.trim();
        final canRead = context.read<AuthController>().user?.can('persons.read') ?? false;
        final List<PersonSuggestion>? matches = canRead ? await repo.suggestDuplicates(given, family) : null;
        if (!mounted) return;
        if (matches == null || matches.isNotEmpty) {
          if (!await _confirmSuggestions(matches)) return;
        }
        if (!mounted) return;
        // El usuario puede editar mientras se consulta o está abierto el aviso.
        if (_given.text.trim() != given || _family.text.trim() != family) {
          setState(() => _error = 'El nombre cambió durante la revisión. Vuelva a guardar para revisarlo de nuevo.');
          return;
        }
      }
      // Grupo con nombre nuevo: se crea primero en el servidor («Estudiantes»,
      // «Profesores»…) y queda seleccionado antes de guardar la persona.
      if (canCreateGroup && _newGroupName.text.trim().isNotEmpty) {
        final createdGroup = await repo.createGroup(_newGroupName.text.trim());
        if (!mounted) return;
        setState(() {
          if (!_availableGroups.any((g) => g.code == createdGroup.code)) {
            _availableGroups = [..._availableGroups, createdGroup];
          }
          _groups = {..._groups, createdGroup.code};
          _newGroupName.clear(); // Si falla la ficha, no volver a crearlo al reintentar.
        });
      }
      Person p;
      if (_isNew) {
        p = await repo.create({...body, 'code': _code.text.trim().toUpperCase(), 'groups': _groups.toList()});
      } else {
        p = await repo.update(widget.existing!.id, body);
        final changed = _groups.length != p.groups.length || !_groups.containsAll(p.groups);
        if (changed && canGroups) p = await repo.setGroups(p.id, _groups.toList()..sort());
      }
      if (mounted) Navigator.of(context).pop(p);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.userMessage);
    } catch (_) {
      if (mounted) setState(() => _error = 'No se pudo completar el guardado. Compruebe la conexión y busque la ficha antes de reintentar.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = context.read<AuthController>().user;
    final terms = user?.groupTerms ?? const GroupTerms();
    final canGroups = _isNew || (user?.can('groups.manage') ?? false);
    final canCreateGroup = user?.can('groups.manage') ?? false;
    final shownGroups = _availableGroups;
    return AlertDialog(
      title: Text(_isNew ? 'Nueva persona' : 'Editar ${widget.existing!.code}'),
      content: SizedBox(
        width: 460,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (_isNew)
                TextFormField(
                  key: const Key('pf-code'),
                  controller: _code,
                  decoration: const InputDecoration(labelText: 'Código *'),
                  validator: (v) => RegExp(r'^[A-Z0-9][A-Z0-9-]{2,31}$').hasMatch((v ?? '').trim().toUpperCase())
                      ? null
                      : '3–32 caracteres: A-Z, 0-9 o guion',
                ),
              TextFormField(key: const Key('pf-given'), controller: _given,
                  decoration: const InputDecoration(labelText: 'Nombre(s) *'), validator: _req),
              TextFormField(key: const Key('pf-family'), controller: _family,
                  decoration: const InputDecoration(labelText: 'Apellidos *'), validator: _req),
              TextFormField(
                controller: _phone,
                decoration: const InputDecoration(labelText: 'Teléfono'),
                validator: (v) => (v ?? '').trim().isEmpty || RegExp(r'^[0-9 +()-]{5,25}$').hasMatch(v!.trim())
                    ? null
                    : 'Formato no válido',
              ),
              TextFormField(controller: _notes, maxLines: 2, decoration: const InputDecoration(labelText: 'Notas')),
              TextFormField(controller: _source, decoration: const InputDecoration(labelText: 'Fuente del dato *'),
                  validator: (v) => (v ?? '').trim().length < 2 ? 'Obligatoria' : null),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: Text('${terms.plural}:', style: Theme.of(context).textTheme.labelLarge),
              ),
              const SizedBox(height: 4),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final g in shownGroups)
                  FilterChip(
                    key: Key('pf-group-${g.code}'),
                    avatar: CircleAvatar(radius: 6, backgroundColor: _hexColor(g.colorHex)),
                    label: Text(terms.name(g.code, g.name)),
                    selected: _groups.contains(g.code),
                    onSelected: canGroups
                        ? (s) => setState(() => _groups = s
                            ? ({..._groups, g.code})
                            : ({..._groups}..remove(g.code)))
                        : null,
                  ),
              ]),
              if (canCreateGroup) ...[
                const SizedBox(height: 10),
                TextField(
                  key: const Key('pf-new-group-name'),
                  controller: _newGroupName,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'Crear ${terms.lowerSingular} con nombre (opcional)',
                    hintText: 'Ej.: Estudiantes, Profesores…',
                    helperText: 'Al guardar, se crea el ${terms.lowerSingular} con ese nombre y la persona '
                        'queda asignada a él. La ficha conserva además su ${terms.lowerSingular} de origen A o B.',
                    isDense: true,
                  ),
                ),
              ],
              Row(children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _consent,
                    decoration: const InputDecoration(labelText: 'Consentimiento'),
                    items: [for (final e in Labels.consent.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                    onChanged: (v) => _consent = v ?? _consent,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _visibility,
                    decoration: const InputDecoration(labelText: 'Visibilidad'),
                    items: const [
                      DropdownMenuItem(value: 'normal', child: Text('Normal')),
                      DropdownMenuItem(value: 'restricted', child: Text('Restringida')),
                    ],
                    onChanged: (v) => _visibility = v ?? _visibility,
                  ),
                ),
              ]),
            ]),
          ),
        ),
      ),
      actions: [
        if (_error != null) SizedBox(width: double.infinity, child: Text(_error!, key: const Key('pf-error'), style: const TextStyle(color: Colors.red))),
        TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(), child: const Text('Cancelar')),
        FilledButton(key: const Key('pf-save'), onPressed: _busy ? null : _save, child: Text(_busy ? 'Guardando…' : 'Guardar')),
      ],
    );
  }

  static String? _req(String? v) => (v ?? '').trim().isEmpty ? 'Obligatorio' : null;

  static Color _hexColor(String hex) {
    final clean = hex.replaceAll('#', '');
    final v = int.tryParse(clean, radix: 16);
    return v == null ? Colors.blue : Color(0xFF000000 | v);
  }
}
