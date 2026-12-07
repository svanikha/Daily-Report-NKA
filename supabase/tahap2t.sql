-- =====================================================================
-- Daily Report NKA - Tahap 2t:
--   1. Tipe fokus diatur MT & PIC NKA (tabel tipe_fokus, berlaku semua area).
--      Fokus sekarang: Reno 17 Series (HP) & Watch 5 (IoT). A7 Pro & Reno 16 bukan fokus lagi.
--   2. Penjualan Reno 17 Series: jenis Pick up / Reguler.
--   3. Stok toko otomatis berkurang saat ada penjualan (bertambah lagi bila penjualan dihapus).
-- Jalankan SETELAH tahap2r.sql. Aman dijalankan ulang.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1a. TABEL TIPE FOKUS
-- ---------------------------------------------------------------------
create table if not exists public.tipe_fokus (
  id serial primary key,
  nama text not null unique,
  tipe text not null check (tipe in ('HP', 'IOT')),
  urutan int not null default 0,
  aktif boolean not null default true,
  created_at timestamptz not null default now()
);
alter table public.tipe_fokus enable row level security;
drop policy if exists tipe_fokus_baca on public.tipe_fokus;
create policy tipe_fokus_baca on public.tipe_fokus for select to authenticated using (true);
drop policy if exists tipe_fokus_pic on public.tipe_fokus;
create policy tipe_fokus_pic on public.tipe_fokus for all to authenticated
  using (public.is_pic()) with check (public.is_pic());

insert into public.tipe_fokus (nama, tipe, urutan) values
  ('Reno 17', 'HP', 1),
  ('Watch 5', 'IOT', 2)
on conflict (nama) do nothing;

-- ---------------------------------------------------------------------
-- 1b. PRODUK: fokus mengacu ke tipe_fokus. A7 Pro & Reno 16 dilepas, Reno 17 Series jadi fokus.
-- ---------------------------------------------------------------------
do $$
declare c record;
begin
  for c in select conname from pg_constraint
            where conrelid = 'public.products'::regclass and contype in ('c', 'f')
              and pg_get_constraintdef(oid) ilike '%fokus%' loop
    execute format('alter table public.products drop constraint %I', c.conname);
  end loop;
end $$;

update public.products set fokus = null where fokus is not null and fokus not in (select nama from public.tipe_fokus);
update public.products set fokus = 'Reno 17' where tipe = 'HP' and nama ilike 'RENO 17%';

alter table public.products add constraint products_fokus_fkey
  foreign key (fokus) references public.tipe_fokus(nama) on update cascade on delete set null;

-- Hanya MT & PIC NKA yang boleh mengubah tipe fokus produk (Trainer tetap bisa ubah harga dll.)
create or replace function public.jaga_fokus_produk() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or public.is_pic() then return new; end if;
  if tg_op = 'INSERT' then
    new.fokus := null;
  elsif new.fokus is distinct from old.fokus then
    new.fokus := old.fokus;
  end if;
  return new;
end $$;
drop trigger if exists trg_jaga_fokus_produk on public.products;
create trigger trg_jaga_fokus_produk before insert or update on public.products
  for each row execute function public.jaga_fokus_produk();

-- ---------------------------------------------------------------------
-- 1c. TARGET TOKO: target fokus memakai jenis 'fokus:<id tipe_fokus>'
-- ---------------------------------------------------------------------
do $$
declare c record;
begin
  for c in select conname from pg_constraint
            where conrelid = 'public.store_targets'::regclass and contype = 'c'
              and pg_get_constraintdef(oid) ilike '%jenis%' loop
    execute format('alter table public.store_targets drop constraint %I', c.conname);
  end loop;
end $$;
alter table public.store_targets add constraint store_targets_jenis_check
  check (jenis in ('unit', 'value', 'iot', 'fokus_a7pro', 'fokus_reno16', 'fokus_watch5') or jenis ~ '^fokus:[0-9]+$');

-- Target Watch 5 lama (fokus_watch5) dipindah ke jenis baru
insert into public.store_targets (store_id, bulan, jenis, nilai)
select t.store_id, t.bulan, 'fokus:' || f.id, t.nilai
  from public.store_targets t join public.tipe_fokus f on f.nama = 'Watch 5'
 where t.jenis = 'fokus_watch5'
on conflict do nothing;

-- Jumlah terjual per tipe fokus aktif: {"fokus:1": 3, "fokus:2": 0}
create or replace function public.fokus_hitung(p_stores int[], p_dari date, p_sampai date) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_object_agg('fokus:' || f.id, coalesce(x.q, 0)), '{}'::jsonb)
    from public.tipe_fokus f
    left join lateral (
      select sum(s.qty) as q
        from public.sales s join public.products p on p.id = s.product_id
       where s.store_id = any(p_stores) and s.tanggal between p_dari and p_sampai and p.fokus = f.nama
    ) x on true
   where f.aktif
$$;
revoke execute on function public.fokus_hitung(int[], date, date) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- 1d. RINGKASAN SELL OUT (beranda): kotak fokus mengikuti tipe_fokus
-- ---------------------------------------------------------------------
create or replace function public.ringkasan_sellout(p_store int, p_tanggal date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_bulan date := date_trunc('month', p_tanggal)::date;
  r jsonb;
begin
  with toko as (
    select id from public.stores
     where aktif and public.can_view_store(id) and (p_store is null or id = p_store)
  ), s as (
    select x.tanggal, x.tipe, x.qty, x.subtotal, p.fokus
      from public.sales x left join public.products p on p.id = x.product_id
     where x.store_id in (select id from toko) and x.tanggal between v_bulan and p_tanggal
  ), h as (select * from s where tanggal = p_tanggal)
  select jsonb_build_object(
    'hari', jsonb_build_object(
      'unit', coalesce((select sum(qty) from h where tipe = 'HP'), 0),
      'value', coalesce((select sum(subtotal) from h where tipe = 'HP'), 0),
      'iot', coalesce((select sum(qty) from h where tipe = 'IOT'), 0),
      'iot_value', coalesce((select sum(subtotal) from h where tipe = 'IOT'), 0))
      || public.fokus_hitung(array(select id from toko), p_tanggal, p_tanggal),
    'bulan', jsonb_build_object(
      'unit', coalesce((select sum(qty) from s where tipe = 'HP'), 0),
      'value', coalesce((select sum(subtotal) from s where tipe = 'HP'), 0),
      'iot', coalesce((select sum(qty) from s where tipe = 'IOT'), 0),
      'iot_value', coalesce((select sum(subtotal) from s where tipe = 'IOT'), 0))
      || public.fokus_hitung(array(select id from toko), v_bulan, p_tanggal),
    'target', (select coalesce(jsonb_object_agg(jenis, total), '{}'::jsonb) from (
                 select jenis, sum(nilai) as total from public.store_targets
                  where store_id in (select id from toko) and bulan = v_bulan group by jenis) t)
  ) into r;
  return r;
end $$;

-- ---------------------------------------------------------------------
-- 1e. REKAP TOKO (laporan harian PC): pencapaian fokus mengikuti tipe_fokus, + jenis Pick up/Reguler
-- ---------------------------------------------------------------------
create or replace function public.rekap_toko(p_store int, p_tanggal date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_bulan date := date_trunc('month', p_tanggal)::date;
  v_akhir date := (date_trunc('month', p_tanggal) + interval '1 month - 1 day')::date;
  v_pc uuid;
  v_area int;
  r jsonb;
begin
  if not public.can_view_store(p_store) then raise exception 'Akses ditolak'; end if;
  select area_id into v_area from public.stores where id = p_store;
  select id into v_pc from public.profiles where store_id = p_store and role = 'pc' and aktif order by created_at limit 1;

  with s as (
    select x.*, p.fokus, public.segmen_harga(x.harga) as segmen
      from public.sales x left join public.products p on p.id = x.product_id
     where x.store_id = p_store and x.tanggal between v_bulan and p_tanggal
  ), h as (select * from s where tanggal = p_tanggal),
  k as (
    select c.* from public.competitor_sales c where c.store_id = p_store and c.tanggal between v_bulan and p_tanggal
  ),
  kd as (
    select d.*, b.nama as brand, b.urutan
      from public.competitor_sales_detail d join public.competitor_brands b on b.id = d.brand_id
     where d.store_id = p_store and d.tanggal = p_tanggal
  )
  select jsonb_build_object(
    'store_id', p_store,
    'toko', (select nama from public.stores where id = p_store),
    'area', (select nama from public.areas where id = v_area),
    'pc_id', v_pc,
    'pc', (select nama from public.profiles where id = v_pc),
    'tl', (select string_agg(nama, ', ' order by nama) from public.profiles where role = 'tl' and aktif and area_id = v_area),
    'libur', (select status from public.pc_day_status where pc_id = v_pc and tanggal = p_tanggal),
    'offday_sisa', (select count(*) from public.pc_day_status where pc_id = v_pc and tanggal >= p_tanggal and tanggal <= v_akhir),
    'hari_akhir', extract(day from v_akhir)::int,
    'hari', jsonb_build_object(
      'unit', coalesce((select sum(qty) from h where tipe = 'HP'), 0),
      'value', coalesce((select sum(subtotal) from h where tipe = 'HP'), 0),
      'iot', coalesce((select sum(qty) from h where tipe = 'IOT'), 0),
      'iot_value', coalesce((select sum(subtotal) from h where tipe = 'IOT'), 0),
      'kompetitor', coalesce((select sum(unit) from k where tanggal = p_tanggal), 0))
      || public.fokus_hitung(array[p_store], p_tanggal, p_tanggal),
    'bulan', jsonb_build_object(
      'unit', coalesce((select sum(qty) from s where tipe = 'HP'), 0),
      'value', coalesce((select sum(subtotal) from s where tipe = 'HP'), 0),
      'iot', coalesce((select sum(qty) from s where tipe = 'IOT'), 0),
      'iot_value', coalesce((select sum(subtotal) from s where tipe = 'IOT'), 0),
      'kompetitor', coalesce((select sum(unit) from k), 0),
      'unit_hari_kompetitor', coalesce((select sum(qty) from s where tipe = 'HP'
                                         and tanggal in (select distinct tanggal from k)), 0))
      || public.fokus_hitung(array[p_store], v_bulan, p_tanggal),
    'target', (select coalesce(jsonb_object_agg(jenis, nilai), '{}'::jsonb)
                 from public.store_targets where store_id = p_store and bulan = v_bulan),
    'penjualan', (select coalesce(jsonb_agg(jsonb_build_object(
                      'nama', nama_produk, 'tipe', tipe, 'qty', qty, 'subtotal', subtotal,
                      'metode', metode, 'cara_bayar', cara_bayar, 'jenis_penjualan', jenis_penjualan) order by created_at), '[]'::jsonb) from h),
    'nihil_penjualan', exists (select 1 from public.checkins where store_id = p_store and tanggal = p_tanggal and modul = 'penjualan'),
    'kompetitor', (select coalesce(jsonb_agg(jsonb_build_object('brand', b.nama, 'unit', c.unit)
                                             order by c.unit desc, b.urutan), '[]'::jsonb)
                     from public.competitor_sales c join public.competitor_brands b on b.id = c.brand_id
                    where c.store_id = p_store and c.tanggal = p_tanggal and c.unit > 0),
    'kompetitor_terisi', exists (select 1 from public.competitor_sales where store_id = p_store and tanggal = p_tanggal),
    -- MS Allbrand per segmen hari ini: OPPO (dari harga jual) dan rincian kompetitor
    'ms_oppo', jsonb_build_object(
      'lt3', coalesce((select sum(qty) from h where tipe = 'HP' and segmen = 'lt3'), 0),
      '3to6', coalesce((select sum(qty) from h where tipe = 'HP' and segmen = '3to6'), 0),
      'gt6', coalesce((select sum(qty) from h where tipe = 'HP' and segmen = 'gt6'), 0)),
    'ms_detail', (select coalesce(jsonb_agg(jsonb_build_object('brand', brand, 'segmen', segmen, 'tipe', tipe, 'unit', unit)
                                            order by urutan, segmen, unit desc), '[]'::jsonb) from kd),
    'cash_unit', coalesce((select sum(qty) from h where tipe = 'HP' and metode = 'Cash'), 0),
    'kredit_unit', coalesce((select sum(qty) from h where tipe = 'HP' and metode = 'Kredit'), 0),
    'kredit_top', (select cara_bayar from h where metode = 'Kredit' group by cara_bayar order by sum(qty) desc limit 1),
    'stok_waktu', (select min(waktu_input) from public.stock_daily where store_id = p_store and tanggal = p_tanggal),
    'stok_kosong_fokus', (select coalesce(jsonb_agg(p.nama order by p.urutan), '[]'::jsonb)
                            from public.products p
                            left join public.stock_daily sd on sd.product_id = p.id and sd.store_id = p_store and sd.tanggal = p_tanggal
                           where p.fokus is not null and p.aktif and coalesce(sd.qty, 0) = 0),
    'display', (select coalesce(jsonb_agg(jsonb_build_object('nama', i.nama, 'ok', coalesce(d.ok, false)) order by i.urutan), '[]'::jsonb)
                  from public.checklist_items i
                  left join public.display_checks d on d.item_id = i.id and d.store_id = p_store and d.tanggal = p_tanggal
                 where i.aktif),
    'display_terisi', exists (select 1 from public.display_reports where store_id = p_store and tanggal = p_tanggal),
    'display_foto', (select count(*) from public.photos ph join public.display_reports dr on dr.id = ph.ref_id
                      where dr.store_id = p_store and dr.tanggal = p_tanggal),
    'istirahat', (select to_jsonb(b) from public.breaks b where b.store_id = p_store and b.tanggal = p_tanggal limit 1),
    'laporan', (select to_jsonb(x) from public.daily_reports x where x.store_id = p_store and x.tanggal = p_tanggal),
    'kurang', to_jsonb(public.laporan_kurang(p_store, p_tanggal))
  ) into r;
  return r;
end $$;

-- ---------------------------------------------------------------------
-- 1f. ESTIMASI GAJI: "unit fokus" KPI = penjualan HP yang bertipe fokus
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
  v_po numeric := 0; v_po_bonus numeric := 0;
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
         coalesce(sum(s.qty) filter (where p.fokus is not null and s.tipe = 'HP'), 0),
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

  -- Bonus PO Reno 17 Series: per unit PO bulan berjalan, dibayar 100%
  select coalesce(sum(qty), 0) into v_po from public.po_reno17
   where store_id = p_store and tanggal between v_awal and p_tanggal;
  if v_po > 0 then
    v_po_bonus := v_po * public.bonus_po_reno17(v_area, v_b);
    v_bonus := v_bonus || jsonb_build_array(jsonb_build_object(
      'nama', 'Bonus PO Reno 17 Series (' || v_po || ' unit)', 'grup', 'po_reno17', 'capai', v_po, 'jumlah', v_po_bonus));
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

-- Capaian per toko (beranda atasan): fokus = HP fokus, target_fokus = jumlah target fokus HP
create or replace function public.capaian_bulan_toko(p_tanggal date) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_object_agg(t.id::text, jsonb_build_object(
           'unit', coalesce(j.unit, 0), 'value', coalesce(j.value, 0), 'iot', coalesce(j.iot, 0),
           'fokus', coalesce(j.fokus, 0),
           'target_fokus', (select coalesce(sum(st.nilai), 0) from public.store_targets st
                              join public.tipe_fokus f on st.jenis = 'fokus:' || f.id and f.tipe = 'HP' and f.aktif
                             where st.store_id = t.id and st.bulan = date_trunc('month', p_tanggal)::date),
           'target', (select coalesce(jsonb_object_agg(jenis, nilai), '{}'::jsonb) from public.store_targets
                       where store_id = t.id and bulan = date_trunc('month', p_tanggal)::date))), '{}'::jsonb)
    from public.stores t
    left join lateral (
      select sum(x.qty) filter (where x.tipe = 'HP') as unit,
             sum(x.subtotal) filter (where x.tipe = 'HP') as value,
             sum(x.qty) filter (where x.tipe = 'IOT') as iot,
             sum(x.qty) filter (where p.fokus is not null and x.tipe = 'HP') as fokus
        from public.sales x left join public.products p on p.id = x.product_id
       where x.store_id = t.id and x.tanggal between date_trunc('month', p_tanggal)::date and p_tanggal
    ) j on true
   where t.aktif and public.can_view_store(t.id)
$$;

-- ---------------------------------------------------------------------
-- 2. PENJUALAN RENO 17 SERIES: Pick up / Reguler
-- ---------------------------------------------------------------------
alter table public.sales add column if not exists jenis_penjualan text;
alter table public.sales drop constraint if exists sales_jenis_penjualan_check;
alter table public.sales add constraint sales_jenis_penjualan_check
  check (jenis_penjualan is null or jenis_penjualan in ('Pick up', 'Reguler'));

-- ---------------------------------------------------------------------
-- 3. STOK BERKURANG OTOMATIS SAAT TERJUAL
--    Stok toko di tanggal penjualan (bila PC sudah mengisi stok hari itu) dikurangi qty terjual.
--    Penjualan dihapus -> stok dikembalikan; penjualan diubah -> selisihnya disesuaikan.
--    Bila stok hari itu belum diisi, angka awal di layar Update stok sudah dikurangi penjualan
--    sejak stok terakhir (dihitung di aplikasi).
-- ---------------------------------------------------------------------
create or replace function public.stok_ikut_penjualan() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  -- Penanda agar perubahan stok otomatis tidak dicatat sebagai "Koreksi stok" di aktivitas
  perform set_config('nka.stok_otomatis', '1', true);
  if tg_op in ('DELETE', 'UPDATE') and old.product_id is not null then
    update public.stock_daily set qty = qty + old.qty
     where store_id = old.store_id and tanggal = old.tanggal and product_id = old.product_id;
  end if;
  if tg_op in ('INSERT', 'UPDATE') and new.product_id is not null then
    update public.stock_daily set qty = greatest(qty - new.qty, 0)
     where store_id = new.store_id and tanggal = new.tanggal and product_id = new.product_id;
  end if;
  perform set_config('nka.stok_otomatis', '', true);
  return null;
end $$;
drop trigger if exists trg_stok_ikut_penjualan on public.sales;
create trigger trg_stok_ikut_penjualan after insert or delete or update of product_id, qty, tanggal, store_id
  on public.sales for each row execute function public.stok_ikut_penjualan();

-- Aktivitas "Update/Koreksi stok" hanya untuk isian PC, bukan pengurangan otomatis
create or replace function public.ev_stok() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if coalesce(current_setting('nka.stok_otomatis', true), '') = '1' then
    return null;
  end if;
  if exists (select 1 from public.aktivitas where store_id = new.store_id and jenis = 'stok' and created_at = now()) then
    return null;
  end if;
  perform public.catat_aktivitas(new.store_id, new.diinput_oleh, 'stok',
    case when tg_op = 'INSERT' then 'Update stok' else 'Koreksi stok' end,
    public.label_aktor(new.diinput_oleh, new.store_id)
      || case when tg_op = 'INSERT' then ' update stok' else ' koreksi stok' end
      || ' pukul ' || public.jam_wib(now()) || ' WIB',
    new.tanggal, null);
  return null;
end $$;

select f.nama as tipe_fokus, f.tipe, count(p.id) as jumlah_produk
  from public.tipe_fokus f left join public.products p on p.fokus = f.nama and p.aktif
 group by f.id, f.nama, f.tipe order by f.urutan;
