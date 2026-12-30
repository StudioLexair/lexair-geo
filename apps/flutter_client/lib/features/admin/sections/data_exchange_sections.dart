import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../auth/auth_controller.dart';
import '../../auth/user_profile.dart';

import '../../../core/net/api_exception.dart';
import '../../../core/util/labels.dart';
import '../admin_repository.dart';
import '../admin_widgets.dart';
import 'import_preview_table.dart';

/// Archivo escogido por el sistema o por un selector simulado en pruebas.
typedef ImportFile = ({String name, Future<Uint8List> Function() readAsBytes});
typedef ImportFilePicker = Future<ImportFile?> Function(List<String> extensions);

Future<ImportFile?> _systemFilePicker(List<String> extensions) async {
  final file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: extensions);
  return file == null ? null : (name: file.name, readAsBytes: file.readAsBytes);
}

/// 6. Importación: primero validación (dry-run) y luego importación.
class ImportSection extends StatefulWidget {
  const ImportSection({super.key, required this.repo, this.pickFile});
  final AdminRepository repo;
  final ImportFilePicker? pickFile;

  @override
  State<ImportSection> createState() => _ImportSectionState();
}

class _ImportSectionState extends State<ImportSection> {
  String? _csvFilename;
  String? _xmlFilename;
  String? _csv;
  String? _xml;
  String? _group;
  String? _classification;
  List<GroupInfo> _availableGroups = const [];
  String? _groupsWarning;
  Json? _result;
  List<List<String>>? _reviewRows;
  String? _reviewSheet;
  bool _reviewIsPdf = false;
  Json? _xmlResult;
  String? _error;
  bool _busy = false;
  bool _geocodeStreets = true;

  @override
  void initState() {
    super.initState();
    final user = context.read<AuthController>().user;
    _availableGroups = user?.groups ?? const [];
    if (user?.can('persons.read') ?? false) unawaited(_loadGroups());
  }

  Future<void> _loadGroups() async {
    try {
      final groups = (await widget.repo.groups()).map(GroupInfo.fromJson).toList();
      if (!mounted) return;
      setState(() {
        _availableGroups = groups;
        _groupsWarning = null;
        // Si una selección ya no existe, se invalida cualquier validación previa.
        if (_group != null && !groups.any((g) => g.code == _group)) _group = null;
        if (_classification != null && !groups.any((g) => g.code == _classification)) _classification = null;
        _result = null;
        _xmlResult = null;
      });
    } catch (_) {
      if (mounted) setState(() => _groupsWarning = 'No se pudo actualizar la lista de grupos; se usan los datos de la sesión, que podrían estar desactualizados.');
    }
  }

  Future<void> _pick() async {
    try {
      final f = await (widget.pickFile ?? _systemFilePicker)(const ['csv']);
      if (f == null) return;
      final bytes = await f.readAsBytes();
      if (!mounted) return;
      if (bytes.length > 20 * 1024 * 1024) throw const FormatException('El fichero supera 20 MB');
      final text = utf8.decode(bytes, allowMalformed: false);
      setState(() { _csvFilename = f.name; _csv = text; _result = null; _reviewRows = null; _reviewSheet = null; _reviewIsPdf = false; _error = null; });
    } on FormatException catch (e) {
      if (mounted) setState(() { _csv = null; _csvFilename = null; _result = null; _reviewRows = null; _reviewSheet = null; _reviewIsPdf = false; _error = e.message == 'El fichero supera 20 MB' ? e.message : 'El CSV no está codificado en UTF-8.'; });
    } catch (_) {
      if (mounted) setState(() { _csv = null; _csvFilename = null; _result = null; _reviewRows = null; _reviewSheet = null; _reviewIsPdf = false; _error = 'No se pudo leer el fichero CSV.'; });
    }
  }

  Future<void> _pickOffice(String format) async {
    try {
      final f = await (widget.pickFile ?? _systemFilePicker)([format]);
      if (f == null || !mounted) return;
      setState(() { _busy = true; _error = null; _csv = null; _csvFilename = null; _result = null; _reviewRows = null; _reviewSheet = null; _reviewIsPdf = false; });
      final bytes = await f.readAsBytes();
      if (bytes.length > (format == 'xls' || format == 'pdf' ? 5 : 10) * 1024 * 1024) throw const FormatException('El fichero supera el límite permitido');
      final result = switch (format) {
        'docx' => await widget.repo.previewWord(bytes),
        'xls' => await widget.repo.previewXls(bytes),
        'pdf' => await widget.repo.previewPdf(bytes),
        _ => await widget.repo.previewXlsx(bytes),
      };
      final csv = result['csv'];
      final allRows = result['allRows'];
      final total = result['total'];
      final sheet = result['sheet'];
      if (csv is! String || sheet is! String || total is! int ||
          allRows is! List || total < 1 || total > 5000 || allRows.length != total + 1) {
        throw const FormatException('La API no proporcionó una vista previa completa. Actualice el servidor.');
      }
      final rows = <List<String>>[];
      for (final row in allRows) {
        if (row is! List || row.isEmpty || row.length > 64 || row.any((v) => v is! String)) {
          throw const FormatException('La vista previa contiene filas inválidas.');
        }
        final values = row.cast<String>().toList();
        if (rows.isNotEmpty && values.length != rows.first.length) {
          throw const FormatException('La vista previa contiene filas inconsistentes.');
        }
        rows.add(values);
      }
      if (mounted) {
        setState(() {
          _csv = csv; _csvFilename = f.name; _reviewRows = rows; _reviewSheet = sheet; _reviewIsPdf = format == 'pdf';
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.userMessage);
    } on FormatException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'No se pudo leer o convertir el fichero.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickXml() async {
    try {
      final f = await (widget.pickFile ?? _systemFilePicker)(const ['xml']);
      if (f == null) return;
      final bytes = await f.readAsBytes();
      if (!mounted) return;
      if (bytes.length > 30 * 1024 * 1024) throw const FormatException('El fichero supera 30 MB');
      final text = utf8.decode(bytes, allowMalformed: false);
      setState(() { _xmlFilename = f.name; _xml = text; _xmlResult = null; _error = null; });
    } on FormatException catch (e) {
      if (mounted) setState(() { _xml = null; _xmlFilename = null; _xmlResult = null; _error = e.message == 'El fichero supera 30 MB' ? e.message : 'El XML no está codificado en UTF-8.'; });
    } catch (_) {
      if (mounted) setState(() { _xml = null; _xmlFilename = null; _xmlResult = null; _error = 'No se pudo leer el fichero XML.'; });
    }
  }

  Color _classificationColor() {
    final code = _classification;
    if (code == null) return Labels.groupColor(const []);
    final groups = _availableGroups.where((g) => g.code == code);
    if (groups.isEmpty) return Labels.groupColorFor(code);
    final hex = groups.first.colorHex.replaceFirst('#', '');
    final value = hex.length == 6 ? int.tryParse(hex, radix: 16) : null;
    return value == null ? Labels.groupColorFor(code) : Color(0xFF000000 | value);
  }

  String _groupName(String code) {
    final matching = _availableGroups.where((g) => g.code == code);
    if (matching.isEmpty) return code;
    final g = matching.first;
    return context.read<AuthController>().user?.groupTerms.name(g.code, g.name) ?? g.name;
  }

  Future<bool> _confirmImport(String group, String? classification) async => await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
    title: const Text('Confirmar importación'),
    content: Text('Origen: ${_groupName(group)} ($group)\n'
        'Grupo adicional: ${classification == null ? 'ninguno' : '${_groupName(classification)} ($classification)'}\n\n'
        'Se importarán las filas válidas. Los códigos que ya existan pueden actualizar nombres y otros datos; las coordenadas pueden sustituir ubicaciones anteriores. Una interrupción puede dejar lotes importados. Revise la validación y haga una copia independiente antes de continuar.'),
    actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
      FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Importar'))],
  )) == true;

  Future<void> _sendXml(bool dryRun) async {
    final group = _group;
    final classification = _classification;
    final xml = _xml;
    final filename = _xmlFilename;
    final geocodeStreets = _geocodeStreets;
    if (group == null || xml == null || filename == null) return;
    bool isCurrent() => _group == group && _classification == classification &&
        _xml == xml && _xmlFilename == filename && _geocodeStreets == geocodeStreets;
    if (!dryRun && !await _confirmImport(group, classification)) return;
    if (!mounted || !isCurrent()) return;
    setState(() { _busy = true; _error = null; if (dryRun) _xmlResult = null; });
    try {
      final r = await widget.repo.importReclusosXml(xml, group: group, dryRun: dryRun, filename: filename,
          classification: classification, geocodeStreets: geocodeStreets);
      if (!mounted) return;
      if (!isCurrent()) {
        if (!dryRun) setState(() => _error = 'La selección cambió mientras se importaba. Revise el historial antes de continuar.');
        return;
      }
      if (classification != null && r['classification'] != classification) {
        throw const FormatException('El servidor no confirmó el grupo adicional. Actualice el servidor antes de importar.');
      }
      if (mounted) setState(() => _xmlResult = r);
    } on FormatException catch (e) {
      if (mounted) setState(() { _xmlResult = null; _error = dryRun ? e.message : '${e.message} La operación pudo ser parcial; revise antes de reintentar.'; });
    } on ApiException catch (e) {
      if (mounted) setState(() { _xmlResult = null; _error = dryRun ? e.userMessage : '${e.userMessage} La operación pudo ser parcial; revise antes de reintentar.'; });
    } catch (_) {
      if (mounted) setState(() { _xmlResult = null; _error = 'No se pudo completar. La importación puede haber sido parcial; revise el historial antes de reintentar.'; });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send(bool dryRun) async {
    final group = _group;
    final classification = _classification;
    final csv = _csv;
    final filename = _csvFilename;
    if (group == null || csv == null || filename == null) return;
    bool isCurrent() => _group == group && _classification == classification && _csv == csv && _csvFilename == filename;
    if (!dryRun && !await _confirmImport(group, classification)) return;
    if (!mounted || !isCurrent()) return;
    setState(() { _busy = true; _error = null; if (dryRun) _result = null; });
    try {
      final r = await widget.repo.importCsv(csv, group: group, dryRun: dryRun, filename: filename, classification: classification);
      if (!mounted) return;
      if (!isCurrent()) {
        if (!dryRun) setState(() => _error = 'La selección cambió mientras se importaba. Revise el historial antes de continuar.');
        return;
      }
      if (classification != null && r['classification'] != classification) {
        throw const FormatException('El servidor no confirmó el grupo adicional. Actualice el servidor antes de importar.');
      }
      if (mounted) setState(() => _result = r);
    } on FormatException catch (e) {
      if (mounted) setState(() { _result = null; _error = dryRun ? e.message : '${e.message} La operación pudo ser parcial; revise antes de reintentar.'; });
    } on ApiException catch (e) {
      if (mounted) setState(() { _result = null; _error = dryRun ? e.userMessage : '${e.userMessage} La operación pudo ser parcial; revise antes de reintentar.'; });
    } catch (_) {
      if (mounted) setState(() { _result = null; _error = 'No se pudo completar. La importación puede haber sido parcial; revise el historial antes de reintentar.'; });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _changeGroup(String? value) {
    final next = value == null || value.isEmpty ? null : value;
    if (next == _group) return;
    setState(() { _group = next; _result = null; _xmlResult = null; _error = null; });
  }

  void _changeClassification(String? value) {
    final next = value == null || value.isEmpty ? null : value;
    if (next == _classification) return;
    setState(() { _classification = next; _result = null; _xmlResult = null; _error = null; });
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthController>().user;
    final r = _result;
    final errors = r == null ? const <Json>[] : itemsOf(r, 'errors');
    final x = _xmlResult;
    final xErrors = x == null ? const <Json>[] : itemsOf(x, 'errors');
    return ListView(padding: const EdgeInsets.all(20), children: [
      Text('Importar datos', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 12),
      const Text('Seleccione el grupo de origen: determina quién podrá acceder a las fichas importadas. Sin selección no se pueden validar ni importar.'),
      const SizedBox(height: 8),
      Row(children: [
        Icon(Icons.circle, key: const Key('import-group-color'), size: 16,
          color: Labels.groupColor(_group == null ? const [] : [_group!])),
        const SizedBox(width: 8),
        DropdownButton<String>(
          key: const Key('import-group'),
          value: _group ?? '',
          items: [
            const DropdownMenuItem(value: '', child: Text('Sin selección')),
            for (final g in _availableGroups)
              if (g.code == 'A' || g.code == 'B')
                DropdownMenuItem(value: g.code, child: Text(user?.groupTerms.name(g.code, g.name) ?? g.name)),
          ],
          onChanged: _busy ? null : _changeGroup,
        ),
      ]),
      if (_groupsWarning != null) Text(_groupsWarning!, style: const TextStyle(color: Colors.orange)),
      if (user?.can('groups.manage') ?? false) ...[
        const SizedBox(height: 8),
        const Text('Grupo adicional (opcional): clasifica las fichas; no cambia sus permisos de origen.'),
        Row(children: [
          Icon(Icons.circle, key: const Key('import-classification-color'), size: 16,
            color: _classificationColor()),
          const SizedBox(width: 8),
          DropdownButton<String>(
            key: const Key('import-classification'),
            value: _classification ?? '',
            items: [
              const DropdownMenuItem(value: '', child: Text('Sin grupo adicional')),
              for (final g in _availableGroups)
                if (g.code != 'A' && g.code != 'B')
                  DropdownMenuItem(value: g.code, child: Text(user?.groupTerms.name(g.code, g.name) ?? g.name)),
            ],
            onChanged: _busy ? null : _changeClassification,
          ),
          IconButton(key: const Key('import-refresh-groups'), tooltip: 'Actualizar grupos',
            onPressed: _busy || !(user?.can('persons.read') ?? false) ? null : _loadGroups,
            icon: const Icon(Icons.refresh)),
        ]),
      ],
      const SizedBox(height: 12),
      Text('Libro XML especializado', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      const Text('Se admiten CSV UTF-8, XLS y XLSX de una hoja, DOCX con una tabla, PDF textual simple y el XML específico de reclusos.'),
      const SizedBox(height: 8),
      const Text('Libro exportado por el registro penitenciario (hojas Hoja1 y '
          'BBDD_CON_DIRECCION). Reconoce NIDENTIDAD, nombres, apellidos, fecha de ingreso, '
          'unidad, provincia, municipio, consejo popular, CDR y dirección. Crea la ficha de '
          'interno de cada persona. Al buscar entre calles, el punto es aproximado y no identifica una vivienda; '
          'si no se encuentra un tramo único, se conserva solo una ubicación municipal aproximada.'),
      const SizedBox(height: 12),
      Row(children: [
        OutlinedButton.icon(
          key: const Key('pick-reclusos-xml'),
          onPressed: _busy ? null : _pickXml,
          icon: const Icon(Icons.table_view),
          label: const Text('Elegir libro XML'),
        ),
        const SizedBox(width: 12),
        Expanded(child: Text(_xml != null ? (_xmlFilename ?? '') : 'Ningún libro seleccionado')),
      ]),
      const SizedBox(height: 12),
      CheckboxListTile(
        key: const Key('xml-between-streets'),
        contentPadding: EdgeInsets.zero,
        title: const Text('Buscar la calle entre sus dos entrecalles'),
        subtitle: const Text('Máximo 200 filas por libro. Puede tardar varios minutos; '
            'las coincidencias ambiguas o faltantes se avisan y no son viviendas verificadas.'),
        value: _geocodeStreets,
        onChanged: _busy ? null : (value) => setState(() {
          _geocodeStreets = value ?? false; _xmlResult = null;
        }),
      ),
      Row(children: [
        OutlinedButton(
          key: const Key('validate-reclusos-xml'),
          onPressed: _group == null || _xml == null || _busy ? null : () => _sendXml(true),
          child: const Text('1. Validar'),
        ),
        const SizedBox(width: 12),
        FilledButton(
          key: const Key('import-reclusos-xml'),
          onPressed: _group == null || x == null || x['dryRun'] != true || (x['okRows'] as num) == 0 || _busy
              ? null : () => _sendXml(false),
          child: const Text('2. Importar datos'),
        ),
      ]),
      if (x != null) ...[
        const SizedBox(height: 12),
        Text('${x['dryRun'] == true ? 'Validación' : 'Importación'}: ${x['status']} · '
            'hoja usada: ${x['sheet']} · ${x['totalRows']} filas · ${x['okRows']} válidas · '
            '${x['inmates']} internos · ${x['located']} con ubicación · ${x['errorRows']} con avisos'),
        if (x['geocodeStreets'] == true)
          Text('Tramos encontrados: ${x['streetCandidates']} · '
              'tramos guardados: ${x['streetApplied']} · sin tramo único: ${x['streetUnresolved']}. '
              'Los puntos son aproximados, no viviendas verificadas.'),
        for (final e in xErrors.take(50))
          Text('Fila ${e['row']}: ${e['message'] ?? e['reason']}', style: const TextStyle(fontSize: 12)),
      ],
      const Divider(height: 40),
      Text('Importar personas (CSV, Excel, DOCX o PDF)', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 8),
      const Text('Columnas obligatorias: code, given_names, family_names, data_source. Opcionales: phone, '
          'notes, cdr, defense_zone, lat, lon, address_text, municipality, precision_level, '
          'consent_status. Codificación UTF-8; máximo 50 000 filas. Las ubicaciones importadas '
          'nunca quedan como «exacta verificada».'),
      const SizedBox(height: 12),
      const Text('XLS y XLSX: una sola hoja y códigos y teléfonos como texto. DOCX: una tabla simple. PDF: una página con texto seleccionable y columnas alineadas; no admite escaneos. La extracción puede diferir del aspecto visual: compare todas las páginas de la vista previa con el original.'),
      const SizedBox(height: 8),
      Wrap(spacing: 12, children: [
        OutlinedButton.icon(key: const Key('pick-import-csv'), onPressed: _busy ? null : _pick, icon: const Icon(Icons.attach_file), label: const Text('Elegir CSV')),
        OutlinedButton.icon(key: const Key('pick-xlsx'), onPressed: _busy ? null : () => _pickOffice('xlsx'), icon: const Icon(Icons.table_view), label: const Text('Elegir XLSX')),
        OutlinedButton.icon(key: const Key('pick-xls'), onPressed: _busy ? null : () => _pickOffice('xls'), icon: const Icon(Icons.table_view), label: const Text('Elegir XLS')),
        OutlinedButton.icon(key: const Key('pick-pdf'), onPressed: _busy ? null : () => _pickOffice('pdf'), icon: const Icon(Icons.picture_as_pdf), label: const Text('Elegir PDF')),
        OutlinedButton.icon(key: const Key('pick-docx'), onPressed: _busy ? null : () => _pickOffice('docx'), icon: const Icon(Icons.description), label: const Text('Elegir DOCX')),
      ]),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: Text(_csvFilename ?? 'Ningún fichero seleccionado')),
      ]),
      if (_reviewRows != null) ...[
        const SizedBox(height: 12),
        ImportPreviewTable(rows: _reviewRows!, label: _reviewSheet!, isPdf: _reviewIsPdf),
      ],
      const SizedBox(height: 12),
      Row(children: [
        OutlinedButton(key: const Key('validate-import-csv'), onPressed: _group == null || _csv == null || _busy ? null : () => _send(true), child: const Text('1. Validar')),
        const SizedBox(width: 12),
        FilledButton(
          key: const Key('commit-import-csv'),
          onPressed: _group == null || r == null || r['dryRun'] != true || (r['okRows'] as num) == 0 || _busy ? null : () => _send(false),
          child: const Text('2. Importar filas válidas'),
        ),
      ]),
      if (_busy) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
      if (_error != null) Padding(padding: const EdgeInsets.only(top: 12),
          child: Text(_error!, style: const TextStyle(color: Colors.red))),
      if (r != null) ...[
        const SizedBox(height: 16),
        Text('${r['dryRun'] == true ? 'Validación' : 'Importación'}: ${r['status']} · '
            '${r['totalRows']} filas · ${r['okRows']} válidas · ${r['errorRows']} con errores'),
        for (final e in errors.take(100))
          Text('Línea ${e['line']}${e['code'] == null ? '' : ' (${e['code']})'}: '
              '${((e['errors'] as List<dynamic>?) ?? const []).join('; ')}', style: const TextStyle(fontSize: 12)),
      ],
    ]);
  }
}

/// 7. Historial de importaciones.
class ImportHistorySection extends StatelessWidget {
  const ImportHistorySection({super.key, required this.repo});
  final AdminRepository repo;

  @override
  Widget build(BuildContext context) => AsyncSection<List<Json>>(
      changes: repo.api.dataChanges,
    title: 'Historial de importaciones',
    load: repo.imports,
    builder: (context, items, _) => items.isEmpty
        ? const Center(child: Text('Sin importaciones'))
        : ListView(children: [
            for (final j in items)
              ListTile(
                dense: true,
                leading: Icon(j['dryRun'] == true ? Icons.rule : Icons.upload_file),
                title: Text('${j['filename']} → ${context.watch<AuthController>().user?.groupDisplay('${j['targetGroup']}') ?? j['targetGroup']} · ${j['status']}'),
                subtitle: Text('${fmtDate(j['createdAt'])} · ${j['createdBy'] ?? ''} · '
                    '${j['okRows']}/${j['totalRows']} válidas · ${j['errorRows']} errores'
                    '${j['dryRun'] == true ? ' · solo validación' : ''}'),
              ),
          ]),
  );
}

/// 8. Exportación CSV autorizada (auditada en el servidor, máx. 50 000 filas).
class ExportSection extends StatefulWidget {
  const ExportSection({super.key, required this.repo});
  final AdminRepository repo;

  @override
  State<ExportSection> createState() => _ExportSectionState();
}

class _ExportSectionState extends State<ExportSection> {
  String _groups = 'A,B';
  bool _inactive = false;
  String? _msg;

  Future<void> _export() async {
    setState(() => _msg = 'Generando…');
    try {
      final csv = await widget.repo.exportCsv({'groups': _groups, 'includeInactive': '$_inactive'});
      final stamp = DateTime.now().toIso8601String().substring(0, 10);
      final uri = await FilePicker.saveFile(
        fileName: 'lexair_personas_$stamp.csv',
        bytes: Uint8List.fromList(utf8.encode(csv)),
        mimeType: 'text/csv',
      );
      setState(() => _msg = uri == null ? 'Exportación cancelada' : 'Exportación guardada');
    } on ApiException catch (e) {
      setState(() => _msg = e.userMessage);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(20), children: [
    Text('Exportar personas (CSV)', style: Theme.of(context).textTheme.titleLarge),
    const SizedBox(height: 8),
    Text('Solo se exportan los ${context.watch<AuthController>().user?.groupTerms.lowerPlural ?? 'grupos'} y campos que su rol permite ver. Cada exportación queda '
        'registrada en la auditoría. Trate el fichero como información sensible.'),
    Row(children: [
      DropdownButton<String>(
        value: _groups,
        items: [
          DropdownMenuItem(value: 'A,B', child: Text('${context.watch<AuthController>().user?.groupTerms.plural ?? 'Grupos'} A y B')),
          DropdownMenuItem(value: 'A', child: Text(context.watch<AuthController>().user?.groupDisplay('A') ?? 'Grupo A')),
          DropdownMenuItem(value: 'B', child: Text(context.watch<AuthController>().user?.groupDisplay('B') ?? 'Grupo B')),
        ],
        onChanged: (v) => setState(() => _groups = v ?? 'A,B'),
      ),
      const SizedBox(width: 16),
      Checkbox(value: _inactive, onChanged: (v) => setState(() => _inactive = v ?? false)),
      const Text('Incluir inactivas'),
    ]),
    const SizedBox(height: 12),
    Align(alignment: Alignment.centerLeft,
        child: FilledButton.icon(onPressed: _export, icon: const Icon(Icons.download), label: const Text('Exportar'))),
    if (_msg != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_msg!)),
  ]);
}
