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
