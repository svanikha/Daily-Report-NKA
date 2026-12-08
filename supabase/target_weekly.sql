-- =====================================================================
-- TARGET WEEKLY PC (template, dipakai ulang setiap minggu). Butuh tahap2u.sql.
-- Bonus weekly (10-13 / 14-16 / 17+ unit All Type) HANYA didapat jika unit minggu itu >= target minggu itu.
-- PC yang tidak ada di daftar = tidak dapat bonus weekly minggu itu.
--
-- Cara pakai:
--   1. Ganti BULAN dan MINGGU di bawah (1 = tgl 1-7, 2 = 8-14, 3 = 15-21, 4 = 22-akhir bulan).
--   2. Isi daftar (nama PC, target). Nama dicocokkan tanpa memperhatikan spasi, titik, huruf besar/kecil.
--   3. Jalankan semua. Menjalankan ulang menimpa target lama minggu itu.
--   4. Lihat hasil cek di bawah: "TIDAK DITEMUKAN" = ejaan nama beda dengan akun PC di aplikasi.
-- =====================================================================

create temp table if not exists tmp_weekly (nama text, target numeric);
truncate tmp_weekly;
insert into tmp_weekly values
  ('NAMA PC 1', 10),
  ('NAMA PC 2', 14);
  -- tambahkan baris lain, pisahkan dengan koma

with param as (select date '2026-12-01' as bulan, 2 as minggu)   -- <== GANTI DI SINI
insert into public.store_targets (store_id, bulan, jenis, nilai)
select p.store_id, (select bulan from param), 'minggu_' || (select minggu from param), v.target
  from tmp_weekly v
  join public.profiles p on p.role = 'pc' and p.aktif and p.store_id is not null
   and regexp_replace(upper(p.nama), '[^A-Z]', '', 'g') = regexp_replace(upper(v.nama), '[^A-Z]', '', 'g')
on conflict (store_id, bulan, jenis) do update set nilai = excluded.nilai, updated_at = now();

-- Cek nama: semua harus punya toko
select v.nama, v.target, coalesce(s.nama, 'TIDAK DITEMUKAN') as toko
  from tmp_weekly v
  left join public.profiles p on p.role = 'pc' and p.aktif
   and regexp_replace(upper(p.nama), '[^A-Z]', '', 'g') = regexp_replace(upper(v.nama), '[^A-Z]', '', 'g')
  left join public.stores s on s.id = p.store_id
 order by v.nama;

-- Jumlah toko yang sudah punya target per minggu
select jenis, count(*) as jumlah_toko
  from public.store_targets where bulan = date '2026-12-01' and jenis like 'minggu_%'
 group by jenis order by jenis;
