import 'package:flutter/material.dart';

import '../services/session.dart';
import '../utils.dart';
import '../widgets/widgets.dart';

/// Riwayat penjualan tipe fokus selama satu bulan, dikelompokkan per hari lalu per tipe.
/// [storeId] null = semua toko di cakupan akun (atasan). [fokus] null = semua tipe fokus.
class RiwayatFokusScreen extends StatefulWidget {
  final int? storeId;
  final DateTime tanggal;
  final String? fokus;
  final String? judul;
  const RiwayatFokusScreen({super.key, this.storeId, required this.tanggal, this.fokus, this.judul});

  @override
  State<RiwayatFokusScreen> createState() => _RiwayatFokusScreenState();
}

class _RiwayatFokusScreenState extends State<RiwayatFokusScreen> {
  late DateTime _bulan = DateTime(widget.tanggal.year, widget.tanggal.month, 1);
  late String? _fokus = widget.fokus;
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _rows = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final akhir = DateTime(_bulan.year, _bulan.month + 1, 0);
      var q = Session.db
          .from('sales')
          .select('id,tanggal,nama_produk,qty,subtotal,cara_bayar,store_id,stores(nama),products!inner(fokus)')
          .not('products.fokus', 'is', null)
          .gte('tanggal', ymd(_bulan))
          .lte('tanggal', ymd(akhir));
      if (widget.storeId != null) q = q.eq('store_id', widget.storeId!);
      _rows = asList(await q.order('tanggal', ascending: false).order('created_at', ascending: false));
    } catch (e) {
      _error = errMsg(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  void _geser(int n) {
    final b = DateTime(_bulan.year, _bulan.month + n, 1);
    if (b.isAfter(wibToday())) return;
    setState(() => _bulan = b);
    _load();
  }

  static String _fokusDari(Map<String, dynamic> r) => '${asMap(r['products'])['fokus'] ?? ''}';

  @override
  Widget build(BuildContext context) {
    final semuaFokus = {for (final r in _rows) _fokusDari(r)}.where((f) => f.isNotEmpty).toList()..sort();
    final list = _rows.where((r) => _fokus == null || _fokusDari(r) == _fokus).toList();
    final total = list.fold<num>(0, (a, r) => a + toNum(r['qty']));
    final value = list.fold<num>(0, (a, r) => a + toNum(r['subtotal']));
    final perTgl = <String, List<Map<String, dynamic>>>{};
    for (final r in list) {
      perTgl.putIfAbsent('${r['tanggal']}', () => []).add(r);
    }
    final bisaMaju = !DateTime(_bulan.year, _bulan.month + 1, 1).isAfter(wibToday());
    final banyakToko = widget.storeId == null;
    final c = Theme.of(context).colorScheme.primary;

    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Riwayat tipe fokus'),
          if (widget.judul != null)
            Text(widget.judul!, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.normal)),
        ]),
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
          child: Row(children: [
            IconButton(onPressed: () => _geser(-1), icon: const Icon(Icons.chevron_left)),
            Expanded(
              child: Text(namaBulan(_bulan),
                  textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            ),
            IconButton(onPressed: bisaMaju ? () => _geser(1) : null, icon: const Icon(Icons.chevron_right)),
          ]),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(children: [
            ChoiceChip(label: const Text('Semua fokus'), selected: _fokus == null, onSelected: (_) => setState(() => _fokus = null)),
            for (final f in {...semuaFokus, if (_fokus != null) _fokus!})
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: ChoiceChip(label: Text(f), selected: _fokus == f, onSelected: (_) => setState(() => _fokus = f)),
              ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Row(children: [
            Expanded(child: Text('${angka(total)} unit', style: TextStyle(fontWeight: FontWeight.bold, color: c))),
            Text(rupiah(value), style: TextStyle(fontWeight: FontWeight.bold, color: c)),
          ]),
        ),
        const Divider(height: 1),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!)))
                  : list.isEmpty
                      ? const EmptyState(icon: Icons.star_outline, text: 'Belum ada penjualan tipe fokus')
                      : RefreshIndicator(
                          onRefresh: _load,
                          child: ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 24), children: [
                            for (final e in perTgl.entries) _hari(context, e.key, e.value, banyakToko),
                          ]),
                        ),
        ),
      ]),
    );
  }

  Widget _hari(BuildContext context, String tgl, List<Map<String, dynamic>> rows, bool banyakToko) {
    // Kelompokkan per tipe (nama produk)
    final perTipe = <String, List<Map<String, dynamic>>>{};
    for (final r in rows) {
      perTipe.putIfAbsent('${r['nama_produk']}', () => []).add(r);
    }
    final unit = rows.fold<num>(0, (a, r) => a + toNum(r['qty']));
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(hariTgl(parseDate(tgl)), style: const TextStyle(fontWeight: FontWeight.bold))),
            Pill('${angka(unit)} unit', color: Theme.of(context).colorScheme.primary),
          ]),
          const SizedBox(height: 6),
          for (final e in perTipe.entries) ...[
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(children: [
                const Icon(Icons.star, size: 16, color: Colors.amber),
                const SizedBox(width: 6),
                Expanded(child: Text(e.key, style: const TextStyle(fontWeight: FontWeight.w600))),
                Text('${angka(e.value.fold<num>(0, (a, r) => a + toNum(r['qty'])))} unit',
                    style: const TextStyle(fontWeight: FontWeight.w600)),
              ]),
            ),
            for (final r in e.value)
              Padding(
                padding: const EdgeInsets.only(left: 22, top: 2),
                child: Text(
                  [
                    if (banyakToko) '${asMap(r['stores'])['nama'] ?? '-'}',
                    'x${r['qty']}',
                    rupiah(toNum(r['subtotal'])),
                    if (r['cara_bayar'] != null) '${r['cara_bayar']}',
                  ].join(' · '),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
          ],
        ]),
      ),
    );
  }
}
