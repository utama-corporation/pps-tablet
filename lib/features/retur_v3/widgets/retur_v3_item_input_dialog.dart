import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_error.dart';
import '../../bahan_pendukung/penerimaan/repository/penerimaan_bahan_pendukung_repository.dart';
import '../../penerimaan_barang_dagang/model/barang_dagang_master_item.dart';
import '../../penerimaan_barang_dagang/repository/penerimaan_barang_dagang_repository.dart';
import '../../production/shared/models/cabinet_material_item.dart';
import '../../furniture_wip_type/model/furniture_wip_type_model.dart';
import '../../furniture_wip_type/widgets/furniture_wip_type_dropdown.dart';
import '../../mst_barang_jadi/model/mst_barang_jadi_model.dart';
import '../../mst_barang_jadi/repository/mst_barang_jadi_repository.dart';
import '../../mst_barang_jadi/view_model/mst_barang_jadi_view_model.dart';
import '../../mst_barang_jadi/widgets/barang_jadi_dropdown.dart';
import '../model/retur_v3_item.dart';

const _kPrimary = Color(0xFF1E6FD9);

/// Hasil input dialog tambah item Retur v3 — dikirim balik ke pemanggil
/// lewat `Navigator.pop(result)`.
class ReturV3ItemInput {
  final String kodeKategori;
  final int idJenis;
  final String namaJenis;
  final int pcs;
  final String kategoriInput;

  const ReturV3ItemInput({
    required this.kodeKategori,
    required this.idJenis,
    required this.namaJenis,
    required this.pcs,
    required this.kategoriInput,
  });
}

/// Gudang acuan daftar master bahan pendukung (sama dengan form penerimaan
/// bahan pendukung). Endpoint master mewajibkan gudang hanya untuk hitung
/// stok; daftar materialnya tetap semua material aktif.
const int _kBahanPendukungWarehouse = 5;

/// Pilihan jenis untuk Barang Dagang / Bahan Pendukung (id + nama).
typedef ReturV3JenisOption = ({int id, String nama});

/// Dialog tambah item retur: toggle kategori (Barang Jadi / Furniture WIP /
/// Barang Dagang / Bahan Pendukung), dropdown jenis sesuai kategori, input
/// pcs, dan toggle Bagus/Rusak (kategoriInput) yang dipilih di awal sebelum
/// keputusan PIC.
class ReturV3ItemInputDialog extends StatefulWidget {
  /// Sumber master Barang Dagang / Bahan Pendukung; default = API. Untuk test.
  final Future<List<ReturV3JenisOption>> Function()? loadBarangDagang;
  final Future<List<ReturV3JenisOption>> Function()? loadBahanPendukung;

  const ReturV3ItemInputDialog({
    super.key,
    this.loadBarangDagang,
    this.loadBahanPendukung,
  });

  @override
  State<ReturV3ItemInputDialog> createState() =>
      _ReturV3ItemInputDialogState();
}

Future<List<ReturV3JenisOption>> _defaultLoadBarangDagang() async {
  final items = await PenerimaanBarangDagangRepository(
    api: ApiClient(),
  ).fetchMasterBarangDagang();
  return [
    for (final BarangDagangMasterItem m in items)
      if (m.enable && m.idBarangDagang > 0)
        (id: m.idBarangDagang, nama: m.namaBarangDagang),
  ]..sort((a, b) => a.nama.compareTo(b.nama));
}

Future<List<ReturV3JenisOption>> _defaultLoadBahanPendukung() async {
  final items = await PenerimaanBahanPendukungRepository(
    api: ApiClient(),
  ).fetchMasterCabinetMaterials(idWarehouse: _kBahanPendukungWarehouse);
  return [
    for (final CabinetMaterialItem m in items)
      if ((m.IdCabinetMaterial ?? 0) > 0)
        (id: m.IdCabinetMaterial!, nama: m.Nama ?? '-'),
  ]..sort((a, b) => a.nama.compareTo(b.nama));
}

class _ReturV3ItemInputDialogState extends State<ReturV3ItemInputDialog> {
  String _kodeKategori = ReturV3Kategori.barangJadi;
  String _kategoriInput = ReturV3KategoriInput.bagus;

  MstBarangJadi? _selectedBarangJadi;
  FurnitureWipType? _selectedFurnitureWip;
  ReturV3JenisOption? _selectedOther;

  /// Cache master per kategori (Barang Dagang / Bahan Pendukung).
  final Map<String, List<ReturV3JenisOption>> _options = {};
  final Map<String, String> _optionErrors = {};

  final _pcsCtrl = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _pcsCtrl.dispose();
    super.dispose();
  }

  Future<void> _ensureOptions(String kode) async {
    if (_options.containsKey(kode)) return;
    final loader = kode == ReturV3Kategori.barangDagang
        ? (widget.loadBarangDagang ?? _defaultLoadBarangDagang)
        : (widget.loadBahanPendukung ?? _defaultLoadBahanPendukung);
    try {
      final list = await loader();
      if (!mounted) return;
      setState(() {
        _options[kode] = list;
        _optionErrors.remove(kode);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _optionErrors[kode] = apiErrorMessage(e));
    }
  }

  void _selectKategori(String kode) {
    setState(() {
      _kodeKategori = kode;
      _selectedOther = null;
      _error = null;
    });
    if (kode == ReturV3Kategori.barangDagang ||
        kode == ReturV3Kategori.bahanPendukung) {
      _ensureOptions(kode);
    }
  }

  void _submit() {
    final pcs = int.tryParse(_pcsCtrl.text.trim()) ?? 0;
    if (pcs <= 0) {
      setState(() => _error = 'Pcs harus lebih dari 0');
      return;
    }

    int idJenis;
    String namaJenis;
    if (_kodeKategori == ReturV3Kategori.barangJadi) {
      if (_selectedBarangJadi == null) {
        setState(() => _error = 'Pilih jenis barang jadi');
        return;
      }
      idJenis = _selectedBarangJadi!.idJenis;
      namaJenis = _selectedBarangJadi!.namaJenis;
    } else if (_kodeKategori == ReturV3Kategori.furnitureWip) {
      if (_selectedFurnitureWip == null) {
        setState(() => _error = 'Pilih jenis furniture WIP');
        return;
      }
      idJenis = _selectedFurnitureWip!.idCabinetWip;
      namaJenis = _selectedFurnitureWip!.nama;
    } else {
      final selected = _selectedOther;
      if (selected == null) {
        setState(
          () => _error = _kodeKategori == ReturV3Kategori.barangDagang
              ? 'Pilih jenis barang dagang'
              : 'Pilih jenis bahan pendukung',
        );
        return;
      }
      idJenis = selected.id;
      namaJenis = selected.nama;
    }

    Navigator.of(context).pop(
      ReturV3ItemInput(
        kodeKategori: _kodeKategori,
        idJenis: idJenis,
        namaJenis: namaJenis,
        pcs: pcs,
        kategoriInput: _kategoriInput,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<MstBarangJadiViewModel>(
      create: (_) =>
          MstBarangJadiViewModel(repository: MstBarangJadiRepository()),
      child: Dialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        insetPadding: const EdgeInsets.symmetric(horizontal: 32, vertical: 40),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Tambah Item Retur',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close, size: 20),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _buildKategoriToggle(),
                  const SizedBox(height: 16),
                  if (_kodeKategori == ReturV3Kategori.barangJadi)
                    BarangJadiDropdown(
                      onChanged: (v) =>
                          setState(() => _selectedBarangJadi = v),
                    )
                  else if (_kodeKategori == ReturV3Kategori.furnitureWip)
                    FurnitureWipTypeDropdown(
                      onChanged: (v) =>
                          setState(() => _selectedFurnitureWip = v),
                    )
                  else
                    _buildOtherJenisPicker(),
                  const SizedBox(height: 16),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 110,
                        child: TextField(
                          controller: _pcsCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Pcs',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(child: _buildKategoriInputToggle()),
                    ],
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _error!,
                      style: TextStyle(
                        color: Colors.red.shade700,
                        fontSize: 12,
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _submit,
                      style: FilledButton.styleFrom(
                        backgroundColor: _kPrimary,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      child: const Text('Tambah'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildKategoriToggle() {
    Widget chip(String kode, String label) => Expanded(
      child: _ToggleChip(
        key: ValueKey('retur-kategori-$kode'),
        label: label,
        selected: _kodeKategori == kode,
        onTap: () => _selectKategori(kode),
      ),
    );
    return Column(
      children: [
        Row(
          children: [
            chip(ReturV3Kategori.barangJadi, 'Barang Jadi'),
            const SizedBox(width: 8),
            chip(ReturV3Kategori.furnitureWip, 'Furniture WIP'),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            chip(ReturV3Kategori.barangDagang, 'Barang Dagang'),
            const SizedBox(width: 8),
            chip(ReturV3Kategori.bahanPendukung, 'Bahan Pendukung'),
          ],
        ),
      ],
    );
  }

  /// Dropdown jenis Barang Dagang / Bahan Pendukung (bisa diketik untuk cari).
  Widget _buildOtherJenisPicker() {
    final kode = _kodeKategori;
    final label = kode == ReturV3Kategori.barangDagang
        ? 'Jenis Barang Dagang'
        : 'Jenis Bahan Pendukung';
    final err = _optionErrors[kode];
    if (err != null) {
      return Row(
        children: [
          Expanded(
            child: Text(err, style: TextStyle(color: Colors.red.shade700)),
          ),
          TextButton(
            onPressed: () => _ensureOptions(kode),
            child: const Text('Coba lagi'),
          ),
        ],
      );
    }
    final options = _options[kode];
    if (options == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: LinearProgressIndicator(),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) => DropdownMenu<ReturV3JenisOption>(
        key: ValueKey('retur-jenis-$kode'),
        width: constraints.maxWidth,
        label: Text(label),
        enableFilter: true,
        requestFocusOnTap: true,
        menuHeight: 320,
        initialSelection: _selectedOther,
        onSelected: (v) => setState(() {
          _selectedOther = v;
          _error = null;
        }),
        dropdownMenuEntries: [
          for (final o in options)
            DropdownMenuEntry<ReturV3JenisOption>(value: o, label: o.nama),
        ],
      ),
    );
  }

  Widget _buildKategoriInputToggle() {
    return Row(
      children: [
        Expanded(
          child: _ToggleChip(
            label: 'Bagus',
            color: Colors.green,
            selected: _kategoriInput == ReturV3KategoriInput.bagus,
            onTap: () =>
                setState(() => _kategoriInput = ReturV3KategoriInput.bagus),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _ToggleChip(
            label: 'Rusak',
            color: Colors.red,
            selected: _kategoriInput == ReturV3KategoriInput.reject,
            onTap: () =>
                setState(() => _kategoriInput = ReturV3KategoriInput.reject),
          ),
        ),
      ],
    );
  }
}

class _ToggleChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color color;

  const _ToggleChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.color = _kPrimary,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(vertical: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? color.withValues(alpha: 0.1) : Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? color : Colors.grey.shade300,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: selected ? color : Colors.grey.shade600,
          ),
        ),
      ),
    );
  }
}
