import 'package:flutter/material.dart';

import '../../services/session.dart';
import '../../utils.dart';
import '../../widgets/widgets.dart';

/// Khusus MT & PIC NKA: daftar akun TL dan Trainer — tambah, ubah, hapus, reset password.
/// Akun baru / yang direset membuat password sendiri saat login berikutnya.
class AkunAtasanScreen extends StatefulWidget {
  const AkunAtasanScreen({super.key});

  @override
  State<AkunAtasanScreen> createState() => _AkunAtasanScreenState();
}

class _AkunAtasanScreenState extends State<AkunAtasanScreen> {
  bool _loading = true;
  bool _busy = false;
  String? _error;
  List<Map<String, dynamic>> _rows = [];
  List<Map<String, dynamic>> _areas = [];

  static String _peran(Object? role) => role == 'tl' ? 'TL' : 'Trainer';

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
      final db = Session.db;
      final r = await Future.wait([
        db
            .from('profiles')
            .select('id,nama,role,auth_uid,area_id,areas(nama)')
            .inFilter('role', ['tl', 'trainer'])
            .eq('aktif', true)
            .order('area_id')
            .order('role')
            .order('nama'),
        db.from('areas').select('id,nama').order('id'),
      ]);
      _rows = asList(r[0]);
      _areas = asList(r[1]);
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

  Future<void> _form([Map<String, dynamic>? p]) async {
    final nama = TextEditingController(text: '${p?['nama'] ?? ''}');
    String role = '${p?['role'] ?? 'tl'}';
    int? area = p == null ? (_areas.length == 1 ? toNum(_areas.first['id']).toInt() : null) : toNum(p['area_id']).toInt();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(p == null ? 'Tambah TL / Trainer' : 'Ubah ${_peran(p['role'])}'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: nama,
              autofocus: p == null,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Nama *'),
            ),
            const SizedBox(height: 12),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'tl', label: Text('Tim Leader'), icon: Icon(Icons.supervisor_account)),
                ButtonSegment(value: 'trainer', label: Text('Trainer'), icon: Icon(Icons.school)),
              ],
              selected: {role},
              onSelectionChanged: (v) => setD(() => role = v.first),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: area,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Area *'),
              items: [
                for (final a in _areas)
                  DropdownMenuItem(value: toNum(a['id']).toInt(), child: Text('${a['nama']}')),
              ],
              onChanged: (v) => setD(() => area = v),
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
    if (n.isEmpty || area == null) {
      if (mounted) showMsg(context, 'Nama dan area wajib diisi');
      return;
    }
    await _jalankan(
      () => Session.db.rpc('simpan_atasan', params: {'p_id': p?['id'], 'p_nama': n, 'p_role': role, 'p_area': area}),
      p == null
          ? '${_peran(role)} $n ditambahkan. Ia membuat password sendiri saat login pertama.'
          : 'Data ${_peran(role)} tersimpan',
    );
  }

  Future<void> _reset(Map<String, dynamic> p) async {
    final ok = await confirmDialog(
      context,
      'Reset password ${p['nama']}?',
      '${_peran(p['role'])} ini akan keluar dari aplikasi, lalu membuat password baru sendiri saat login berikutnya '
          '(pilih namanya di layar login, isi password baru 2x).',
      yes: 'Reset',
    );
    if (!ok) return;
    await _jalankan(() => Session.db.rpc('reset_password', params: {'p_profile': p['id']}), 'Password ${p['nama']} direset');
  }

  Future<void> _hapus(Map<String, dynamic> p) async {
    final ok = await confirmDialog(
      context,
      'Hapus ${_peran(p['role'])} ${p['nama']}?',
      'Akun dinonaktifkan dan tidak bisa login lagi. Riwayat aktivitasnya tetap tersimpan.',
      yes: 'Hapus',
    );
    if (!ok) return;
    await _jalankan(() => Session.db.rpc('hapus_atasan', params: {'p_id': p['id']}), '${p['nama']} dihapus');
  }

  @override
  Widget build(BuildContext context) {
    final out = <Widget>[
      if (_busy) const LinearProgressIndicator(),
      const InfoBanner('Tambah, ubah, atau hapus akun TL dan Trainer. Akun baru dan akun yang direset '
          'membuat password sendiri saat login berikutnya.'),
    ];
    String? areaNama;
    for (final p in _rows) {
      final a = '${asMap(p['areas'])['nama'] ?? '-'}';
      if (a != areaNama) {
        areaNama = a;
        out.add(SectionHeader('Area $a'));
      }
      final sudah = p['auth_uid'] != null;
      out.add(Card(
        margin: const EdgeInsets.only(bottom: 4),
        child: ListTile(
          leading: CircleAvatar(child: Icon(p['role'] == 'tl' ? Icons.supervisor_account : Icons.school)),
          title: Text('${p['nama']}', style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text('${p['role'] == 'tl' ? 'Tim Leader' : 'Trainer'} · '
              '${sudah ? 'sudah aktif login' : 'belum membuat password'}'),
          onTap: _busy ? null : () => _form(p),
          trailing: PopupMenuButton<String>(
            enabled: !_busy,
            onSelected: (v) {
              if (v == 'ubah') _form(p);
              if (v == 'reset') _reset(p);
              if (v == 'hapus') _hapus(p);
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'ubah', child: ListTile(leading: Icon(Icons.edit), title: Text('Ubah'))),
              if (sudah)
                const PopupMenuItem(
                    value: 'reset', child: ListTile(leading: Icon(Icons.lock_reset), title: Text('Reset password'))),
              const PopupMenuItem(
                  value: 'hapus', child: ListTile(leading: Icon(Icons.delete_outline), title: Text('Hapus'))),
            ],
          ),
        ),
      ));
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Akun TL & Trainer')),
      floatingActionButton: _loading || _error != null
          ? null
          : FloatingActionButton.extended(
              onPressed: _busy ? null : () => _form(),
              icon: const Icon(Icons.person_add),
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
