import 'package:flutter/material.dart';

import '../services/session.dart';
import '../utils.dart';
import 'widgets.dart';
import '../theme.dart';

/// Kartu Target Weekly: unit All Type minggu berjalan vs target minggu itu, estimasi akhir minggu,
/// keterangan bonus weekly, dan ringkasan M1-M4. Bonus weekly hanya didapat jika target minggu tercapai.
class TargetWeeklyCard extends StatefulWidget {
  final int storeId;
  final DateTime tanggal;
  const TargetWeeklyCard({super.key, required this.storeId, required this.tanggal});

  @override
  State<TargetWeeklyCard> createState() => _TargetWeeklyCardState();
}

class _TargetWeeklyCardState extends State<TargetWeeklyCard> {
  Map<String, dynamic>? _r;
  bool _gagal = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = asMap(await Session.db.rpc('target_weekly', params: {'p_store': widget.storeId, 'p_tanggal': ymd(widget.tanggal)}));
      if (mounted) setState(() => _r = r);
    } catch (_) {
      // Fungsi belum ada di server (tahap2u.sql belum dijalankan): sembunyikan kartu.
      if (mounted) setState(() => _gagal = true);
    }
  }

  /// Bonus weekly menurut tier unit (tanpa melihat target).
  num _bonusTier(num unit) {
    num b = 0;
    for (final t in asList(_r?['tiers'])) {
      final max = t['max'];
      if (unit >= toNum(t['min']) && (max == null || unit <= toNum(max)) && toNum(t['nilai']) > b) b = toNum(t['nilai']);
    }
    return b;
  }

  num get _tierTerendah {
    final tiers = asList(_r?['tiers']);
    return tiers.isEmpty ? 0 : tiers.map((t) => toNum(t['min'])).reduce((a, b) => a < b ? a : b);
  }

  @override
  Widget build(BuildContext context) {
    final r = _r;
    if (_gagal) return const SizedBox.shrink();
    if (r == null) return const Card(child: Padding(padding: EdgeInsets.all(16), child: LinearProgressIndicator()));
    final minggu = asList(r['minggu']);
    if (minggu.length < 4) return const SizedBox.shrink();
    final ini = toNum(r['minggu_ini']).toInt().clamp(1, 4);
    final m = minggu[ini - 1];
    final unit = toNum(m['unit']);
    final target = m['target'] == null ? null : toNum(m['target']);
    final dari = parseDate('${m['dari']}');
    final sampai = parseDate('${m['sampai']}');
    final tgl = widget.tanggal;
    final totalHari = sampai.difference(dari).inDays + 1;
    final jalan = (tgl.difference(dari).inDays + 1).clamp(1, totalHari);
    final sisaHari = (sampai.difference(tgl).inDays + 1).clamp(1, totalHari); // termasuk hari ini
    final estimasi = (unit / jalan * totalHari).round();
    final tercapai = target != null && unit >= target;
    final kurang = target == null ? 0 : (target - unit).clamp(0, target);
    final perHari = kurang <= 0 ? 0 : (kurang / sisaHari).ceil();
    final cs = Theme.of(context).colorScheme;
    final hijau = warnaBaik;
    final warna = tercapai ? hijau : cs.primary;

    final String ket;
    if (target == null) {
      ket = 'Target minggu ini belum keluar, bonus weekly menunggu target';
    } else if (tercapai) {
      final b = toNum(m['bonus']);
      ket = b > 0
          ? 'Target tercapai · bonus weekly saat ini ${rupiah(b)}'
          : 'Target tercapai · bonus weekly mulai ${angka(_tierTerendah)} unit';
    } else {
      final dapat = _bonusTier(target > _tierTerendah ? target : _tierTerendah);
      ket = _bonusTier(unit) > 0
          ? 'Tier unit saja belum cukup: capai target ${angka(target)} unit untuk bonus ${rupiah(dapat)}'
          : 'Capai target ${angka(target)} unit untuk bonus weekly ${rupiah(dapat)}';
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.flag, color: warna),
            const SizedBox(width: 8),
            Expanded(
              child: Text('Target Weekly · Minggu $ini (${dari.day}-${sampai.day} ${namaBulan(dari).split(' ').first})',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
            if (target != null)
              Pill(tercapai ? 'TERCAPAI' : 'Kurang ${angka(kurang)} unit', color: tercapai ? hijau : warnaWaspada),
          ]),
          const SizedBox(height: 8),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(angka(unit), style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold, color: warna)),
            Text(' / ${target == null ? '-' : angka(target)} unit All Type', style: Theme.of(context).textTheme.bodyMedium),
          ]),
          if (target != null) ...[
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: target <= 0 ? 1 : (unit / target).clamp(0, 1).toDouble(),
                minHeight: 8,
                color: warna,
                backgroundColor: warna.withValues(alpha: 0.15),
              ),
            ),
          ],
          const SizedBox(height: 6),
          Text(
            'Estimasi akhir minggu ${angka(estimasi)} unit · sisa $sisaHari hari'
            '${perHari > 0 ? ' · butuh $perHari unit/hari' : ''}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 4),
          Text(ket, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: tercapai ? hijau : null)),
          const Divider(height: 18),
          Row(children: [
            for (final w in minggu)
              Expanded(child: _ringkas(w, toNum(w['minggu']).toInt() == ini, hijau)),
          ]),
        ]),
      ),
    );
  }

  Widget _ringkas(Map<String, dynamic> w, bool aktif, Color hijau) {
    final t = w['target'] == null ? null : toNum(w['target']);
    final ok = w['tercapai'] == true;
    final c = ok ? hijau : (aktif ? Theme.of(context).colorScheme.primary : Colors.grey.shade600);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 2),
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: ok ? hijau.withValues(alpha: 0.12) : null,
        border: Border.all(color: c.withValues(alpha: aktif ? 0.9 : 0.3)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(children: [
        Text('M${w['minggu']}', style: TextStyle(fontSize: 11, color: c, fontWeight: FontWeight.bold)),
        Text('${angka(toNum(w['unit']))}/${t == null ? '-' : angka(t)}',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c)),
      ]),
    );
  }
}
