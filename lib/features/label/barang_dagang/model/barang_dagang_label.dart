import '../../../production/shared/models/label_usage_status.dart';

class BarangDagangLabel {
  const BarangDagangLabel({
    required this.code,
    required this.name,
    required this.supplier,
    required this.qty,
    required this.remainingQty,
    required this.used,
    required this.isPartial,
    required this.printCount,
    this.receipt = '',
    this.blok = '',
    this.idLokasi = '',
    this.kodeLokasi = '',
    this.notes = '',
  });
  final String code, name, supplier, receipt, blok, idLokasi, notes;
  final String kodeLokasi;
  final double qty, remainingQty;
  final bool used, isPartial;
  final int printCount;
  String get location {
    final kode = kodeLokasi.trim();
    return kode.isNotEmpty ? kode : '$blok$idLokasi';
  }

  /// Sama seperti [location], tapi '-' bila lokasi kosong (kolom LOKASI tabel).
  String get lokasiDisplay {
    final kode = kodeLokasi.trim();
    if (kode.isNotEmpty) return kode;
    if (blok.trim().isEmpty && idLokasi.trim().isEmpty) return '-';
    return '$blok$idLokasi';
  }
  BarangDagangLabel copyWith({
    String? code,
    String? name,
    String? supplier,
    String? receipt,
    String? blok,
    String? idLokasi,
    String? kodeLokasi,
    String? notes,
    double? qty,
    double? remainingQty,
    bool? used,
    bool? isPartial,
    int? printCount,
  }) {
    return BarangDagangLabel(
      code: code ?? this.code,
      name: name ?? this.name,
      supplier: supplier ?? this.supplier,
      qty: qty ?? this.qty,
      remainingQty: remainingQty ?? this.remainingQty,
      used: used ?? this.used,
      isPartial: isPartial ?? this.isPartial,
      printCount: printCount ?? this.printCount,
      receipt: receipt ?? this.receipt,
      blok: blok ?? this.blok,
      idLokasi: idLokasi ?? this.idLokasi,
      kodeLokasi: kodeLokasi ?? this.kodeLokasi,
      notes: notes ?? this.notes,
    );
  }

  LabelUsageStatus get usageStatus => used || remainingQty <= 0
      ? LabelUsageStatus.habis
      : isPartial || remainingQty < qty
      ? LabelUsageStatus.terpakai
      : LabelUsageStatus.belumDipakai;
  bool get hasStock => !used && remainingQty > 0;

  factory BarangDagangLabel.fromJson(Map<String, dynamic> json) {
    String text(String key) => json[key]?.toString().trim() ?? '';
    double number(dynamic value) {
      final n = value is num
          ? value.toDouble()
          : double.tryParse('$value') ?? 0;
      return n.isFinite && n >= 0 ? n : 0;
    }

    bool flag(dynamic value) =>
        value == true ||
        value == 1 ||
        value == '1' ||
        value?.toString().toLowerCase() == 'true';
    final code = text('NoBarangDagang');
    if (code.isEmpty) {
      throw const FormatException('Nomor label Barang Dagang tidak valid.');
    }
    final qty = number(json['Qty']);
    final used = flag(json['Used']) || text('DateUsage').isNotEmpty;
    final remaining = used
        ? 0.0
        : number(json['QtySisa'] ?? qty).clamp(0.0, qty).toDouble();
    final count = number(json['HasBeenPrinted']).toInt();
    return BarangDagangLabel(
      code: code,
      name: text('NamaBarangDagang'),
      supplier: text('NamaSupplier'),
      qty: qty,
      remainingQty: remaining,
      used: used,
      isPartial: flag(json['IsPartial']),
      printCount: count,
      receipt: text('NoPenerimaan'),
      blok: text('Blok'),
      idLokasi: text('IdLokasi'),
      kodeLokasi: (json['KodeLokasi'] ?? json['kodeLokasi'])?.toString()?.trim() ?? '',
      notes: text('Keterangan'),
    );
  }
}

class BarangDagangLabelPage {
  const BarangDagangLabelPage({
    required this.items,
    required this.page,
    required this.totalPages,
    required this.total,
  });
  final List<BarangDagangLabel> items;
  final int page, totalPages, total;
}
