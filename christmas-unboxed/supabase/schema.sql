-- Christmas Unboxed: run only in a NEW dedicated Supabase project.
create extension if not exists pgcrypto;
create table if not exists public.gifts (
 id uuid primary key default gen_random_uuid(),
 recipient_name text not null,
 title text not null,
 message text not null default '',
 theme text not null default 'winter-red',
 reveal_order text not null default 'photos-audio-letter',
 share_token_hash text not null unique,
 edit_card_hash text not null,
 is_active boolean not null default true,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create table if not exists public.gift_media (
 id uuid primary key default gen_random_uuid(),
 gift_id uuid not null references public.gifts(id) on delete cascade,
 object_path text not null,
 media_type text not null check (media_type in ('image','audio')),
 display_name text not null default '',
 sort_order integer not null default 0,
 created_at timestamptz not null default now()
);
create table if not exists public.platform_admin (
 id boolean primary key default true check (id = true),
 master_card_hash text not null,
 updated_at timestamptz not null default now()
);
alter table public.gifts enable row level security;
alter table public.gift_media enable row level security;
alter table public.platform_admin enable row level security;
revoke all on public.gifts,public.gift_media,public.platform_admin from anon,authenticated;
grant all on public.gifts,public.gift_media,public.platform_admin to service_role;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('gift-private','gift-private',false,10485760,array['image/jpeg','image/png','image/webp','audio/mpeg','audio/mp4','audio/webm','audio/ogg'])
on conflict(id) do nothing;
-- Card hashes must be generated and verified server-side. Never store plaintext codes.
