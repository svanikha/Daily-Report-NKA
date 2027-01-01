import 'package:flutter/material.dart';

import '../theme.dart';
import '../services/session.dart';
import '../utils.dart';

/// Pengumuman yang disematkan di beranda semua akun (tabel `pengumuman`, aktif = true).
/// Dimuat sekali per jalannya aplikasi; bila tabel belum ada, tidak tampil apa-apa.
class PengumumanBanner extends StatefulWidget {
  const PengumumanBanner({super.key});

  static Future<List<Map<String, dynamic>>>? _cache;

  /// Dipanggil setelah pengumuman diubah, agar banner memuat ulang saat tampil lagi.
  static void segarkan() => _cache = null;

  static Future<List<Map<String, dynamic>>> _muat() => _cache ??= () async {
        try {
          final r = await Session.db
              .from('pengumuman')
              .select('judul, isi')
              .eq('aktif', true)
              .order('urutan')
              .order('id');
          return asList(r);
        } catch (_) {
          _cache = null; // coba lagi lain kali
          return <Map<String, dynamic>>[];
        }
      }();

  @override
  State<PengumumanBanner> createState() => _PengumumanBannerState();
}

class _PengumumanBannerState extends State<PengumumanBanner> {
  List<Map<String, dynamic>> _list = const [];

  @override
  void initState() {
    super.initState();
    PengumumanBanner._muat().then((v) {
      if (mounted) setState(() => _list = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_list.isEmpty) return const SizedBox.shrink();
    final c = Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Column(children: [
        for (final p in _list)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(4, 0, 4, 6),
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: LinearGradient(
                colors: modeGelap ? [c, Color.lerp(c, const Color(0xFFFF8F00), 0.55)!] : const [burgundyTua, burgundyTerang],
              ),
            ),
            child: Row(children: [
              const Icon(Icons.campaign, color: Colors.white, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${p['judul']}',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14)),
                  if ('${p['isi'] ?? ''}'.isNotEmpty)
                    Text('${p['isi']}', style: const TextStyle(color: Colors.white, fontSize: 11.5)),
                ]),
              ),
            ]),
          ),
      ]),
    );
  }
}
