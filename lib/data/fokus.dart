import '../services/session.dart';
import '../utils.dart';

/// Satu tipe fokus (diatur MT & PIC NKA, berlaku semua area), misal "Reno 17" (HP) atau "Watch 5" (IoT).
class TipeFokus {
  final int id;
  final String nama;
  final String tipe; // 'HP' | 'IOT'
  const TipeFokus(this.id, this.nama, this.tipe);

  /// Kunci di data capaian & target toko: 'fokus:<id>'.
  String get kunci => 'fokus:$id';
  bool get isHp => tipe == 'HP';
}

/// Daftar tipe fokus aktif, dimuat saat login / buka aplikasi (urut sesuai pengaturan).
class FokusData {
  static List<TipeFokus> daftar = const [];

  static List<TipeFokus> get hp => daftar.where((f) => f.isHp).toList();
  static List<TipeFokus> get iot => daftar.where((f) => !f.isHp).toList();

  static Future<void> muat() async {
    try {
      final r = asList(await Session.db
          .from('tipe_fokus')
          .select('id,nama,tipe')
          .eq('aktif', true)
          .order('urutan')
          .order('id'));
      daftar = [for (final f in r) TipeFokus(toNum(f['id']).toInt(), '${f['nama']}', '${f['tipe']}')];
    } catch (_) {
      // Tabel belum ada (SQL tahap2t belum dijalankan): tanpa kotak fokus.
    }
  }
}
