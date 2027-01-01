import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/session.dart';
import '../theme.dart';
import '../utils.dart';
import 'kontribusi_tipe.dart';
import 'sell_out_card.dart';
import 'widgets.dart';

/// Ukuran yang dibandingkan.
enum UkuranBanding {
  hp('HP', 'unit', false),
  value('Value HP', 'value', false),
  iot('IoT', 'iot', true);

  final String label;

  /// Kolom di hasil kalender_penjualan.
  final String kolom;
  final bool iotSaja;
  const UkuranBanding(this.label, this.kolom, this.iotSaja);

  String fmt(num v) => this == UkuranBanding.value ? rupiahSingkat(v) : '${angka(v)} unit';
}

/// Capaian satu tipe bulan ini dan bulan lalu, keduanya sampai tanggal yang sama.
class BandingTipe {
  final String nama;
  final num kini;
  final num lalu;
  const BandingTipe(this.nama, this.kini, this.lalu);
  num get selisih => kini - lalu;
}

/// Penjualan bulan berjalan dan bulan sebelumnya. Memakai fungsi server yang sudah ada
/// (kalender_penjualan & kontribusi_tipe), jadi tidak butuh SQL tambahan.
class DataBanding {
  final DateTime tanggal;
  final List<Map<String, dynamic>> _hariKini, _hariLalu, _tipeKini, _tipeLalu;
  DataBanding._(this.tanggal, this._hariKini, this._hariLalu, this._tipeKini, this._tipeLalu);

  /// Bulan lalu tidak berubah lagi, jadi cukup diunduh sekali selama aplikasi terbuka.
  static final _cacheLalu = <String, List<List<Map<String, dynamic>>>>{};

  static DateTime tanggalLalu(DateTime t) =>
      DateTime(t.year, t.month - 1, math.min(t.day, DateTime(t.year, t.month, 0).day));

  static Future<DataBanding> muat(int? storeId, DateTime tanggal) async {
    Future<List<List<Map<String, dynamic>>>> ambil(DateTime t) => Future.wait([
          Session.db
              .rpc('kalender_penjualan', params: {'p_bulan': ymd(monthStart(t)), 'p_store': storeId}).then((v) => asList(v)),
          Session.db.rpc('kontribusi_tipe', params: {'p_store': storeId, 'p_tanggal': ymd(t)}).then((v) => asList(v)),
        ]);
    final lalu = tanggalLalu(tanggal);
    final kunci = '${Session.current?.id}|$storeId|${ymd(lalu)}';
    final kini = ambil(tanggal);
    final hasil = await Future.wait([
      kini,
      _cacheLalu.containsKey(kunci) ? Future.value(_cacheLalu[kunci]!) : ambil(lalu),
    ]);
    _cacheLalu[kunci] = hasil[1];
    return DataBanding._(tanggal, hasil[0][0], hasil[1][0], hasil[0][1], hasil[1][1]);
  }

  String get bulanKini => namaBulan(tanggal).split(' ').first;
  String get bulanLalu => namaBulan(tanggalLalu(tanggal)).split(' ').first;
  int get hariLalu => tanggalLalu(tanggal).day;

  static List<num> _kumulatif(List<Map<String, dynamic>> rows, String kolom, int sampai) {
    final perHari = List<num>.filled(sampai, 0);
    for (final r in rows) {
      final d = parseDate('${r['tanggal']}').day;
      if (d <= sampai) perHari[d - 1] += toNum(r[kolom]);
    }
    num total = 0;
    return [for (final v in perHari) total += v];
  }

  /// Total berjalan tgl 1 s.d. tanggal terpilih.
  List<num> kini(UkuranBanding u) => _kumulatif(_hariKini, u.kolom, tanggal.day);

  /// Total berjalan bulan lalu, satu bulan penuh.
  List<num> lalu(UkuranBanding u) =>
      _kumulatif(_hariLalu, u.kolom, DateTime(tanggal.year, tanggal.month, 0).day);

  List<BandingTipe> tipe(UkuranBanding u) {
    final kolom = u == UkuranBanding.value ? 'value' : 'unit';
    Map<String, num> jumlah(List<Map<String, dynamic>> rows) {
      final m = <String, num>{};
      for (final r in rows) {
        if ((r['tipe'] == 'IOT') != u.iotSaja) continue;
        final n = namaTipe('${r['nama']}');
        m[n] = (m[n] ?? 0) + toNum(r[kolom]);
      }
      return m;
    }

    final a = jumlah(_tipeKini);
    final b = jumlah(_tipeLalu);
    return [for (final n in {...a.keys, ...b.keys}) BandingTipe(n, a[n] ?? 0, b[n] ?? 0)];
  }

  /// Tipe yang turun, dari penurunan terbesar.
  List<BandingTipe> turun(UkuranBanding u) =>
      tipe(u).where((t) => t.selisih < 0).toList()..sort((a, b) => a.selisih.compareTo(b.selisih));

  /// Tipe yang naik, dari kenaikan terbesar.
  List<BandingTipe> naik(UkuranBanding u) =>
      tipe(u).where((t) => t.selisih > 0).toList()..sort((a, b) => b.selisih.compareTo(a.selisih));
}

/// Kartu beranda: grafik penjualan bulan ini vs bulan lalu dan tipe yang paling turun.
/// [storeId] null = semua toko di cakupan akun.
class BandingPenjualanCard extends StatefulWidget {
  final int? storeId;
  final DateTime tanggal;
  final String? judul;
  final int rev;

  /// Jeda minimal muat ulang saat [rev] naik (beranda atasan menyegarkan diri tiap menit).
  final Duration jeda;
  const BandingPenjualanCard({
    super.key,
    required this.storeId,
    required this.tanggal,
    this.judul,
    this.rev = 0,
    this.jeda = Duration.zero,
  });

  @override
  State<BandingPenjualanCard> createState() => _BandingPenjualanCardState();
}

class _BandingPenjualanCardState extends State<BandingPenjualanCard> {
  DataBanding? _d;
  String? _error;
  DateTime _dimuat = DateTime(2000);
  UkuranBanding _u = UkuranBanding.hp;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant BandingPenjualanCard old) {
    super.didUpdateWidget(old);
    if (old.rev != widget.rev && DateTime.now().difference(_dimuat) >= widget.jeda) _load();
  }

  Future<void> _load() async {
    _dimuat = DateTime.now();
    try {
      final d = await DataBanding.muat(widget.storeId, widget.tanggal);
      if (mounted) {
        setState(() {
          _d = d;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = errMsg(e));
    }
  }

  void _riwayat() => Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => RiwayatPenjualanScreen(storeId: widget.storeId, tanggal: widget.tanggal)));

  @override
  Widget build(BuildContext context) {
    final d = _d;
    if (d == null) {
      return Card(
        child: _error == null
            ? const Padding(padding: EdgeInsets.all(16), child: LinearProgressIndicator())
            : ListTile(
                title: const Text('Grafik penjualan gagal dimuat'),
                subtitle: Text(_error!),
                trailing: IconButton(onPressed: _load, icon: const Icon(Icons.refresh), tooltip: 'Coba lagi'),
              ),
      );
    }
    final turun = d.turun(_u);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${d.bulanKini} vs ${d.bulanLalu}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          if (widget.judul != null) Text(widget.judul!, style: TextStyle(fontSize: 12, color: abu700)),
          const SizedBox(height: 10),
          PilihUkuran(nilai: _u, onPilih: (u) => setState(() => _u = u)),
          const SizedBox(height: 12),
          RingkasBanding(data: d, ukuran: _u),
          const SizedBox(height: 10),
          GrafikBanding(key: ValueKey(_u), data: d, ukuran: _u),
          Divider(height: 24, color: abu200),
          if (turun.isEmpty)
            Text('Tidak ada tipe yang turun', style: TextStyle(color: abu700))
          else ...[
            Text('Tipe yang turun (${turun.length})', style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            for (final t in turun.take(3)) BarisBanding(t, _u),
          ],
          const SizedBox(height: 4),
          Wrap(spacing: 4, children: [
            TextButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => BandingTipeScreen(data: d, ukuran: _u, judul: widget.judul),
              )),
              child: const Text('Lihat semua tipe'),
            ),
            TextButton(onPressed: _riwayat, child: const Text('Riwayat penjualan')),
          ]),
        ]),
      ),
    );
  }
}

class PilihUkuran extends StatelessWidget {
  final UkuranBanding nilai;
  final ValueChanged<UkuranBanding> onPilih;
  const PilihUkuran({super.key, required this.nilai, required this.onPilih});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: double.infinity,
        child: SegmentedButton<UkuranBanding>(
          showSelectedIcon: false,
          segments: [for (final u in UkuranBanding.values) ButtonSegment(value: u, label: Text(u.label))],
          selected: {nilai},
          onSelectionChanged: (s) => onPilih(s.first),
        ),
      );
}

/// Angka utama: capaian bulan ini, selisih terhadap bulan lalu s.d. tanggal yang sama.
class RingkasBanding extends StatelessWidget {
  final DataBanding data;
  final UkuranBanding ukuran;
  const RingkasBanding({super.key, required this.data, required this.ukuran});

  @override
  Widget build(BuildContext context) {
    final kini = data.kini(ukuran).last;
    final penuh = data.lalu(ukuran);
    final lalu = penuh[data.hariLalu - 1];
    final beda = kini - lalu;
    final warna = beda > 0 ? warnaBaik : (beda < 0 ? warnaBuruk : abu700);
    final String ket;
    if (penuh.last <= 0) {
      ket = 'Belum ada data ${data.bulanLalu}';
    } else if (beda == 0) {
      ket = 'Sama dengan ${data.bulanLalu}';
    } else {
      final persen = lalu > 0 ? ' (${(beda.abs() / lalu * 100).toStringAsFixed(0)}%)' : '';
      ket = '${beda > 0 ? 'Naik' : 'Turun'} ${ukuran.fmt(beda.abs())}$persen';
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 10, children: [
        Text(ukuran.fmt(kini), style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
        Row(mainAxisSize: MainAxisSize.min, children: [
          if (penuh.last > 0 && beda != 0)
            Icon(beda > 0 ? Icons.arrow_upward : Icons.arrow_downward, size: 16, color: warna),
          Text(ket, style: TextStyle(color: penuh.last > 0 ? warna : abu700, fontWeight: FontWeight.w600)),
        ]),
      ]),
      if (penuh.last > 0)
        Text(
          '${data.bulanLalu} s.d. tgl ${data.hariLalu}: ${ukuran.fmt(lalu)} · sebulan penuh ${ukuran.fmt(penuh.last)}',
          style: TextStyle(fontSize: 12, color: abu700),
        ),
    ]);
  }
}

/// Grafik garis total berjalan: bulan ini (berwarna) dan bulan lalu (abu). Sentuh atau geser untuk melihat per tanggal.
class GrafikBanding extends StatefulWidget {
  final DataBanding data;
  final UkuranBanding ukuran;
  const GrafikBanding({super.key, required this.data, required this.ukuran});

  @override
  State<GrafikBanding> createState() => _GrafikBandingState();
}

class _GrafikBandingState extends State<GrafikBanding> {
  int? _hari;

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final u = widget.ukuran;
    final kini = d.kini(u);
    final lalu = d.lalu(u);
    if (kini.last <= 0 && lalu.last <= 0) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Text('Belum ada penjualan ${u.label} di kedua bulan', style: TextStyle(color: abu700)),
      );
    }
    final totalHari = math.max(monthEnd(d.tanggal).day, lalu.length);
    final hari = (_hari ?? d.tanggal.day).clamp(1, totalHari);
    final utama = Theme.of(context).colorScheme.primary;
    String isi(List<num> v) => hari <= v.length ? u.fmt(v[hari - 1]) : '-';

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 14, runSpacing: 2, children: [
        Text('Tgl $hari', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
        _legenda(utama, '${d.bulanKini}: ${isi(kini)}'),
        _legenda(warnaBulanLalu, '${d.bulanLalu}: ${isi(lalu)}'),
      ]),
      const SizedBox(height: 8),
      LayoutBuilder(builder: (context, c) {
        void sentuh(Offset p) {
          final lebar = c.maxWidth - _PelukisBanding.kiri - _PelukisBanding.kanan;
          final h = ((p.dx - _PelukisBanding.kiri) / lebar * (totalHari - 1)).round() + 1;
          setState(() => _hari = h.clamp(1, totalHari));
        }

        return Semantics(
          label: 'Grafik total ${u.label} berjalan. ${d.bulanKini} ${u.fmt(kini.last)} sampai tanggal ${d.tanggal.day}, '
              '${d.bulanLalu} ${u.fmt(lalu[d.hariLalu - 1])} sampai tanggal ${d.hariLalu}.',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (e) => sentuh(e.localPosition),
            onHorizontalDragUpdate: (e) => sentuh(e.localPosition),
            child: CustomPaint(
              size: Size(c.maxWidth, 160),
              painter: _PelukisBanding(
                kini: kini,
                lalu: lalu,
                totalHari: totalHari,
                hari: hari,
                warnaKini: utama,
                warnaLalu: warnaBulanLalu,
                garis: abu200,
                tulisan: abu700,
                kartu: Theme.of(context).cardTheme.color ?? Colors.white,
                fmt: (v) => u == UkuranBanding.value ? rupiahSingkat(v).replaceFirst('Rp', '') : angka(v),
              ),
            ),
          ),
        );
      }),
    ]);
  }

  Widget _legenda(Color c, String teks) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 14, height: 3, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(2))),
        const SizedBox(width: 5),
        Text(teks, style: const TextStyle(fontSize: 12)),
      ]);
}

class _PelukisBanding extends CustomPainter {
  static const kiri = 44.0;
  static const kanan = 8.0;
  static const _bawah = 18.0;
  static const _atas = 8.0;

  final List<num> kini, lalu;
  final int totalHari, hari;
  final Color warnaKini, warnaLalu, garis, tulisan, kartu;
  final String Function(num) fmt;
  const _PelukisBanding({
    required this.kini,
    required this.lalu,
    required this.totalHari,
    required this.hari,
    required this.warnaKini,
    required this.warnaLalu,
    required this.garis,
    required this.tulisan,
    required this.kartu,
    required this.fmt,
  });

  /// Batas atas sumbu yang bulat dan habis dibagi 2 (0, tengah, atas).
  static double _batas(num maks) {
    if (maks <= 2) return 2;
    final p = math.pow(10, (math.log(maks) / math.ln10).floor()).toDouble();
    for (final k in const [1, 2, 4, 5, 6, 8, 10]) {
      final v = k * p;
      if (v >= maks && (p > 1 || v % 2 == 0)) return v;
    }
    return 10 * p;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final lebar = size.width - kiri - kanan;
    final tinggi = size.height - _atas - _bawah;
    final batas = _batas(math.max(kini.last, lalu.last));
    double x(int h) => kiri + (h - 1) / (totalHari - 1) * lebar;
    double y(num v) => _atas + tinggi - v / batas * tinggi;

    void teks(String s, Offset p, {bool rataKanan = false, bool tengah = false}) {
      final t = TextPainter(
        text: TextSpan(text: s, style: TextStyle(fontFamily: 'Figtree', fontSize: 11, color: tulisan)),
        textDirection: TextDirection.ltr,
      )..layout();
      final dx = rataKanan ? p.dx - t.width : (tengah ? p.dx - t.width / 2 : p.dx);
      t.paint(canvas, Offset(math.min(dx, size.width - t.width), p.dy));
    }

    final kisi = Paint()
      ..color = garis
      ..strokeWidth = 1;
    for (final v in [0.0, batas / 2, batas]) {
      canvas.drawLine(Offset(kiri, y(v)), Offset(size.width - kanan, y(v)), kisi);
      teks(fmt(v), Offset(kiri - 6, y(v) - 7), rataKanan: true);
    }
    for (final h in {1, 10, 20, totalHari}) {
      teks('$h', Offset(x(h), size.height - 14), tengah: true);
    }
    canvas.drawLine(
        Offset(x(hari), _atas),
        Offset(x(hari), _atas + tinggi),
        Paint()
          ..color = tulisan.withValues(alpha: 0.5)
          ..strokeWidth = 1);

    void jalur(List<num> v, Color c, double tebal) {
      final p = Path()..moveTo(x(1), y(v.first));
      for (var i = 1; i < v.length; i++) {
        p.lineTo(x(i + 1), y(v[i]));
      }
      canvas.drawPath(
          p,
          Paint()
            ..color = c
            ..style = PaintingStyle.stroke
            ..strokeWidth = tebal
            ..strokeJoin = StrokeJoin.round
            ..strokeCap = StrokeCap.round);
      if (hari <= v.length) {
        final o = Offset(x(hari), y(v[hari - 1]));
        canvas.drawCircle(o, 6, Paint()..color = kartu);
        canvas.drawCircle(o, 4, Paint()..color = c);
      }
    }

    jalur(lalu, warnaLalu, 2);
    jalur(kini, warnaKini, 2.5);
  }

  @override
  bool shouldRepaint(covariant _PelukisBanding o) =>
      o.kini != kini || o.lalu != lalu || o.hari != hari || o.warnaKini != warnaKini || o.kartu != kartu;
}

/// Satu tipe: bulan lalu → bulan ini, dan selisihnya.
class BarisBanding extends StatelessWidget {
  final BandingTipe t;
  final UkuranBanding ukuran;
  const BarisBanding(this.t, this.ukuran, {super.key});

  @override
  Widget build(BuildContext context) {
    final naik = t.selisih > 0;
    final c = naik ? warnaBaik : (t.selisih < 0 ? warnaBuruk : abu700);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t.nama, style: const TextStyle(fontWeight: FontWeight.w600)),
            Text('${ukuran.fmt(t.lalu)} → ${ukuran.fmt(t.kini)}', style: TextStyle(fontSize: 12, color: abu700)),
          ]),
        ),
        if (t.selisih != 0) Icon(naik ? Icons.arrow_upward : Icons.arrow_downward, size: 16, color: c),
        Text(t.selisih == 0 ? 'Tetap' : ukuran.fmt(t.selisih.abs()), style: TextStyle(fontWeight: FontWeight.bold, color: c)),
      ]),
    );
  }
}

/// Semua tipe: yang turun lebih dulu, lalu yang naik dan yang tetap.
class BandingTipeScreen extends StatefulWidget {
  final DataBanding data;
  final UkuranBanding ukuran;
  final String? judul;
  const BandingTipeScreen({super.key, required this.data, required this.ukuran, this.judul});

  @override
  State<BandingTipeScreen> createState() => _BandingTipeScreenState();
}

class _BandingTipeScreenState extends State<BandingTipeScreen> {
  late UkuranBanding _u = widget.ukuran;

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final tetap = d.tipe(_u).where((t) => t.selisih == 0 && t.kini > 0).toList();
    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Tipe naik & turun'),
          Text(
            [
              if (widget.judul != null) widget.judul!,
              '${d.bulanKini} tgl 1-${d.tanggal.day} vs ${d.bulanLalu} tgl 1-${d.hariLalu}',
            ].join(' · '),
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.normal),
          ),
        ]),
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 24), children: [
        PilihUkuran(nilai: _u, onPilih: (u) => setState(() => _u = u)),
        ..._bagian('Turun', d.turun(_u)),
        ..._bagian('Naik', d.naik(_u)),
        ..._bagian('Tetap', tetap),
        if (d.tipe(_u).isEmpty) const EmptyState(icon: Icons.bar_chart, text: 'Belum ada penjualan di kedua bulan'),
      ]),
    );
  }

  List<Widget> _bagian(String judul, List<BandingTipe> list) => list.isEmpty
      ? const []
      : [
          SectionHeader('$judul (${list.length})'),
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Column(children: [
                for (final (i, t) in list.indexed) ...[
                  if (i > 0) Divider(height: 1, color: abu200),
                  BarisBanding(t, _u),
                ],
              ]),
            ),
          ),
        ];
}
