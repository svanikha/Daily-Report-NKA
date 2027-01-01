import 'package:flutter/material.dart';
import '../../theme.dart';

import '../../data/nka.dart';
import '../riwayat_fokus_screen.dart';
import '../../services/session.dart';
import '../../utils.dart';
import '../../widgets/banding_penjualan.dart';
import '../../widgets/beranda_ringkas.dart';
import '../../widgets/estimasi_gaji.dart';
import '../../widgets/insentif_harian.dart';
import '../../widgets/kalender_penjualan.dart';
import '../../widgets/kewajiban_card.dart';
import '../../widgets/kontribusi_kategori.dart';
import '../../widgets/kontribusi_tipe.dart';
import '../../widgets/pengingat_pc.dart';
import '../../widgets/pengumuman.dart';
import '../../widgets/reno17.dart';
import '../../widgets/sell_out_card.dart';
import '../../widgets/target_weekly.dart';
import '../../widgets/widgets.dart';
import '../pc/istirahat_card.dart';
import 'activity_screen.dart';
import 'display_screen.dart';
import 'ms_allbrand_screen.dart';
import 'laporan_screen.dart';
import 'penjualan_bulan_screen.dart';
import 'penjualan_screen.dart';
import 'stok_screen.dart';

/// Menu bawah tampilan toko.
enum _Menu {
  beranda('Beranda', Icons.home_outlined),
  laporan('Laporan', Icons.checklist),
  penjualan('Penjualan', Icons.bar_chart),
  pendapatan('Pendapatan', Icons.account_balance_wallet_outlined);

  final String label;
  final IconData icon;
  const _Menu(this.label, this.icon);
}

/// Isi satu toko pada satu tanggal, dibagi 4 menu: beranda ringkas, laporan harian, penjualan,
/// dan pendapatan (hanya toko yang punya PC). Dipakai beranda PC dan detail toko atasan.
class HariTokoView extends StatefulWidget {
  final TokoHari toko;

  /// Dipanggil setiap data selesai dimuat (beranda PC memakainya untuk menjadwalkan pengingat).
  final void Function(Map<String, dynamic> rekap)? onLoaded;
  const HariTokoView({super.key, required this.toko, this.onLoaded});

  @override
  State<HariTokoView> createState() => HariTokoViewState();
}

class HariTokoViewState extends State<HariTokoView> {
  bool _loading = true;
  bool _sending = false;
  String? _error;
  Map<String, dynamic> _r = {};
  int _rev = 0; // naik setiap dimuat ulang: kartu kalender, kontribusi, insentif ikut memuat ulang
  _Menu _menu = _Menu.beranda;
  final _dibuka = <_Menu>{}; // menu yang sudah pernah dibuka

  TokoHari get t => widget.toko.denganLibur(_r['libur'] as String? ?? widget.toko.libur);

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void didUpdateWidget(covariant HariTokoView old) {
    super.didUpdateWidget(old);
    if (old.toko.storeId != widget.toko.storeId || old.toko.tgl != widget.toko.tgl) load();
  }

  Future<void> load() async {
    setState(() {
      _loading = _r.isEmpty;
      _error = null;
    });
    try {
      _r = asMap(await Session.db.rpc('rekap_toko', params: {'p_store': widget.toko.storeId, 'p_tanggal': widget.toko.tgl}));
      try {
        // Activity sosmed & cek limit (tahap1f.sql). Jika belum dijalankan, bagian Activity dikosongkan.
        _r['activity'] = await Session.db.rpc('rekap_activity', params: {'p_store': widget.toko.storeId, 'p_tanggal': widget.toko.tgl});
      } catch (_) {}
      try {
        // Kewajiban activity area (tahap2m.sql)
        _r['kewajiban'] = await Session.db.rpc('kewajiban_status', params: {'p_store': widget.toko.storeId, 'p_tanggal': widget.toko.tgl});
      } catch (_) {}
      widget.onLoaded?.call(_r);
      _rev++;
    } catch (e) {
      _error = errMsg(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _open(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    load();
  }

  Future<void> _kirim() async {
    final ok = await confirmDialog(context, 'Kirim laporan?',
        'Laporan ${t.toko} ${tglPendek(t.tanggal)} akan ditandai terkirim. Data masih bisa dikoreksi sampai 22.30 WIB.',
        yes: 'Kirim');
    if (!ok) return;
    setState(() => _sending = true);
    try {
      await Session.db.rpc('kirim_laporan', params: {'p_store': t.storeId, 'p_tanggal': t.tgl});
      await load();
      if (mounted) _open(LaporanScreen(toko: t));
    } catch (e) {
      if (mounted) showErr(context, e);
    }
    if (mounted) setState(() => _sending = false);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return ErrorRetry(error: _error!, onRetry: load);
    final tabs = [for (final m in _Menu.values) if (m != _Menu.pendapatan || t.punyaPc) m];
    final aktif = tabs.contains(_menu) ? _menu : _Menu.beranda;
    _dibuka.add(aktif);
    final sisaTugas = _wajib().where((x) => !x.ok).length;
    final perluLapor = _r['laporan'] == null && t.libur == null && t.hariIni;

    return PopScope(
      // PC: tombol kembali HP menuju Beranda dulu sebelum menutup aplikasi.
      canPop: aktif == _Menu.beranda || !Session.current!.isPc,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _pindah(_Menu.beranda);
      },
      child: Column(children: [
        Expanded(
          // Tab dibuat saat pertama dibuka lalu disimpan, jadi pindah tab tidak memuat ulang data.
          child: IndexedStack(
            index: tabs.indexOf(aktif),
            sizing: StackFit.expand,
            children: [
              for (final m in tabs)
                if (_dibuka.contains(m)) KeyedSubtree(key: ValueKey(m), child: _isi(m)) else const SizedBox.shrink(),
            ],
          ),
        ),
        NavigationBar(
          selectedIndex: tabs.indexOf(aktif),
          onDestinationSelected: (i) => _pindah(tabs[i]),
          destinations: [
            for (final m in tabs)
              NavigationDestination(
                icon: Badge(
                  isLabelVisible: m == _Menu.laporan && perluLapor && sisaTugas > 0,
                  label: Text('$sisaTugas'),
                  child: Icon(m.icon),
                ),
                label: m.label,
              ),
          ],
        ),
      ]),
    );
  }

  void _pindah(_Menu m) => setState(() => _menu = m);

  Widget _isi(_Menu m) => switch (m) {
        _Menu.beranda => _daftar(_beranda()),
        _Menu.laporan => _laporan(),
        _Menu.penjualan => _daftar(_penjualan()),
        _Menu.pendapatan => _daftar(_pendapatan()),
      };

  Widget _daftar(List<Widget> isi) => RefreshIndicator(
        onRefresh: load,
        child: ListView(
          primary: false,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
          children: isi,
        ),
      );

  Map<String, dynamic> get _hari => asMap(_r['hari']);
  Map<String, dynamic> get _bulan => asMap(_r['bulan']);
  Map<String, dynamic> get _target => asMap(_r['target']);
  HariKerja get _hk => HariKerja.dari(t.tanggal, offdaySisa: toNum(_r['offday_sisa']).toInt());

  void _bukaFokus(String f) =>
      _open(RiwayatFokusScreen(storeId: t.storeId, tanggal: t.tanggal, fokus: f, judul: t.toko));

  // ---------------------------------------------------------------- Beranda
  List<Widget> _beranda() {
    final me = Session.current!;
    final libur = _r['libur'] as String?;
    final istirahat = _istirahat();
    final sedangIstirahat = _r['istirahat'] != null && asMap(_r['istirahat'])['selesai'] == null;
    return [
      // Pengumuman disematkan paling atas beranda
      const PengumumanBanner(),
      if (me.isPc) HeaderTema(judul: 'Halo, ${me.nama.split(' ').first}', sorot: namaBulan(t.tanggal)),
      if (libur != null)
        InfoBanner(
          'Hari ini ${libur == 'izin' ? 'IZIN' : 'OFFDAY'}: PC tidak wajib lapor.'
          '${me.isPc ? '' : ' TL/Trainer bisa melengkapi data toko jika perlu.'}',
          icon: Icons.beach_access,
          color: Colors.teal,
        ),
      if (me.isPc) const PengingatPcCard(),
      if (sedangIstirahat && istirahat != null) istirahat,
      PenjualanUtamaCard(
        hari: _hari,
        bulan: _bulan,
        target: _target,
        hk: _hk,
        onTap: () => _pindah(_Menu.penjualan),
      ),
      _progres(onTap: () => _pindah(_Menu.laporan)),
      if (t.bolehIsiPenjualan)
        Padding(
          padding: const EdgeInsets.all(4),
          child: FilledButton.tonalIcon(
            onPressed: () => _open(PenjualanScreen(toko: t)),
            icon: const Icon(Icons.add),
            label: const Text('Catat penjualan'),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          ),
        ),
      if (t.punyaPc)
        TargetWeeklyCard(
          key: ValueKey('tw-${t.storeId}-${t.tgl}-$_rev'),
          storeId: t.storeId,
          tanggal: t.tanggal,
        ),
      BandingPenjualanCard(
        key: ValueKey('banding-${t.storeId}-${t.tgl}'),
        storeId: t.storeId,
        tanggal: t.tanggal,
        rev: _rev,
      ),
      FokusRingkas(bulan: _bulan, target: _target, hk: _hk, onTap: _bukaFokus),
      if (t.punyaPc) _insentifHari(),
      if (!sedangIstirahat && istirahat != null) istirahat,
    ];
  }

  Widget _insentifHari() => InsentifHariCard(
        key: ValueKey('ins-${t.storeId}-${t.tgl}-$_rev'),
        storeId: t.storeId,
        tanggal: t.tanggal,
      );

  /// Kartu istirahat: PC bisa mulai/kembali hari ini, atasan hanya melihat.
  Widget? _istirahat() {
    if (Session.current!.isPc && t.hariIni && _r['libur'] == null) {
      return IstirahatCard(
        istirahat: _r['istirahat'] == null ? null : asMap(_r['istirahat']),
        toko: t.toko,
        onChanged: load,
      );
    }
    return _r['istirahat'] == null ? null : _istirahatInfo(asMap(_r['istirahat']));
  }

  // ---------------------------------------------------------------- Laporan
  /// Empat bagian yang wajib terisi sebelum laporan bisa dikirim (sama dengan laporan_kurang di server).
  List<TugasLaporan> _wajib() {
    final hari = _hari;
    final stokWaktu = _r['stok_waktu'] == null ? null : parseWib('${_r['stok_waktu']}');
    final display = asList(_r['display']);
    final displayOk = display.where((d) => d['ok'] == true).length;
    final adaJual = asList(_r['penjualan']).isNotEmpty;
    final pasar = toNum(hari['unit']) + toNum(hari['kompetitor']);
    return [
      TugasLaporan(
        icon: Icons.inventory_2_outlined,
        judul: 'Update stok',
        status: stokWaktu == null ? 'Belum diisi' : 'Diisi ${jamMenit(stokWaktu)}',
        ok: stokWaktu != null,
        buka: () => _open(StokScreen(toko: t)),
      ),
      TugasLaporan(
        icon: Icons.point_of_sale,
        judul: 'Penjualan OPPO',
        status: adaJual
            ? 'HP ${angka(toNum(hari['unit']))} unit · ${rupiah(toNum(hari['value']))} · IoT ${angka(toNum(hari['iot']))}'
            : (_r['nihil_penjualan'] == true ? 'Tidak ada penjualan (NOSELL)' : 'Belum ada penjualan'),
        ok: adaJual || _r['nihil_penjualan'] == true,
        buka: () => _open(PenjualanScreen(toko: t)),
      ),
      TugasLaporan(
        icon: Icons.pie_chart_outline,
        judul: 'MS Allbrand',
        status: _r['kompetitor_terisi'] == true
            ? 'Brand lain ${angka(toNum(hari['kompetitor']))} unit · MS OPPO ${pctStr(toNum(hari['unit']), pasar)}'
            : 'Belum diisi',
        ok: _r['kompetitor_terisi'] == true,
        buka: () => _open(MsAllbrandScreen(toko: t)),
      ),
      TugasLaporan(
        icon: Icons.storefront_outlined,
        judul: 'Cek display',
        status: _r['display_terisi'] == true
            ? '$displayOk/${display.length} checklist · ${_r['display_foto']} foto'
            : 'Belum diisi',
        ok: _r['display_terisi'] == true,
        peringatan: _r['display_terisi'] == true && displayOk < display.length,
        buka: () => _open(DisplayScreen(toko: t)),
      ),
    ];
  }

  /// Progres dan status waktu laporan (terkirim, sisa waktu, atau tidak lapor).
  Widget _progres({VoidCallback? onTap}) {
    final tugas = _wajib();
    final selesai = tugas.where((x) => x.ok).length;
    String ket;
    Color warna;
    if (_r['laporan'] != null) {
      final laporan = asMap(_r['laporan']);
      final pada = parseWib('${laporan['dikirim_pada']}');
      final tepat = isSameDay(pada, t.tanggal) && !lewatBatasLaporan(pada);
      ket = 'Terkirim ${jamMenit(pada)} WIB${tepat ? '' : ' (terlambat)'}'
          '${laporan['catatan'] != null ? '\nCatatan: ${laporan['catatan']}' : ''}';
      warna = tepat ? warnaBaik : warnaWaspada;
    } else if (t.libur != null) {
      ket = 'Tidak wajib lapor';
      warna = abu700;
    } else if (!t.hariIni || lewatBatasLaporan()) {
      ket = 'TIDAK LAPOR: belum dikirim sampai 22.30 WIB';
      warna = warnaBuruk;
    } else {
      final sisa = batasLaporanPada(t.tanggal).difference(wibNow());
      ket = '${selesai == tugas.length ? 'Lengkap, tinggal dikirim' : 'Belum dikirim'} · '
          'sisa ${sisa.inHours} jam ${sisa.inMinutes % 60} menit (batas 22.30 WIB)';
      warna = Theme.of(context).colorScheme.primary;
    }
    return ProgresLaporanCard(selesai: selesai, total: tugas.length, keterangan: ket, warna: warna, onTap: onTap);
  }

  Widget _laporan() {
    final wajib = _wajib();
    final berikut = wajib.where((x) => !x.ok).firstOrNull;
    final belumKirim = _r['laporan'] == null && t.bolehIsiHarian;
    return Column(children: [
      Expanded(
        child: _daftar([
          _progres(),
          const SectionHeader('Wajib diisi'),
          DaftarTugasCard(tugas: wajib),
          const SectionHeader('Activity'),
          DaftarTugasCard(tugas: [_activity()]),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => _open(LaporanScreen(toko: t)),
            icon: const Icon(Icons.image_outlined),
            label: const Text('Lihat & bagikan gambar laporan'),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          ),
        ]),
      ),
      if (belumKirim)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: berikut != null
              ? FilledButton.icon(
                  onPressed: berikut.buka,
                  icon: const Icon(Icons.arrow_forward),
                  label: Text('Lanjut isi ${berikut.judul}'),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                )
              : FilledButton.icon(
                  onPressed: _sending ? null : _kirim,
                  icon: busyIcon(_sending, Icons.send),
                  label: const Text('Kirim laporan'),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                ),
        ),
    ]);
  }

  /// Activity (sosmed & cek limit): tidak wajib untuk kirim laporan.
  TugasLaporan _activity() {
    final a = asMap(_r['activity']);
    final sosmed = asMap(a['sosmed_hari']).values.fold<num>(0, (x, v) => x + toNum(v));
    final leasing = asList(a['leasing_hari']);
    final approve = leasing.where((l) => l['hasil'] == 'Approve').length;
    final ada = sosmed > 0 || leasing.isNotEmpty;
    final wajib = asList(_r['kewajiban']);
    final h = hitungKewajiban(wajib);
    final ringkas = 'Activity ${angka(sosmed)} · cek limit ${leasing.length} ($approve approve)';
    return TugasLaporan(
      icon: Icons.campaign_outlined,
      judul: 'Activity (sosmed & cek limit)',
      status: wajib.isNotEmpty
          ? 'Kewajiban ${h.penuh}/${h.total} terpenuhi · $ringkas'
          : (ada ? ringkas : 'Belum ada (tidak ada kewajiban)'),
      ok: wajib.isNotEmpty ? h.penuh == h.total : ada,
      buka: () => _open(ActivityScreen(toko: t)),
    );
  }

  // -------------------------------------------------------------- Penjualan
  List<Widget> _penjualan() {
    final me = Session.current!;
    return [
      TimegoneBar(hk: _hk),
      SellOutCard(
        hari: _hari,
        bulan: _bulan,
        target: _target,
        hk: _hk,
        onTapHp: () => _open(PenjualanBulanScreen(toko: t, tipe: 'HP')),
        onTapIot: () => _open(PenjualanBulanScreen(toko: t, tipe: 'IOT')),
        onTapFokus: _bukaFokus,
      ),
      Reno17Card(
        key: ValueKey('r17-${t.storeId}-${t.tgl}'),
        storeId: t.storeId,
        tanggal: t.tanggal,
        namaToko: t.toko,
        rev: _rev,
        bolehInput: me.isPc || me.isTl || me.isPic,
      ),
      KalenderPenjualan(
        key: ValueKey('kal-${t.storeId}-$_rev'),
        selected: t.tanggal,
        storeId: t.storeId,
        // Ketuk tanggal: langsung buka detail penjualan tanggal itu
        onSelect: (d) => _open(PenjualanScreen(toko: t.padaTanggal(d))),
      ),
      if (!me.isPc)
        KontribusiKategori(
          key: ValueKey('kk-${t.storeId}-${t.tgl}-$_rev'),
          storeId: t.storeId,
          tanggal: t.tanggal,
        ),
      KontribusiTipe(
        key: ValueKey('kt-${t.storeId}-${t.tgl}-$_rev'),
        storeId: t.storeId,
        tanggal: t.tanggal,
      ),
    ];
  }

  // ------------------------------------------------------------- Pendapatan
  List<Widget> _pendapatan() => [
        EstimasiGajiCard(
          key: ValueKey('gaji-${t.storeId}-${t.tgl}-$_rev'),
          storeId: t.storeId,
          tanggal: t.tanggal,
          pcNama: t.pcNama,
        ),
        _insentifHari(),
      ];

  Widget _istirahatInfo(Map<String, dynamic> b) {
    final mulai = parseWib('${b['mulai']}');
    final durasi = toNum(b['durasi_menit']).toInt();
    final label = labelDurasi(durasi);
    if (b['selesai'] == null) {
      final lewat = wibNow().difference(mulai).inMinutes - durasi;
      return Card(
        child: ListTile(
          leading: Icon(Icons.timer, color: lewat > 0 ? warnaBuruk : Colors.amber.shade900),
          title: Text('Istirahat $label sejak ${jamMenit(mulai)}'),
          subtitle: Text(lewat > 0 ? 'Belum kembali · terlambat $lewat menit' : 'Masih istirahat'),
        ),
      );
    }
    final telat = toNum(b['terlambat_menit']).toInt();
    return Card(
      child: ListTile(
        leading: Icon(Icons.free_breakfast, color: telat > 0 ? warnaBuruk : warnaBaik),
        title: Text('Istirahat $label: ${jamMenit(mulai)} - ${jamMenit(parseWib('${b['selesai']}'))}'),
        subtitle: Text(telat > 0 ? 'Terlambat $telat menit' : 'Tepat waktu'),
      ),
    );
  }
}
