import 'package:flutter/material.dart';

import '../data/nka.dart';
import '../services/session.dart';
import '../theme.dart';
import '../utils.dart';
import 'sell_out_card.dart';
import 'widgets.dart';

/// Varian Reno 17 Series dan pilihan warnanya (Moonlight White khusus 17F 8+256).
const reno17Warna = <String, List<String>>{
  'RENO 17 F 5G [8/128]': ['Wonder Blue', 'Cozy Brown'],
  'RENO 17 F 5G [8/256]': ['Wonder Blue', 'Cozy Brown', 'Moonlight White'],
  'RENO 17 5G [8/256]': ['Wonder Blue', 'Cozy Brown'],
  'RENO 17 5G [12/512]': ['Wonder Blue', 'Cozy Brown'],
};

/// Nama pendek varian: "RENO 17 F 5G [8/256]" -> "17F 8+256".
String reno17Pendek(String v) {
  final m = RegExp(r'RENO 17( F)? 5G \[(\d+)/(\d+)\]', caseSensitive: false).firstMatch(v);
  if (m == null) return v;
  return '17${m.group(1) == null ? '' : 'F'} ${m.group(2)}+${m.group(3)}';
}

Color warnaReno17(String w) => switch (w) {
      'Wonder Blue' => const Color(0xFF4A7BD8),
      'Cozy Brown' => const Color(0xFF8D6E58),
      _ => const Color(0xFFB8B4AC),
    };

String _persen(num a, num b) => b > 0 ? '${(a / b * 100).toStringAsFixed(0)}%' : '-';

/// Kartu "Reno 17 Series": PO & sell out Reno 17 (satu toko / semua toko cakupan),
/// dengan estimasi (÷ timegone), rincian per varian/warna, dan tabel per area untuk atasan.
class Reno17Card extends StatefulWidget {
  /// null = semua toko di cakupan akun.
  final int? storeId;
  final DateTime tanggal;
  final String? namaToko;

  /// Tampilkan tombol Input / lihat PO.
  final bool bolehInput;
  final int rev;
  const Reno17Card({super.key, this.storeId, required this.tanggal, this.namaToko, this.bolehInput = false, this.rev = 0});

  @override
  State<Reno17Card> createState() => _Reno17CardState();
}

class _Reno17CardState extends State<Reno17Card> {
  Map<String, dynamic>? _r;
  bool _gagal = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant Reno17Card old) {
    super.didUpdateWidget(old);
    if (old.rev != widget.rev || old.storeId != widget.storeId || old.tanggal != widget.tanggal) _load();
  }

  Future<void> _load() async {
    try {
      final r = asMap(await Session.db
          .rpc('ringkasan_reno17', params: {'p_store': widget.storeId, 'p_tanggal': ymd(widget.tanggal)}));
      if (mounted) {
        setState(() {
          _r = r;
          _gagal = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _gagal = true);
    }
  }

  Future<void> _input() async {
    if (widget.storeId == null) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => PoReno17Screen(storeId: widget.storeId!, tanggal: widget.tanggal, namaToko: widget.namaToko),
    ));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    // Fungsi server belum ada (tahap2p.sql belum dijalankan): sembunyikan.
    if (_gagal) return const SizedBox.shrink();
    final r = _r;
    if (r == null) return const Card(child: Padding(padding: EdgeInsets.all(16), child: LinearProgressIndicator()));
    final c = Theme.of(context).colorScheme.primary;
    final hk = HariKerja.dari(widget.tanggal);
    final poB = toNum(r['po_bulan']);
    final soB = toNum(r['so_bulan']);
    final poT = toNum(r['po_total']);
    final soT = toNum(r['so_total']);
    final estPo = estimasiCapaian(poB, hk);
    final estSo = estimasiCapaian(soB, hk);
    final varian = asList(r['per_varian']);
    final area = asList(r['per_area']);
    final banyakToko = widget.storeId == null;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.auto_awesome, size: 18, color: c),
            const SizedBox(width: 6),
            const Expanded(
              child: Text('RENO 17 SERIES', style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: 0.5)),
            ),
            Text('${namaBulan(widget.tanggal)}', style: TextStyle(fontSize: 12, color: abu700)),
          ]),
          const SizedBox(height: 8),
          IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(child: _kotak('PO', poB, toNum(r['po_hari']), estPo, poT, Colors.indigo)),
              const SizedBox(width: 8),
              Expanded(child: _kotak('Sell out', soB, toNum(r['so_hari']), estSo, soT, Colors.teal.shade700)),
            ]),
          ),
          const SizedBox(height: 6),
          Text('Sell out ÷ PO bulan ini: ${_persen(soB, poB)} · total ${_persen(soT, poT)}',
              style: TextStyle(fontSize: 12, color: abu700, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          _tabelVarian(varian),
          if (banyakToko && area.isNotEmpty) ...[
            const SizedBox(height: 10),
            const Text('Per area', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
            const SizedBox(height: 4),
            _tabelArea(area),
          ],
          if (widget.bolehInput && widget.storeId != null) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _input,
                icon: const Icon(Icons.edit_note),
                label: const Text('Input / lihat PO Reno 17'),
              ),
            ),
          ],
        ]),
      ),
    );
  }

  Widget _kotak(String label, num bulan, num hari, double? est, num total, Color c) => Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        decoration: BoxDecoration(
          color: c.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: c.withValues(alpha: 0.25)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: abu800)),
          Text('${angka(bulan)} unit', style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold, color: c)),
          if (est != null)
            Text('Est. ${angka(est.round())} unit', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: c)),
          if (hari > 0) Text('+${angka(hari)} hari ini', style: TextStyle(fontSize: 11, color: abu700)),
          Text('Total ${angka(total)} unit', style: TextStyle(fontSize: 11, color: abu700)),
        ]),
      );

  Widget _sel(String t, {bool tebal = false, TextAlign align = TextAlign.right, Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
        child: Text(t,
            textAlign: align,
            style: TextStyle(fontSize: 12, fontWeight: tebal ? FontWeight.bold : FontWeight.w500, color: color)),
      );

  Widget _tabelVarian(List<Map<String, dynamic>> varian) {
    final head = TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: abu700);
    final rows = <TableRow>[
      TableRow(children: [
        Padding(padding: const EdgeInsets.all(4), child: Text('Varian', style: head)),
        Padding(padding: const EdgeInsets.all(4), child: Text('PO', textAlign: TextAlign.right, style: head)),
        Padding(padding: const EdgeInsets.all(4), child: Text('SO', textAlign: TextAlign.right, style: head)),
        Padding(padding: const EdgeInsets.all(4), child: Text('%', textAlign: TextAlign.right, style: head)),
      ]),
    ];
    for (final v in varian) {
      final po = toNum(v['po_bulan']);
      final so = toNum(v['so_bulan']);
      rows.add(TableRow(
        decoration: BoxDecoration(border: Border(top: BorderSide(color: abu200))),
        children: [
          _sel(reno17Pendek('${v['varian']}'), tebal: true, align: TextAlign.left),
          _sel(angka(po)),
          _sel(angka(so)),
          _sel(_persen(so, po)),
        ],
      ));
      for (final w in asList(v['warna'])) {
        if (toNum(w['po_bulan']) <= 0) continue;
        rows.add(TableRow(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 1, 4, 3),
            child: Row(children: [
              CircleAvatar(radius: 5, backgroundColor: warnaReno17('${w['warna']}')),
              const SizedBox(width: 6),
              Flexible(child: Text('${w['warna']}', style: TextStyle(fontSize: 11.5, color: abu700))),
            ]),
          ),
          _sel(angka(toNum(w['po_bulan'])), color: abu700),
          const SizedBox(),
          const SizedBox(),
        ]));
      }
    }
    return Table(
      columnWidths: const {0: FlexColumnWidth(2.4), 1: FlexColumnWidth(1), 2: FlexColumnWidth(1), 3: FlexColumnWidth(1)},
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: rows,
    );
  }

  Widget _tabelArea(List<Map<String, dynamic>> area) {
    final head = TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: abu700);
    num tPo = 0, tSo = 0;
    final rows = <TableRow>[
      TableRow(children: [
        Padding(padding: const EdgeInsets.all(4), child: Text('Area', style: head)),
        Padding(padding: const EdgeInsets.all(4), child: Text('PO', textAlign: TextAlign.right, style: head)),
        Padding(padding: const EdgeInsets.all(4), child: Text('SO', textAlign: TextAlign.right, style: head)),
        Padding(padding: const EdgeInsets.all(4), child: Text('%', textAlign: TextAlign.right, style: head)),
      ]),
    ];
    for (final a in area) {
      final po = toNum(a['po_bulan']);
      final so = toNum(a['so_bulan']);
      tPo += po;
      tSo += so;
      rows.add(TableRow(
        decoration: BoxDecoration(border: Border(top: BorderSide(color: abu200))),
        children: [_sel('${a['area']}', align: TextAlign.left), _sel(angka(po)), _sel(angka(so)), _sel(_persen(so, po))],
      ));
    }
    if (area.length > 1) {
      rows.add(TableRow(
        decoration: BoxDecoration(border: Border(top: BorderSide(color: abu300))),
        children: [
          _sel('Total', tebal: true, align: TextAlign.left),
          _sel(angka(tPo), tebal: true),
          _sel(angka(tSo), tebal: true),
          _sel(_persen(tSo, tPo), tebal: true),
        ],
      ));
    }
    return Table(
      columnWidths: const {0: FlexColumnWidth(2.4), 1: FlexColumnWidth(1), 2: FlexColumnWidth(1), 3: FlexColumnWidth(1)},
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: rows,
    );
  }
}

/// Input & daftar PO Reno 17 satu toko (bulan tanggal yang dipilih).
class PoReno17Screen extends StatefulWidget {
  final int storeId;
  final DateTime tanggal;
  final String? namaToko;
  const PoReno17Screen({super.key, required this.storeId, required this.tanggal, this.namaToko});

  @override
  State<PoReno17Screen> createState() => _PoReno17ScreenState();
}

class _PoReno17ScreenState extends State<PoReno17Screen> {
  late DateTime _tgl = widget.tanggal.isAfter(wibToday()) ? wibToday() : widget.tanggal;
  String? _varian;
  String? _warna;
  final _qty = TextEditingController(text: '1');
  bool _busy = false;
  bool _loading = true;
  List<Map<String, dynamic>> _list = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _qty.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final b = DateTime(_tgl.year, _tgl.month, 1);
      final akhir = DateTime(_tgl.year, _tgl.month + 1, 0);
      _list = asList(await Session.db
          .from('po_reno17')
          .select('id,tanggal,varian,warna,qty,created_at')
          .eq('store_id', widget.storeId)
          .gte('tanggal', ymd(b))
          .lte('tanggal', ymd(akhir))
          .order('tanggal', ascending: false)
          .order('created_at', ascending: false));
    } catch (e) {
      if (mounted) showErr(context, e);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _pilihTanggal() async {
    final now = wibToday();
    final d = await showDatePicker(
      context: context,
      initialDate: _tgl,
      firstDate: DateTime(now.year, now.month - 2, 1),
      lastDate: now,
    );
    if (d == null) return;
    final gantiBulan = d.month != _tgl.month || d.year != _tgl.year;
    setState(() => _tgl = d);
    if (gantiBulan) _load();
  }

  Future<void> _simpan() async {
    final q = int.tryParse(_qty.text.trim()) ?? 0;
    if (_varian == null) return showMsg(context, 'Pilih varian');
    if (_warna == null) return showMsg(context, 'Pilih warna');
    if (q <= 0) return showMsg(context, 'Isi jumlah PO');
    setState(() => _busy = true);
    try {
      await Session.db.from('po_reno17').insert({
        'store_id': widget.storeId,
        'tanggal': ymd(_tgl),
        'varian': _varian,
        'warna': _warna,
        'qty': q,
      });
      if (mounted) {
        showMsg(context, 'PO tersimpan: ${reno17Pendek(_varian!)} $_warna x$q');
        setState(() {
          _warna = null;
          _qty.text = '1';
        });
      }
      await _load();
    } catch (e) {
      if (mounted) showErr(context, e);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _hapus(Map<String, dynamic> r) async {
    final ok = await confirmDialog(context, 'Hapus PO?',
        '${reno17Pendek('${r['varian']}')} ${r['warna']} x${r['qty']} · ${hariTgl(parseDate('${r['tanggal']}'))}',
        yes: 'Hapus');
    if (!ok) return;
    try {
      await Session.db.from('po_reno17').delete().eq('id', '${r['id']}');
      await _load();
    } catch (e) {
      if (mounted) showErr(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final warnaList = _varian == null ? const <String>[] : reno17Warna[_varian]!;
    final total = _list.fold<num>(0, (a, r) => a + toNum(r['qty']));
    final perTgl = <String, List<Map<String, dynamic>>>{};
    for (final r in _list) {
      perTgl.putIfAbsent('${r['tanggal']}', () => []).add(r);
    }
    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('PO Reno 17 Series'),
          if (widget.namaToko != null)
            Text(widget.namaToko!, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.normal)),
        ]),
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 32), children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Input PO', style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _pilihTanggal,
                icon: const Icon(Icons.event),
                label: Text('Tanggal: ${hariTgl(_tgl)}'),
              ),
              const SizedBox(height: 10),
              const Text('Varian *', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final v in reno17Warna.keys)
                  ChoiceChip(
                    label: Text(reno17Pendek(v)),
                    selected: _varian == v,
                    onSelected: (_) => setState(() {
                      _varian = v;
                      if (_warna != null && !reno17Warna[v]!.contains(_warna)) _warna = null;
                    }),
                  ),
              ]),
              const SizedBox(height: 10),
              const Text('Warna *', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              if (_varian == null)
                Text('Pilih varian dulu', style: TextStyle(color: abu600, fontSize: 12))
              else
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final w in warnaList)
                    ChoiceChip(
                      avatar: CircleAvatar(radius: 7, backgroundColor: warnaReno17(w)),
                      label: Text(w),
                      selected: _warna == w,
                      onSelected: (_) => setState(() => _warna = w),
                    ),
                ]),
              const SizedBox(height: 10),
              Row(children: [
                const Expanded(child: Text('Jumlah *', style: TextStyle(fontWeight: FontWeight.w600))),
                IconButton(
                  onPressed: () {
                    final q = int.tryParse(_qty.text) ?? 1;
                    if (q > 1) setState(() => _qty.text = '${q - 1}');
                  },
                  icon: const Icon(Icons.remove_circle_outline),
                ),
                SizedBox(
                  width: 64,
                  child: TextField(
                    controller: _qty,
                    textAlign: TextAlign.center,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(isDense: true),
                  ),
                ),
                IconButton(
                  onPressed: () => setState(() => _qty.text = '${(int.tryParse(_qty.text) ?? 0) + 1}'),
                  icon: const Icon(Icons.add_circle_outline),
                ),
              ]),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _busy ? null : _simpan,
                  icon: _busy
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.save),
                  label: const Text('Simpan PO'),
                ),
              ),
            ]),
          ),
        ),
        SectionHeader('PO ${namaBulan(_tgl)} · ${angka(total)} unit'),
        if (_loading)
          const Padding(padding: EdgeInsets.all(16), child: LinearProgressIndicator())
        else if (_list.isEmpty)
          const EmptyState(icon: Icons.inventory_2_outlined, text: 'Belum ada PO bulan ini')
        else
          for (final e in perTgl.entries)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(hariTgl(parseDate(e.key)), style: const TextStyle(fontWeight: FontWeight.bold)),
                  for (final r in e.value)
                    Row(children: [
                      CircleAvatar(radius: 6, backgroundColor: warnaReno17('${r['warna']}')),
                      const SizedBox(width: 8),
                      Expanded(child: Text('${reno17Pendek('${r['varian']}')} · ${r['warna']}')),
                      Text('x${r['qty']}', style: const TextStyle(fontWeight: FontWeight.bold)),
                      IconButton(
                        tooltip: 'Hapus',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => _hapus(r),
                      ),
                    ]),
                ]),
              ),
            ),
      ]),
    );
  }
}
