-- Daily Report NKA - Tahap 2p: PO Reno 17 Series
-- Jalankan SETELAH tahap2o.sql.
--
--   1. Produk Reno 17 Series masuk list produk (harga 0 = belum diisi; ubah di Kelola > Produk & harga).
--   2. Tabel po_reno17: PO per toko per tanggal, varian, warna, jumlah.
--      Warna: Wonder Blue & Cozy Brown untuk semua varian; Moonlight White khusus RENO 17 F 5G [8/256].
--   3. ringkasan_reno17(p_store, p_tanggal): PO & sell out Reno 17 (sell out = penjualan dengan nama
--      produk mengandung "Reno 17"), per varian/warna, per area, dan per toko.

-- ---------------------------------------------------------------------
-- 1. PRODUK
-- ---------------------------------------------------------------------
insert into public.products (tipe, nama, grup, harga, fokus, urutan) values
  ('HP', 'RENO 17 F 5G [8/128]', 'Reno Series', 0, null, 22),
  ('HP', 'RENO 17 F 5G [8/256]', 'Reno Series', 0, null, 23),
  ('HP', 'RENO 17 5G [8/256]', 'Reno Series', 0, null, 24),
  ('HP', 'RENO 17 5G [12/512]', 'Reno Series', 0, null, 25)
on conflict (tipe, nama) do nothing;

-- ---------------------------------------------------------------------
-- 2. TABEL PO
-- ---------------------------------------------------------------------
create table if not exists public.po_reno17 (
  id uuid primary key default gen_random_uuid(),
  store_id int not null references public.stores(id),
  diinput_oleh uuid references public.profiles(id) default public.my_profile_id(),
  tanggal date not null,
  varian text not null check (varian in ('RENO 17 F 5G [8/128]', 'RENO 17 F 5G [8/256]',
                                         'RENO 17 5G [8/256]', 'RENO 17 5G [12/512]')),
  warna text not null check (warna in ('Wonder Blue', 'Cozy Brown', 'Moonlight White')),
  qty int not null check (qty > 0),
  created_at timestamptz not null default now(),
  check (warna <> 'Moonlight White' or varian = 'RENO 17 F 5G [8/256]')
);
create index if not exists po_reno17_idx on public.po_reno17(store_id, tanggal);

alter table public.po_reno17 enable row level security;
drop policy if exists po_reno17_select on public.po_reno17;
create policy po_reno17_select on public.po_reno17 for select to authenticated using (public.can_view_store(store_id));
drop policy if exists po_reno17_insert on public.po_reno17;
create policy po_reno17_insert on public.po_reno17 for insert to authenticated
  with check (public.can_write_sales(store_id, tanggal));
drop policy if exists po_reno17_update on public.po_reno17;
create policy po_reno17_update on public.po_reno17 for update to authenticated
  using (public.can_write_sales(store_id, tanggal)) with check (public.can_write_sales(store_id, tanggal));
drop policy if exists po_reno17_delete on public.po_reno17;
create policy po_reno17_delete on public.po_reno17 for delete to authenticated
  using (public.can_write_sales(store_id, tanggal));
grant select, insert, update, delete on public.po_reno17 to authenticated;

-- Notifikasi aktivitas ke atasan saat PO baru masuk
create or replace function public.ev_po_reno17() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  begin
    perform public.catat_aktivitas(new.store_id, new.diinput_oleh, 'penjualan_hp', 'PO Reno 17',
      public.label_aktor(new.diinput_oleh, new.store_id) || ': PO ' || new.varian || ' ' || new.warna || ' x' || new.qty, new.tanggal, new.id);
  exception when others then null;
  end;
  return new;
end $$;
drop trigger if exists trg_ev_po_reno17 on public.po_reno17;
create trigger trg_ev_po_reno17 after insert on public.po_reno17
  for each row execute function public.ev_po_reno17();

-- ---------------------------------------------------------------------
-- 3. RINGKASAN
--    p_store null = semua toko di cakupan akun. Angka "bulan" = tgl 1 s.d. p_tanggal,
--    "total" = semua PO / sell out Reno 17 s.d. p_tanggal.
-- ---------------------------------------------------------------------
create or replace function public.ringkasan_reno17(p_store int, p_tanggal date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_awal date := date_trunc('month', p_tanggal)::date;
  r jsonb;
begin
  with toko as (
    select s.id, s.nama, s.area_id, a.nama as area
      from public.stores s join public.areas a on a.id = s.area_id
     where s.aktif and public.can_view_store(s.id) and (p_store is null or s.id = p_store)
  ), po as (
    select x.store_id, x.tanggal, x.varian, x.warna, x.qty
      from public.po_reno17 x where x.store_id in (select id from toko) and x.tanggal <= p_tanggal
  ), so as (
    select x.store_id, x.tanggal, upper(x.nama_produk) as varian, x.qty
      from public.sales x
     where x.store_id in (select id from toko) and x.tanggal <= p_tanggal and x.nama_produk ilike '%reno 17%'
  ), varian as (
    select v from (values ('RENO 17 F 5G [8/128]'), ('RENO 17 F 5G [8/256]'),
                          ('RENO 17 5G [8/256]'), ('RENO 17 5G [12/512]')) t(v)
    union select varian as v from so where varian not in ('RENO 17 F 5G [8/128]', 'RENO 17 F 5G [8/256]',
                                                     'RENO 17 5G [8/256]', 'RENO 17 5G [12/512]')
  )
  select jsonb_build_object(
    'po_hari', coalesce((select sum(qty) from po where tanggal = p_tanggal), 0),
    'po_bulan', coalesce((select sum(qty) from po where tanggal >= v_awal), 0),
    'po_total', coalesce((select sum(qty) from po), 0),
    'so_hari', coalesce((select sum(qty) from so where tanggal = p_tanggal), 0),
    'so_bulan', coalesce((select sum(qty) from so where tanggal >= v_awal), 0),
    'so_total', coalesce((select sum(qty) from so), 0),
    'per_varian', coalesce((select jsonb_agg(jsonb_build_object(
        'varian', vv.v,
        'po_bulan', coalesce((select sum(qty) from po where varian = vv.v and tanggal >= v_awal), 0),
        'po_total', coalesce((select sum(qty) from po where varian = vv.v), 0),
        'so_bulan', coalesce((select sum(qty) from so where varian = vv.v and tanggal >= v_awal), 0),
        'so_total', coalesce((select sum(qty) from so where varian = vv.v), 0),
        'warna', coalesce((select jsonb_agg(jsonb_build_object('warna', w.warna, 'po_bulan', w.b, 'po_total', w.t)
                                            order by w.warna desc)
                             from (select warna, sum(qty) filter (where tanggal >= v_awal) as b, sum(qty) as t
                                     from po where varian = vv.v group by warna) w), '[]'::jsonb))
        order by vv.v desc) from varian vv), '[]'::jsonb),
    'per_area', coalesce((select jsonb_agg(jsonb_build_object(
        'area', a.area,
        'po_bulan', coalesce((select sum(qty) from po join toko t on t.id = po.store_id where t.area_id = a.area_id and po.tanggal >= v_awal), 0),
        'po_total', coalesce((select sum(qty) from po join toko t on t.id = po.store_id where t.area_id = a.area_id), 0),
        'so_bulan', coalesce((select sum(qty) from so join toko t on t.id = so.store_id where t.area_id = a.area_id and so.tanggal >= v_awal), 0),
        'so_total', coalesce((select sum(qty) from so join toko t on t.id = so.store_id where t.area_id = a.area_id), 0))
        order by a.area_id) from (select distinct area_id, area from toko) a), '[]'::jsonb),
    'per_toko', coalesce((select jsonb_agg(jsonb_build_object(
        'store_id', t.id, 'toko', t.nama, 'area', t.area,
        'po_bulan', coalesce((select sum(qty) from po where store_id = t.id and tanggal >= v_awal), 0),
        'po_total', coalesce((select sum(qty) from po where store_id = t.id), 0),
        'so_bulan', coalesce((select sum(qty) from so where store_id = t.id and tanggal >= v_awal), 0),
        'so_total', coalesce((select sum(qty) from so where store_id = t.id), 0))
        order by t.area_id, t.nama) from toko t), '[]'::jsonb)
  ) into r;
  return r;
end $$;
grant execute on function public.ringkasan_reno17(int, date) to authenticated;

select nama, harga from public.products where nama ilike 'reno 17%' order by urutan;
