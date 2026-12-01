import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

const brandGreen = Color(0xFF008A4E);

/// Warna tema biru Reno 17 (langit biru muda, pita biru).
const renoBlue = Color(0xFF3F6FD1);
const _renoLatar = Color(0xFFDCE8FC);

/// Pilihan tema aplikasi.
enum TemaApp {
  terang('Terang', Icons.light_mode),
  gelap('Gelap', Icons.dark_mode),
  reno('Biru Reno 17 (kucing)', Icons.pets);

  final String label;
  final IconData icon;
  const TemaApp(this.label, this.icon);
}

/// Tema yang sedang dipakai; disimpan di HP (per perangkat).
final temaAktif = ValueNotifier<TemaApp>(TemaApp.terang);

bool get modeGelap => temaAktif.value == TemaApp.gelap;

// Warna abu yang menyesuaikan tema (dipakai menggantikan Colors.grey.shadeXXX).
Color get abu100 => modeGelap ? const Color(0x14FFFFFF) : Colors.grey.shade100;
Color get abu200 => modeGelap ? const Color(0x29FFFFFF) : Colors.grey.shade200;
Color get abu300 => modeGelap ? Colors.grey.shade700 : Colors.grey.shade300;
Color get abu600 => modeGelap ? Colors.grey.shade500 : Colors.grey.shade600;
Color get abu700 => modeGelap ? Colors.grey.shade400 : Colors.grey.shade700;
Color get abu800 => modeGelap ? Colors.grey.shade300 : Colors.grey.shade800;
Color get teks87 => modeGelap ? Colors.white.withValues(alpha: 0.87) : Colors.black87;

/// Warna latar di luar area aplikasi (versi web di laptop).
Color get latarLuar => switch (temaAktif.value) {
      TemaApp.gelap => const Color(0xFF0B0F0D),
      TemaApp.reno => const Color(0xFFC9DBF8),
      TemaApp.terang => const Color(0xFFE3E9E6),
    };

/// Palet warna gambar laporan harian PC, mengikuti tema yang dipilih.
class WarnaLaporan {
  final Color latar, tinta, redup, aksen, tint, garis, panel, zebra, batas;
  const WarnaLaporan({
    required this.latar,
    required this.tinta,
    required this.redup,
    required this.aksen,
    required this.tint,
    required this.garis,
    required this.panel,
    required this.zebra,
    required this.batas,
  });
}

WarnaLaporan get warnaLaporan => switch (temaAktif.value) {
      TemaApp.terang => const WarnaLaporan(
          latar: Colors.white,
          tinta: Color(0xFF1B2421),
          redup: Color(0xFF66736E),
          aksen: brandGreen,
          tint: Color(0xFFF1F8F4),
          garis: Color(0xFFE4E9E7),
          panel: Color(0xFFF1F4F3),
          zebra: Color(0xFFFAFBFB),
          batas: Color(0xFFDDE3E1),
        ),
      TemaApp.reno => const WarnaLaporan(
          latar: Color(0xFFFAFCFF),
          tinta: Color(0xFF1A2233),
          redup: Color(0xFF5F6B80),
          aksen: renoBlue,
          tint: Color(0xFFEAF1FD),
          garis: Color(0xFFDCE6F7),
          panel: Color(0xFFEEF3FC),
          zebra: Color(0xFFF6F9FE),
          batas: Color(0xFFD3DEF2),
        ),
      TemaApp.gelap => const WarnaLaporan(
          latar: Color(0xFF1C2220),
          tinta: Color(0xFFE8ECEA),
          redup: Color(0xFF9AA5A0),
          aksen: Color(0xFF2E9E6A),
          tint: Color(0xFF22302A),
          garis: Color(0xFF2E3833),
          panel: Color(0xFF242B28),
          zebra: Color(0xFF202725),
          batas: Color(0xFF34403B),
        ),
    };

const _kunci = 'tema_app';

Future<void> muatTema() async {
  try {
    final p = await SharedPreferences.getInstance();
    final n = p.getString(_kunci);
    temaAktif.value = TemaApp.values.firstWhere((t) => t.name == n, orElse: () => TemaApp.terang);
  } catch (_) {}
}

Future<void> simpanTema(TemaApp t) async {
  temaAktif.value = t;
  try {
    final p = await SharedPreferences.getInstance();
    await p.setString(_kunci, t.name);
  } catch (_) {}
}

ThemeData buildTheme([TemaApp tema = TemaApp.terang]) {
  switch (tema) {
    case TemaApp.gelap:
      final scheme = ColorScheme.fromSeed(
        seedColor: brandGreen,
        brightness: Brightness.dark,
        primary: const Color(0xFF4CC38A),
      );
      return ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        scaffoldBackgroundColor: const Color(0xFF121614),
        cardTheme: const CardThemeData(color: Color(0xFF1C2220)),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF1A201E),
          foregroundColor: Colors.white,
          centerTitle: false,
        ),
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
          filled: true,
          fillColor: Color(0xFF1C2220),
        ),
      );
    case TemaApp.reno:
      final scheme = ColorScheme.fromSeed(seedColor: renoBlue, primary: renoBlue);
      return ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        // Latar transparan: gambar kucing Reno 17 dipasang per halaman lewat transisi.
        scaffoldBackgroundColor: Colors.transparent,
        pageTransitionsTheme: const PageTransitionsTheme(builders: {
          TargetPlatform.android: _LatarKucingTransisi(),
          TargetPlatform.iOS: _LatarKucingTransisi(),
          TargetPlatform.windows: _LatarKucingTransisi(),
          TargetPlatform.macOS: _LatarKucingTransisi(),
          TargetPlatform.linux: _LatarKucingTransisi(),
          TargetPlatform.fuchsia: _LatarKucingTransisi(),
        }),
        cardTheme: const CardThemeData(color: Color(0xF2F7FAFF)),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xE65B86DB),
          foregroundColor: Colors.white,
          centerTitle: false,
        ),
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
          filled: true,
          fillColor: Colors.white,
        ),
      );
    case TemaApp.terang:
      final scheme = ColorScheme.fromSeed(seedColor: brandGreen, primary: brandGreen);
      return ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        scaffoldBackgroundColor: const Color(0xFFF5F7F6),
        appBarTheme: const AppBarTheme(
          backgroundColor: brandGreen,
          foregroundColor: Colors.white,
          centerTitle: false,
        ),
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
          filled: true,
          fillColor: Colors.white,
        ),
      );
  }
}

/// Dialog pilih tema. Setelah dipilih, seluruh layar digambar ulang dengan warna baru.
Future<void> pilihTemaDialog(BuildContext context) async {
  final t = await showDialog<TemaApp>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: const Text('Tema tampilan'),
      children: [
        for (final t in TemaApp.values)
          ListTile(
            onTap: () => Navigator.pop(ctx, t),
            leading: Icon(t.icon, color: _contoh(t)),
            title: Text(t.label),
            trailing: t == temaAktif.value ? const Icon(Icons.check_circle) : null,
          ),
      ],
    ),
  );
  if (t == null || t == temaAktif.value) return;
  await simpanTema(t);
  // Widget yang memakai warna abu (getter global) ikut digambar ulang.
  void ulang(Element e) {
    e.markNeedsBuild();
    e.visitChildren(ulang);
  }

  WidgetsBinding.instance.addPostFrameCallback((_) {
    final root = WidgetsBinding.instance.rootElement;
    if (root != null) ulang(root);
  });
}

/// Latar bergambar kucing Reno 17: siluet kucing pita biru besar dan
/// barisan kucing putih kecil. Dipasang di setiap halaman agar halaman
/// tetap tidak tembus pandang saat berpindah layar.
class LatarKucingReno extends StatelessWidget {
  final Widget child;
  const LatarKucingReno({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: _renoLatar,
        image: DecorationImage(
          image: AssetImage('assets/latar_reno17.jpg'),
          fit: BoxFit.cover,
          alignment: Alignment.bottomRight,
        ),
      ),
      child: child,
    );
  }
}

class _LatarKucingTransisi extends PageTransitionsBuilder {
  const _LatarKucingTransisi();

  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation,
      Animation<double> secondaryAnimation, Widget child) {
    return const ZoomPageTransitionsBuilder()
        .buildTransitions(route, context, animation, secondaryAnimation, LatarKucingReno(child: child));
  }
}

Color _contoh(TemaApp t) => switch (t) {
      TemaApp.terang => brandGreen,
      TemaApp.gelap => Colors.blueGrey.shade800,
      TemaApp.reno => renoBlue,
    };
