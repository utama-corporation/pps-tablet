import 'package:flutter/material.dart';

import 'package:pps_tablet/features/mapping/model/mapping_lokasi_model.dart';

const Color _primary = Color(0xFF0D47A1);

/// Pilihan "Induk Lokasi" (null = lokasi biasa / bukan sublokasi).
class IndukLokasiDropdown extends StatelessWidget {
  final List<MappingLokasi> options;
  final int? value;
  final ValueChanged<int?>? onChanged;

  const IndukLokasiDropdown({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<int?>(
      key: const ValueKey('lokasi-induk'),
      initialValue: options.any((l) => l.idLokasi == value) ? value : null,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'Induk Lokasi',
        helperText: 'Pilih induk bila lokasi ini sebuah sublokasi',
        isDense: true,
        border: OutlineInputBorder(),
      ),
      items: [
        const DropdownMenuItem<int?>(
          value: null,
          child: Text('Tidak ada (lokasi biasa)'),
        ),
        for (final l in options)
          DropdownMenuItem<int?>(
            value: l.idLokasi,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  l.label,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  blokIdText(l),
                  style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                ),
              ],
            ),
          ),
      ],
      // Yang terpilih cukup satu baris: "PL11 · Blok PL1 · ID 1".
      selectedItemBuilder: (_) => [
        const Text('Tidak ada (lokasi biasa)'),
        for (final l in options)
          Text(
            '${l.label} · ${blokIdText(l)}',
            overflow: TextOverflow.ellipsis,
          ),
      ],
      onChanged: onChanged,
    );
  }
}

/// Kode Lokasi: diketik sendiri, atau tekan "Ambil" untuk memakai template
/// (kode sublokasi berikutnya bila ada induk, atau Blok+IdLokasi).
class KodeLokasiField extends StatelessWidget {
  final TextEditingController controller;
  final String template;
  final bool enabled;

  const KodeLokasiField({
    super.key,
    required this.controller,
    required this.template,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          key: const ValueKey('lokasi-kode'),
          controller: controller,
          enabled: enabled,
          maxLength: 30,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(
            labelText: 'Kode Lokasi',
            helperText: 'Ketik sendiri, atau kosongkan untuk kode default',
            isDense: true,
            border: OutlineInputBorder(),
          ),
        ),
        if (template.isNotEmpty)
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (_, value, __) {
              final dipakai =
                  value.text.trim().toUpperCase() == template.toUpperCase();
              return Row(
                children: [
                  Icon(
                    Icons.auto_awesome_rounded,
                    size: 14,
                    color: Colors.grey.shade600,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text.rich(
                      key: const ValueKey('lokasi-kode-template'),
                      TextSpan(
                        text: 'Template: ',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey.shade700,
                        ),
                        children: [
                          TextSpan(
                            text: template,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              color: _primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  TextButton.icon(
                    key: const ValueKey('lokasi-kode-ambil-template'),
                    onPressed: (!enabled || dipakai)
                        ? null
                        : () {
                            controller.text = template;
                            controller.selection = TextSelection.collapsed(
                              offset: template.length,
                            );
                          },
                    icon: Icon(
                      dipakai ? Icons.check_rounded : Icons.download_rounded,
                      size: 16,
                    ),
                    label: Text(dipakai ? 'Dipakai' : 'Ambil'),
                  ),
                ],
              );
            },
          ),
      ],
    );
  }
}

/// Angka batas kapasitas dari isian: terima "1500", "1.500" atau "1500,5".
double? parseKapasitasMaks(String raw) {
  var t = raw.trim().replaceAll(' ', '');
  if (t.isEmpty) return null;
  if (t.contains(',')) {
    t = t.replaceAll('.', '').replaceAll(',', '.');
  } else if (RegExp(r'^\d{1,3}(\.\d{3})+$').hasMatch(t)) {
    t = t.replaceAll('.', ''); // pemisah ribuan
  }
  return double.tryParse(t);
}

/// Pesan galat isian kapasitas; null = valid (termasuk "tanpa batasan").
String? kapasitasError(String? satuan, String raw) {
  if (satuan == null) return null;
  final maks = parseKapasitasMaks(raw);
  if (maks == null || maks <= 0) return 'Isi batas lebih dari 0';
  if (satuan != 'KG' && maks != maks.roundToDouble()) {
    return 'Batas ${kapasitasSatuanText(satuan)} harus bilangan bulat';
  }
  return null;
}

/// Kapasitas lokasi: "Tanpa batasan" atau batas maksimal per satuan.
class KapasitasLokasiField extends StatelessWidget {
  final String? satuan;
  final ValueChanged<String?> onSatuanChanged;
  final TextEditingController maksController;
  final String? errorText;

  const KapasitasLokasiField({
    super.key,
    required this.satuan,
    required this.onSatuanChanged,
    required this.maksController,
    this.errorText,
  });

  static const _labels = {
    'LABEL': 'Jumlah label',
    'PCS': 'Pcs',
    'KG': 'Berat (kg)',
  };

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 5,
          child: DropdownButtonFormField<String?>(
            key: const ValueKey('lokasi-kapasitas-satuan'),
            initialValue: satuan,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Kapasitas',
              helperText: 'Batas isi lokasi ini',
              isDense: true,
              border: OutlineInputBorder(),
            ),
            items: [
              const DropdownMenuItem<String?>(
                value: null,
                child: Text('Tanpa batasan'),
              ),
              for (final s in kKapasitasSatuan)
                DropdownMenuItem<String?>(value: s, child: Text(_labels[s]!)),
            ],
            onChanged: onSatuanChanged,
          ),
        ),
        if (satuan != null) ...[
          const SizedBox(width: 10),
          Expanded(
            flex: 4,
            child: TextField(
              key: const ValueKey('lokasi-kapasitas-maks'),
              controller: maksController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'Maksimal',
                suffixText: kapasitasSatuanText(satuan!),
                errorText: errorText,
                isDense: true,
                border: const OutlineInputBorder(),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Warna kapasitas: hijau (< 80%), kuning (80–99%), merah (penuh / lebih).
Color kapasitasColor(KapasitasInfo k) => switch (k.level) {
      2 => const Color(0xFFDC2626),
      1 => const Color(0xFFD97706),
      _ => const Color(0xFF16A34A),
    };

/// Bar isi vs batas lokasi, mis. "18 / 20 label". Kosong bila tanpa batasan.
class KapasitasBar extends StatelessWidget {
  final KapasitasInfo? kapasitas;
  final bool compact;

  const KapasitasBar({super.key, required this.kapasitas, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final k = kapasitas;
    if (k == null) return const SizedBox.shrink();
    final color = kapasitasColor(k);
    final status = k.lebih ? ' · lebih' : (k.penuh ? ' · penuh' : '');
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(
            value: k.rasio.clamp(0, 1).toDouble(),
            minHeight: compact ? 4 : 6,
            backgroundColor: color.withValues(alpha: 0.15),
            valueColor: AlwaysStoppedAnimation(color),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          '${k.text}$status',
          textAlign: compact ? TextAlign.center : TextAlign.start,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: compact ? 9 : 11,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ],
    );
  }
}
