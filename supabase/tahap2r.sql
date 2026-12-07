-- Daily Report NKA - Tahap 2r:
--   1. Produk IoT baru Watch 5 Series (insentif 0 dulu) + jadi tipe fokus "Watch 5" (target & kotak fokus sendiri)
--   2. Bonus "unit fokus" KPI tetap hanya menghitung HP fokus (A7 Pro / Reno 16), Watch 5 tidak ikut
--   3. Pengumuman beranda bisa ditambah / diubah / dihapus oleh MT & PIC NKA
--   4. MT & PIC NKA bisa menambah dan menghapus akun TL & Trainer
-- Jalankan sekali di Supabase SQL Editor (aman dijalankan ulang). Butuh tahap2q.sql sudah dijalankan.

-- ---------------------------------------------------------------------
-- 1a. TIPE FOKUS "Watch 5" (produk & target toko)
-- ---------------------------------------------------------------------
do $$
declare c record;
begin
  for c in select conname from pg_constraint
            where conrelid = 'public.products'::regclass and contype = 'c'
              and pg_get_constraintdef(oid) ilike '%fokus%' loop
    execute format('alter table public.products drop constraint %I', c.conname);
  end loop;
  for c in select conname from pg_constraint
            where conrelid = 'public.store_targets'::regclass and contype = 'c'
              and pg_get_constraintdef(oid) ilike '%jenis%' loop
    execute format('alter table public.store_targets drop constraint %I', c.conname);
  end loop;
end $$;
alter table public.products add constraint products_fokus_check
  check (fokus in ('A7 Pro', 'Reno 16', 'Watch 5'));
alter table public.store_targets add constraint store_targets_jenis_check
  check (jenis in ('unit', 'value', 'fokus_a7pro', 'fokus_reno16', 'fokus_watch5', 'iot'));

-- ---------------------------------------------------------------------
-- 1b. PRODUK WATCH 5 SERIES (IoT, insentif 0 dulu karena menyusul)
-- ---------------------------------------------------------------------
insert into public.products (tipe, nama, grup, harga, fokus, urutan) values
  ('IOT', 'Watch 5 Cool Black', 'Watch', 2399000, 'Watch 5', 106),
  ('IOT', 'Watch 5 Mint Green', 'Watch', 2399000, 'Watch 5', 106),
  ('IOT', 'Watch 5 Twinkle Purple', 'Watch', 2499000, 'Watch 5', 107)
on conflict (tipe, nama) do update set fokus = 'Watch 5', harga = excluded.harga, aktif = true;

insert into public.insentif_produk (area_id, bulan, product_id, nilai)
select g.area_id, g.bulan, p.id, 0
  from public.gaji_area g
  cross join public.products p
 where p.fokus = 'Watch 5'
   and g.bulan >= coalesce(public.bulan_kpi(g.area_id, current_date), date_trunc('month', current_date)::date)
on conflict do nothing;

-- ---------------------------------------------------------------------
-- 1c. RINGKASAN SELL OUT + fokus Watch 5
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
      'fokus_a7pro', coalesce((select sum(qty) from h where fokus = 'A7 Pro'), 0),
      'fokus_reno16', coalesce((select sum(qty) from h where fokus = 'Reno 16'), 0),
      'fokus_watch5', coalesce((select sum(qty) from h where fokus = 'Watch 5'), 0),
      'iot', coalesce((select sum(qty) from h where tipe = 'IOT'), 0),
      'iot_value', coalesce((select sum(subtotal) from h where tipe = 'IOT'), 0)),
    'bulan', jsonb_build_object(
      'unit', coalesce((select sum(qty) from s where tipe = 'HP'), 0),
      'value', coalesce((select sum(subtotal) from s where tipe = 'HP'), 0),
      'fokus_a7pro', coalesce((select sum(qty) from s where fokus = 'A7 Pro'), 0),
      'fokus_reno16', coalesce((select sum(qty) from s where fokus = 'Reno 16'), 0),
      'fokus_watch5', coalesce((select sum(qty) from s where fokus = 'Watch 5'), 0),
      'iot', coalesce((select sum(qty) from s where tipe = 'IOT'), 0),
      'iot_value', coalesce((select sum(subtotal) from s where tipe = 'IOT'), 0)),
    'target', (select coalesce(jsonb_object_agg(jenis, total), '{}'::jsonb) from (
                 select jenis, sum(nilai) as total from public.store_targets
                  where store_id in (select id from toko) and bulan = v_bulan group by jenis) t)
  ) into r;
  return r;
end $$;

-- ---------------------------------------------------------------------
-- 2. ESTIMASI GAJI: "unit fokus" hanya HP fokus (A7 Pro / Reno 16)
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
         -- TODO(human): tentukan produk fokus mana yang dihitung di bonus KPI "unit fokus".
         -- Sekarang: hanya HP fokus. Tambahkan 'Watch 5' di daftar bila jam Watch 5 ikut dihitung.
         coalesce(sum(s.qty) filter (where p.fokus in ('A7 Pro', 'Reno 16')), 0),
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

-- Capaian per toko (beranda atasan): fokus = HP fokus saja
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
             sum(x.qty) filter (where p.fokus in ('A7 Pro', 'Reno 16')) as fokus
        from public.sales x left join public.products p on p.id = x.product_id
       where x.store_id = t.id and x.tanggal between date_trunc('month', p_tanggal)::date and p_tanggal
    ) j on true
   where t.aktif and public.can_view_store(t.id)
$$;

-- ---------------------------------------------------------------------
-- 3. PENGUMUMAN: MT & PIC NKA (role pic) bisa tambah / ubah / hapus
-- ---------------------------------------------------------------------
drop policy if exists pengumuman_pic_tulis on public.pengumuman;
create policy pengumuman_pic_tulis on public.pengumuman for all to authenticated
  using (public.is_pic()) with check (public.is_pic());

-- ---------------------------------------------------------------------
-- 4. AKUN TL & TRAINER: MT & PIC NKA bisa tambah, ubah, hapus
--    Akun baru membuat password sendiri saat login pertama (pilih nama di layar login).
-- ---------------------------------------------------------------------
create or replace function public.simpan_atasan(p_id uuid, p_nama text, p_role text, p_area int) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v public.profiles;
  v_id uuid;
begin
  if not public.is_pic() then raise exception 'Hanya MT & PIC NKA yang bisa mengatur akun TL / Trainer'; end if;
  if coalesce(trim(p_nama), '') = '' then raise exception 'Nama wajib diisi'; end if;
  if p_role not in ('tl', 'trainer') then raise exception 'Peran harus TL atau Trainer'; end if;
  if not exists (select 1 from public.areas where id = p_area) then raise exception 'Area tidak ditemukan'; end if;
  if p_id is null then
    insert into public.profiles (nama, role, area_id, email)
    values (trim(p_nama), p_role, p_area,
            p_role || to_char(now(), 'YYMMDDHH24MISS') || substr(md5(random()::text), 1, 4) || '@dailyreportnka.app')
    returning id into v_id;
    return v_id;
  end if;
  select * into v from public.profiles where id = p_id;
  if v.id is null or v.role not in ('tl', 'trainer') then raise exception 'Akun TL / Trainer tidak ditemukan'; end if;
  update public.profiles set nama = trim(p_nama), role = p_role, area_id = p_area, aktif = true where id = p_id;
  return p_id;
end $$;

-- Hapus: akun dinonaktifkan dan login dihapus. Riwayat aktivitas tetap tersimpan.
create or replace function public.hapus_atasan(p_id uuid) returns void
language plpgsql security definer set search_path = public, auth as $$
declare v public.profiles;
begin
  if not public.is_pic() then raise exception 'Hanya MT & PIC NKA yang bisa menghapus akun TL / Trainer'; end if;
  select * into v from public.profiles where id = p_id;
  if v.id is null or v.role not in ('tl', 'trainer') then raise exception 'Akun TL / Trainer tidak ditemukan'; end if;
  if v.auth_uid is not null then delete from auth.users where id = v.auth_uid; end if;
  update public.profiles set aktif = false, auth_uid = null, fcm_token = null where id = p_id;
end $$;

grant execute on function public.simpan_atasan(uuid, text, text, int) to authenticated;
grant execute on function public.hapus_atasan(uuid) to authenticated;

select nama, harga, fokus, aktif from public.products where fokus = 'Watch 5' order by nama;
