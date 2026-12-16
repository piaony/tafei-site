-- Christmas Unboxed — secure database foundation
-- Run ONLY in the dedicated Supabase project:
-- https://llfqraragwqzvlecqlvi.supabase.co
-- This is for a NEW/empty project. Do not run against the TAFEI project.
--
-- Security model:
-- * Browser clients (anon/authenticated) have no direct table or Storage access.
-- * All reads/writes go through the Edge Function using service_role.
-- * Password/card-code hashing and verification happen in the Edge Function
--   (use Argon2id; never store plaintext card codes).
-- * Share tokens are random high-entropy values; store only their SHA-256 hashes.

begin;

create table if not exists public.gifts (
  id uuid primary key default gen_random_uuid(),
  recipient_name text not null check (char_length(recipient_name) between 1 and 100),
  title text not null check (char_length(title) between 1 and 160),
  message text not null default '' check (char_length(message) <= 12000),
  theme text not null default 'winter-red'
    check (theme in ('winter-red', 'forest-green', 'champagne-gold')),
  reveal_order text not null default 'photos-audio-letter'
    check (reveal_order in ('photos-audio-letter', 'letter-photos-audio', 'audio-letter-photos')),
  edit_card_hash text not null,
  share_token_hash text,
  share_enabled boolean not null default false,
  is_active boolean not null default true,
  expires_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create unique index if not exists gifts_share_token_hash_unique
  on public.gifts (share_token_hash)
  where share_token_hash is not null;
create index if not exists gifts_active_created_idx
  on public.gifts (is_active, created_at desc);

create table if not exists public.gift_media (
  id uuid primary key default gen_random_uuid(),
  gift_id uuid not null references public.gifts(id) on delete cascade,
  object_path text not null unique,
  media_type text not null check (media_type in ('image', 'audio')),
  mime_type text not null,
  byte_size bigint not null check (byte_size > 0 and byte_size <= 10485760),
  display_name text not null default '' check (char_length(display_name) <= 255),
  sort_order integer not null default 0 check (sort_order between 0 and 10000),
  created_at timestamptz not null default now()
);
create index if not exists gift_media_gift_sort_idx
  on public.gift_media (gift_id, sort_order, created_at);

-- One platform-wide administrator credential hash.
-- Initialize/rotate this row only from a trusted server-side administrative operation.
create table if not exists public.platform_admin (
  singleton boolean primary key default true check (singleton = true),
  master_card_hash text not null,
  updated_at timestamptz not null default now()
);

-- Server-side rate-limit counters. The key must itself be a hash, never a raw card code/IP.
create table if not exists public.security_rate_limits (
  bucket_key text primary key,
  window_started_at timestamptz not null,
  attempt_count integer not null default 0 check (attempt_count >= 0),
  blocked_until timestamptz,
  updated_at timestamptz not null default now()
);

-- Minimal security audit trail. Never store card codes, raw share tokens, or private media URLs.
create table if not exists public.security_audit_log (
  id bigint generated always as identity primary key,
  event_type text not null check (char_length(event_type) between 1 and 80),
  gift_id uuid references public.gifts(id) on delete set null,
  actor_fingerprint_hash text,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
create index if not exists security_audit_created_idx
  on public.security_audit_log (created_at desc);
create index if not exists security_audit_gift_idx
  on public.security_audit_log (gift_id, created_at desc);

create or replace function public.set_updated_at()
returns trigger
language plpgsql
set search_path = pg_catalog
as $$
begin
  new.updated_at := pg_catalog.now();
  return new;
end;
$$;

drop trigger if exists gifts_set_updated_at on public.gifts;
create trigger gifts_set_updated_at
before update on public.gifts
for each row execute function public.set_updated_at();

drop trigger if exists platform_admin_set_updated_at on public.platform_admin;
create trigger platform_admin_set_updated_at
before update on public.platform_admin
for each row execute function public.set_updated_at();

drop trigger if exists rate_limits_set_updated_at on public.security_rate_limits;
create trigger rate_limits_set_updated_at
before update on public.security_rate_limits
for each row execute function public.set_updated_at();

-- Enable RLS and explicitly remove direct client privileges.
alter table public.gifts enable row level security;
alter table public.gift_media enable row level security;
alter table public.platform_admin enable row level security;
alter table public.security_rate_limits enable row level security;
alter table public.security_audit_log enable row level security;

revoke all on table public.gifts from anon, authenticated;
revoke all on table public.gift_media from anon, authenticated;
revoke all on table public.platform_admin from anon, authenticated;
revoke all on table public.security_rate_limits from anon, authenticated;
revoke all on table public.security_audit_log from anon, authenticated;

grant all on table public.gifts to service_role;
grant all on table public.gift_media to service_role;
grant all on table public.platform_admin to service_role;
grant all on table public.security_rate_limits to service_role;
grant all on table public.security_audit_log to service_role;
grant usage, select on all sequences in schema public to service_role;

-- Private media bucket. No anon/authenticated Storage policies are created.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'gift-private',
  'gift-private',
  false,
  10485760,
  array['image/jpeg', 'image/png', 'image/webp', 'audio/mpeg', 'audio/mp4', 'audio/webm', 'audio/ogg']
)
on conflict (id) do update
set public = false,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

-- Ensure client roles cannot directly manipulate objects in the private bucket.
-- The Edge Function must authorize the gift first, then use service_role for
-- uploads/downloads and issue short-lived signed URLs only after authorization.
drop policy if exists "gift private client access" on storage.objects;

commit;

-- IMPORTANT:
-- 1. Configure SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY as Edge Function Secrets.
-- 2. Never put the service-role/secret key in HTML, JavaScript, GitHub, or chat.
-- 3. Generate edit-card codes and share tokens with a cryptographically secure RNG.
-- 4. Hash edit-card codes with Argon2id in the Edge Function; store only the encoded hash.
-- 5. Store SHA-256(token) for share tokens; compare hashes server-side.
-- 6. Enforce per-gift authorization in every edit/delete/upload endpoint.
-- 7. Revoke sharing by setting share_enabled=false and share_token_hash=NULL.
-- 8. This SQL creates the secure data foundation; it does NOT by itself enable the API.
