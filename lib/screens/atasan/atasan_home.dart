import 'dart:async';
import '../../theme.dart';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide Session;

import '../../data/nka.dart';
import '../../services/akun.dart';
import '../../services/presence_service.dart';
import '../../services/push_service.dart';
import '../../services/session.dart';
import '../../services/update_service.dart';
import '../../utils.dart';
import '../../widgets/beranda_ringkas.dart';
import '../../widgets/banding_penjualan.dart';
import '../../widgets/kalender_penjualan.dart';
import '../../widgets/pengumuman.dart';
import '../../widgets/avatar.dart';
import '../../widgets/kontribusi_bayar.dart';
import '../../widgets/kontribusi_kategori.dart';
import '../../widgets/kontribusi_tipe.dart';
import '../../widgets/pengingat_pc.dart';
import '../../widgets/reno17.dart';
import '../../widgets/sell_out_card.dart';
import '../../widgets/status_online.dart';
import '../../widgets/widgets.dart';
import '../izin_notif_screen.dart';
import '../riwayat_screens.dart';
import 'akun_atasan_screen.dart';
import 'akun_pc_screen.dart';
import 'aktivitas_screen.dart';
import 'checklist_screen.dart';
import 'export_screen.dart';
import 'kewajiban_screen.dart';
import 'kpi_screen.dart';
import 'offday_screen.dart';
import 'pesan_screen.dart';
import 'fokus_screen.dart';
import 'pengumuman_screen.dart';
import 'storage_screen.dart';
import 'produk_screen.dart';
import 'target_screen.dart';
import 'toko_detail_screen.dart';

/// Beranda TL, Trainer, dan PIC NKA: status laporan semua toko di cakupannya + menu kelola.
class AtasanHome extends StatefulWidget {
  const AtasanHome({super.key});

  @override
  State<AtasanHome> createState() => _AtasanHomeState();
}

class _AtasanHomeState extends State<AtasanHome> {
  int _tab = 0;
  DateTime _tanggal = wibToday();
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _toko = [];
  int _unread = 0;
  int _pesanBaru = 0; // pesan pribadi antar atasan yang belum dibaca
  RealtimeChannel? _chPesan;
  int? _filterStore; // null = semua toko di cakupan
  int _rev = 0; // naik setiap data dimuat ulang (kartu ringkasan ikut memuat ulang)
  RealtimeChannel? _channel;
  Timer? _refresh;
  final Map<String, StatusOnline> _online = {}; // pc_id -> status online
  final Map<String, String?> _fotoPc = {}; // pc_id -> foto profil
  Map<String, dynamic> _capaian = {}; // store_id -> capaian bulan berjalan (estimasi per PC)

  Profile get me => Session.current!;

  @override
  void initState() {
    super.initState();
    // Push diketuk saat aplikasi di latar belakang / tertutup -> buka Aktivitas
    PushService.onOpenInbox = () {
      if (mounted) _bukaAktivitas();
    };
    // Push pesan atasan -> buka percakapan; balasan PC -> cukup tampil; lainnya -> Aktivitas
    PushService.onOpen = (data) {
      if (!mounted) return;
      final jenis = '${data['jenis'] ?? ''}';
      if (jenis == 'pesan') {
        _bukaPesan(data['dari'] as String?);
      } else if (jenis != 'respon_pengingat' && jenis != 'tes') {
        _bukaAktivitas();
      }
    };
    _loadPesan();
    _chPesan = Session.db
        .channel('pesan_badge')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'pesan_atasan',
          callback: (_) => _loadPesan(),
        )
        .subscribe();
    PushService.registerAdmin();
    // Perbarui lampu online PC setiap 1 menit selama halaman terbuka
    _refresh = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted && _tab == 0) _load();
    });
    _load();
    _loadUnread();
    _channel = Session.db
        .channel('aktivitas_badge')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'aktivitas',
          callback: (_) {
            _loadUnread();
            if (_tab == 0) _load();
          },
        )
        .subscribe();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) UpdateService.check(context);
      if (mounted) IzinNotif.tawarkan(context);
    });
  }

  @override
  void dispose() {
    PushService.onOpenInbox = null;
    PushService.onOpen = null;
    final cp = _chPesan;
    if (cp != null) Session.db.removeChannel(cp);
    _refresh?.cancel();
    final c = _channel;
    if (c != null) Session.db.removeChannel(c);
    super.dispose();
  }

  Future<void> _loadUnread() async {
    try {
      final n = toNum(await Session.db.rpc('my_inbox_unread')).toInt();
      if (mounted) setState(() => _unread = n);
    } catch (_) {}
  }

  Future<void> _loadPesan() async {
    try {
      final n = toNum(await Session.db.rpc('pesan_belum_dibaca')).toInt();
      if (mounted) setState(() => _pesanBaru = n);
    } catch (_) {}
  }

  Future<void> _bukaPesan([String? dari]) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => PesanKontakScreen(bukaDari: dari)));
    _loadPesan();
  }

  Future<void> _bukaAktivitas() async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AktivitasScreen()));
    _loadUnread();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = _toko.isEmpty;
      _error = null;
    });
    try {
      _toko = asList(await Session.db.rpc('status_toko', params: {'p_tanggal': ymd(_tanggal)}));
      try {
        final pcs = asList(await Session.db
            .from('profiles')
            .select('id,auth_uid,last_seen,last_login,logged_in')
            .eq('role', 'pc')
            .eq('aktif', true));
        _online
          ..clear()
          ..addAll({for (final p in pcs) '${p['id']}': StatusOnline.dari(p, parseWib)});
      } catch (_) {}
      try {
        _capaian = asMap(await Session.db.rpc('capaian_bulan_toko', params: {'p_tanggal': ymd(_tanggal)}));
      } catch (_) {}
      try {
        final f = asList(await Session.db.from('profiles').select('id,foto_url').eq('role', 'pc').eq('aktif', true));
        _fotoPc
          ..clear()
          ..addAll({for (final p in f) '${p['id']}': p['foto_url'] as String?});
      } catch (_) {}
    } catch (e) {
      _error = errMsg(e);
    }
    if (mounted) setState(() {
      _loading = false;
      _rev++;
    });
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _tanggal,
      firstDate: DateTime(2026, 1, 1),
      lastDate: wibToday(),
      helpText: 'Tanggal laporan',
    );
    if (d != null) {
      setState(() => _tanggal = dateOnly(d));
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final cakupan = me.isPic ? 'Semua area' : 'Area ${me.area}';
    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_tab == 0 ? 'Laporan toko' : 'Kelola'),
          Text('${me.nama} · ${me.roleLabel} · $cakupan', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.normal)),
        ]),
        actions: [
          IconButton(
            onPressed: _bukaPesan,
            tooltip: 'Pesan TL, Trainer, PIC',
            icon: Badge(
              isLabelVisible: _pesanBaru > 0,
              label: Text(_pesanBaru > 99 ? '99+' : '$_pesanBaru'),
              child: const Icon(Icons.chat),
            ),
          ),
          IconButton(
            onPressed: _bukaAktivitas,
            tooltip: 'Aktivitas toko',
            icon: Badge(
              isLabelVisible: _unread > 0,
              label: Text(_unread > 99 ? '99+' : '$_unread'),
              child: const Icon(Icons.notifications),
            ),
          ),
          if (_tab == 0) ...[
            IconButton(onPressed: _pickDate, icon: const Icon(Icons.calendar_month), tooltip: 'Pilih tanggal'),
            IconButton(onPressed: _load, icon: const Icon(Icons.refresh), tooltip: 'Muat ulang'),
          ],
          const AkunMenuButton(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.storefront), label: 'Toko'),
          NavigationDestination(icon: Icon(Icons.settings), label: 'Kelola'),
        ],
      ),
      body: _tab == 0 ? _tokoTab() : _kelolaTab(),
    );
  }

  // ------------------------------------------------------------------
  Widget _tokoTab() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return ErrorRetry(error: _error!, onRetry: _load);
    final hariIni = isSameDay(_tanggal, wibToday());
    final lewatBatas = !hariIni || lewatBatasLaporan();
    // Filter toko berlaku untuk semua angka di halaman ini (bukan hanya kalender)
    final list = _filterStore == null
        ? _toko
        : _toko.where((t) => toNum(t['store_id']).toInt() == _filterStore).toList();
    final wajib = list.where((t) => t['libur'] == null && t['punya_pc'] != false).toList();
    final terkirim = wajib.where((t) => t['laporan_pada'] != null).length;
    final stokOk = wajib.where((t) => t['stok_waktu'] != null).length;
    final unit = list.fold<num>(0, (a, t) => a + toNum(t['unit']));
    final value = list.fold<num>(0, (a, t) => a + toNum(t['value']));
    final komp = list.fold<num>(0, (a, t) => a + toNum(t['kompetitor_unit']));
    final unitBulan = list.fold<num>(0, (a, t) => a + toNum(t['unit_bulan']));
    final targetUnit = list.fold<num>(0, (a, t) => a + toNum(t['target_unit']));
    final valueBulan = list.fold<num>(0, (a, t) => a + toNum(t['value_bulan']));
    final targetValue = list.fold<num>(0, (a, t) => a + toNum(t['target_value']));
    final namaFilter = _filterStore == null ? null : '${list.isEmpty ? '' : list.first['toko']}';

    final hk = HariKerja.dari(_tanggal);

    final out = <Widget>[
      // Pengumuman disematkan paling atas beranda
      const PengumumanBanner(),
      HeaderTema(judul: 'Halo, ${me.nama.split(' ').first}', sorot: namaBulan(_tanggal)),
      if (_toko.length > 1)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: DropdownButtonFormField<int?>(
            initialValue: _filterStore,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Tampilkan toko', prefixIcon: Icon(Icons.filter_alt), isDense: true),
            items: [
              DropdownMenuItem<int?>(value: null, child: Text(me.isPic ? 'Semua toko' : 'Semua toko area ${me.area}')),
              for (final t in _toko) DropdownMenuItem<int?>(value: toNum(t['store_id']).toInt(), child: Text('${t['toko']}')),
            ],
            onChanged: (v) => setState(() => _filterStore = v),
          ),
        ),
      TimegoneBar(hk: hk, tampilSisa: false),
      RingkasanSellOut(
        key: ValueKey('so-$_filterStore-${ymd(_tanggal)}'),
        rev: _rev,
        storeId: _filterStore,
        tanggal: _tanggal,
        judul: namaFilter ?? (me.isPic ? 'semua toko' : 'area ${me.area}'),
        cadangan: _progressLama(unitBulan, targetUnit, valueBulan, targetValue),
      ),
      BandingPenjualanCard(
        key: ValueKey('banding-$_filterStore-${ymd(_tanggal)}'),
        rev: _rev,
        jeda: const Duration(minutes: 5),
        storeId: _filterStore,
        tanggal: _tanggal,
        judul: namaFilter ?? (me.isPic ? 'Semua toko' : 'Semua toko area ${me.area}'),
      ),
      Reno17Card(
        key: ValueKey('r17-$_filterStore-${ymd(_tanggal)}'),
        rev: _rev,
        storeId: _filterStore,
        tanggal: _tanggal,
        namaToko: namaFilter,
        bolehInput: _filterStore != null && (me.isTl || me.isPic),
      ),
      KalenderPenjualan(
        key: const ValueKey('kal-atasan'),
        selected: _tanggal,
        storeId: _filterStore,
        onSelect: (d) {
          setState(() => _tanggal = d);
          _load();
        },
      ),
      KontribusiBayar(tanggal: _tanggal, storeId: _filterStore),
      KontribusiKategori(key: ValueKey('kk-$_filterStore-${ymd(_tanggal)}'), storeId: _filterStore, tanggal: _tanggal),
      KontribusiTipe(key: ValueKey('kt-$_filterStore-${ymd(_tanggal)}'), storeId: _filterStore, tanggal: _tanggal),
      Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 8),
        child: Text('Laporan ${hariTgl(_tanggal)}${namaFilter == null ? '' : ' · $namaFilter'}',
            style: const TextStyle(fontWeight: FontWeight.bold)),
      ),
      StatGrid(children: [
        StatCard(label: 'Laporan terkirim', value: '$terkirim/${wajib.length}', sub: 'PC wajib lapor', icon: Icons.verified),
        StatCard(label: 'Stok diupdate', value: '$stokOk/${wajib.length}', sub: 'toko wajib lapor', icon: Icons.inventory_2),
        StatCard(label: 'Sell-out HP', value: '${angka(unit)} unit', sub: rupiah(value), icon: Icons.smartphone),
        StatCard(
          label: 'MS Allbrand',
          value: unit + komp > 0 ? '${(unit / (unit + komp) * 100).toStringAsFixed(0)}%' : '-',
          sub: 'OPPO ${angka(unit)} · brand lain ${angka(komp)}',
          icon: Icons.pie_chart,
        ),
      ]),
    ];

    String? area;
    for (final t in list) {
      if (t['area'] != area) {
        area = '${t['area']}';
        out.add(SectionHeader('Area $area'));
      }
      out.add(_tokoCard(t, lewatBatas));
    }
    if (_toko.isEmpty) out.add(const EmptyState(text: 'Tidak ada toko di cakupan akun ini', icon: Icons.store));

    return RefreshIndicator(onRefresh: _load, child: ListView(padding: const EdgeInsets.all(12), children: out));
  }

  /// Tampilan lama capaian unit & value (dipakai jika tahap2f.sql belum dijalankan).
  Widget _progressLama(num unitBulan, num targetUnit, num valueBulan, num targetValue) => Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Column(children: [
            ProgressTile(
              label: _filterStore != null
                  ? 'Unit HP bulan ini'
                  : (me.isTl ? 'Pencapaian TL (unit HP, bulan ini)' : 'Unit HP bulan ini'),
              actual: unitBulan,
              target: targetUnit,
              fmt: (v) => '${angka(v)} unit',
            ),
            ProgressTile(
              label: _filterStore != null
                  ? 'Value HP bulan ini'
                  : (me.isTl ? 'Pencapaian TL (value HP, bulan ini)' : 'Value HP bulan ini'),
              actual: valueBulan,
              target: targetValue,
              fmt: rupiah,
            ),
          ]),
        ),
      );

  Widget _tokoCard(Map<String, dynamic> t, bool lewatBatas) {
    final libur = t['libur'] as String?;
    final nonPc = t['punya_pc'] == false;
    final stok = t['stok_waktu'] == null ? null : parseWib('${t['stok_waktu']}');
    final lap = t['laporan_pada'] == null ? null : parseWib('${t['laporan_pada']}');
    final ist = t['istirahat'] == null ? null : asMap(t['istirahat']);

    Widget laporanPill;
    if (lap != null) {
      laporanPill = Pill('Lapor ${jamMenit(lap)}', color: warnaBaik);
    } else if (libur != null) {
      laporanPill = Pill(libur == 'izin' ? 'Izin' : 'Offday', color: Colors.teal);
    } else if (lewatBatas) {
      laporanPill = Pill('Tidak lapor', color: warnaBuruk);
    } else {
      laporanPill = Pill('Belum lapor', color: abu700);
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () async {
          await Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => TokoDetailScreen(toko: TokoHari.dariStatus(t, _tanggal)),
          ));
          _load();
        },
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              if (!nonPc) ...[
                AvatarProfil(url: _fotoPc['${t['pc_id']}'], nama: '${t['pc'] ?? ''}', radius: 20),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${t['toko']}', style: const TextStyle(fontWeight: FontWeight.bold)),
                  Text(nonPc ? 'Non PC (diinput TL)' : 'PC: ${t['pc'] ?? '-'}', style: Theme.of(context).textTheme.bodySmall),
                  if (!nonPc && _online['${t['pc_id']}'] != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: InkWell(
                        onTap: () => showRiwayatLogin(context, '${t['pc_id']}', '${t['pc']}', _online['${t['pc_id']}']!),
                        child: StatusOnlineRow(status: _online['${t['pc_id']}']!),
                      ),
                    ),
                ]),
              ),
              if (!nonPc) laporanPill,
              if (!nonPc && t['pc_id'] != null && isSameDay(_tanggal, wibToday()))
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Ingatkan PC',
                  icon: Icon(Icons.notifications_active, color: Theme.of(context).colorScheme.primary),
                  onPressed: () => showKirimPengingat(
                    context,
                    storeId: toNum(t['store_id']).toInt(),
                    toko: '${t['toko']}',
                    pcNama: t['pc'] as String?,
                    pilihAwal: lap != null || libur != null ? const [] : pengingatBelum(t),
                  ),
                ),
            ]),
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 6, children: [
              _chip(
                stok == null ? 'Stok belum' : 'Stok ${jamMenit(stok)}',
                stok != null,
              ),
              _chip(
                toNum(t['unit']) > 0 || toNum(t['iot']) > 0
                    ? 'HP ${angka(toNum(t['unit']))} · IoT ${angka(toNum(t['iot']))}'
                    : (t['nihil'] == true ? 'NOSELL' : 'Jual belum'),
                toNum(t['unit']) > 0 || toNum(t['iot']) > 0 || t['nihil'] == true,
              ),
              _chip(
                t['kompetitor_terisi'] == true ? 'MS ${angka(toNum(t['kompetitor_unit']))}' : 'MS belum',
                t['kompetitor_terisi'] == true,
              ),
              _chip(t['display_terisi'] == true ? 'Display ✓' : 'Display belum', t['display_terisi'] == true),
              if (ist != null) _istirahatChip(ist),
            ]),
            if (_capaian['${t['store_id']}'] != null) _estimasiPc(asMap(_capaian['${t['store_id']}'])),
          ]),
        ),
      ),
    );
  }

  /// Estimasi akhir bulan per PC/toko: capaian ÷ timegone, dengan persen terhadap target.
  Widget _estimasiPc(Map<String, dynamic> c) {
    final hk = HariKerja.dari(_tanggal);
    final tg = asMap(c['target']);
    final fokusTarget = toNum(c['target_fokus']);
    String item(String label, num capai, num target, String Function(num) fmt) {
      final est = estimasiCapaian(capai, hk) ?? 0;
      return '$label ${fmt(est.round())}${target > 0 ? ' (${(est / target * 100).toStringAsFixed(0)}%)' : ''}';
    }

    final teks = [
      item('Est. unit', toNum(c['unit']), toNum(tg['unit']), angka),
      item('value', toNum(c['value']), toNum(tg['value']), rupiahSingkat),
      item('IoT', toNum(c['iot']), toNum(tg['iot']), angka),
      item('Fokus', toNum(c['fokus']), fokusTarget, angka),
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(children: [
        Icon(Icons.trending_up, size: 14, color: abu700),
        const SizedBox(width: 4),
        Expanded(child: Text(teks, style: TextStyle(fontSize: 11.5, color: abu800))),
      ]),
    );
  }

  Widget _chip(String text, bool ok, {bool warn = false}) =>
      Pill(text, color: !ok ? abu600 : (warn ? warnaWaspada : warnaBaik));

  Widget _istirahatChip(Map<String, dynamic> b) {
    final mulai = parseWib('${b['mulai']}');
    final durasi = toNum(b['durasi_menit']).toInt();
    if (b['selesai'] == null) {
      final lewat = wibNow().difference(mulai).inMinutes - durasi;
      return Pill(lewat > 0 ? 'Istirahat telat $lewat mnt' : 'Istirahat sejak ${jamMenit(mulai)}',
          color: lewat > 0 ? warnaBuruk : Colors.amber.shade900);
    }
    final telat = toNum(b['terlambat_menit']).toInt();
    return Pill(telat > 0 ? 'Istirahat telat $telat mnt' : 'Istirahat OK',
        color: telat > 0 ? warnaBuruk : warnaBaik);
  }

  // ------------------------------------------------------------------
  Widget _kelolaTab() {
    final bisaAtur = me.isPic || me.isTrainer;
    void go(Widget w) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));
    return ListView(padding: const EdgeInsets.all(12), children: [
      const SectionHeader('Riwayat & data PC'),
      Card(
        child: Column(children: [
          ListTile(
            leading: const Icon(Icons.receipt_long),
            title: const Text('Riwayat penjualan'),
            subtitle: Text(me.isPic ? 'Semua toko, per bulan dan per tipe' : 'Toko area ${me.area}, per bulan dan per tipe'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => go(RiwayatPenjualanScreen(storeId: null, tanggal: wibToday())),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.fact_check),
            title: const Text('Riwayat cek limit'),
            subtitle: const Text('Semua pengajuan cek limit leasing PC'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => go(const RiwayatCekLimitScreen()),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.free_breakfast),
            title: const Text('Riwayat istirahat'),
            subtitle: const Text('Jam keluar & kembali, keterlambatan, dan selfie'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => go(const RiwayatIstirahatScreen()),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.photo_library),
            title: const Text('Galeri foto PC'),
            subtitle: const Text('Foto display, istirahat, sosmed, dan cek limit'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => go(const GaleriFotoScreen()),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.table_chart),
            title: const Text('Export data Excel'),
            subtitle: const Text('Sell out, IoT, tipe fokus, stok, MS Allbrand, cek limit (pilih tanggal)'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => go(const ExportScreen()),
          ),
        ]),
      ),
      const SectionHeader('Pengaturan'),
      Card(
        child: ListTile(
          leading: const Icon(Icons.flag),
          title: const Text('Activity & kewajiban PC'),
          subtitle: Text(me.isPic
              ? 'Target harian sosmed & cek limit per area, tambah activity baru'
              : 'Target harian sosmed & cek limit PC area ${me.area}, tambah activity baru'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => go(const KewajibanScreen()),
        ),
      ),
      if (!bisaAtur)
        const InfoBanner('Jadwal offday, produk & harga, dan target diatur oleh Trainer dan PIC NKA.'),
      if (bisaAtur) ...[
        Card(
          child: ListTile(
            leading: const Icon(Icons.event_busy),
            title: const Text('Jadwal offday & izin PC'),
            subtitle: Text(me.isPic ? 'Semua area' : 'PC area ${me.area}'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => go(const OffdayScreen()),
          ),
        ),
        Card(
          child: ListTile(
            leading: const Icon(Icons.sell),
            title: const Text('Produk & harga'),
            subtitle: const Text('Tambah produk HP/IoT, ubah harga'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => go(const ProdukScreen()),
          ),
        ),
      ],
      Card(
        child: ListTile(
          leading: const Icon(Icons.payments),
          title: const Text('KPI & insentif'),
          subtitle: Text(me.isPic
              ? 'UMR, tier, potongan, bonus, denda, insentif produk (semua area)'
              : 'UMR, tier, potongan, bonus, denda, insentif produk area ${me.area}'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => go(const KpiScreen()),
        ),
      ),
      Card(
        child: ListTile(
          leading: const Icon(Icons.manage_accounts),
          title: const Text('Akun PC'),
          subtitle: Text(me.isPic ? 'Tambah, ubah, hapus, reset password PC (semua area)'
              : 'Tambah, ubah, hapus, reset password PC di area ${me.area}'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => go(const AkunPcScreen()),
        ),
      ),
      if (me.isPic)
        Card(
          child: ListTile(
            leading: const Icon(Icons.lock_reset),
            title: const Text('Akun TL & Trainer'),
            subtitle: const Text('Tambah, ubah, hapus, reset password TL & Trainer'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => go(const AkunAtasanScreen()),
          ),
        ),
      if (me.isPic)
        Card(
          child: ListTile(
            leading: const Icon(Icons.campaign),
            title: const Text('Pengumuman beranda'),
            subtitle: const Text('Tambah, ubah, sembunyikan pengumuman di paling atas beranda'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => go(const PengumumanScreen()),
          ),
        ),
      if (me.isPic)
        Card(
          child: ListTile(
            leading: const Icon(Icons.center_focus_strong),
            title: const Text('Tipe fokus'),
            subtitle: const Text('Atur tipe fokus & produknya (semua area)'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => go(const FokusScreen()),
          ),
        ),
      if (me.isPic)
        Card(
          child: ListTile(
            leading: const Icon(Icons.storage),
            title: const Text('Penyimpanan server'),
            subtitle: const Text('Pemakaian storage, hapus otomatis foto > 30 hari / di atas 80%'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => go(const StorageScreen()),
          ),
        ),
      Card(
        child: ListTile(
          leading: const Icon(Icons.checklist),
          title: const Text('Checklist display'),
          subtitle: const Text('Tambah, ubah, urutkan item cek display PC'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => go(const ChecklistScreen()),
        ),
      ),
      Card(
        child: ListTile(
          leading: const Icon(Icons.flag),
          title: const Text('Target bulanan toko'),
          subtitle: Text(bisaAtur ? 'Atur target unit, value, tipe fokus, IoT' : 'Lihat target toko di area'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => go(const TargetScreen()),
        ),
      ),
      Card(
        child: ListTile(
          leading: const Icon(Icons.key),
          title: const Text('Ganti password'),
          onTap: () => changePasswordDialog(context),
        ),
      ),
      Card(
        child: ListTile(
          leading: const Icon(Icons.logout),
          title: const Text('Keluar'),
          onTap: () => logout(context),
        ),
      ),
      const SizedBox(height: 12),
      Center(child: Text('Daily Report NKA · versi ${UpdateService.versionName}', style: Theme.of(context).textTheme.bodySmall)),
    ]);
  }
}
