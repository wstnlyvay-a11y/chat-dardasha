-- شات دردشة: الملف الشخصي. شغّل هذا الملف في SQL Editor لمشروعك.
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  email text not null,
  display_name text not null default '',
  phone text,
  phone_verified boolean not null default false,
  phone_verified_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint profiles_display_name_length check (char_length(display_name) <= 60)
);

alter table public.profiles enable row level security;

create policy "Users can read their own profile"
  on public.profiles for select to authenticated
  using (auth.uid() = id);

create policy "Users can insert their own profile"
  on public.profiles for insert to authenticated
  with check (auth.uid() = id);

create policy "Users can update their own profile"
  on public.profiles for update to authenticated
  using (auth.uid() = id)
  with check (auth.uid() = id);

create or replace function public.profiles_guard_and_timestamp()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  new.updated_at := now();
  -- لا يمكن للعميل توثيق رقم الهاتف. لاحقاً تُضاف آلية تحقق خادمية مدروسة.
  new.phone_verified := false;
  new.phone_verified_at := null;
  return new;
end;
$$;

create trigger profiles_guard_and_timestamp_trigger
  before insert or update on public.profiles
  for each row execute function public.profiles_guard_and_timestamp();

create or replace function public.create_profile_for_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, email)
  values (new.id, coalesce(new.email, ''))
  on conflict (id) do update set email = excluded.email;
  return new;
end;
$$;

create trigger on_auth_user_created_profile
  after insert or update of email on auth.users
  for each row execute function public.create_profile_for_new_user();

grant select, insert, update on public.profiles to authenticated;
