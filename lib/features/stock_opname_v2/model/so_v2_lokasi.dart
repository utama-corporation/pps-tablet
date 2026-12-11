/// Sentinel blok value untuk label yang tidak memiliki Blok tercatat.
const String kSoV2UnknownBlok = 'TIDAK_DIKETAHUI';

/// Sentinel locationId untuk label yang tidak memiliki lokasi tercatat.
const int kSoV2UnknownLocationId = 0;

/// User yang diizinkan mengakses satu lokasi (dari field `allowedUsers`
/// pada response lokasi).
class SoV2LokasiAllowedUser {
  final int idUsername;
  final String username;
  final String fullName;

  SoV2LokasiAllowedUser({
    required this.idUsername,
    required this.username,
    required this.fullName,
  });

  String get displayName => fullName.isEmpty ? username : fullName;

  factory SoV2LokasiAllowedUser.fromJson(Map<String, dynamic> json) {
    return SoV2LokasiAllowedUser(
      idUsername: (json['idUsername'] as num?)?.toInt() ?? 0,
      username: json['username']?.toString() ?? '',
      fullName: json['fullName']?.toString() ?? '',
    );
  }
}

class SoV2Lokasi {
  final int locationId;

  /// Blok pemilik lokasi ini (dari level page response / field `blok` item).
  final String blok;

  /// Kode tampilan lokasi (MstLokasi.KodeLokasi); kosong pada backend lama.
  final String kodeLokasi;

  /// IdLokasi induk (MstLokasi.IdLokasiInduk) bila lokasi ini sublokasi;
  /// null = lokasi biasa/induk. Backend lama mungkin tidak mengirimnya —
  /// daftar lokasi lalu tampil datar seperti sebelumnya. Perhatikan nilai
  /// 0 adalah IdLokasi yang sah di master (mis. A0), jadi jangan dianggap
  /// kosong; yang memakai 0 sebagai sentinel "tidak diketahui" adalah
  /// [isUnknown] pada level stock opname.
  final int? idLokasiInduk;

  final String description;
  final int labelCount;
  final int scannedCount;
  final double totalWeight;
  final List<SoV2LokasiAllowedUser> allowedUsers;

  SoV2Lokasi({
    required this.locationId,
    this.blok = '',
    this.kodeLokasi = '',
    this.idLokasiInduk,
    required this.description,
    required this.labelCount,
    required this.scannedCount,
    required this.totalWeight,
    this.allowedUsers = const [],
  });

  bool get isUnknown => locationId == kSoV2UnknownLocationId;

  /// Teks lokasi: KodeLokasi bila ada, selain itu gabungan Blok+IdLokasi.
  String get kodeDisplay {
    if (isUnknown) return 'Lokasi Tidak Diketahui';
    if (kodeLokasi.isNotEmpty) return kodeLokasi;
    return '$blok$locationId';
  }

  double get progress => labelCount > 0 ? scannedCount / labelCount : 0;

  SoV2Lokasi copyWith({
    int? scannedCount,
    double? totalWeight,
    int? idLokasiInduk,
  }) {
    return SoV2Lokasi(
      locationId: locationId,
      blok: blok,
      kodeLokasi: kodeLokasi,
      idLokasiInduk: idLokasiInduk ?? this.idLokasiInduk,
      description: description,
      labelCount: labelCount,
      scannedCount: scannedCount ?? this.scannedCount,
      totalWeight: totalWeight ?? this.totalWeight,
      allowedUsers: allowedUsers,
    );
  }

  factory SoV2Lokasi.fromJson(Map<String, dynamic> json) {
    final allowedUsersList = (json['allowedUsers'] as List?) ?? const [];
    final rawInduk = json['idLokasiInduk'] ?? json['IdLokasiInduk'];
    return SoV2Lokasi(
      locationId: (json['locationId'] as num?)?.toInt() ?? 0,
      blok: json['blok']?.toString() ?? '',
      kodeLokasi:
          (json['kodeLokasi'] ?? json['KodeLokasi'])?.toString().trim() ?? '',
      idLokasiInduk: rawInduk is num
          ? rawInduk.toInt()
          : int.tryParse(rawInduk?.toString() ?? ''),
      description: json['description']?.toString() ?? '',
      labelCount: (json['labelCount'] as num?)?.toInt() ?? 0,
      scannedCount: (json['scannedCount'] as num?)?.toInt() ?? 0,
      // Kategori berbasis pcs (mis. furniturewip) mengirim "totalPcs",
      // bukan "totalWeight".
      totalWeight:
          (json['totalWeight'] as num?)?.toDouble() ??
          (json['totalPcs'] as num?)?.toDouble() ??
          0,
      allowedUsers: allowedUsersList
          .map(
            (e) => SoV2LokasiAllowedUser.fromJson(
              Map<String, dynamic>.from(e as Map),
            ),
          )
          .toList(),
    );
  }
}

/// Satu baris pada daftar lokasi berhierarki (induk → sublokasi).
///
/// Baris header grup ([isGroupHeader]) hanya menampilkan ringkasan
/// (rollup) induknya dan berfungsi expand/collapse; isi induk sendiri
/// tetap bisa dibuka lewat baris "(umum)" ([isUmum]) yang menjorok
/// sejajar sublokasi langsungnya — sama seperti tile "KODE (umum)" di
/// peta Mapping.
class SoV2LokasiTreeRow {
  final SoV2Lokasi lokasi;

  /// Kedalaman untuk indentasi: 0 = induk/lokasi biasa, 1 = sublokasi
  /// langsung (termasuk baris "(umum)"), 2 = sublokasi di bawahnya, dst.
  final int depth;

  /// Baris ini mewakili isi induk sendiri ([lokasi]) di bawah header grupnya.
  final bool isUmum;

  /// Header grup: lokasi ini punya sublokasi, jadi tap baris ini
  /// expand/collapse — label miliknya dibuka dari baris [isUmum].
  final bool isGroupHeader;

  /// Jumlah label/scan lokasi ini ditambah seluruh sublokasi di bawahnya
  /// (untuk leaf dan baris "(umum)" nilainya isi lokasi itu sendiri).
  final int rollupScannedCount;
  final int rollupLabelCount;

  /// Jumlah seluruh sublokasi di bawah baris ini (0 untuk leaf).
  final int descendantCount;

  const SoV2LokasiTreeRow({
    required this.lokasi,
    required this.depth,
    this.isUmum = false,
    this.isGroupHeader = false,
    required this.rollupScannedCount,
    required this.rollupLabelCount,
    this.descendantCount = 0,
  });
}

/// Lengkapi [SoV2Lokasi.idLokasiInduk] dari peta induk master
/// (IdLokasi → IdLokasiInduk) untuk lokasi yang belum membawanya.
///
/// Endpoint lokasi SO v2 saat ini tidak mengirim field induk, jadi
/// repository melengkapinya dari master Mapping. Lokasi yang sudah
/// punya nilai (backend kelak mengirimnya) tidak ditimpa, dan lokasi
/// tidak diketahui selalu dilewati.
List<SoV2Lokasi> withSoV2LokasiInduk(
  List<SoV2Lokasi> items,
  Map<int, int> indukById,
) {
  if (indukById.isEmpty) return items;
  return [
    for (final l in items)
      if (!l.isUnknown && l.idLokasiInduk == null && indukById.containsKey(l.locationId))
        l.copyWith(idLokasiInduk: indukById[l.locationId])
      else
        l,
  ];
}

/// Ubah daftar lokasi datar (satu blok) menjadi baris-baris hierarki
/// induk → sublokasi untuk ditampilkan menjorok per kedalaman.
///
/// Aturan mengikuti Mapping (satu tingkat: induk tidak punya induk,
/// sublokasi tidak jadi induk), tetapi flattening-nya rekursif generik
/// sehingga data bertingkat pun tetap tampil rapi dan tidak hilang.
/// Lokasi yang induknya tidak ada di daftar (nonaktif/terhapus/siklus)
/// diperlakukan sebagai lokasi biasa di level atas, dan lokasi tidak
/// diketahui ([SoV2Lokasi.isUnknown]) selalu terakhir tanpa hierarki —
/// perilaku lama saat backend belum mengirim `idLokasiInduk`.
List<SoV2LokasiTreeRow> flattenSoV2LokasiTree(
  List<SoV2Lokasi> items, {
  Set<int> collapsedParentIds = const {},
}) {
  final byId = <int, SoV2Lokasi>{for (final l in items) l.locationId: l};

  bool hasValidInduk(SoV2Lokasi l) {
    final induk = l.idLokasiInduk;
    if (induk == null || induk == l.locationId || l.isUnknown) return false;
    final parent = byId[induk];
    return parent != null && !parent.isUnknown;
  }

  final childrenByInduk = <int, List<SoV2Lokasi>>{};
  for (final l in items) {
    if (!hasValidInduk(l)) continue;
    childrenByInduk.putIfAbsent(l.idLokasiInduk!, () => []).add(l);
  }

  // Rollup per lokasi = isi sendiri + seluruh keturunannya (aman siklus).
  final rollup = <int, ({int scanned, int label, int descendants})>{};
  ({int scanned, int label, int descendants}) sum(
    int id,
    Set<int> path,
  ) {
    final cached = rollup[id];
    if (cached != null) return cached;
    final self = byId[id]!;
    var scanned = self.scannedCount;
    var label = self.labelCount;
    var descendants = 0;
    for (final c in childrenByInduk[id] ?? const <SoV2Lokasi>[]) {
      if (!path.add(c.locationId)) continue; // jaga-jaga data berputar
      descendants++;
      final t = sum(c.locationId, path);
      scanned += t.scanned;
      label += t.label;
      descendants += t.descendants;
    }
    return rollup[id] = (
      scanned: scanned,
      label: label,
      descendants: descendants,
    );
  }

  final rows = <SoV2LokasiTreeRow>[];
  final visited = <int>{};

  void emit(SoV2Lokasi l, int depth) {
    if (!visited.add(l.locationId)) return;
    final children = childrenByInduk[l.locationId] ?? const <SoV2Lokasi>[];
    final isGroup = children.isNotEmpty && !l.isUnknown;
    final totals = sum(l.locationId, {l.locationId});
    rows.add(
      SoV2LokasiTreeRow(
        lokasi: l,
        depth: depth,
        isGroupHeader: isGroup,
        rollupScannedCount: totals.scanned,
        rollupLabelCount: totals.label,
        descendantCount: totals.descendants,
      ),
    );
    if (!isGroup) return;
    if (collapsedParentIds.contains(l.locationId)) {
      // Tandai seluruh keturunan selesai supaya tidak muncul lagi sebagai
      // baris level atas oleh sweep "sisa siklus" di bawah.
      void markSubtree(SoV2Lokasi node) {
        if (!visited.add(node.locationId)) return;
        for (final c in childrenByInduk[node.locationId] ??
            const <SoV2Lokasi>[]) {
          markSubtree(c);
        }
      }

      for (final c in children) {
        markSubtree(c);
      }
      return;
    }
    // Baris "(umum)": isi induk sendiri, sejajar sublokasi langsungnya.
    rows.add(
      SoV2LokasiTreeRow(
        lokasi: l,
        depth: depth + 1,
        isUmum: true,
        rollupScannedCount: l.scannedCount,
        rollupLabelCount: l.labelCount,
      ),
    );
    for (final c in children) {
      emit(c, depth + 1);
    }
  }

  // Level atas: urutan server dipertahankan, yang tidak diketahui terakhir.
  final roots = items.where((l) => !hasValidInduk(l)).toList();
  final indexedRoots = [for (var i = 0; i < roots.length; i++) (i, roots[i])]
    ..sort((a, b) {
      if (a.$2.isUnknown != b.$2.isUnknown) return a.$2.isUnknown ? 1 : -1;
      return a.$1.compareTo(b.$1);
    });
  for (final (_, root) in indexedRoots) {
    emit(root, 0);
  }
  // Sisa siklus induk berputar (tidak punya level atas) tetap ditampilkan.
  for (final l in items) {
    if (!visited.contains(l.locationId)) emit(l, 0);
  }
  return rows;
}
