-- =====================================================================
-- Target bulanan toko DESEMBER 2026 (dari tabel "TARGET & ACV PRODUCT CONSULTANT - DESEMBER 2026")
--   Value, unit all type, IoT  -> langsung masuk (aplikasi versi sekarang sudah bisa menampilkan).
--   Sell out Reno 17           -> ikut masuk bila tahap2t.sql sudah dijalankan (tipe fokus "Reno 17");
--                                 bila belum, dilewati. Jalankan ulang file ini setelah tahap2t.sql.
--   Toko dicari dari nama PC (akun PC aktif), karena nama dealer di tabel berbeda dengan nama toko di aplikasi.
-- Aman dijalankan ulang (angka ditimpa).
-- =====================================================================

create temp table if not exists tmp_target_des (pc text, nilai_value numeric, unit numeric, so_reno17 numeric, iot numeric);
truncate tmp_target_des;
insert into tmp_target_des values
  ('Suryani Ahmad',     70000000, 30, 3,  3),
  ('Fais Catherine',    70000000, 30, 3,  3),
  ('Muhammad Syaufi',   90000000, 30, 4,  8),
  ('Indra Aryudi',     160000000, 40, 5, 10),
  ('Ahmad Syafiq',     130000000, 30, 4,  5),
  ('Nuriyah',          160000000, 30, 4,  8),
  ('Era Novallisti',   160000000, 40, 5, 15);

do $$
declare
  v_reno17 int;
begin
  -- Value, unit, IoT
  insert into public.store_targets (store_id, bulan, jenis, nilai)
  select p.store_id, date '2026-12-01', j.jenis, j.nilai
    from tmp_target_des v
    join public.profiles p on lower(trim(p.nama)) = lower(v.pc) and p.role = 'pc' and p.aktif and p.store_id is not null
    cross join lateral (values ('value', v.nilai_value), ('unit', v.unit), ('iot', v.iot)) as j(jenis, nilai)
  on conflict (store_id, bulan, jenis) do update set nilai = excluded.nilai, updated_at = now();

  -- Sell out Reno 17 (butuh tabel tipe_fokus dari tahap2t.sql)
  if to_regclass('public.tipe_fokus') is not null then
    execute 'select id from public.tipe_fokus where nama = ''Reno 17''' into v_reno17;
  end if;
  if v_reno17 is null then
    raise notice 'Target sell out Reno 17 dilewati: jalankan tahap2t.sql dulu, lalu jalankan ulang file ini.';
  else
    insert into public.store_targets (store_id, bulan, jenis, nilai)
    select p.store_id, date '2026-12-01', 'fokus:' || v_reno17, v.so_reno17
      from tmp_target_des v
      join public.profiles p on lower(trim(p.nama)) = lower(v.pc) and p.role = 'pc' and p.aktif and p.store_id is not null
    on conflict (store_id, bulan, jenis) do update set nilai = excluded.nilai, updated_at = now();
  end if;
end $$;

-- Cek hasil: semua 7 PC harus muncul dengan nama toko. "TIDAK DITEMUKAN" = nama PC beda ejaan di aplikasi.
select v.pc,
       coalesce(s.nama, 'TIDAK DITEMUKAN') as toko,
       (select jsonb_object_agg(t.jenis, t.nilai) from public.store_targets t
         where t.store_id = s.id and t.bulan = date '2026-12-01') as target_desember
  from tmp_target_des v
  left join public.profiles p on lower(trim(p.nama)) = lower(v.pc) and p.role = 'pc' and p.aktif
  left join public.stores s on s.id = p.store_id
 order by v.pc;
