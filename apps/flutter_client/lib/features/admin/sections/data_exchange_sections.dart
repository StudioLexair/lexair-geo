import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../auth/auth_controller.dart';

import '../../../core/net/api_exception.dart';
import '../admin_repository.dart';
import '../admin_widgets.dart';

/// 6. Importación CSV: primero validación (dry-run) y luego importación.
class ImportSection extends StatefulWidget {
  const ImportSection({super.key, required this.repo});
  final AdminRepository repo;

  @override
  State<ImportSection> createState() => _ImportSectionState();
}

class _ImportSectionState extends State<ImportSection> {
  String? _csvFilename;
  String? _xmlFilename;
  String? _csv;
  String? _xml;
  String _group = 'A';
  Json? _result;
  List<List<String>>? _xlsxSample;
  String? _xlsxSheet;
  List<List<String>>? _pdfRows;
  int _pdfPage = 0;
  static const int _pdfPageSize = 20;
  Json? _xmlResult;
  String? _error;
  bool _busy = false;
  bool _geocodeStreets = true;

  Future<void> _pick() async {
    try {
      final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: const ['csv']);
      if (f == null) return;
      final bytes = await f.readAsBytes();
      if (!mounted) return;
      if (bytes.length > 20 * 1024 * 1024) throw const FormatException('El fichero supera 20 MB');
      final text = utf8.decode(bytes, allowMalformed: false);
      setState(() { _csvFilename = f.name; _csv = text; _result = null; _xlsxSample = null; _xlsxSheet = null; _pdfRows = null; _pdfPage = 0; _error = null; });
    } on FormatException catch (e) {
      if (mounted) setState(() { _csv = null; _csvFilename = null; _result = null; _xlsxSample = null; _xlsxSheet = null; _pdfRows = null; _pdfPage = 0; _error = e.message == 'El fichero supera 20 MB' ? e.message : 'El CSV no está codificado en UTF-8.'; });
    } catch (_) {
      if (mounted) setState(() { _csv = null; _csvFilename = null; _result = null; _xlsxSample = null; _xlsxSheet = null; _pdfRows = null; _pdfPage = 0; _error = 'No se pudo leer el fichero CSV.'; });
    }
  }

  Future<void> _pickOffice(String format) async {
    try {
      final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: [format]);
      if (f == null || !mounted) return;
      setState(() { _busy = true; _error = null; _csv = null; _csvFilename = null; _result = null; _xlsxSample = null; _xlsxSheet = null; _pdfRows = null; _pdfPage = 0; });
      final bytes = await f.readAsBytes();
      if (bytes.length > (format == 'xls' || format == 'pdf' ? 5 : 10) * 1024 * 1024) throw const FormatException('El fichero supera el límite permitido');
      final result = switch (format) {
        'docx' => await widget.repo.previewWord(bytes),
        'xls' => await widget.repo.previewXls(bytes),
        'pdf' => await widget.repo.previewPdf(bytes),
        _ => await widget.repo.previewXlsx(bytes),
      };
      final csv = result['csv'];
      final sample = result['sample'];
      if (csv is! String || sample is! List || result['sheet'] is! String) throw const FormatException('Respuesta inválida');
      final rows = sample.map((r) => (r as List).map((v) => v.toString()).toList()).toList();
      List<List<String>>? pdfRows;
      if (format == 'pdf') {
        final allRows = result['allRows'];
        if (allRows is! List || allRows.length < 2 || allRows.length > 5001) throw const FormatException('Respuesta PDF inválida');
        pdfRows = allRows.map((r) => (r as List).map((v) => v.toString()).toList()).toList();
        if (pdfRows.any((row) => row.length != pdfRows!.first.length)) throw const FormatException('Filas PDF inconsistentes');
      }
      if (mounted) setState(() { _csv = csv; _csvFilename = f.name; _xlsxSample = rows; _xlsxSheet = result['sheet'] as String; _pdfRows = pdfRows; _pdfPage = 0; });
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
      final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: const ['xml']);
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

  Future<bool> _confirmImport() async => await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
    title: const Text('Confirmar importación'),
    content: const Text('Se importarán las filas válidas. Los códigos que ya existan pueden actualizar nombres y otros datos; las coordenadas pueden sustituir ubicaciones anteriores. Una interrupción puede dejar lotes importados. Revise la validación y haga una copia independiente antes de continuar.'),
    actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
      FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Importar'))],
  )) == true;

  Future<void> _sendXml(bool dryRun) async {
    if (!dryRun && !await _confirmImport()) return;
    if (!mounted) return;
    setState(() { _busy = true; _error = null; if (dryRun) _xmlResult = null; });
    try {
      final r = await widget.repo.importReclusosXml(_xml!, group: _group, dryRun: dryRun, filename: _xmlFilename!,
          geocodeStreets: _geocodeStreets);
      if (mounted) setState(() => _xmlResult = r);
    } on ApiException catch (e) {
      if (mounted) setState(() { _xmlResult = null; _error = dryRun ? e.userMessage : '${e.userMessage} La operación pudo ser parcial; revise antes de reintentar.'; });
    } catch (_) {
      if (mounted) setState(() { _xmlResult = null; _error = 'No se pudo completar. La importación puede haber sido parcial; revise el historial antes de reintentar.'; });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send(bool dryRun) async {
    if (!dryRun && !await _confirmImport()) return;
    if (!mounted) return;
    setState(() { _busy = true; _error = null; if (dryRun) _result = null; });
    try {
      final r = await widget.repo.importCsv(_csv!, group: _group, dryRun: dryRun, filename: _csvFilename!);
      if (mounted) setState(() => _result = r);
    } on ApiException catch (e) {
      if (mounted) setState(() { _result = null; _error = dryRun ? e.userMessage : '${e.userMessage} La operación pudo ser parcial; revise antes de reintentar.'; });
    } catch (_) {
      if (mounted) setState(() { _result = null; _error = 'No se pudo completar. La importación puede haber sido parcial; revise el historial antes de reintentar.'; });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _changeGroup(String? value) {
    if (value == null || value == _group) return;
    setState(() { _group = value; _result = null; _xmlResult = null; _error = null; });
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthController>().user;
    final r = _result;
    final errors = r == null ? const <Json>[] : itemsOf(r, 'errors');
    final x = _xmlResult;
    final xErrors = x == null ? const <Json>[] : itemsOf(x, 'errors');
    return ListView(padding: const EdgeInsets.all(20), children: [
      Text('Importar reclusos en pase (Excel XML)', style: Theme.of(context).textTheme.titleLarge),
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
        DropdownButton<String>(
          value: _group,
          items: [
            DropdownMenuItem(value: 'A', child: Text(user?.groupDisplay('A') ?? 'Grupo A')),
            DropdownMenuItem(value: 'B', child: Text(user?.groupDisplay('B') ?? 'Grupo B')),
          ],
          onChanged: _busy ? null : _changeGroup,
        ),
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
          onPressed: _xml == null || _busy ? null : () => _sendXml(true),
          child: const Text('1. Validar'),
        ),
        const SizedBox(width: 12),
        FilledButton(
          key: const Key('import-reclusos-xml'),
          onPressed: x == null || x['dryRun'] != true || (x['okRows'] as num) == 0 || _busy
              ? null : () => _sendXml(false),
          child: const Text('2. Importar reclusos'),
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
        OutlinedButton.icon(onPressed: _busy ? null : _pick, icon: const Icon(Icons.attach_file), label: const Text('Elegir CSV')),
        OutlinedButton.icon(key: const Key('pick-xlsx'), onPressed: _busy ? null : () => _pickOffice('xlsx'), icon: const Icon(Icons.table_view), label: const Text('Elegir XLSX')),
        OutlinedButton.icon(key: const Key('pick-xls'), onPressed: _busy ? null : () => _pickOffice('xls'), icon: const Icon(Icons.table_view), label: const Text('Elegir XLS')),
        OutlinedButton.icon(key: const Key('pick-pdf'), onPressed: _busy ? null : () => _pickOffice('pdf'), icon: const Icon(Icons.picture_as_pdf), label: const Text('Elegir PDF')),
        OutlinedButton.icon(key: const Key('pick-docx'), onPressed: _busy ? null : () => _pickOffice('docx'), icon: const Icon(Icons.description), label: const Text('Elegir DOCX')),
      ]),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: Text(_csvFilename ?? 'Ningún fichero seleccionado')),
        DropdownButton<String>(
          value: _group,
          items: [
            DropdownMenuItem(value: 'A', child: Text(user?.groupDisplay('A') ?? 'Grupo A')),
            DropdownMenuItem(value: 'B', child: Text(user?.groupDisplay('B') ?? 'Grupo B')),
          ],
          onChanged: _busy ? null : _changeGroup,
        ),
      ]),
      if (_pdfRows != null) ...[
        const SizedBox(height: 12),
        Text('Tabla extraída del PDF: compare cada fila con el original. Página ${_pdfPage + 1} de ${((_pdfRows!.length - 2) ~/ _pdfPageSize) + 1}.'),
        SingleChildScrollView(scrollDirection: Axis.horizontal, child: DataTable(
          columns: [for (final cell in _pdfRows!.first) DataColumn(label: Text(cell))],
          rows: [for (final row in _pdfRows!.skip(1 + _pdfPage * _pdfPageSize).take(_pdfPageSize)) DataRow(cells: [for (final cell in row) DataCell(Text(cell))])],
        )),
        Row(children: [
          TextButton(onPressed: _pdfPage == 0 ? null : () => setState(() => _pdfPage--), child: const Text('Página anterior')),
          TextButton(onPressed: (_pdfPage + 1) * _pdfPageSize >= _pdfRows!.length - 1 ? null : () => setState(() => _pdfPage++), child: const Text('Página siguiente')),
        ]),
      ] else if (_xlsxSample != null) ...[
        const SizedBox(height: 12),
        Text('Vista previa de $_xlsxSheet: encabezados y hasta cinco filas. Revise antes de validar.'),
        SingleChildScrollView(scrollDirection: Axis.horizontal, child: DataTable(
          columns: [for (final cell in _xlsxSample!.first) DataColumn(label: Text(cell))],
          rows: [for (final row in _xlsxSample!.skip(1)) DataRow(cells: [for (final cell in row) DataCell(Text(cell))])],
        )),
      ],
      const SizedBox(height: 12),
      Row(children: [
        OutlinedButton(onPressed: _csv == null || _busy ? null : () => _send(true), child: const Text('1. Validar')),
        const SizedBox(width: 12),
        FilledButton(
          onPressed: r == null || r['dryRun'] != true || (r['okRows'] as num) == 0 || _busy ? null : () => _send(false),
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
