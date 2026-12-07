-- =====================================================================
-- Daily Report NKA - Tahap 2s: hapus semua APK lama di Supabase Storage
--   APK sudah diunduh dari GitHub Releases, jadi file .apk di bucket "apk" tidak dipakai lagi
--   (±138 MB: uji v1.0.39, 41-44 dan rilis v1.0.3). Pembersihan harian kini menyimpan 0 APK.
--   File latest.json / latest_sm.json / latest_pic.json TIDAK ikut terhapus (hanya *.apk).
-- Tidak perlu deploy ulang edge function. Aman dijalankan ulang.
-- =====================================================================

update public.pengaturan set nilai = '0' where kunci = 'simpan_apk';
insert into public.pengaturan (kunci, nilai) values ('simpan_apk', '0') on conflict (kunci) do nothing;

-- Langsung bersihkan sekarang (lewat edge function, file benar-benar terhapus dari storage)
-- Pemicu 'jadwal' (sama seperti cron harian), karena SQL Editor tidak login sebagai akun PIC.
select public.jalankan_bersihkan('jadwal');

select kunci, nilai from public.pengaturan where kunci = 'simpan_apk';
