-- SVASTHA OUTDOOR: shared database for website (Vercel) and Flutter admin.
-- Run this file in Supabase SQL Editor. Review the launch checklist before opening bookings.

create extension if not exists pgcrypto;

-- -----------------------------
-- Admin profiles and role checks
-- -----------------------------
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  email text,
  full_name text,
  role text not null default 'customer' check (role in ('customer','admin','super_admin')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.profiles p
    where p.id = auth.uid() and p.role in ('admin','super_admin')
  );
$$;

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  insert into public.profiles (id, email, full_name, role)
  values (new.id, new.email, coalesce(new.raw_user_meta_data->>'full_name',''), 'customer')
  on conflict (id) do update set email = excluded.email;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created_svastha on auth.users;
create trigger on_auth_user_created_svastha
  after insert on auth.users
  for each row execute procedure public.handle_new_user();

-- -----------------------------
-- Product catalog
-- stock_total = NULL means the owner has not entered inventory yet;
-- such orders are created with stock_review_required = true for manual review.
-- -----------------------------
create table if not exists public.products (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  category text,
  description text,
  price_per_day numeric(14,2) not null check (price_per_day >= 0),
  image_url text,
  has_size boolean not null default false,
  sizes jsonb not null default '[]'::jsonb check (jsonb_typeof(sizes) = 'array'),
  stock_total integer check (stock_total is null or stock_total >= 0),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint products_name_unique unique (name)
);

-- -----------------------------
-- Store settings
-- -----------------------------
create table if not exists public.store_settings (
  id integer primary key default 1 check (id = 1),
  qris_image_url text,
  qris_instructions text not null default 'DP minimal 50% dari total sewa.',
  qris_dp_percent integer not null default 50 check (qris_dp_percent between 1 and 100),
  whatsapp_number text not null default '6285835484908',
  updated_at timestamptz not null default now()
);
insert into public.store_settings (id) values (1) on conflict (id) do nothing;

-- -----------------------------
-- Orders and order line snapshots
-- -----------------------------
create table if not exists public.orders (
  id uuid primary key default gen_random_uuid(),
  order_code text not null unique default ('SO-' || to_char(now(),'YYMMDD') || '-' || upper(substr(gen_random_uuid()::text,1,6))),
  customer_name text not null,
  phone text not null,
  social_media text,
  pickup_location text not null,
  pickup_date date not null,
  pickup_time time not null,
  duration_days integer not null check (duration_days between 1 and 60),
  return_date date not null,
  address text not null,
  total_amount numeric(14,2) not null check (total_amount >= 0),
  payment_amount numeric(14,2) not null check (payment_amount >= 0),
  amount_paid numeric(14,2) not null default 0 check (amount_paid >= 0 and amount_paid <= total_amount),
  payment_method text not null check (payment_method in ('qris','cash')),
  payment_status text not null default 'waiting_proof' check (payment_status in ('waiting_proof','pending_verification','partially_paid','paid','rejected','pay_on_pickup')),
  order_status text not null default 'pending' check (order_status in ('pending','confirmed','ready_for_pickup','ongoing','returned','cancelled')),
  payment_proof_path text,
  stock_review_required boolean not null default false,
  admin_note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint orders_partial_payment_amount_check check (payment_status <> 'partially_paid' or (amount_paid > 0 and amount_paid < total_amount)),
  constraint orders_paid_amount_check check (payment_status <> 'paid' or amount_paid = total_amount)
);

create table if not exists public.order_items (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  product_id uuid references public.products(id) on delete set null,
  product_name text not null,
  quantity integer not null check (quantity > 0),
  selected_size text,
  price_per_day numeric(14,2) not null check (price_per_day >= 0),
  duration_days integer not null check (duration_days between 1 and 60),
  line_total numeric(14,2) not null check (line_total >= 0),
  created_at timestamptz not null default now()
);
create index if not exists orders_created_at_idx on public.orders(created_at desc);
create index if not exists orders_pickup_dates_idx on public.orders(pickup_date, return_date);
create index if not exists order_items_product_idx on public.order_items(product_id);
create index if not exists order_items_order_idx on public.order_items(order_id);

-- Public checkout RPC. Prices and names are always taken from the database,
-- never trusted from browser-supplied totals.
create or replace function public.create_public_order(
  p_customer_name text,
  p_phone text,
  p_social_media text,
  p_pickup_location text,
  p_pickup_date date,
  p_pickup_time time,
  p_duration_days integer,
  p_address text,
  p_payment_method text,
  p_items jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_method text := lower(trim(coalesce(p_payment_method,'')));
  v_return_date date;
  v_order_id uuid := gen_random_uuid();
  v_order_code text;
  v_total numeric(14,2) := 0;
  v_payment_amount numeric(14,2) := 0;
  v_dp_percent integer := 50;
  v_product_id uuid;
  v_product public.products%rowtype;
  v_item record;
  v_requested integer;
  v_reserved integer;
  v_stock_review_required boolean := false;
  v_quantity integer;
  v_size text;
begin
  if coalesce(trim(p_customer_name),'') = '' or coalesce(trim(p_phone),'') = ''
     or coalesce(trim(p_pickup_location),'') = '' or coalesce(trim(p_address),'') = '' then
    raise exception 'Data penyewa belum lengkap.';
  end if;
  if p_pickup_date < current_date then raise exception 'Tanggal pengambilan tidak boleh di masa lalu.'; end if;
  if p_duration_days is null or p_duration_days < 1 or p_duration_days > 60 then raise exception 'Durasi sewa harus 1 sampai 60 hari.'; end if;
  if v_method not in ('qris','cash') then raise exception 'Metode pembayaran tidak valid.'; end if;
  if p_items is null or jsonb_typeof(p_items) is distinct from 'array' or jsonb_array_length(p_items) = 0 then raise exception 'Keranjang masih kosong.'; end if;
  if v_method='qris' and not exists (select 1 from public.store_settings where id=1 and coalesce(qris_image_url,'') <> '') then
    raise exception 'QRIS toko belum dikonfigurasi oleh admin.';
  end if;
  v_return_date := p_pickup_date + p_duration_days;

  select coalesce(qris_dp_percent,50) into v_dp_percent from public.store_settings where id=1;

  -- Lock product rows before checking the inventory date range to reduce double booking.
  for v_product_id in
    select distinct (item->>'product_id')::uuid
    from jsonb_array_elements(p_items) as x(item)
    order by 1
  loop
    select * into v_product from public.products where id=v_product_id and is_active=true for update;
    if not found then raise exception 'Salah satu produk tidak tersedia atau sudah dinonaktifkan.'; end if;
    select coalesce(sum(greatest(coalesce((item->>'quantity')::integer,1),1)),0)::integer
      into v_requested
      from jsonb_array_elements(p_items) as x(item)
      where (item->>'product_id')::uuid = v_product_id;
    if v_product.stock_total is null then
      v_stock_review_required := true;
    else
      select coalesce(sum(oi.quantity),0)::integer into v_reserved
      from public.order_items oi
      join public.orders o on o.id=oi.order_id
      where oi.product_id=v_product_id
        and o.order_status in ('pending','confirmed','ready_for_pickup','ongoing')
        and daterange(o.pickup_date,o.return_date,'[)') && daterange(p_pickup_date,v_return_date,'[)');
      if v_reserved + v_requested > v_product.stock_total then
        raise exception 'Stok produk % tidak cukup pada tanggal yang dipilih.', v_product.name;
      end if;
    end if;
  end loop;

  -- Validate each line and calculate the total using the current database prices.
  for v_item in select value from jsonb_array_elements(p_items)
  loop
    v_product_id := (v_item.value->>'product_id')::uuid;
    v_quantity := greatest(coalesce((v_item.value->>'quantity')::integer,1),1);
    v_size := nullif(trim(coalesce(v_item.value->>'selected_size','')),'');
    select * into v_product from public.products where id=v_product_id and is_active=true;
    if v_product.has_size and (v_size is null or not (v_product.sizes ? v_size)) then
      raise exception 'Ukuran untuk produk % belum dipilih atau tidak valid.', v_product.name;
    end if;
    if not v_product.has_size then v_size := null; end if;
    v_total := v_total + (v_product.price_per_day * v_quantity * p_duration_days);
  end loop;

  if v_method='qris' then
    v_payment_amount := ceil(v_total * v_dp_percent / 100.0);
  else
    v_payment_amount := v_total;
  end if;
  v_order_code := 'SO-' || to_char(now(),'YYMMDD') || '-' || upper(substr(replace(v_order_id::text,'-',''),1,6));

  insert into public.orders (
    id,order_code,customer_name,phone,social_media,pickup_location,pickup_date,pickup_time,
    duration_days,return_date,address,total_amount,payment_amount,payment_method,payment_status,
    order_status,stock_review_required
  ) values (
    v_order_id,v_order_code,trim(p_customer_name),trim(p_phone),nullif(trim(coalesce(p_social_media,'')),''),
    trim(p_pickup_location),p_pickup_date,p_pickup_time,p_duration_days,v_return_date,trim(p_address),
    v_total,v_payment_amount,v_method,case when v_method='qris' then 'waiting_proof' else 'pay_on_pickup' end,
    'pending',v_stock_review_required
  );

  for v_item in select value from jsonb_array_elements(p_items)
  loop
    v_product_id := (v_item.value->>'product_id')::uuid;
    v_quantity := greatest(coalesce((v_item.value->>'quantity')::integer,1),1);
    v_size := nullif(trim(coalesce(v_item.value->>'selected_size','')),'');
    select * into v_product from public.products where id=v_product_id;
    if not v_product.has_size then v_size := null; end if;
    insert into public.order_items(order_id,product_id,product_name,quantity,selected_size,price_per_day,duration_days,line_total)
    values(v_order_id,v_product.id,v_product.name,v_quantity,v_size,v_product.price_per_day,p_duration_days,v_product.price_per_day*v_quantity*p_duration_days);
  end loop;

  return jsonb_build_object(
    'order_id',v_order_id,'order_code',v_order_code,'total_amount',v_total,
    'payment_amount',v_payment_amount,'payment_method',v_method,'stock_review_required',v_stock_review_required
  );
end;
$$;

-- Called only after the customer has uploaded the receipt to the private bucket.
create or replace function public.attach_payment_proof(p_order_id uuid, p_storage_path text)
returns void
language plpgsql
security definer
set search_path = public, storage, pg_temp
as $$
begin
  if p_storage_path is null or split_part(p_storage_path,'/',1) <> p_order_id::text then
    raise exception 'Lokasi file bukti pembayaran tidak valid.';
  end if;
  if not exists (select 1 from storage.objects where bucket_id='payment-proofs' and name=p_storage_path) then
    raise exception 'File bukti pembayaran tidak ditemukan.';
  end if;
  update public.orders
  set payment_proof_path=p_storage_path,payment_status='pending_verification',updated_at=now()
  where id=p_order_id and payment_method='qris' and payment_status in ('waiting_proof','pending_verification');
  if not found then raise exception 'Pesanan tidak ditemukan atau tidak menerima bukti QRIS.'; end if;
end;
$$;

-- -----------------------------
-- Row Level Security
-- -----------------------------
alter table public.profiles enable row level security;
alter table public.products enable row level security;
alter table public.store_settings enable row level security;
alter table public.orders enable row level security;
alter table public.order_items enable row level security;

drop policy if exists "profiles read self or admin" on public.profiles;
create policy "profiles read self or admin" on public.profiles for select to authenticated using (id=auth.uid() or public.is_admin());
drop policy if exists "products read active or admin" on public.products;
create policy "products read active or admin" on public.products for select to anon,authenticated using (is_active=true or public.is_admin());
drop policy if exists "products admin manage" on public.products;
create policy "products admin manage" on public.products for all to authenticated using (public.is_admin()) with check (public.is_admin());
drop policy if exists "store settings public read" on public.store_settings;
create policy "store settings public read" on public.store_settings for select to anon,authenticated using (true);
drop policy if exists "store settings admin manage" on public.store_settings;
create policy "store settings admin manage" on public.store_settings for all to authenticated using (public.is_admin()) with check (public.is_admin());
drop policy if exists "orders admin read" on public.orders;
create policy "orders admin read" on public.orders for select to authenticated using (public.is_admin());
drop policy if exists "orders admin update" on public.orders;
create policy "orders admin update" on public.orders for update to authenticated using (public.is_admin()) with check (public.is_admin());
drop policy if exists "order items admin read" on public.order_items;
create policy "order items admin read" on public.order_items for select to authenticated using (public.is_admin());
drop policy if exists "order items admin manage" on public.order_items;
create policy "order items admin manage" on public.order_items for all to authenticated using (public.is_admin()) with check (public.is_admin());

revoke all on public.profiles, public.products, public.store_settings, public.orders, public.order_items from anon, authenticated;
grant select on public.products, public.store_settings to anon, authenticated;
grant select on public.profiles, public.orders, public.order_items to authenticated;
grant insert,update,delete on public.products, public.store_settings to authenticated;
grant update on public.orders to authenticated;
grant insert,update,delete on public.order_items to authenticated;
grant execute on function public.create_public_order(text,text,text,text,date,time,integer,text,text,jsonb) to anon,authenticated;
grant execute on function public.attach_payment_proof(uuid,text) to anon,authenticated;

-- -----------------------------
-- Storage buckets and policies
-- -----------------------------
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values
 ('product-images','product-images',true,5242880,array['image/jpeg','image/png','image/webp']),
 ('qris-codes','qris-codes',true,5242880,array['image/jpeg','image/png','image/webp']),
 ('payment-proofs','payment-proofs',false,5242880,array['image/jpeg','image/png','image/webp','application/pdf'])
on conflict(id) do update set public=excluded.public,file_size_limit=excluded.file_size_limit,allowed_mime_types=excluded.allowed_mime_types;

drop policy if exists "public read product images" on storage.objects;
create policy "public read product images" on storage.objects for select to anon,authenticated using (bucket_id='product-images');
drop policy if exists "admin upload product images" on storage.objects;
create policy "admin upload product images" on storage.objects for insert to authenticated with check (bucket_id='product-images' and public.is_admin());
drop policy if exists "admin update product images" on storage.objects;
create policy "admin update product images" on storage.objects for update to authenticated using (bucket_id='product-images' and public.is_admin()) with check (bucket_id='product-images' and public.is_admin());
drop policy if exists "admin delete product images" on storage.objects;
create policy "admin delete product images" on storage.objects for delete to authenticated using (bucket_id='product-images' and public.is_admin());

drop policy if exists "public read qris images" on storage.objects;
create policy "public read qris images" on storage.objects for select to anon,authenticated using (bucket_id='qris-codes');
drop policy if exists "admin upload qris images" on storage.objects;
create policy "admin upload qris images" on storage.objects for insert to authenticated with check (bucket_id='qris-codes' and public.is_admin());
drop policy if exists "admin delete qris images" on storage.objects;
create policy "admin delete qris images" on storage.objects for delete to authenticated using (bucket_id='qris-codes' and public.is_admin());

create or replace function public.can_upload_payment_proof(p_order_id text)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select case when p_order_id ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    then exists(select 1 from public.orders o where o.id::text=p_order_id and o.payment_method='qris')
    else false end;
$$;
grant execute on function public.can_upload_payment_proof(text) to anon,authenticated;
drop policy if exists "customer upload qris proof" on storage.objects;
create policy "customer upload qris proof" on storage.objects for insert to anon,authenticated with check (
  bucket_id='payment-proofs' and public.can_upload_payment_proof((storage.foldername(name))[1])
);
drop policy if exists "admin read qris proofs" on storage.objects;
create policy "admin read qris proofs" on storage.objects for select to authenticated using (bucket_id='payment-proofs' and public.is_admin());
drop policy if exists "admin delete qris proofs" on storage.objects;
create policy "admin delete qris proofs" on storage.objects for delete to authenticated using (bucket_id='payment-proofs' and public.is_admin());

-- -----------------------------
-- Seed current storefront catalog from index.html.
-- Inventory remains NULL until the owner enters actual physical stock in Admin.
-- -----------------------------
insert into public.products(name,category,description,price_per_day,image_url,has_size,sizes,stock_total,is_active) values
 ('Paket Tektok','Paket','Sepatu + Hydropack + Headlamp + Tracking Pole',50000,'img/pakettektok.jpeg',true,'["37","38","39","40","41","42","43"]',null,true),
 ('Sepatu Rubtrack','Alas kaki','Anti slip & kuat',30000,'img/sepatuu.jpg',true,'["37","38","39","40","41","42","43"]',null,true),
 ('Consina Venial 30L','Tas','Carrier 30L',50000,'img/Daypackconsina.jpg',false,'[]',null,true),
 ('Hydropack Boogaaboo','Aksesori','Tas air minum mendaki',15000,'img/hydropackk.jpg',false,'[]',null,true),
 ('Tracking Pole','Aksesori','Alumunium alloy',10000,'img/trackingpole.jpg',false,'[]',null,true),
 ('Nesting + Kompor','Peralatan masak','Set masak outdoor',25000,'img/nesting.jpeg',false,'[]',null,true),
 ('Jaket Gunung','Pakaian','Windproof & waterproof',30000,'https://images.tokopedia.net/img/cache/500-square/aphluv/1997/1/1/5f5836bc25b44f6a9d19688b2151a23f~.jpeg',false,'[]',null,true),
 ('Headlamp LED','Penerangan','Senter kepala sangat terang',5000,'img/headlamp.jpg',false,'[]',null,true),
 ('Burung Murai','Lainnya','Senter kepala sangat terang',5000,'img/headlamp.jpg',false,'[]',null,true)
on conflict(name) do nothing;

-- BOOTSTRAP THE FIRST OWNER AFTER SIGNING UP:
-- update public.profiles set role='super_admin', full_name='Nama Pemilik' where email='email-owner@example.com';
-- Do not expose a service_role key in website code or Flutter build arguments.
