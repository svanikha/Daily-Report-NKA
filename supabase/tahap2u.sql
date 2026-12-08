-- =====================================================================
-- Daily Report NKA - Tahap 2u: KPI & insentif PC DESEMBER 2026
-- (sama dengan aturan LKA; sumber: PRD-KPI-Desember-2026-untuk-NKA.md)
--
--   1. Metrik KPI baru: unit_reno17 / unit_po (filter periode 'YYYY-MM-DD..YYYY-MM-DD'),
--      pc_bintang (filter = minimal unit all type), unit_mingguan (bonus weekly).
--   2. Target weekly per toko: jenis minggu_1 .. minggu_4 di store_targets (diisi lewat target_weekly.sql).
--      Bonus weekly WAJIB mencapai target minggu itu. Target belum ada = tidak dapat bonus.
--   3. Aturan Desember untuk 3 area: UMR, tier, potongan, insentif per unit disalin dari bulan sebelumnya;
--      bonus & denda diganti aturan Desember. Area Palangkaraya memakai denda khusus Palangkaraya.
--      Bonus PO lama (50K/unit sepanjang bulan) dinonaktifkan di Desember (diganti PO 11-22 Des).
--   4. Estimasi gaji, insentif harian, dan data Kartu Target Weekly ikut aturan baru.
--
-- Jalankan SETELAH tahap2t.sql. Aman dijalankan ulang, TETAPI bonus & denda Desember yang sudah
-- diubah di aplikasi akan dikembalikan ke aturan di file ini.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. METRIK BARU & JENIS TARGET WEEKLY
-- ---------------------------------------------------------------------
alter table public.kpi_aturan drop constraint if exists kpi_aturan_metrik_check;
alter table public.kpi_aturan add constraint kpi_aturan_metrik_check
  check (metrik in ('unit_hp', 'value_hp', 'unit_fokus', 'unit_a7_reno', 'unit_iot', 'unit_produk', 'cek_limit',
                    'unit_reno17', 'unit_po', 'pc_bintang', 'unit_mingguan'));

alter table public.store_targets drop constraint if exists store_targets_jenis_check;
alter table public.store_targets add constraint store_targets_jenis_check
  check (jenis in ('unit', 'value', 'iot', 'fokus_a7pro', 'fokus_reno16', 'fokus_watch5',
                   'minggu_1', 'minggu_2', 'minggu_3', 'minggu_4')
         or jenis ~ '^fokus:[0-9]+$');

-- ---------------------------------------------------------------------
-- 2. FUNGSI BANTU
-- ---------------------------------------------------------------------
-- Rentang minggu ke-w dalam bulan: M1 = 1-7, M2 = 8-14, M3 = 15-21, M4 = 22-akhir bulan
create or replace function public.minggu_awal(p_bulan date, p_w int) returns date
language sql stable as $$
  select date_trunc('month', p_bulan)::date + (p_w - 1) * 7
$$;
create or replace function public.minggu_akhir(p_bulan date, p_w int) returns date
language sql stable as $$
  select case when p_w >= 4 then (date_trunc('month', p_bulan) + interval '1 month - 1 day')::date
              else date_trunc('month', p_bulan)::date + p_w * 7 - 1 end
$$;

-- Unit all type (HP + IoT >= 2 jt) satu toko dalam rentang tanggal
create or replace function public.unit_at(p_store int, p_d1 date, p_d2 date) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(sum(qty), 0) from public.sales
   where store_id = p_store and tanggal between p_d1 and p_d2 and (tipe = 'HP' or harga >= 2000000)
$$;
revoke execute on function public.unit_at(int, date, date) from public, anon, authenticated;

-- Bonus weekly sesuai tier unit (tanpa melihat target): aturan metrik unit_mingguan
create or replace function public.bonus_mingguan(p_area int, p_bulan date, p_unit numeric) returns bigint
language sql stable security definer set search_path = public as $$
  select coalesce((select max(nilai) from public.kpi_aturan
                    where area_id = p_area and bulan = p_bulan and jenis = 'bonus' and metrik = 'unit_mingguan'
                      and p_unit >= batas_min and (batas_max is null or p_unit <= batas_max)), 0)
$$;

-- Bonus PO Reno 17 per unit untuk PO tanggal p_tanggal (insentif harian).
-- Jika bulan itu punya aturan bonus metrik unit_po: pakai aturan itu (0 di luar periodenya).
-- Jika tidak: bonus PO lama (insentif_lain po_reno17).
create or replace function public.po_bonus_per_unit(p_area int, p_bulan date, p_tanggal date) returns bigint
language plpgsql stable security definer set search_path = public as $$
declare
  a record;
  v bigint := 0;
  ada boolean := false;
begin
  for a in select * from public.kpi_aturan
            where area_id = p_area and bulan = p_bulan and jenis = 'bonus' and metrik = 'unit_po' and per_unit loop
    ada := true;
    if a.filter is null or a.filter !~ '^\d{4}-\d{2}-\d{2}\.\.\d{4}-\d{2}-\d{2}$'
       or p_tanggal between split_part(a.filter, '..', 1)::date and split_part(a.filter, '..', 2)::date then
      v := greatest(v, a.nilai);
    end if;
  end loop;
  if ada then return v; end if;
  return public.bonus_po_reno17(p_area, p_bulan);
end $$;

-- ---------------------------------------------------------------------
-- 3. ATURAN DESEMBER 2026 (3 area)
-- ---------------------------------------------------------------------
do $$
declare
  a record;
  b date := date '2026-12-01';
  src date;
  pky boolean;
begin
  for a in select id, nama from public.areas order by id loop
    src := public.bulan_kpi(a.id, b);
    if src is null then
      raise notice 'Area % belum punya aturan KPI sama sekali, dilewati', a.nama;
      continue;
    end if;

    -- UMR, tier, potongan, insentif per unit: salin dari bulan terakhir (sama dengan November)
    if src < b then
      insert into public.gaji_area select area_id, b, umr from public.gaji_area where area_id = a.id and bulan = src;
      insert into public.kpi_tier (area_id, bulan, urutan, nama, value_min, value_max, unit_min, persen_insentif, gaji_persen_umr)
        select area_id, b, urutan, nama, value_min, value_max, unit_min, persen_insentif, gaji_persen_umr
          from public.kpi_tier where area_id = a.id and bulan = src;
      insert into public.kpi_potongan (area_id, bulan, unit_min, unit_max, potongan)
        select area_id, b, unit_min, unit_max, potongan from public.kpi_potongan where area_id = a.id and bulan = src;
      insert into public.insentif_produk select area_id, b, product_id, nilai
        from public.insentif_produk where area_id = a.id and bulan = src
      on conflict do nothing;
      insert into public.insentif_lain select area_id, b, kode, nilai
        from public.insentif_lain where area_id = a.id and bulan = src
      on conflict do nothing;
    end if;

    -- Insentif Avanto (bila belum ada) & bonus PO lama dinonaktifkan
    insert into public.insentif_lain (area_id, bulan, kode, nilai) values
      (a.id, b, 'avanto_lt2', 15000), (a.id, b, 'avanto_2to5', 20000), (a.id, b, 'avanto_ge5', 25000)
    on conflict do nothing;
    insert into public.insentif_lain (area_id, bulan, kode, nilai) values (a.id, b, 'po_reno17', 0)
    on conflict (area_id, bulan, kode) do update set nilai = 0;

    -- Bonus & denda Desember
    delete from public.kpi_aturan where area_id = a.id and bulan = b;
    insert into public.kpi_aturan (area_id, bulan, jenis, nama, metrik, filter, batas_min, batas_max, nilai, per_unit, grup, urutan) values
      -- Bonus All Type (ambil yang tertinggi)
      (a.id, b, 'bonus', 'All Type 30 unit',  'unit_hp', null, 30, null, 300000, false, 'bonus_at', 1),
      (a.id, b, 'bonus', 'All Type 40 unit',  'unit_hp', null, 40, null, 400000, false, 'bonus_at', 2),
      (a.id, b, 'bonus', 'All Type 50 unit',  'unit_hp', null, 50, null, 500000, false, 'bonus_at', 3),
      (a.id, b, 'bonus', 'All Type 60 unit',  'unit_hp', null, 60, null, 600000, false, 'bonus_at', 4),
      (a.id, b, 'bonus', 'All Type 70 unit',  'unit_hp', null, 70, null, 800000, false, 'bonus_at', 5),
      -- Bonus produk
      (a.id, b, 'bonus', 'IoT 10 unit',       'unit_iot', null, 10, null, 200000, false, 'bonus_iot', 6),
      (a.id, b, 'bonus', 'Enco Air5 Series 3 unit', 'unit_produk', 'Air5', 3, null, 200000, false, 'bonus_enco', 7),
      -- Reno 17 Series (per unit, periode khusus, bertumpuk)
      (a.id, b, 'bonus', 'PO Reno 17 (11-22 Des)',        'unit_po',     '2026-12-11..2026-12-22', 1, null, 50000, true, null, 8),
      (a.id, b, 'bonus', 'Pickup First Sale (23 Des)',    'unit_reno17', '2026-12-23..2026-12-23', 1, null, 50000, true, null, 9),
      (a.id, b, 'bonus', 'Pickup Reno 17 (23-31 Des)',    'unit_reno17', '2026-12-23..2026-12-31', 1, null, 30000, true, null, 10),
      (a.id, b, 'bonus', 'Reno 17 reguler min 3 unit (23-31 Des)', 'unit_reno17', '2026-12-23..2026-12-31', 3, null, 80000, true, null, 11),
      -- PC Bintang (syarat All Type >= 40, dilihat dari unit Reno 17; ambil yang tertinggi)
      (a.id, b, 'bonus', 'PC Bintang Junior', 'pc_bintang', '40', 3, null, 50000,  false, 'pc_bintang', 12),
      (a.id, b, 'bonus', 'PC Bintang Senior', 'pc_bintang', '40', 5, null, 100000, false, 'pc_bintang', 13),
      (a.id, b, 'bonus', 'PC Bintang Elite',  'pc_bintang', '40', 7, null, 150000, false, 'pc_bintang', 14),
      -- Bonus weekly (wajib mencapai target minggu itu)
      (a.id, b, 'bonus', 'Weekly 10-13 unit', 'unit_mingguan', null, 10, 13,   100000, false, null, 15),
      (a.id, b, 'bonus', 'Weekly 14-16 unit', 'unit_mingguan', null, 14, 16,   150000, false, null, 16),
      (a.id, b, 'bonus', 'Weekly 17 unit ke atas', 'unit_mingguan', null, 17, null, 200000, false, null, 17);

    pky := a.nama ilike 'palangka%' or a.nama ilike 'pky%';
    if pky then
      insert into public.kpi_aturan (area_id, bulan, jenis, nama, metrik, filter, batas_min, batas_max, nilai, per_unit, grup, urutan) values
        (a.id, b, 'denda', 'Reno 17 Series kurang dari 4 unit (50K/kekurangan)', 'unit_reno17', null, 4, null, 50000, true, null, 1),
        (a.id, b, 'denda', 'IoT kurang dari 5 unit (40K/kekurangan)',            'unit_iot',    null, 5, null, 40000, true, null, 2),
        (a.id, b, 'denda', 'Cek limit Avanto kurang dari 10 kali',               'cek_limit', 'Avanto', 10, null, 100000, false, null, 3);
    else
      insert into public.kpi_aturan (area_id, bulan, jenis, nama, metrik, filter, batas_min, batas_max, nilai, per_unit, grup, urutan) values
        (a.id, b, 'denda', 'No sale Reno 17 Series',               'unit_reno17', null, 1, null, 200000, false, null, 1),
        (a.id, b, 'denda', 'No sale IoT',                          'unit_iot',    null, 1, null, 200000, false, null, 2),
        (a.id, b, 'denda', 'Cek limit Avanto kurang dari 10 kali', 'cek_limit', 'Avanto', 10, null, 100000, false, null, 3);
    end if;
    raise notice 'Aturan Desember area % terpasang (denda %)', a.nama, case when pky then 'Palangkaraya' else 'standar' end;
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- 4. ESTIMASI GAJI (metrik baru + bonus weekly wajib target)
-- ---------------------------------------------------------------------
create or replace function public.estimasi_gaji(p_store int, p_tanggal date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_area int;
  v_awal date := date_trunc('month', p_tanggal)::date;
  v_b date;
  v_umr bigint;
  v_unit numeric; v_value numeric; v_unit_hp numeric; v_value_hp numeric; v_iot_2jt numeric;
  v_fokus numeric; v_a7reno numeric; v_iot numeric; v_reno17 numeric;
  v_ins_hp numeric; v_ins_iot numeric;
  v_avanto numeric; v_avanto_unit numeric;
  v_po numeric := 0; v_po_bonus numeric := 0; v_cek_avanto numeric := 0;
  t record;
  v_tier_nama text;
  v_persen numeric := 0;
  v_gpu numeric;
  v_pot bigint;
  v_gaji numeric;
  a record;
  v_m numeric;
  v_amt numeric;
  v_bonus jsonb := '[]'::jsonb;
  v_denda jsonb := '[]'::jsonb;
  v_grup jsonb := '{}'::jsonb;
  v_tot_bonus numeric := 0;
  v_tot_denda numeric := 0;
  v_tiers jsonb;
  v_d1 date; v_d2 date; v_w int; v_wu numeric; v_wt numeric;
begin
  if not public.can_view_store(p_store) then raise exception 'Akses ditolak'; end if;
  select area_id into v_area from public.stores where id = p_store;
  v_b := public.bulan_kpi(v_area, p_tanggal);
  if v_b is null then return jsonb_build_object('ada_aturan', false); end if;
  select umr into v_umr from public.gaji_area where area_id = v_area and bulan = v_b;

  -- Pencapaian bulan berjalan. Unit & value all type = HP + IoT >= 2 jt.
  select coalesce(sum(s.qty) filter (where s.tipe = 'HP' or s.harga >= 2000000), 0),
         coalesce(sum(s.subtotal) filter (where s.tipe = 'HP' or s.harga >= 2000000), 0),
         coalesce(sum(s.qty) filter (where s.tipe = 'HP'), 0),
         coalesce(sum(s.subtotal) filter (where s.tipe = 'HP'), 0),
         coalesce(sum(s.qty) filter (where s.tipe = 'IOT' and s.harga >= 2000000), 0),
         coalesce(sum(s.qty) filter (where p.fokus is not null and s.tipe = 'HP'), 0),
         coalesce(sum(s.qty) filter (where p.fokus = 'A7 Pro' or s.grup = 'Reno Series'), 0),
         coalesce(sum(s.qty) filter (where s.tipe = 'IOT'), 0),
         coalesce(sum(s.qty) filter (where s.nama_produk ~* 'reno\s*17'), 0),
         coalesce(sum(s.qty * public.insentif_unit(v_area, v_b, s.product_id, s.tipe, s.grup, s.harga)) filter (where s.tipe = 'HP'), 0),
         coalesce(sum(s.qty * public.insentif_unit(v_area, v_b, s.product_id, s.tipe, s.grup, s.harga)) filter (where s.tipe = 'IOT'), 0),
         coalesce(sum(s.qty * public.avanto_unit(v_area, v_b, s.harga)) filter (where s.cara_bayar = 'Avanto'), 0),
         coalesce(sum(s.qty) filter (where s.cara_bayar = 'Avanto'), 0)
    into v_unit, v_value, v_unit_hp, v_value_hp, v_iot_2jt, v_fokus, v_a7reno, v_iot, v_reno17,
         v_ins_hp, v_ins_iot, v_avanto, v_avanto_unit
    from public.sales s left join public.products p on p.id = s.product_id
   where s.store_id = p_store and s.tanggal between v_awal and p_tanggal;

  select coalesce(sum(qty), 0) into v_po from public.po_reno17
   where store_id = p_store and tanggal between v_awal and p_tanggal;
  select count(*) into v_cek_avanto from public.leasing_checks
   where store_id = p_store and tanggal between v_awal and p_tanggal and leasing = 'Avanto';

  -- Tier (dari value & unit all type)
  for t in select * from public.kpi_tier where area_id = v_area and bulan = v_b order by urutan, id loop
    if (t.value_min is null or v_value >= t.value_min)
       and (t.value_max is null or v_value < t.value_max)
       and (t.unit_min is null or v_unit >= t.unit_min) then
      v_tier_nama := t.nama;
      v_persen := t.persen_insentif;
      v_gpu := t.gaji_persen_umr;
      exit;
    end if;
  end loop;

  -- Gaji pokok
  select potongan into v_pot from public.kpi_potongan
   where area_id = v_area and bulan = v_b and v_unit >= unit_min and (unit_max is null or v_unit <= unit_max)
   order by unit_min desc limit 1;
  if v_gpu is not null then
    v_gaji := v_umr * v_gpu / 100;
    v_pot := null;
  else
    v_gaji := v_umr - coalesce(v_pot, 0);
  end if;

  -- Bonus & denda
  for a in select * from public.kpi_aturan where area_id = v_area and bulan = v_b order by jenis, urutan, id loop
    -- Periode khusus (filter 'YYYY-MM-DD..YYYY-MM-DD') untuk metrik Reno 17 / PO
    v_d1 := v_awal; v_d2 := p_tanggal;
    if a.metrik in ('unit_reno17', 'unit_po') and a.filter ~ '^\d{4}-\d{2}-\d{2}\.\.\d{4}-\d{2}-\d{2}$' then
      v_d1 := greatest(v_awal, split_part(a.filter, '..', 1)::date);
      v_d2 := least(p_tanggal, split_part(a.filter, '..', 2)::date);
    end if;

    -- Bonus weekly: tiap minggu dinilai sendiri, WAJIB unit >= target minggu itu (tanpa target = tidak dapat)
    if a.metrik = 'unit_mingguan' then
      if a.jenis = 'bonus' then
        for v_w in 1..4 loop
          v_d1 := public.minggu_awal(v_awal, v_w);
          continue when v_d1 > p_tanggal;
          v_d2 := least(p_tanggal, public.minggu_akhir(v_awal, v_w));
          v_wt := (select st.nilai from public.store_targets st
                    where st.store_id = p_store and st.bulan = v_awal and st.jenis = 'minggu_' || v_w);
          continue when v_wt is null or v_wt <= 0;
          v_wu := public.unit_at(p_store, v_d1, v_d2);
          continue when v_wu < v_wt;
          if v_wu >= a.batas_min and (a.batas_max is null or v_wu <= a.batas_max) then
            v_bonus := v_bonus || jsonb_build_array(jsonb_build_object(
              'nama', a.nama || ' (minggu ' || v_w || ', target ' || v_wt || ')', 'grup', 'weekly',
              'capai', v_wu, 'jumlah', a.nilai));
          end if;
        end loop;
      end if;
      continue;
    end if;

    v_m := case a.metrik
      when 'unit_hp' then v_unit
      when 'value_hp' then v_value
      when 'unit_fokus' then v_fokus
      when 'unit_a7_reno' then v_a7reno
      when 'unit_iot' then v_iot
      when 'unit_reno17' then case when v_d1 = v_awal and v_d2 = p_tanggal then v_reno17
                                   when v_d1 > v_d2 then 0
                                   else coalesce((select sum(x.qty) from public.sales x
                                                   where x.store_id = p_store and x.tanggal between v_d1 and v_d2
                                                     and x.nama_produk ~* 'reno\s*17'), 0) end
      when 'unit_po' then case when v_d1 > v_d2 then 0
                               else coalesce((select sum(o.qty) from public.po_reno17 o
                                               where o.store_id = p_store and o.tanggal between v_d1 and v_d2), 0) end
      when 'pc_bintang' then case when v_unit >= coalesce(nullif(regexp_replace(coalesce(a.filter, ''), '[^0-9]', '', 'g'), '')::numeric, 0)
                                  then v_reno17 else 0 end
      when 'unit_produk' then coalesce((select sum(x.qty) from public.sales x
                                          where x.store_id = p_store and x.tanggal between v_awal and p_tanggal
                                            and replace(x.nama_produk, ' ', '') ilike '%' || replace(coalesce(a.filter, ''), ' ', '') || '%'), 0)
      when 'cek_limit' then coalesce((select count(*) from public.leasing_checks x
                                        where x.store_id = p_store and x.tanggal between v_awal and p_tanggal
                                          and (a.filter is null or x.leasing = a.filter)), 0)
      else 0 end;
    if a.jenis = 'bonus' then
      if v_m >= a.batas_min and (a.batas_max is null or v_m <= a.batas_max) then
        v_amt := case when a.per_unit then a.nilai * v_m else a.nilai end;
        if a.grup is not null and coalesce((v_grup ->> a.grup)::numeric, -1) >= v_amt then
          continue;
        end if;
        if a.grup is not null then
          v_bonus := coalesce((select jsonb_agg(e) from jsonb_array_elements(v_bonus) e where e ->> 'grup' is distinct from a.grup), '[]'::jsonb);
          v_grup := v_grup || jsonb_build_object(a.grup, v_amt);
        end if;
        v_bonus := v_bonus || jsonb_build_array(jsonb_build_object('nama', a.nama, 'grup', a.grup, 'capai', v_m, 'jumlah', v_amt));
      end if;
    else
      if v_m < a.batas_min then
        v_amt := case when a.per_unit then a.nilai * (a.batas_min - v_m) else a.nilai end;
        v_denda := v_denda || jsonb_build_array(jsonb_build_object('nama', a.nama, 'capai', v_m, 'target', a.batas_min, 'jumlah', v_amt));
      end if;
    end if;
  end loop;

  -- Insentif tambahan Avanto: baris bonus, dibayar 100%
  if v_avanto > 0 then
    v_bonus := v_bonus || jsonb_build_array(jsonb_build_object(
      'nama', 'Insentif Avanto (' || v_avanto_unit || ' unit)', 'grup', 'avanto', 'capai', v_avanto_unit, 'jumlah', v_avanto));
  end if;

  -- Bonus PO lama (per unit sepanjang bulan). Desember = 0 karena diganti aturan PO 11-22 Des.
  if v_po > 0 then
    v_po_bonus := v_po * public.bonus_po_reno17(v_area, v_b);
    if v_po_bonus > 0 then
      v_bonus := v_bonus || jsonb_build_array(jsonb_build_object(
        'nama', 'Bonus PO Reno 17 Series (' || v_po || ' unit)', 'grup', 'po_reno17', 'capai', v_po, 'jumlah', v_po_bonus));
    end if;
  end if;

  select coalesce(sum((e ->> 'jumlah')::numeric), 0) into v_tot_bonus from jsonb_array_elements(v_bonus) e;
  select coalesce(sum((e ->> 'jumlah')::numeric), 0) into v_tot_denda from jsonb_array_elements(v_denda) e;

  select coalesce(jsonb_agg(jsonb_build_object('nama', nama, 'value_min', value_min, 'value_max', value_max,
                                               'unit_min', unit_min, 'persen', persen_insentif, 'gaji_persen_umr', gaji_persen_umr)
                            order by urutan, id), '[]'::jsonb)
    into v_tiers from public.kpi_tier where area_id = v_area and bulan = v_b;

  return jsonb_build_object(
    'ada_aturan', true,
    'versi', 3,
    'bulan_aturan', v_b,
    'area', (select nama from public.areas where id = v_area),
    'umr', v_umr,
    'unit_hp', v_unit, 'value_hp', v_value,
    'unit_hp_saja', v_unit_hp, 'value_hp_saja', v_value_hp, 'unit_iot_2jt', v_iot_2jt,
    'unit_fokus', v_fokus, 'unit_a7_reno', v_a7reno, 'unit_iot', v_iot,
    'unit_reno17', v_reno17, 'unit_po', v_po, 'cek_avanto', v_cek_avanto,
    'tier', v_tier_nama,
    'persen_insentif', v_persen,
    'gaji_persen_umr', v_gpu,
    'potongan', v_pot,
    'gaji_pokok', round(v_gaji),
    'insentif_hp_penuh', v_ins_hp,
    'insentif_hp', round(v_ins_hp * v_persen / 100),
    'insentif_iot_penuh', v_ins_iot,
    'insentif_iot', round(v_ins_iot * v_persen / 100),
    'insentif_avanto', v_avanto,
    'unit_avanto', v_avanto_unit,
    'unit_po_reno17', v_po,
    'bonus_po_reno17', v_po_bonus,
    'bonus', v_bonus,
    'denda', v_denda,
    'total_bonus', v_tot_bonus,
    'total_denda', v_tot_denda,
    'total', round(v_gaji + (v_ins_hp + v_ins_iot) * v_persen / 100 + v_tot_bonus - v_tot_denda),
    'tiers', v_tiers
  );
end $$;

-- ---------------------------------------------------------------------
-- 5. INSENTIF HARI INI: bonus PO hari ini ikut aturan PO bulan itu (Desember: 50K/unit 11-22 Des)
-- ---------------------------------------------------------------------
create or replace function public.insentif_harian(p_store int, p_tanggal date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_area int;
  v_b date;
  v_persen numeric := 100;
  v_tier text;
  v_est jsonb;
  v_po numeric;
  v_po_unit bigint;
  r jsonb;
begin
  if not public.can_view_store(p_store) then raise exception 'Akses ditolak'; end if;
  select area_id into v_area from public.stores where id = p_store;
  v_b := public.bulan_kpi(v_area, p_tanggal);
  if v_b is null then return jsonb_build_object('ada_aturan', false); end if;
  begin
    v_est := public.estimasi_gaji(p_store, p_tanggal);
    v_persen := coalesce((v_est->>'persen_insentif')::numeric, 100);
    v_tier := v_est->>'tier';
  exception when others then null;
  end;
  select coalesce(sum(qty), 0) into v_po from public.po_reno17 where store_id = p_store and tanggal = p_tanggal;
  v_po_unit := public.po_bonus_per_unit(v_area, v_b, p_tanggal);

  with x as (
    select s.id, s.tipe, s.nama_produk, s.qty, s.harga, s.created_at, s.cara_bayar,
           public.insentif_unit(v_area, v_b, s.product_id, s.tipe, s.grup, s.harga) as per_unit,
           case when s.cara_bayar = 'Avanto' then public.avanto_unit(v_area, v_b, s.harga) else 0 end as avanto_per_unit
      from public.sales s
     where s.store_id = p_store and s.tanggal = p_tanggal
  )
  select jsonb_build_object(
    'ada_aturan', true,
    'versi', 2,
    'tier', v_tier,
    'persen_hp', v_persen,
    'persen_iot', v_persen,
    'total_hp', coalesce((select sum(qty * per_unit) from x where tipe = 'HP'), 0),
    'total_hp_tier', round(coalesce((select sum(qty * per_unit) from x where tipe = 'HP'), 0) * v_persen / 100),
    'total_iot_penuh', coalesce((select sum(qty * per_unit) from x where tipe = 'IOT'), 0),
    'total_iot', round(coalesce((select sum(qty * per_unit) from x where tipe = 'IOT'), 0) * v_persen / 100),
    'total_avanto', coalesce((select sum(qty * avanto_per_unit) from x), 0),
    'po_reno17_unit', v_po,
    'po_reno17_per_unit', v_po_unit,
    'total_po_reno17', v_po * v_po_unit,
    'rows', coalesce((select jsonb_agg(jsonb_build_object(
                'tipe', tipe, 'nama', nama_produk, 'qty', qty, 'per_unit', per_unit, 'insentif', qty * per_unit)
                order by tipe, created_at) from x), '[]'::jsonb),
    'avanto', coalesce((select jsonb_agg(jsonb_build_object(
                'tipe', tipe, 'nama', nama_produk, 'qty', qty, 'harga', harga, 'per_unit', avanto_per_unit,
                'insentif', qty * avanto_per_unit) order by created_at) from x where cara_bayar = 'Avanto'), '[]'::jsonb)
  ) into r;
  return r;
end $$;

-- ---------------------------------------------------------------------
-- 6. KARTU TARGET WEEKLY: unit / target per minggu + tier bonus weekly
-- ---------------------------------------------------------------------
create or replace function public.target_weekly(p_store int, p_tanggal date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_area int;
  v_awal date := date_trunc('month', p_tanggal)::date;
  v_b date;
  v_w int;
  v_d1 date; v_d2 date;
  v_unit numeric; v_target numeric; v_tier bigint;
  v_minggu jsonb := '[]'::jsonb;
  v_ini int;
begin
  if not public.can_view_store(p_store) then raise exception 'Akses ditolak'; end if;
  select area_id into v_area from public.stores where id = p_store;
  v_b := public.bulan_kpi(v_area, p_tanggal);
  v_ini := least(4, (extract(day from p_tanggal)::int - 1) / 7 + 1);
  for v_w in 1..4 loop
    v_d1 := public.minggu_awal(v_awal, v_w);
    v_d2 := public.minggu_akhir(v_awal, v_w);
    v_unit := case when v_d1 > p_tanggal then 0 else public.unit_at(p_store, v_d1, least(v_d2, p_tanggal)) end;
    v_target := (select st.nilai from public.store_targets st
                  where st.store_id = p_store and st.bulan = v_awal and st.jenis = 'minggu_' || v_w and st.nilai > 0);
    v_tier := case when v_b is null then 0 else public.bonus_mingguan(v_area, v_b, v_unit) end;
    v_minggu := v_minggu || jsonb_build_array(jsonb_build_object(
      'minggu', v_w, 'dari', v_d1, 'sampai', v_d2, 'unit', v_unit, 'target', v_target,
      'tercapai', v_target is not null and v_unit >= v_target,
      'bonus_tier', v_tier,
      'bonus', case when v_target is not null and v_unit >= v_target then v_tier else 0 end));
  end loop;
  return jsonb_build_object(
    'minggu_ini', v_ini,
    'tanggal', p_tanggal,
    'minggu', v_minggu,
    'tiers', coalesce((select jsonb_agg(jsonb_build_object('min', batas_min, 'max', batas_max, 'nilai', nilai) order by batas_min)
                         from public.kpi_aturan
                        where area_id = v_area and bulan = v_b and jenis = 'bonus' and metrik = 'unit_mingguan'), '[]'::jsonb));
end $$;
grant execute on function public.target_weekly(int, date) to authenticated;

-- ---------------------------------------------------------------------
-- 7. CEK HASIL: jumlah aturan Desember per area (harus 17 bonus + 3 denda)
-- ---------------------------------------------------------------------
select a.nama as area,
       count(*) filter (where k.jenis = 'bonus') as bonus,
       count(*) filter (where k.jenis = 'denda') as denda,
       string_agg(k.nama, ' | ' order by k.urutan) filter (where k.jenis = 'denda') as daftar_denda
  from public.areas a
  left join public.kpi_aturan k on k.area_id = a.id and k.bulan = date '2026-12-01'
 group by a.id, a.nama order by a.id;
