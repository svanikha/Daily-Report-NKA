-- Daily Report NKA - Tahap 2o: KPI sesuai tabel, insentif Avanto, estimasi pencapaian
-- Jalankan SETELAH tahap2n.sql.
--
-- Perubahan aturan:
--   1. Unit & value "all type" = HP + IoT seharga >= Rp2 juta. Dipakai untuk tier, potongan gaji,
--      dan bonus berdasarkan unit HP.
--   2. Semua tier dengan value < 70 juta: gaji pokok = 50% UMR.
--   3. Insentif HP + IoT sama-sama dikali persen tier KPI (sebelumnya IoT selalu 100%).
--   4. Insentif tambahan Avanto per unit (HP & IoT) yang dibayar dengan Avanto:
--      < 2 jt Rp15.000 · 2-5 jt Rp20.000 · >= 5 jt Rp25.000. Dibayar 100% (tidak kena persen tier).
--   5. capaian_bulan_toko: capaian bulan berjalan per toko (untuk estimasi di beranda atasan).

-- ---------------------------------------------------------------------
-- 1. KODE INSENTIF AVANTO
-- ---------------------------------------------------------------------
alter table public.insentif_lain drop constraint if exists insentif_lain_kode_check;
alter table public.insentif_lain add constraint insentif_lain_kode_check
  check (kode in ('hp_lt2', 'hp_2to3', 'hp_gt3', 'hp_reno', 'hp_find', 'iot_lain',
                  'avanto_lt2', 'avanto_2to5', 'avanto_ge5'));

insert into public.insentif_lain (area_id, bulan, kode, nilai)
select g.area_id, g.bulan, v.kode, v.nilai
  from public.gaji_area g
  cross join (values ('avanto_lt2', 15000), ('avanto_2to5', 20000), ('avanto_ge5', 25000)) as v(kode, nilai)
on conflict do nothing;

-- Insentif Avanto per unit sesuai harga
create or replace function public.avanto_unit(p_area int, p_bulan date, p_harga bigint) returns bigint
language sql stable security definer set search_path = public as $$
  select coalesce(
    (select nilai from public.insentif_lain where area_id = p_area and bulan = p_bulan and kode =
       case when p_harga < 2000000 then 'avanto_lt2' when p_harga < 5000000 then 'avanto_2to5' else 'avanto_ge5' end),
    case when p_harga < 2000000 then 15000 when p_harga < 5000000 then 20000 else 25000 end)
$$;

-- ---------------------------------------------------------------------
-- 2. GAJI POKOK 50% UMR UNTUK SEMUA TIER VALUE < 70 JUTA
-- ---------------------------------------------------------------------
update public.kpi_tier
   set gaji_persen_umr = 50
 where value_min is null and value_max is not null and value_max <= 70000000;

-- ---------------------------------------------------------------------
-- 3. ESTIMASI GAJI (aturan baru)
-- ---------------------------------------------------------------------
create or replace function public.estimasi_gaji(p_store int, p_tanggal date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_area int;
  v_awal date := date_trunc('month', p_tanggal)::date;
  v_b date;
  v_umr bigint;
  v_unit numeric; v_value numeric; v_unit_hp numeric; v_value_hp numeric; v_iot_2jt numeric;
  v_fokus numeric; v_a7reno numeric; v_iot numeric;
  v_ins_hp numeric; v_ins_iot numeric;
  v_avanto numeric; v_avanto_unit numeric;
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
         coalesce(sum(s.qty) filter (where p.fokus is not null), 0),
         coalesce(sum(s.qty) filter (where p.fokus = 'A7 Pro' or s.grup = 'Reno Series'), 0),
         coalesce(sum(s.qty) filter (where s.tipe = 'IOT'), 0),
         coalesce(sum(s.qty * public.insentif_unit(v_area, v_b, s.product_id, s.tipe, s.grup, s.harga)) filter (where s.tipe = 'HP'), 0),
         coalesce(sum(s.qty * public.insentif_unit(v_area, v_b, s.product_id, s.tipe, s.grup, s.harga)) filter (where s.tipe = 'IOT'), 0),
         coalesce(sum(s.qty * public.avanto_unit(v_area, v_b, s.harga)) filter (where s.cara_bayar = 'Avanto'), 0),
         coalesce(sum(s.qty) filter (where s.cara_bayar = 'Avanto'), 0)
    into v_unit, v_value, v_unit_hp, v_value_hp, v_iot_2jt, v_fokus, v_a7reno, v_iot,
         v_ins_hp, v_ins_iot, v_avanto, v_avanto_unit
    from public.sales s left join public.products p on p.id = s.product_id
   where s.store_id = p_store and s.tanggal between v_awal and p_tanggal;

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
    v_m := case a.metrik
      when 'unit_hp' then v_unit
      when 'value_hp' then v_value
      when 'unit_fokus' then v_fokus
      when 'unit_a7_reno' then v_a7reno
      when 'unit_iot' then v_iot
      when 'unit_produk' then coalesce((select sum(x.qty) from public.sales x
                                          where x.store_id = p_store and x.tanggal between v_awal and p_tanggal
                                            and x.nama_produk ilike '%' || coalesce(a.filter, '') || '%'), 0)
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

  select coalesce(sum((e ->> 'jumlah')::numeric), 0) into v_tot_bonus from jsonb_array_elements(v_bonus) e;
  select coalesce(sum((e ->> 'jumlah')::numeric), 0) into v_tot_denda from jsonb_array_elements(v_denda) e;

  select coalesce(jsonb_agg(jsonb_build_object('nama', nama, 'value_min', value_min, 'value_max', value_max,
                                               'unit_min', unit_min, 'persen', persen_insentif, 'gaji_persen_umr', gaji_persen_umr)
                            order by urutan, id), '[]'::jsonb)
    into v_tiers from public.kpi_tier where area_id = v_area and bulan = v_b;

  return jsonb_build_object(
    'ada_aturan', true,
    'versi', 2,
    'bulan_aturan', v_b,
    'area', (select nama from public.areas where id = v_area),
    'umr', v_umr,
    'unit_hp', v_unit, 'value_hp', v_value,
    'unit_hp_saja', v_unit_hp, 'value_hp_saja', v_value_hp, 'unit_iot_2jt', v_iot_2jt,
    'unit_fokus', v_fokus, 'unit_a7_reno', v_a7reno, 'unit_iot', v_iot,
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
    'bonus', v_bonus,
    'denda', v_denda,
    'total_bonus', v_tot_bonus,
    'total_denda', v_tot_denda,
    'total', round(v_gaji + (v_ins_hp + v_ins_iot) * v_persen / 100 + v_tot_bonus - v_tot_denda),
    'tiers', v_tiers
  );
end $$;

-- ---------------------------------------------------------------------
-- 4. INSENTIF HARI INI (HP + IoT x persen tier, Avanto 100%)
-- ---------------------------------------------------------------------
create or replace function public.insentif_harian(p_store int, p_tanggal date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_area int;
  v_b date;
  v_persen numeric := 100;
  v_tier text;
  v_est jsonb;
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
-- 5. CAPAIAN BULAN BERJALAN PER TOKO (estimasi di beranda atasan)
-- ---------------------------------------------------------------------
create or replace function public.capaian_bulan_toko(p_tanggal date) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_object_agg(t.id::text, jsonb_build_object(
           'unit', coalesce(j.unit, 0), 'value', coalesce(j.value, 0), 'iot', coalesce(j.iot, 0),
           'fokus', coalesce(j.fokus, 0),
           'target', (select coalesce(jsonb_object_agg(jenis, nilai), '{}'::jsonb) from public.store_targets
                       where store_id = t.id and bulan = date_trunc('month', p_tanggal)::date))), '{}'::jsonb)
    from public.stores t
    left join lateral (
      select sum(x.qty) filter (where x.tipe = 'HP') as unit,
             sum(x.subtotal) filter (where x.tipe = 'HP') as value,
             sum(x.qty) filter (where x.tipe = 'IOT') as iot,
             sum(x.qty) filter (where p.fokus is not null) as fokus
        from public.sales x left join public.products p on p.id = x.product_id
       where x.store_id = t.id and x.tanggal between date_trunc('month', p_tanggal)::date and p_tanggal
    ) j on true
   where t.aktif and public.can_view_store(t.id)
$$;

grant execute on function public.avanto_unit(int, date, bigint) to authenticated;
grant execute on function public.capaian_bulan_toko(date) to authenticated;

select a.nama as area, t.nama as tier, t.value_max, t.gaji_persen_umr,
       (select count(*) from public.insentif_lain l where l.area_id = a.id and l.kode like 'avanto%') as kode_avanto
  from public.kpi_tier t join public.areas a on a.id = t.area_id
 where t.bulan = (select max(bulan) from public.kpi_tier where area_id = a.id)
 order by a.id, t.urutan;
