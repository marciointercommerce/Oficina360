import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/format.dart';
import '../../core/validators.dart';
import '../../core/widgets.dart' show formatDate, formatDateTime;
import '../../data/api.dart';
import '../../data/operation_api.dart';

/// PDF da OS ou do orçamento, para imprimir ou enviar ao cliente.
/// Observações internas, conferências e nomes de colaboradores não entram.
Future<Uint8List> buildOrderPdf(OrderDetail d, Json company) async {
  final o = d.order, customer = o['customers'] as Json?, v = o['vehicles'] as Json?;
  Future<pw.Font> font(String n) async => pw.Font.ttf(await rootBundle.load('assets/fonts/Roboto-$n.ttf'));
  final doc = pw.Document(
    title: 'OS ${o['number']}',
    theme: pw.ThemeData.withFont(base: await font('Regular'), bold: await font('Bold')),
  );
  final quote = {'quote', 'awaiting_approval'}.contains(d.status);
  final bold = pw.TextStyle(fontWeight: pw.FontWeight.bold);
  final contact = [
    [
      company['street'],
      company['street_number'],
      company['district'],
      company['city'],
      company['state'],
    ].nonNulls.join(', '),
    company['phone'],
    company['email'],
  ].nonNulls.where((s) => '$s'.isNotEmpty).join(' · ');

  pw.Widget block(String title, String text) => text.trim().isEmpty
      ? pw.SizedBox()
      : pw.Padding(
          padding: const pw.EdgeInsets.only(top: 12),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(title, style: bold),
              pw.SizedBox(height: 3),
              pw.Text(text),
            ],
          ),
        );

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(36),
      footer: (c) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text('Página ${c.pageNumber} de ${c.pagesCount}', style: const pw.TextStyle(fontSize: 8)),
      ),
      build: (_) => [
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(company['trade_name'] as String, style: bold.copyWith(fontSize: 16)),
                  pw.Text('CNPJ ${Validators.formatCnpj(company['cnpj'] as String)}'),
                  if (contact.isNotEmpty) pw.Text(contact, style: const pw.TextStyle(fontSize: 9)),
                ],
              ),
            ),
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Text(quote ? 'ORÇAMENTO' : 'ORDEM DE SERVIÇO', style: bold.copyWith(fontSize: 12)),
                pw.Text('Nº ${o['number']}', style: bold.copyWith(fontSize: 16)),
                pw.Text('Entrada ${formatDate(DateTime.parse(o['entered_at'] as String))}'),
              ],
            ),
          ],
        ),
        pw.Divider(height: 24),
        pw.Text('Cliente: ${customer?['name'] ?? '-'}', style: bold),
        pw.Text(
          [
            if (customer?['document'] != null) Validators.formatDocument(customer!['document'] as String),
            customer?['whatsapp'] ?? customer?['phone'],
          ].nonNulls.join(' · '),
        ),
        if (v != null)
          pw.Text(
            [
              'Veículo: ${v['brand']} ${v['model']} ${v['trim_level'] ?? ''}'.trim(),
              if (v['plate'] != null) 'Placa ${v['plate']}',
              if (v['model_year'] != null) 'Ano ${v['model_year']}',
              if (o['odometer_km'] != null) '${o['odometer_km']} km',
            ].join(' · '),
          ),
        block('Solicitação', o['complaint'] as String),
        block('Diagnóstico', o['diagnosis'] as String),
        pw.SizedBox(height: 16),
        pw.TableHelper.fromTextArray(
          headers: ['Descrição', 'Qtd.', 'Unitário', 'Total'],
          data: [
            for (final i in d.items)
              [
                i['description'],
                '${quantity(i['quantity'] as num)} ${i['unit']}',
                money(i['unit_price_cents'] as int),
                money(i['total_cents'] as int),
              ],
          ],
          headerStyle: bold,
          headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
          border: pw.TableBorder.all(color: PdfColors.grey400, width: .5),
          columnWidths: const {
            0: pw.FlexColumnWidth(5),
            1: pw.FlexColumnWidth(1.4),
            2: pw.FlexColumnWidth(1.8),
            3: pw.FlexColumnWidth(1.8),
          },
          cellAlignments: const {1: pw.Alignment.centerRight, 2: pw.Alignment.centerRight, 3: pw.Alignment.centerRight},
        ),
        pw.SizedBox(height: 10),
        pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              if (o['discount_cents'] as int > 0) ...[
                pw.Text('Subtotal: ${money(o['subtotal_cents'] as int)}'),
                pw.Text('Desconto: ${money(o['discount_cents'] as int)}'),
              ],
              pw.Text('Total: ${money(d.total)}', style: bold.copyWith(fontSize: 14)),
            ],
          ),
        ),
        if (o['approved_at'] != null)
          block(
            'Aprovação',
            'Aprovado por ${o['approved_by_name']} (${approvalMethods[o['approval_method']]}) em '
                '${formatDateTime(DateTime.parse(o['approved_at'] as String))}, '
                'no valor de ${money(o['approved_total_cents'] as int)}.',
          ),
        pw.SizedBox(height: 56),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
          children: [
            for (final who in ['Cliente', 'Oficina'])
              pw.Container(
                width: 200,
                padding: const pw.EdgeInsets.only(top: 4),
                decoration: const pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(width: .5))),
                child: pw.Text(who, textAlign: pw.TextAlign.center),
              ),
          ],
        ),
      ],
    ),
  );
  return doc.save();
}
