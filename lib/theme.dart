import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:shared_preferences/shared_preferences.dart';

const brandGreen = Color(0xFF008A4E);

// Palet tema Burgundy 2027 OPPO Big Sampit (Tahun Kambing). Nama mengikuti tokens.css paket tema.
const burgundy = Color(0xFF7D2630);
const burgundyTua = Color(0xFF551117);
const burgundyPekat = Color(0xFF260210);
const burgundyTerang = Color(0xFF9E3E46);
const emas = Color(0xFFF5B93A);

/// Hanya untuk tulisan di atas burgundy; di atas krem tidak terbaca.
const emasTerang = Color(0xFFFFD45C);
const krem = Color(0xFFFDF1DA);
const kremKartu = Color(0xFFFFFDF6);
const kremTua = Color(0xFFFBEBD3);
const teksTema = Color(0xFF3B0C12);
const teksLembut = Color(0xFF74403A);
const teksTerang = Color(0xFFFFF6DF);
const garisEmas = Color(0xFFEBB94B);
const garisHalus = Color(0xFFF0D9A4);
const garisIsian = Color(0xFFB8646A);

/// Pilihan tema aplikasi.
enum TemaApp {
  burgundy('Burgundy 2027', Icons.local_fire_department),
  gelap('Gelap', Icons.dark_mode);

  final String label;
  final IconData icon;
  const TemaApp(this.label, this.icon);
}

/// Tema yang sedang dipakai; disimpan di HP (per perangkat).
final temaAktif = ValueNotifier<TemaApp>(TemaApp.burgundy);

bool get modeGelap => temaAktif.value == TemaApp.gelap;

// Warna abu yang menyesuaikan tema (dipakai menggantikan Colors.grey.shadeXXX).
Color get abu100 => modeGelap ? const Color(0x14FFFFFF) : kremTua;
Color get abu200 => modeGelap ? const Color(0x29FFFFFF) : const Color(0xFFF3E0BC);
Color get abu300 => modeGelap ? Colors.grey.shade700 : const Color(0xFFE3C78F);
Color get abu600 => modeGelap ? Colors.grey.shade500 : const Color(0xFF855750);
Color get abu700 => modeGelap ? Colors.grey.shade400 : teksLembut;
Color get abu800 => modeGelap ? Colors.grey.shade300 : const Color(0xFF5A2A28);
Color get teks87 => modeGelap ? Colors.white.withValues(alpha: 0.87) : teksTema;

/// Warna status, satu sumber untuk seluruh aplikasi (lebih terang di mode gelap agar terbaca).
Color get warnaBaik => modeGelap ? const Color(0xFF5FD39A) : const Color(0xFF1B7A43);
Color get warnaWaspada => modeGelap ? const Color(0xFFFFB74D) : const Color(0xFFA65300);
Color get warnaBuruk => modeGelap ? const Color(0xFFFF8A80) : const Color(0xFFB3321F);

/// Warna informasi/netral (dulu biru).
Color get warnaInfo => modeGelap ? const Color(0xFF90CAF9) : burgundy;

/// Warna seri data (series HP, kategori user, PO/sell out) supaya senada dengan tema.
Color get warnaSeriHijau => modeGelap ? const Color(0xFF66BB6A) : const Color(0xFF1B7A43);
Color get warnaSeriUtama => modeGelap ? const Color(0xFF64B5F6) : burgundy;
Color get warnaSeriEmas => modeGelap ? const Color(0xFFFFD54F) : const Color(0xFFA87600);

/// Garis bulan pembanding di grafik; sedikit lebih tua dari `bulan-lalu` agar garis tipis tetap terlihat.
Color get warnaBulanLalu => modeGelap ? abu600 : const Color(0xFFB8860B);

/// Teks di atas bidang berwarna status.
Color get diAtasStatus => modeGelap ? Colors.black87 : Colors.white;

/// Warna latar di luar area aplikasi (versi web di laptop).
Color get latarLuar => switch (temaAktif.value) {
      TemaApp.gelap => const Color(0xFF0B0F0D),
      TemaApp.burgundy => const Color(0xFFF0DDB8),
    };

/// Palet warna gambar laporan harian PC.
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

/// Laporan harian PC selalu bergaya Burgundy 2027 untuk semua akun, apa pun tema HP-nya,
/// agar gambar yang dibagikan ke grup seragam.
const warnaLaporan = WarnaLaporan(
  latar: kremKartu,
  tinta: teksTema,
  redup: teksLembut,
  aksen: burgundy,
  tint: Color(0xFFFBE3B4),
  garis: garisHalus,
  panel: kremTua,
  zebra: Color(0xFFFDF5E4),
  batas: garisHalus,
);

const _kunci = 'tema_app';

/// Penanda bahwa HP ini sudah dipindah otomatis ke tema Burgundy 2027 (sekali saja).
const _kunciPindah = 'tema_pindah_burgundy2027';

Future<void> muatTema() async {
  try {
    final p = await SharedPreferences.getInstance();
    final n = p.getString(_kunci);
    // Sekali saja: semua HP dipindah ke tema Burgundy 2027 (tema biru Reno 17 sudah dihapus).
    // Setelah itu pilihan Gelap tetap dihormati bila dipilih ulang.
    if (p.getBool(_kunciPindah) != true) {
      await p.setString(_kunci, TemaApp.burgundy.name);
      await p.setBool(_kunciPindah, true);
      temaAktif.value = TemaApp.burgundy;
      return;
    }
    temaAktif.value = TemaApp.values.firstWhere((t) => t.name == n, orElse: () => TemaApp.burgundy);
  } catch (_) {}
}

Future<void> simpanTema(TemaApp t) async {
  temaAktif.value = t;
  try {
    final p = await SharedPreferences.getInstance();
    await p.setString(_kunci, t.name);
  } catch (_) {}
}

/// Bentuk komponen yang sama untuk semua tema: sudut membulat, tanpa bayangan, judul menyatu dengan latar.
ThemeData _tema({
  required ColorScheme scheme,
  required Color latar,
  required Color kartu,
  required Color menu,
  required Color tinta,
  Color bilah = Colors.transparent,
  bool burgundy2027 = false,
  PageTransitionsTheme? transisi,
}) {
  final gelap = scheme.brightness == Brightness.dark;
  final sudut = BorderRadius.circular(burgundy2027 ? 10 : 14);
  final sudutTombol = RoundedRectangleBorder(borderRadius: sudut);
  final hurufTombol = burgundy2027 ? const TextStyle(fontFamily: 'Figtree', fontSize: 15, fontWeight: FontWeight.w800) : null;
  return ThemeData(
    useMaterial3: true,
    fontFamily: 'Figtree',
    colorScheme: scheme,
    dividerTheme: burgundy2027 ? const DividerThemeData(color: garisHalus) : null,
    scaffoldBackgroundColor: latar,
    pageTransitionsTheme: transisi,
    cardTheme: CardThemeData(
      color: kartu,
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      shape: burgundy2027
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: garisEmas, width: 1.5),
            )
          : RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: bilah,
      surfaceTintColor: Colors.transparent,
      foregroundColor: tinta,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      // Ikon status bar HP terang di atas bilah burgundy dan di mode gelap.
      systemOverlayStyle: gelap || burgundy2027 ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
    ),
    tabBarTheme: burgundy2027
        ? const TabBarThemeData(
            labelColor: emasTerang,
            unselectedLabelColor: teksTerang,
            indicatorColor: emasTerang,
            dividerColor: Colors.transparent,
          )
        : null,
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: menu,
      surfaceTintColor: Colors.transparent,
      indicatorColor: burgundy2027 ? scheme.secondaryContainer : scheme.primary.withValues(alpha: 0.16),
      elevation: 0,
      height: 68,
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: sudut),
      enabledBorder: burgundy2027
          ? OutlineInputBorder(borderRadius: sudut, borderSide: const BorderSide(color: garisIsian, width: 1.5))
          : null,
      filled: true,
      fillColor: kartu,
    ),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(shape: sudutTombol, textStyle: hurufTombol)),
    outlinedButtonTheme: OutlinedButtonThemeData(style: 
        OutlinedButton.styleFrom(
          shape: sudutTombol,
          textStyle: hurufTombol,
          side: burgundy2027 ? const BorderSide(color: burgundy, width: 1.5) : null,
        )),
    dialogTheme: DialogThemeData(
      backgroundColor: menu,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: menu, surfaceTintColor: Colors.transparent),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
  );
}

ThemeData buildTheme([TemaApp tema = TemaApp.burgundy]) {
  switch (tema) {
    case TemaApp.gelap:
      return _tema(
        scheme: ColorScheme.fromSeed(
          seedColor: brandGreen,
          brightness: Brightness.dark,
          primary: const Color(0xFF4CC38A),
        ),
        latar: const Color(0xFF121614),
        kartu: const Color(0xFF1C2220),
        menu: const Color(0xFF1A201E),
        tinta: Colors.white,
      );
    case TemaApp.burgundy:
      return _tema(
        burgundy2027: true,
        scheme: ColorScheme.fromSeed(
          seedColor: burgundy,
          primary: burgundy,
          onPrimary: teksTerang,
          primaryContainer: const Color(0xFFF8DDD3),
          onPrimaryContainer: burgundyTua,
          secondary: const Color(0xFF8A5A00),
          secondaryContainer: const Color(0xFFFFE3A0),
          onSecondaryContainer: teksTema,
          error: const Color(0xFFB3321F),
          surface: kremKartu,
          onSurface: teksTema,
          onSurfaceVariant: teksLembut,
          outline: garisIsian,
          outlineVariant: garisHalus,
          surfaceTint: Colors.transparent,
        ),
        // Latar transparan: gambar krem berhias awan dipasang per halaman lewat transisi.
        latar: Colors.transparent,
        kartu: kremKartu,
        menu: kremKartu,
        tinta: teksTerang,
        bilah: burgundy,
        transisi: const PageTransitionsTheme(builders: {
          TargetPlatform.android: _LatarTemaTransisi(),
          TargetPlatform.iOS: _LatarTemaTransisi(),
          TargetPlatform.windows: _LatarTemaTransisi(),
          TargetPlatform.macOS: _LatarTemaTransisi(),
          TargetPlatform.linux: _LatarTemaTransisi(),
          TargetPlatform.fuchsia: _LatarTemaTransisi(),
        }),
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

/// Latar krem berhias awan. Dipasang di setiap halaman agar halaman
/// tetap tidak tembus pandang saat berpindah layar.
class LatarTema extends StatelessWidget {
  final Widget child;
  const LatarTema({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: krem,
        image: DecorationImage(
          image: AssetImage('assets/latar_burgundy.jpg'),
          fit: BoxFit.cover,
          alignment: Alignment.bottomRight,
        ),
      ),
      child: child,
    );
  }
}

class _LatarTemaTransisi extends PageTransitionsBuilder {
  const _LatarTemaTransisi();

  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation,
      Animation<double> secondaryAnimation, Widget child) {
    return const ZoomPageTransitionsBuilder()
        .buildTransitions(route, context, animation, secondaryAnimation, LatarTema(child: child));
  }
}

Color _contoh(TemaApp t) => switch (t) {
      TemaApp.gelap => Colors.blueGrey.shade800,
      TemaApp.burgundy => burgundy,
    };
