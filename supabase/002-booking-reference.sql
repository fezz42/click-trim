-- Click & Trim v3.0.2: additive migration for the existing v3.0.1 database.
-- Run once in Supabase SQL Editor as postgres BEFORE deploying the website update.
-- No appointment, account, UUID, status or schedule is deleted or replaced.
begin;

alter table public.appointments add column if not exists booking_reference text;
create sequence if not exists click_trim_private.booking_reference_seq as bigint;
revoke all on sequence click_trim_private.booking_reference_seq from public, anon, authenticated;

create or replace function click_trim_private.next_booking_reference(p_mode text, p_date date)
returns text language plpgsql volatile set search_path = '' as $$
declare
  v_number text;
begin
  v_number := pg_catalog.nextval('click_trim_private.booking_reference_seq'::regclass)::text;
  return 'CT-' || case p_mode when 'shop' then 'S' when 'home' then 'H' end
    || '-' || pg_catalog.to_char(p_date, 'YYMMDD') || '-'
    || pg_catalog.lpad(v_number, greatest(4, pg_catalog.length(v_number)), '0');
end;
$$;
revoke all on function click_trim_private.next_booking_reference(text,date) from public, anon, authenticated;

-- Backfill existing appointments in creation order; retain their internal UUIDs.
do $$
declare v_row record;
begin
  for v_row in select id, mode, booking_date from public.appointments
    where booking_reference is null order by created_at, id
  loop
    update public.appointments
      set booking_reference = click_trim_private.next_booking_reference(v_row.mode,v_row.booking_date)
      where id = v_row.id;
  end loop;
end;
$$;

alter table public.appointments alter column booking_reference set not null;
create unique index if not exists appointments_booking_reference_unique
  on public.appointments(booking_reference);

-- Automatically assign new references; never accept a client-supplied reference.
create or replace function click_trim_private.assign_booking_reference()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if TG_OP = 'INSERT' then
    new.booking_reference := click_trim_private.next_booking_reference(new.mode,new.booking_date);
  elsif new.booking_reference is distinct from old.booking_reference then
    raise exception 'Booking references cannot be changed';
  end if;
  return new;
end;
$$;
revoke all on function click_trim_private.assign_booking_reference() from public, anon, authenticated;
drop trigger if exists click_trim_booking_reference on public.appointments;
create trigger click_trim_booking_reference before insert or update of booking_reference
  on public.appointments for each row execute function click_trim_private.assign_booking_reference();

-- Existing grants, RLS policies and request_appointment UUID return type stay unchanged.
notify pgrst, 'reload schema';
commit;

select 'Booking reference update successful' as result,
  count(*) as total_appointments,
  count(booking_reference) as appointments_with_reference,
  count(distinct booking_reference) as unique_references
from public.appointments;
