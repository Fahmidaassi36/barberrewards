create extension if not exists pgcrypto with schema extensions;
create schema private;
create type public.shop_role as enum ('owner','employee');
create type public.reward_type as enum ('free_haircut','percent','fixed','free_service','gift','points','none');
create type public.reward_status as enum ('pending','available','redeemed','expired','cancelled');
create type public.game_type as enum ('wheel','double_six','scratch','mystery_box');

create table profiles(id uuid primary key references auth.users on delete cascade,
  full_name text not null, phone text unique, locale text not null default 'fr' check(locale in('fr','ar')),
  is_super_admin boolean not null default false);
create table customers(id uuid primary key default gen_random_uuid(),
  user_id uuid not null unique references profiles on delete cascade,
  referral_code text not null unique default upper(substr(replace(gen_random_uuid()::text,'-',''),1,10)));
create table subscription_plans(id uuid primary key default gen_random_uuid(), code text not null unique,
  name text not null, price_millimes int not null default 0 check(price_millimes>=0),
  features jsonb not null default '{}', limits jsonb not null default '{}', active boolean not null default true);
create table shops(id uuid primary key default gen_random_uuid(), name text not null,
  slug text not null unique check(slug ~ '^[a-z0-9-]{3,50}$'), phone text, address text,
  status text not null default 'active' check(status in('active','suspended')),
  min_visit_hours int not null default 12 check(min_visit_hours between 0 and 720));
create table subscriptions(id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references shops, plan_id uuid not null references subscription_plans,
  status text not null default 'pending' check(status in('pending','active','expired','cancelled')),
  starts_at timestamptz, ends_at timestamptz, provider_ref text unique);
create table shop_members(id uuid primary key default gen_random_uuid(), shop_id uuid not null references shops,
  user_id uuid not null references profiles, role shop_role not null, active boolean not null default true,
  can_manage_games boolean not null default false, unique(shop_id,user_id));
create table shop_customers(id uuid primary key default gen_random_uuid(), shop_id uuid not null references shops,
  customer_id uuid not null references customers, visit_count int not null default 0,
  points int not null default 0 check(points>=0), last_visit_at timestamptz, unique(shop_id,customer_id));
create table visits(id uuid primary key default gen_random_uuid(), shop_id uuid not null, customer_id uuid not null,
  confirmed_by uuid not null references profiles, method text not null check(method in('dashboard','pin')),
  idempotency_key uuid not null, unique(shop_id,idempotency_key), unique(shop_id,id),
  foreign key(shop_id,customer_id) references shop_customers(shop_id,customer_id));
create table loyalty_programs(id uuid primary key default gen_random_uuid(), shop_id uuid not null references shops,
  name text not null, active boolean not null default false, max_per_customer int, unique(shop_id,id));
create table loyalty_rewards(id uuid primary key default gen_random_uuid(), shop_id uuid not null,
  program_id uuid not null, visits_required int not null check(visits_required>0), type reward_type not null,
  value numeric, label text not null, expires_days int, unique(program_id,visits_required),
  foreign key(shop_id,program_id) references loyalty_programs(shop_id,id));
create table games(id uuid primary key default gen_random_uuid(), shop_id uuid not null references shops,
  type game_type not null, active boolean not null default false, daily_limit int not null default 1,
  rules jsonb not null default '{}', unique(shop_id,type), unique(shop_id,id));
create table game_prizes(id uuid primary key default gen_random_uuid(), shop_id uuid not null, game_id uuid not null,
  label text not null, type reward_type not null, value numeric, combination text,
  probability_bp int check(probability_bp between 0 and 10000), max_quantity int, won_count int not null default 0,
  expires_days int, active boolean not null default true, unique(shop_id,id),
  foreign key(shop_id,game_id) references games(shop_id,id));
create table game_attempts(id uuid primary key default gen_random_uuid(), shop_id uuid not null,
  game_id uuid not null, customer_id uuid not null, prize_id uuid, visit_id uuid, result jsonb not null,
  idempotency_key uuid not null, unique(shop_id,idempotency_key), unique(shop_id,id),
  foreign key(shop_id,game_id) references games(shop_id,id),
  foreign key(shop_id,prize_id) references game_prizes(shop_id,id),
  foreign key(shop_id,visit_id) references visits(shop_id,id),
  foreign key(shop_id,customer_id) references shop_customers(shop_id,customer_id));
create table campaigns(id uuid primary key default gen_random_uuid(), shop_id uuid not null references shops,
  name text not null, starts_at timestamptz, ends_at timestamptz, config jsonb not null default '{}');
create table referrals(id uuid primary key default gen_random_uuid(), shop_id uuid not null,
  referrer_id uuid not null, referred_id uuid not null, status text not null default 'pending'
  check(status in('pending','validated','rejected')), check(referrer_id<>referred_id),
  unique(shop_id,referred_id), unique(shop_id,id),
  foreign key(shop_id,referrer_id) references shop_customers(shop_id,customer_id),
  foreign key(shop_id,referred_id) references shop_customers(shop_id,customer_id));
create table rewards(id uuid primary key default gen_random_uuid(), shop_id uuid not null, customer_id uuid not null,
  game_attempt_id uuid, loyalty_program_id uuid, referral_id uuid, type reward_type not null, value numeric,
  label text not null, status reward_status not null default 'available',
  code text not null unique default upper(substr(replace(gen_random_uuid()::text,'-',''),1,12)),
  expires_at timestamptz, redeemed_at timestamptz, unique(shop_id,id),
  check(num_nonnulls(game_attempt_id,loyalty_program_id,referral_id)=1),
  foreign key(shop_id,customer_id) references shop_customers(shop_id,customer_id),
  foreign key(shop_id,game_attempt_id) references game_attempts(shop_id,id),
  foreign key(shop_id,loyalty_program_id) references loyalty_programs(shop_id,id),
  foreign key(shop_id,referral_id) references referrals(shop_id,id));
create table redemptions(id uuid primary key default gen_random_uuid(), shop_id uuid not null,
  reward_id uuid not null unique, redeemed_by uuid not null references profiles,
  foreign key(shop_id,reward_id) references rewards(shop_id,id));
create table audit_logs(id uuid primary key default gen_random_uuid(), shop_id uuid references shops,
  actor_id uuid, action text not null, entity_id uuid, meta jsonb not null default '{}');
create table private.visit_pins(shop_id uuid not null references shops, pin_hash text not null,
  issued_by uuid not null, expires_at timestamptz not null, primary key(shop_id,pin_hash));
create table private.rate_limits(key text primary key, hits int not null, reset_at timestamptz not null);

create function private.touch() returns trigger language plpgsql as $$begin new.updated_at=now(); return new; end$$;
do $$ declare t text; begin
  for t in select tablename from pg_tables where schemaname='public' loop
    execute format('alter table public.%I add created_at timestamptz not null default now(), add updated_at timestamptz not null default now()',t);
    execute format('create trigger touch before update on public.%I for each row execute function private.touch()',t);
    execute format('alter table public.%I enable row level security',t);
  end loop;
end$$;
create index on shop_members(user_id);
create index on shop_customers(customer_id);
create index on visits(shop_id,customer_id,created_at desc);
create index on rewards(shop_id,customer_id,status);
create index on game_attempts(shop_id,customer_id,game_id,created_at);
create index on subscriptions(shop_id);
create index on audit_logs(shop_id,created_at desc);
