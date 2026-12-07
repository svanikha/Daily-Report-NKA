import 'package:flutter/material.dart';

import '../../services/session.dart';
import '../../utils.dart';
import '../../widgets/pengumuman.dart';
import '../../widgets/widgets.dart';

/// Khusus MT & PIC NKA: atur pengumuman yang disematkan di atas kotak tipe fokus
/// di beranda semua akun.
class PengumumanScreen extends StatefulWidget {
  const PengumumanScreen({super.key});

  @override
  State<PengumumanScreen> createState() => _PengumumanScreenState();
}

class _PengumumanScreenState extends State<PengumumanScreen> {
  bool _loading = true;
  bool _busy = false;
  String? _error;
  List<Map<String, dynamic>> _rows = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = _rows.isEmpty;
      _error = null;
    });
    try {
      _rows = asList(await Session.db.from('pengumuman').select().order('urutan').order('id'));
    } catch (e) {
      _error = errMsg(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _jalankan(Future<dynamic> Function() aksi, String pesan) async {
    setState(() => _busy = true);
    try {
      await aksi();
      PengumumanBanner.segarkan();
      await _load();
      if (mounted) showMsg(context, pesan);
    } catch (e) {
      if (mounted) showErr(context, e);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _form([Map<String, dynamic>? p]) async {
    final judul = TextEditingController(text: '${p?['judul'] ?? ''}');
    final isi = TextEditingController(text: '${p?['isi'] ?? ''}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(p == null ? 'Pengumuman baru' : 'Ubah pengumuman'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: judul,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Judul *', hintText: 'Contoh: A6c Naik kelas! Insentif Naik!'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: isi,
            minLines: 2,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Keterangan (opsional)'),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Simpan')),
        ],
      ),
    );
    final j = judul.text.trim();
    final i = isi.text.trim();
    if (ok != true) return;
    if (j.isEmpty) {
      if (mounted) showMsg(context, 'Judul wajib diisi');
      return;
    }
    final data = {'judul': j, 'isi': i.isEmpty ? null : i};
    if (p == null) {
      final urutan = _rows.isEmpty ? 1 : _rows.map((r) => toNum(r['urutan'])).reduce((a, b) => a > b ? a : b) + 1;
      await _jalankan(() => Session.db.from('pengumuman').insert({...data, 'urutan': urutan}), 'Pengumuman ditambahkan');
    } else {
      await _jalankan(() => Session.db.from('pengumuman').update(data).eq('id', p['id']), 'Pengumuman diubah');
    }
  }

  Future<void> _hapus(Map<String, dynamic> p) async {
    final ok = await confirmDialog(context, 'Hapus pengumuman?', '"${p['judul']}" hilang dari beranda semua akun.',
        yes: 'Hapus');
    if (!ok) return;
    await _jalankan(() => Session.db.from('pengumuman').delete().eq('id', p['id']), 'Pengumuman dihapus');
  }

  @override
  Widget build(BuildContext context) {
    final out = <Widget>[
      if (_busy) const LinearProgressIndicator(),
      const InfoBanner('Pengumuman aktif tampil di atas kotak tipe fokus di beranda semua akun. '
          'Matikan saklar untuk menyembunyikan tanpa menghapus.'),
      if (_rows.isEmpty) const EmptyState(icon: Icons.campaign, text: 'Belum ada pengumuman'),
      for (final p in _rows)
        Card(
          margin: const EdgeInsets.only(bottom: 6),
          child: ListTile(
            leading: Switch(
              value: p['aktif'] == true,
              onChanged: _busy
                  ? null
                  : (v) => _jalankan(() => Session.db.from('pengumuman').update({'aktif': v}).eq('id', p['id']),
                      v ? 'Pengumuman ditampilkan' : 'Pengumuman disembunyikan'),
            ),
            title: Text('${p['judul']}', style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: p['isi'] == null ? null : Text('${p['isi']}'),
            onTap: _busy ? null : () => _form(p),
            trailing: IconButton(
              tooltip: 'Hapus',
              icon: const Icon(Icons.delete_outline),
              onPressed: _busy ? null : () => _hapus(p),
            ),
          ),
        ),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Pengumuman beranda')),
      floatingActionButton: FloatingActionButton.extended(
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
}
