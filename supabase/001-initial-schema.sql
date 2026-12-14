-- Click & Trim v3.0.1 | Initial database migration for a NEW Supabase project.
-- Run the entire file once in the SQL Editor as postgres.
-- Sample service prices and staffing capacities match prototype v2.2.
-- Extended hours: shop 10 AM to midnight (1–2 PM break); home 10 AM to 10 PM.
begin;

create schema if not exists click_trim_private;
revoke all on schema click_trim_private from public, anon, authenticated;
grant usage on schema click_trim_private to authenticated;

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null default '' check (char_length(full_name) <= 120),
  phone text not null default '' check (char_length(phone) <= 30),
  created_at timestamptz not null default now()
);
create table public.staff_roles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  role text not null check (role in ('barber','admin')),
  created_at timestamptz not null default now()
);
create table public.services (
  id text primary key,
  mode text not null check (mode in ('shop','home')),
  name text not null,
  name_ms text not null,
  price_myr numeric(10,2) not null check (price_myr >= 0),
  active boolean not null default true,
  unique (id,mode)
);
create table public.operating_slots (
  mode text not null check (mode in ('shop','home')),
  start_time time not null,
  duration_minutes integer not null,
  capacity integer not null check (capacity between 1 and 20),
  active boolean not null default true,
  primary key (mode,start_time),
  check ((mode = 'home' and duration_minutes = 120 and capacity = 1
      and start_time in (time '10:00',time '12:00',time '14:00',time '16:00',time '18:00',time '20:00'))
    or (mode = 'shop' and duration_minutes = 60
      and start_time in (time '10:00',time '11:00',time '12:00',time '14:00',time '15:00',time '16:00',time '17:00',time '18:00',time '19:00',time '20:00',time '21:00',time '22:00',time '23:00')))
);
create table public.closed_dates (
  booking_date date primary key,
  reason text not null default 'Closed'
);
create table public.appointments (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references auth.users(id) on delete restrict,
  service_id text not null,
  mode text not null,
  booking_date date not null,
  start_time time not null,
  duration_minutes integer not null check ((mode = 'home' and duration_minutes = 120) or (mode = 'shop' and duration_minutes = 60)),
  slot_position integer not null check (slot_position between 1 and 20 and (mode <> 'home' or slot_position = 1)),
  customer_name text not null check (char_length(customer_name) between 1 and 120),
  customer_phone text not null check (char_length(customer_phone) between 1 and 30),
  address text not null default '' check (char_length(address) <= 1000),
  notes text not null default '' check (char_length(notes) <= 1000),
  price_myr numeric(10,2) not null check (price_myr >= 0),
  status text not null default 'pending' check (status in ('pending','approved','rejected','cancelled','completed','incomplete')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  foreign key (service_id,mode) references public.services(id,mode),
  foreign key (mode,start_time) references public.operating_slots(mode,start_time),
  check (mode <> 'home' or length(btrim(address)) > 0)
);
-- Fixed non-overlapping home blocks, plus one position for each home block.
-- Unique indexes guard capacity even if simultaneous requests arrive.
create unique index appointments_occupied_position on public.appointments
  (mode,booking_date,start_time,slot_position)
  where status in ('pending','approved','completed','incomplete');
create unique index appointments_customer_slot on public.appointments
  (customer_id,mode,booking_date,start_time)
  where status in ('pending','approved','completed','incomplete');
create index appointments_customer_idx on public.appointments(customer_id,booking_date);
create table public.appointment_status_history (
  id uuid primary key default gen_random_uuid(),
  appointment_id uuid not null references public.appointments(id) on delete cascade,
  old_status text,
  new_status text not null,
  changed_by uuid references auth.users(id) on delete set null,
  changed_at timestamptz not null default now()
);
create index appointment_history_idx on public.appointment_status_history(appointment_id);

insert into public.services(id,mode,name,name_ms,price_myr) values
 ('shop-adult','shop','Adult haircut','Potongan dewasa',15),
 ('shop-child','shop','Child haircut (12 & under)','Potongan kanak-kanak (12 ke bawah)',10),
 ('home-adult','home','Adult haircut','Potongan dewasa',30),
 ('home-child','home','Child haircut (12 & under)','Potongan kanak-kanak (12 ke bawah)',25);
insert into public.operating_slots(mode,start_time,duration_minutes,capacity)
select 'shop', t, 60, 3 from unnest(array[time '10:00',time '11:00',time '12:00',time '14:00',time '15:00',time '16:00',time '17:00',time '18:00',time '19:00',time '20:00',time '21:00',time '22:00',time '23:00']) as s(t);
insert into public.operating_slots(mode,start_time,duration_minutes,capacity)
select 'home', t, 120, 1 from unnest(array[time '10:00',time '12:00',time '14:00',time '16:00',time '18:00',time '20:00']) as s(t);

-- A staff role must be assigned by the database owner, never by signup metadata.
create function click_trim_private.is_staff() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists(select 1 from public.staff_roles where user_id = auth.uid());
$$;
create function click_trim_private.create_profile() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles(id,full_name,phone) values(new.id,
    left(btrim(coalesce(new.raw_user_meta_data->>'full_name','')),120),
    left(btrim(coalesce(new.raw_user_meta_data->>'phone','')),30));
  return new;
end;
$$;
create trigger click_trim_new_user after insert on auth.users
for each row execute function click_trim_private.create_profile();
-- Also create profiles for any accounts created before this migration.
insert into public.profiles(id,full_name,phone)
select id,left(btrim(coalesce(raw_user_meta_data->>'full_name','')),120),
left(btrim(coalesce(raw_user_meta_data->>'phone','')),30) from auth.users
on conflict (id) do nothing;

create function click_trim_private.record_status() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if TG_OP = 'INSERT' then
    insert into public.appointment_status_history(appointment_id,old_status,new_status,changed_by)
    values(new.id,null,new.status,auth.uid());
  elsif old.status is distinct from new.status then
    insert into public.appointment_status_history(appointment_id,old_status,new_status,changed_by)
    values(new.id,old.status,new.status,auth.uid());
  end if;
  return new;
end;
$$;
create trigger click_trim_status_history after insert or update on public.appointments
for each row execute function click_trim_private.record_status();

-- Read availability without exposing customer information to guests.
create function public.get_availability(p_date date,p_mode text)
returns table(start_time time,duration_minutes integer,remaining integer)
language sql stable security definer set search_path = '' as $$
  select s.start_time,s.duration_minutes,
    case when p_date + s.start_time <= (now() at time zone 'Asia/Kuala_Lumpur')
      or exists(select 1 from public.closed_dates c where c.booking_date = p_date)
      then 0 else greatest(0,s.capacity - (select count(*)::integer from public.appointments a
        where a.mode=s.mode and a.booking_date=p_date and a.start_time=s.start_time
        and a.status in ('pending','approved','completed','incomplete'))) end
  from public.operating_slots s where s.active and s.mode=p_mode and p_date is not null
  order by s.start_time;
$$;

-- Booking is available only after authentication; price and duration are server controlled.
create function public.request_appointment(p_service_id text,p_date date,p_start_time time,
  p_address text default '',p_notes text default '') returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  v_user uuid := auth.uid();
  v_service public.services%rowtype;
  v_slot public.operating_slots%rowtype;
  v_profile public.profiles%rowtype;
  v_position integer;
  v_id uuid;
begin
  if v_user is null or coalesce((auth.jwt()->>'is_anonymous')::boolean,false) then
    raise exception 'Sign in or create an account before requesting an appointment';
  end if;
  if p_date is null or p_start_time is null or
    p_date + p_start_time <= (now() at time zone 'Asia/Kuala_Lumpur') then
    raise exception 'Choose a future appointment';
  end if;
  select * into v_service from public.services where id=p_service_id and active;
  if not found then raise exception 'Service unavailable'; end if;
  select * into v_slot from public.operating_slots where mode=v_service.mode and start_time=p_start_time and active;
  if not found then raise exception 'Invalid time slot'; end if;
  if exists(select 1 from public.closed_dates where booking_date=p_date) then
    raise exception 'Closed on this date';
  end if;
  select * into v_profile from public.profiles where id=v_user;
  if not found or length(btrim(v_profile.full_name))=0 or length(btrim(v_profile.phone))=0 then
    raise exception 'Complete your name and phone number first';
  end if;
  if v_service.mode='home' and length(btrim(coalesce(p_address,'')))=0 then
    raise exception 'Home service requires an address';
  end if;
  -- Serialize requests for the same slot. Partial unique indexes are a second guard.
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_service.mode||':'||p_date::text||':'||p_start_time::text,0));
  if exists(select 1 from public.appointments where customer_id=v_user and mode=v_service.mode
    and booking_date=p_date and start_time=p_start_time and status in ('pending','approved','completed','incomplete')) then
    raise exception 'You already have a booking for this slot';
  end if;
  select g.n into v_position from pg_catalog.generate_series(1,v_slot.capacity) as g(n)
  where not exists(select 1 from public.appointments a where a.mode=v_service.mode and a.booking_date=p_date
    and a.start_time=p_start_time and a.slot_position=g.n and a.status in ('pending','approved','completed','incomplete'))
  order by g.n limit 1;
  if v_position is null then raise exception 'This slot is full. Please choose another time'; end if;
  insert into public.appointments(customer_id,service_id,mode,booking_date,start_time,duration_minutes,slot_position,
    customer_name,customer_phone,address,notes,price_myr)
  values(v_user,v_service.id,v_service.mode,p_date,p_start_time,v_slot.duration_minutes,v_position,
    v_profile.full_name,v_profile.phone,case when v_service.mode='home' then btrim(coalesce(p_address,'')) else '' end,
    btrim(coalesce(p_notes,'')),v_service.price_myr) returning id into v_id;
  return v_id;
end;
$$;

-- Only a customer can cancel their own booking; only staff can approve/reject/complete.
create function public.change_appointment_status(p_id uuid,p_status text) returns void
language plpgsql security definer set search_path = '' as $$
declare v_a public.appointments%rowtype; v_staff boolean;
begin
  if auth.uid() is null or p_status is null then raise exception 'Not authorised'; end if;
  v_staff := click_trim_private.is_staff();
  select * into v_a from public.appointments where id=p_id for update;
  if not found then raise exception 'Appointment unavailable'; end if;
  if not v_staff and v_a.customer_id <> auth.uid() then raise exception 'Appointment unavailable'; end if;
  if not (
    (v_a.status in ('pending','approved') and p_status='cancelled')
    or (v_staff and v_a.status='pending' and p_status in ('approved','rejected'))
    or (v_staff and v_a.status='approved' and p_status in ('completed','incomplete'))
  ) then raise exception 'Status change not permitted'; end if;
  update public.appointments set status=p_status,updated_at=now() where id=p_id;
end;
$$;

-- Enable RLS explicitly; remove any default grants and add only required privileges.
alter table public.profiles enable row level security;
alter table public.staff_roles enable row level security;
alter table public.services enable row level security;
alter table public.operating_slots enable row level security;
alter table public.closed_dates enable row level security;
alter table public.appointments enable row level security;
alter table public.appointment_status_history enable row level security;
revoke all on public.profiles,public.staff_roles,public.services,public.operating_slots,
 public.closed_dates,public.appointments,public.appointment_status_history from public,anon,authenticated;
grant select on public.profiles,public.staff_roles,public.appointments,public.appointment_status_history to authenticated;
grant update(full_name,phone) on public.profiles to authenticated;
grant select on public.services,public.operating_slots to anon,authenticated;
create policy profile_read on public.profiles for select to authenticated using(id=(select auth.uid()));
create policy profile_edit on public.profiles for update to authenticated using(id=(select auth.uid())) with check(id=(select auth.uid()));
create policy staff_read_self on public.staff_roles for select to authenticated using(user_id=(select auth.uid()));
create policy service_read on public.services for select to anon,authenticated using(active);
create policy slot_read on public.operating_slots for select to anon,authenticated using(active);
create policy appointment_read on public.appointments for select to authenticated using(customer_id=(select auth.uid()) or (select click_trim_private.is_staff()));
create policy history_read on public.appointment_status_history for select to authenticated using(exists(select 1 from public.appointments a where a.id=appointment_id));

revoke all on function click_trim_private.is_staff(),click_trim_private.create_profile(),click_trim_private.record_status() from public,anon,authenticated;
grant execute on function click_trim_private.is_staff() to authenticated;
revoke all on function public.get_availability(date,text),public.request_appointment(text,date,time,text,text),public.change_appointment_status(uuid,text) from public,anon,authenticated;
grant execute on function public.get_availability(date,text) to anon,authenticated;
grant execute on function public.request_appointment(text,date,time,text,text),public.change_appointment_status(uuid,text) to authenticated;

commit;
select 'Click & Trim database created successfully' as result,
 (select count(*) from public.services) as services,
 (select count(*) from public.operating_slots where mode='home') as home_slots,
 (select count(*) from public.operating_slots where mode='shop') as shop_slots;
