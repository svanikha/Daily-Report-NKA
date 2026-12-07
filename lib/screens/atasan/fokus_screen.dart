import 'package:flutter/material.dart';

import '../../data/fokus.dart';
import '../../services/session.dart';
import '../../utils.dart';
import '../../widgets/widgets.dart';

/// Khusus MT & PIC NKA: atur tipe fokus (berlaku semua area) dan produk yang masuk ke tiap tipe fokus.
/// Tiap tipe fokus tampil sebagai kotak capaian di beranda dan punya target bulanan sendiri.
class FokusScreen extends StatefulWidget {
  const FokusScreen({super.key});

  @override
  State<FokusScreen> createState() => _FokusScreenState();
}

class _FokusScreenState extends State<FokusScreen> {
  bool _loading = true;
  bool _busy = false;
  String? _error;
  List<Map<String, dynamic>> _fokus = [];
  List<Map<String, dynamic>> _produk = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = _fokus.isEmpty;
      _error = null;
    });
    try {
      final db = Session.db;
      final r = await Future.wait([
        db.from('tipe_fokus').select().order('urutan').order('id'),
        db.from('products').select('id,tipe,nama,grup,fokus').eq('aktif', true).order('tipe').order('urutan').order('nama'),
      ]);
      _fokus = asList(r[0]);
      _produk = asList(r[1]);
      await FokusData.muat(); // beranda & target ikut daftar terbaru
    } catch (e) {
      _error = errMsg(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _jalankan(Future<dynamic> Function() aksi, String pesan) async {
    setState(() => _busy = true);
    try {
      await aksi();
      await _load();
      if (mounted) showMsg(context, pesan);
    } catch (e) {
      if (mounted) showErr(context, e);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _form([Map<String, dynamic>? f]) async {
    final nama = TextEditingController(text: '${f?['nama'] ?? ''}');
    String tipe = '${f?['tipe'] ?? 'HP'}';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(f == null ? 'Tipe fokus baru' : 'Ubah tipe fokus'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: nama,
              autofocus: f == null,
              decoration: const InputDecoration(labelText: 'Nama *', hintText: 'Contoh: Reno 17'),
            ),
            const SizedBox(height: 12),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'HP', label: Text('HP'), icon: Icon(Icons.smartphone)),
                ButtonSegment(value: 'IOT', label: Text('IoT'), icon: Icon(Icons.watch)),
              ],
              selected: {tipe},
              onSelectionChanged: f == null ? (v) => setD(() => tipe = v.first) : null,
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan')),
          ],
        ),
      ),
    );
    final n = nama.text.trim();
    nama.dispose();
    if (ok != true) return;
    if (n.isEmpty) {
      if (mounted) showMsg(context, 'Nama wajib diisi');
      return;
    }
    if (f == null) {
      final urutan = _fokus.isEmpty ? 1 : _fokus.map((r) => toNum(r['urutan'])).reduce((a, b) => a > b ? a : b) + 1;
      await _jalankan(() => Session.db.from('tipe_fokus').insert({'nama': n, 'tipe': tipe, 'urutan': urutan}),
          'Tipe fokus $n ditambahkan. Pilih produknya di bawah.');
    } else {
      // Nama produk yang mengacu ke tipe fokus ini ikut berganti otomatis (on update cascade).
      await _jalankan(() => Session.db.from('tipe_fokus').update({'nama': n}).eq('id', f['id']), 'Tipe fokus diubah');
    }
  }

  Future<void> _hapus(Map<String, dynamic> f) async {
    final ok = await confirmDialog(
      context,
      'Hapus tipe fokus ${f['nama']}?',
      'Produknya tidak lagi menjadi tipe fokus dan kotaknya hilang dari beranda. Data penjualan tetap tersimpan.',
      yes: 'Hapus',
    );
    if (!ok) return;
    await _jalankan(() => Session.db.from('tipe_fokus').delete().eq('id', f['id']), 'Tipe fokus ${f['nama']} dihapus');
  }

  Future<void> _pilihProduk(Map<String, dynamic> f) async {
    final nama = '${f['nama']}';
    final daftar = _produk.where((p) => p['tipe'] == f['tipe']).toList();
    final pilih = {for (final p in daftar) if (p['fokus'] == nama) toNum(p['id']).toInt()};
    final awal = {...pilih};
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.8,
          maxChildSize: 0.95,
          builder: (ctx, sc) => Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text('Produk tipe fokus $nama', style: Theme.of(ctx).textTheme.titleMedium),
            ),
            Expanded(
              child: ListView(controller: sc, children: [
                for (final p in daftar)
                  CheckboxListTile(
                    value: pilih.contains(toNum(p['id']).toInt()),
                    onChanged: (v) => setD(() => v == true ? pilih.add(toNum(p['id']).toInt()) : pilih.remove(toNum(p['id']).toInt())),
                    title: Text('${p['nama']}'),
                    subtitle: Text([
                      '${p['grup']}',
                      if (p['fokus'] != null && p['fokus'] != nama) 'sekarang fokus ${p['fokus']}',
                    ].join(' · ')),
                  ),
              ]),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: FilledButton.icon(
                  onPressed: () => Navigator.pop(ctx, true),
                  icon: const Icon(Icons.save),
                  label: Text('Simpan (${pilih.length} produk)'),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
    if (ok != true) return;
    final tambah = pilih.difference(awal).toList();
    final lepas = awal.difference(pilih).toList();
    if (tambah.isEmpty && lepas.isEmpty) return;
    await _jalankan(() async {
      if (tambah.isNotEmpty) await Session.db.from('products').update({'fokus': nama}).inFilter('id', tambah);
      if (lepas.isNotEmpty) await Session.db.from('products').update({'fokus': null}).inFilter('id', lepas);
    }, 'Produk tipe fokus $nama tersimpan');
  }

  @override
  Widget build(BuildContext context) {
    final out = <Widget>[
      if (_busy) const LinearProgressIndicator(),
      const InfoBanner('Tipe fokus berlaku untuk semua area. Tiap tipe fokus tampil sebagai kotak capaian di beranda '
          'dan punya target bulanan sendiri. Ketuk "Produk" untuk memilih produk yang masuk tipe fokus.'),
      if (_fokus.isEmpty) const EmptyState(icon: Icons.center_focus_strong, text: 'Belum ada tipe fokus'),
      for (final f in _fokus) _kartu(f),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Tipe fokus')),
      floatingActionButton: _loading || _error != null
          ? null
          : FloatingActionButton.extended(
              onPressed: _busy ? null : () => _form(),
              icon: const Icon(Icons.add),
              label: const Text('Tambah'),
            ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? ErrorRetry(error: _error!, onRetry: _load)
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 88), children: out)),
    );
  }

  Widget _kartu(Map<String, dynamic> f) {
    final nama = '${f['nama']}';
    final hp = f['tipe'] == 'HP';
    final produk = _produk.where((p) => p['fokus'] == nama).map((p) => '${p['nama']}').toList();
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ListTile(
            leading: CircleAvatar(child: Icon(hp ? Icons.smartphone : Icons.watch)),
            title: Text('Fokus $nama', style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text('${hp ? 'HP' : 'IoT'} · ${produk.length} produk${f['aktif'] == true ? '' : ' · nonaktif'}'),
            trailing: Switch(
              value: f['aktif'] == true,
              onChanged: _busy
                  ? null
                  : (v) => _jalankan(() => Session.db.from('tipe_fokus').update({'aktif': v}).eq('id', f['id']),
                      v ? 'Fokus $nama ditampilkan' : 'Fokus $nama disembunyikan'),
            ),
          ),
          if (produk.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(produk.join(', '), style: Theme.of(context).textTheme.bodySmall),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
            child: Wrap(spacing: 8, children: [
              FilledButton.tonalIcon(
                onPressed: _busy ? null : () => _pilihProduk(f),
                icon: const Icon(Icons.checklist, size: 18),
                label: const Text('Produk'),
              ),
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _form(f),
                icon: const Icon(Icons.edit, size: 18),
                label: const Text('Ubah'),
              ),
              TextButton.icon(
                onPressed: _busy ? null : () => _hapus(f),
                icon: const Icon(Icons.delete_outline, size: 18),
                label: const Text('Hapus'),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}
