-- =====================================================================
-- TARGET WEEKLY DESEMBER 2026 - MINGGU 4 (22-31 Des), hanya PC NKA. Butuh tahap2u.sql.
-- Aman dijalankan ulang (target ditimpa).
-- SURYANI AHMAD tidak ada di daftar target M4; diisi 10 mengikuti keputusan minggu 3. Hapus barisnya jika tidak ada target.
-- =====================================================================

create temp table if not exists tmp_weekly (nama text, target numeric);
truncate tmp_weekly;
insert into tmp_weekly values
  ('INDRA ARYUDI',     10),
  ('MUHAMMAD SYAUFI',  10),
  ('AHMAD SYAFIQ',     10),
  ('SURYANI AHMAD',    10),
  ('FAIS CATHERINE',   10),
  ('ERA NOVALLISTI',   10),
  ('NURIYAH',          10);

insert into public.store_targets (store_id, bulan, jenis, nilai)
select p.store_id, date '2026-12-01', 'minggu_4', v.target
  from tmp_weekly v
  join public.profiles p on p.role = 'pc' and p.aktif and p.store_id is not null
   and regexp_replace(upper(p.nama), '[^A-Z]', '', 'g') = regexp_replace(upper(v.nama), '[^A-Z]', '', 'g')
on conflict (store_id, bulan, jenis) do update set nilai = excluded.nilai, updated_at = now();

-- Cek 1: ketujuh nama harus punya toko. "TIDAK DITEMUKAN" = ejaan nama beda dengan akun PC.
select v.nama, v.target, coalesce(s.nama, 'TIDAK DITEMUKAN') as toko
  from tmp_weekly v
  left join public.profiles p on p.role = 'pc' and p.aktif
   and regexp_replace(upper(p.nama), '[^A-Z]', '', 'g') = regexp_replace(upper(v.nama), '[^A-Z]', '', 'g')
  left join public.stores s on s.id = p.store_id
 order by v.nama;

-- Cek 2: PC NKA aktif yang BELUM punya target minggu 4 (tidak akan dapat bonus weekly minggu 4)
select p.nama as pc, s.nama as toko
  from public.profiles p
  join public.stores s on s.id = p.store_id
 where p.role = 'pc' and p.aktif
   and not exists (select 1 from public.store_targets t
                    where t.store_id = p.store_id and t.bulan = date '2026-12-01' and t.jenis = 'minggu_4')
 order by p.nama;
