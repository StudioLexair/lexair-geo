import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Vista paginada de las filas convertidas; no importa ni valida datos.
class ImportPreviewTable extends StatefulWidget {
  const ImportPreviewTable({super.key, required this.rows, required this.label, this.isPdf = false});

  /// Primera fila: encabezados. Todas las filas deben tener el mismo ancho.
  final List<List<String>> rows;
  final String label;
  final bool isPdf;

  @override
  State<ImportPreviewTable> createState() => _ImportPreviewTableState();
}

class _ImportPreviewTableState extends State<ImportPreviewTable> {
  static const _pageSize = 20;
  int _page = 0;

  @override
  void didUpdateWidget(covariant ImportPreviewTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.rows, widget.rows)) _page = 0;
  }

  @override
  Widget build(BuildContext context) {
    final dataCount = widget.rows.length - 1;
    final totalPages = ((dataCount - 1) ~/ _pageSize) + 1;
    final first = _page * _pageSize + 1;
    final last = math.min((_page + 1) * _pageSize, dataCount);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Vista previa de ${widget.label}: filas $first–$last de $dataCount. Página ${_page + 1} de $totalPages.'),
      if (widget.isPdf) const Text('Compare cada fila con el PDF original: la extracción puede diferir de lo visible.'),
      SingleChildScrollView(scrollDirection: Axis.horizontal, child: DataTable(
        columns: [for (final cell in widget.rows.first) DataColumn(label: Text(cell))],
        rows: [for (final row in widget.rows.skip(first).take(_pageSize))
          DataRow(cells: [for (final cell in row) DataCell(Text(cell))])],
      )),
      Row(children: [
        TextButton(key: const Key('import-preview-previous'),
          onPressed: _page == 0 ? null : () => setState(() => _page--), child: const Text('Página anterior')),
        TextButton(key: const Key('import-preview-next'),
          onPressed: last >= dataCount ? null : () => setState(() => _page++), child: const Text('Página siguiente')),
      ]),
    ]);
  }
}
