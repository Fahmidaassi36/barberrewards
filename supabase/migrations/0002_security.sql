create function private.is_admin() returns boolean language sql stable security definer set search_path='' as
$$select exists(select 1 from public.profiles where id=auth.uid() and is_super_admin)$$;
create function private.has_role(s uuid, r public.shop_role[]) returns boolean language sql stable security definer set search_path='' as
$$select exists(select 1 from public.shop_members m join public.shops h on h.id=m.shop_id
  where m.shop_id=s and m.user_id=auth.uid() and m.active and m.role=any(r) and h.status='active')$$;
create function private.my_customer() returns uuid language sql stable security definer set search_path='' as
$$select id from public.customers where user_id=auth.uid()$$;
-- false = limit reached
create function private.hit(k text, max int, w interval) returns boolean language sql security definer set search_path='' as
$$insert into private.rate_limits as r values(k,1,now()+w) on conflict(key) do update
  set hits=case when r.reset_at<now() then 1 else r.hits+1 end,
      reset_at=case when r.reset_at<now() then now()+w else r.reset_at end
  returning hits<=max$$;

create function private.new_user() returns trigger language plpgsql security definer set search_path='' as $$
begin
  insert into public.profiles(id,full_name,phone)
    values(new.id, coalesce(nullif(trim(new.raw_user_meta_data->>'full_name'),''),'Client'), new.phone);
  insert into public.customers(user_id) values(new.id);
  return new;
end$$;
create trigger on_auth_user after insert on auth.users for each row execute function private.new_user();

-- default deny, then grant only what is needed
revoke all on all tables in schema public from anon, authenticated;
grant select on all tables in schema public to authenticated;
grant update(full_name,locale) on profiles to authenticated;
grant update(name,phone,address,min_visit_hours) on shops to authenticated;

create policy p_read on profiles for select to authenticated using(id=auth.uid() or private.is_admin());
create policy p_upd on profiles for update to authenticated using(id=auth.uid()) with check(id=auth.uid());
create policy c_read on customers for select to authenticated using(user_id=auth.uid() or private.is_admin());
create policy plan_read on subscription_plans for select to authenticated using(active or private.is_admin());
create policy shop_read on shops for select to authenticated using(private.is_admin()
  or exists(select 1 from shop_members m where m.shop_id=shops.id and m.user_id=auth.uid() and m.active)
  or exists(select 1 from shop_customers s where s.shop_id=shops.id and s.customer_id=private.my_customer()));
create policy shop_upd on shops for update to authenticated
  using(private.has_role(id,'{owner}')) with check(private.has_role(id,'{owner}'));
create policy mem_read on shop_members for select to authenticated
  using(user_id=auth.uid() or private.has_role(shop_id,'{owner}') or private.is_admin());
do $$ declare t text; begin
  -- customer's own rows + shop staff
  foreach t in array array['shop_customers','visits','rewards','game_attempts'] loop
    execute format($f$create policy r on public.%I for select to authenticated using(customer_id=private.my_customer()
      or private.has_role(shop_id,'{owner,employee}') or private.is_admin())$f$,t);
  end loop;
  -- owner only
  foreach t in array array['subscriptions','campaigns','audit_logs','game_prizes','games','loyalty_programs','loyalty_rewards'] loop
    execute format($f$create policy r on public.%I for select to authenticated
      using(private.has_role(shop_id,'{owner}') or private.is_admin())$f$,t);
  end loop;
end$$;
create policy ref_read on referrals for select to authenticated using(
  private.my_customer() in(referrer_id,referred_id) or private.has_role(shop_id,'{owner}') or private.is_admin());
create policy red_read on redemptions for select to authenticated using(private.is_admin()
  or private.has_role(shop_id,'{owner,employee}')
  or exists(select 1 from rewards w where w.id=reward_id and w.customer_id=private.my_customer()));

create function public.get_public_shop(p_slug text) returns table(name text,address text,phone text)
language sql stable security definer set search_path='' as
$$select name,address,phone from public.shops where slug=p_slug and status='active'$$;

create function public.create_shop(p_name text,p_slug text,p_owner_phone text) returns uuid
language plpgsql security definer set search_path='' as $$
declare s uuid; o uuid;
begin
  if not private.is_admin() then raise exception 'forbidden'; end if;
  select id into o from public.profiles where phone=p_owner_phone;
  if o is null then raise exception 'owner_not_found'; end if;
  insert into public.shops(name,slug) values(p_name,p_slug) returning id into s;
  insert into public.shop_members(shop_id,user_id,role) values(s,o,'owner');
  insert into public.audit_logs(shop_id,actor_id,action) values(s,auth.uid(),'shop.created');
  return s;
end$$;

create function public.join_shop(p_slug text) returns uuid language plpgsql security definer set search_path='' as $$
declare s uuid; c uuid:=private.my_customer();
begin
  select id into s from public.shops where slug=p_slug and status='active';
  if s is null or c is null then raise exception 'not_found'; end if;
  insert into public.shop_customers(shop_id,customer_id) values(s,c) on conflict do nothing;
  return s;
end$$;

create function public.search_customers(p_shop uuid,p_q text) returns table(customer_id uuid,full_name text,phone text,visit_count int)
language plpgsql security definer set search_path='' as $$
begin
  if not private.has_role(p_shop,'{owner,employee}') then raise exception 'forbidden'; end if;
  return query select s.customer_id,p.full_name,p.phone,s.visit_count from public.shop_customers s
    join public.customers c on c.id=s.customer_id join public.profiles p on p.id=c.user_id
    where s.shop_id=p_shop and (strpos(lower(p.full_name),lower(p_q))>0 or strpos(p.phone,p_q)>0)
    order by p.full_name limit 20;
end$$;

create function private.record_visit(s uuid,c uuid,staff uuid,m text,k uuid) returns uuid
language plpgsql security definer set search_path='' as $$
declare sc public.shop_customers; h int; v uuid;
begin
  select * into sc from public.shop_customers where shop_id=s and customer_id=c for update;
  if not found then raise exception 'not_a_customer'; end if;
  if exists(select 1 from public.customers where id=c and user_id=staff) then raise exception 'self_confirmation'; end if;
  select id into v from public.visits where shop_id=s and idempotency_key=k and customer_id=c;
  if v is not null then return v; end if;
  select min_visit_hours into h from public.shops where id=s;
  if sc.last_visit_at > now()-make_interval(hours=>h) then raise exception 'too_soon'; end if;
  insert into public.visits(shop_id,customer_id,confirmed_by,method,idempotency_key) values(s,c,staff,m,k) returning id into v;
  update public.shop_customers set visit_count=visit_count+1,last_visit_at=now() where id=sc.id;
  insert into public.audit_logs(shop_id,actor_id,action,entity_id) values(s,staff,'visit.'||m,v);
  return v;
end$$;

create function public.confirm_visit(p_shop uuid,p_customer uuid,p_key uuid) returns uuid
language plpgsql security definer set search_path='' as $$
begin
  if not private.has_role(p_shop,'{owner,employee}') then raise exception 'forbidden'; end if;
  if not private.hit('visit:'||auth.uid(),30,'1 minute') then raise exception 'rate_limited'; end if;
  return private.record_visit(p_shop,p_customer,auth.uid(),'dashboard',p_key);
end$$;

create function public.issue_visit_pin(p_shop uuid) returns text language plpgsql security definer set search_path='' as $$
declare pin text;
begin
  if not private.has_role(p_shop,'{owner,employee}') then raise exception 'forbidden'; end if;
  if not private.hit('issue:'||auth.uid(),10,'1 minute') then raise exception 'rate_limited'; end if;
  pin:=lpad(((('x'||encode(extensions.gen_random_bytes(4),'hex'))::bit(32)::bigint)%1000000)::text,6,'0');
  delete from private.visit_pins where shop_id=p_shop and expires_at<now();
  insert into private.visit_pins values(p_shop,encode(extensions.digest(pin,'sha256'),'hex'),auth.uid(),now()+interval '2 minutes');
  return pin;
end$$;

-- returns NULL on a wrong PIN (no exception, so the rate-limit counter is kept)
create function public.redeem_visit_pin(p_shop uuid,p_pin text,p_key uuid) returns uuid
language plpgsql security definer set search_path='' as $$
declare staff uuid; c uuid:=private.my_customer();
begin
  if c is null then raise exception 'forbidden'; end if;
  if not private.hit('pin:'||auth.uid()||p_shop,5,'10 minutes') or not private.hit('pinshop:'||p_shop,60,'10 minutes') then return null; end if;
  delete from private.visit_pins where shop_id=p_shop and expires_at>now()
    and pin_hash=encode(extensions.digest(p_pin,'sha256'),'hex') returning issued_by into staff;
  if staff is null then return null; end if;
  return private.record_visit(p_shop,c,staff,'pin',p_key);
end$$;

revoke execute on all functions in schema public, private from public, anon, authenticated;
grant usage on schema private to authenticated;
grant execute on function private.is_admin(), private.has_role(uuid,public.shop_role[]), private.my_customer() to authenticated;
grant execute on function public.join_shop(text), public.create_shop(text,text,text), public.search_customers(uuid,text),
  public.confirm_visit(uuid,uuid,uuid), public.issue_visit_pin(uuid), public.redeem_visit_pin(uuid,text,uuid) to authenticated;
grant execute on function public.get_public_shop(text) to anon, authenticated;
