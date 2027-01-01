import 'package:flutter/material.dart';

import '../data/fokus.dart';
import '../data/nka.dart';
import '../theme.dart';
import '../utils.dart';
import 'sell_out_card.dart';

/// Header tema: gradasi burgundy, logo di kiri atas, Ollie kambing di kanan. Satu per layar.
class HeaderTema extends StatelessWidget {
  final String judul;

  /// Baris kedua berwarna emas.
  final String sorot;
  final double tinggi;
  const HeaderTema({super.key, required this.judul, required this.sorot, this.tinggi = 116});

  @override
  Widget build(BuildContext context) {
    final huruf = TextStyle(fontSize: tinggi * 0.19, height: 1.15, fontWeight: FontWeight.w800, color: teksTerang);
    return Container(
      constraints: BoxConstraints(minHeight: tinggi),
      margin: const EdgeInsets.all(4),
      padding: const EdgeInsets.fromLTRB(18, 8, 12, 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: const RadialGradient(
          center: Alignment(0.56, 1),
          radius: 2.4,
          colors: [burgundyTerang, burgundy, burgundyPekat],
          stops: [0, 0.42, 1],
        ),
      ),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Image.asset('assets/logo_big_sampit.png', height: 15, semanticLabel: 'OPPO Big Sampit'),
            SizedBox(height: tinggi * 0.1),
            Text(judul, maxLines: 1, overflow: TextOverflow.ellipsis, style: huruf),
            Text(sorot, maxLines: 1, overflow: TextOverflow.ellipsis, style: huruf.copyWith(color: emasTerang)),
          ]),
        ),
        const SizedBox(width: 8),
        Image.asset('assets/ollie_kambing.png', height: tinggi - 16, excludeFromSemantics: true),
      ]),
    );
  }
}

/// Kartu utama beranda: unit HP bulan ini terhadap target, dengan kebutuhan per hari kerja.
class PenjualanUtamaCard extends StatelessWidget {
  final Map<String, dynamic> hari;
  final Map<String, dynamic> bulan;
  final Map<String, dynamic> target;
  final HariKerja hk;
  final VoidCallback onTap;
  const PenjualanUtamaCard({
    super.key,
    required this.hari,
    required this.bulan,
    required this.target,
    required this.hk,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final unit = toNum(bulan['unit']);
    final tgt = toNum(target['unit']);
    final kurang = tgt - unit;
    final String ket;
    if (tgt <= 0) {
      ket = 'Target bulan ini belum diatur';
    } else if (kurang <= 0) {
      ket = 'Target tercapai';
    } else if (hk.sisaHariKerja <= 0) {
      ket = 'Kurang ${angka(kurang)} unit';
    } else {
      ket = 'Kurang ${angka(kurang)} unit · sisa ${hk.sisaHariKerja} hari kerja · '
          'perlu ${angka(hk.perHari(tgt, unit).ceil())} unit/hari';
    }
    const putih = TextStyle(color: teksTerang, fontSize: 13);
    final sorot = modeGelap ? Colors.white : emasTerang;
    return Card(
      color: modeGelap ? const Color(0xFF1F4735) : burgundy,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Expanded(child: Text('Penjualan HP bulan ini', style: putih)),
              if (tgt > 0) Text(pctStr(unit, tgt), style: putih.copyWith(fontWeight: FontWeight.bold)),
              const Icon(Icons.chevron_right, color: teksTerang, size: 20),
            ]),
            const SizedBox(height: 4),
            Text.rich(
              TextSpan(children: [
                TextSpan(text: angka(unit), style: TextStyle(fontSize: 40, fontWeight: FontWeight.w900, height: 1.1, color: sorot)),
                TextSpan(text: tgt > 0 ? ' / ${angka(tgt)} unit' : ' unit', style: const TextStyle(fontSize: 16)),
              ]),
              style: const TextStyle(color: teksTerang),
            ),
            if (tgt > 0) ...[
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(5),
                child: LinearProgressIndicator(
                  value: (unit / tgt).clamp(0, 1).toDouble(),
                  minHeight: 10,
                  color: sorot,
                  backgroundColor: Colors.white.withValues(alpha: 0.28),
                ),
              ),
            ],
            const SizedBox(height: 10),
            Text(ket, style: putih.copyWith(fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text(
              'Hari ini ${angka(toNum(hari['unit']))} unit · value ${rupiahSingkat(toNum(bulan['value']))} · '
              'timegone ${hk.timegone.toStringAsFixed(0)}%',
              style: putih,
            ),
          ]),
        ),
      ),
    );
  }
}

/// Kotak kecil capaian tiap tipe fokus aktif (HP dan IoT), 2 kolom. Datanya dari rekap yang sudah dimuat.
class FokusRingkas extends StatelessWidget {
  final Map<String, dynamic> bulan;
  final Map<String, dynamic> target;
  final HariKerja hk;
  final void Function(String fokus) onTap;
  const FokusRingkas({super.key, required this.bulan, required this.target, required this.hk, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final list = [...FokusData.hp, ...FokusData.iot];
    if (list.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(builder: (context, c) {
      final kolom = list.length == 1 ? 1 : 2;
      return Wrap(children: [
        for (final f in list) SizedBox(width: c.maxWidth / kolom, child: _kotak(context, f)),
      ]);
    });
  }

  Widget _kotak(BuildContext context, TipeFokus f) {
    final capai = toNum(bulan[f.kunci]);
    final tgt = toNum(target[f.kunci]);
    final warna = tgt <= 0 ? abu800 : (pct(capai, tgt) >= hk.timegone ? warnaBaik : warnaBuruk);
    return Card(
      child: InkWell(
        onTap: () => onTap(f.nama),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(f.nama, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: abu700)),
            const SizedBox(height: 2),
            Text('${angka(capai)} unit', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: warna)),
            Text(tgt > 0 ? 'dari ${angka(tgt)} · ${pctStr(capai, tgt)}' : 'bulan ini',
                style: TextStyle(fontSize: 12, color: abu700)),
          ]),
        ),
      ),
    );
  }
}

/// Satu bagian laporan harian untuk daftar tugas.
class TugasLaporan {
  final IconData icon;
  final String judul;
  final String status;
  final bool ok;
  final bool peringatan;
  final VoidCallback buka;
  const TugasLaporan({
    required this.icon,
    required this.judul,
    required this.status,
    required this.ok,
    this.peringatan = false,
    required this.buka,
  });
}

/// Progres laporan harian: "3 dari 4 selesai".
class ProgresLaporanCard extends StatelessWidget {
  final int selesai;
  final int total;
  final String keterangan;
  final Color warna;
  final VoidCallback? onTap;
  const ProgresLaporanCard({
    super.key,
    required this.selesai,
    required this.total,
    required this.keterangan,
    required this.warna,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            SizedBox(
              width: 48,
              height: 48,
              child: Stack(alignment: Alignment.center, children: [
                Positioned.fill(
                  child: CircularProgressIndicator(
                    value: total == 0 ? 0 : selesai / total,
                    strokeWidth: 5,
                    color: warna,
                    backgroundColor: abu200,
                  ),
                ),
                Text('$selesai/$total', style: const TextStyle(fontWeight: FontWeight.bold)),
              ]),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Laporan $selesai dari $total selesai', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                Text(keterangan, style: TextStyle(fontSize: 13, color: warna)),
              ]),
            ),
            if (onTap != null) Icon(Icons.chevron_right, color: abu600),
          ]),
        ),
      ),
    );
  }
}

/// Daftar tugas laporan dalam satu kartu.
class DaftarTugasCard extends StatelessWidget {
  final List<TugasLaporan> tugas;
  const DaftarTugasCard({super.key, required this.tugas});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      child: Column(children: [
        for (final (i, t) in tugas.indexed) ...[
          if (i > 0) Divider(height: 1, indent: 68, color: abu200),
          _baris(t, cs),
        ],
      ]),
    );
  }

  Widget _baris(TugasLaporan t, ColorScheme cs) {
    final c = !t.ok ? abu700 : (t.peringatan ? warnaWaspada : warnaBaik);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(color: cs.primary.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
        child: Icon(t.icon, color: cs.primary, size: 22),
      ),
      title: Text(t.judul, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(t.status, style: TextStyle(color: c)),
      trailing: Icon(!t.ok ? Icons.chevron_right : (t.peringatan ? Icons.warning_amber : Icons.check_circle), color: c),
      onTap: t.buka,
    );
  }
}
