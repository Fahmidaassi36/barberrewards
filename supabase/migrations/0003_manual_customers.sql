-- Customers no longer sign up: the barber creates them. Staff still log in (email + password).
create extension if not exists pg_trgm with schema extensions;
drop trigger if exists on_auth_user on auth.users;
create or replace function private.new_user() returns trigger language plpgsql security definer set search_path='' as $$
begin
  insert into public.profiles(id,full_name,phone)
    values(new.id, coalesce(nullif(trim(new.raw_user_meta_data->>'full_name'),''),'Utilisateur'), new.phone);
  return new;
end$$;
create trigger on_auth_user after insert on auth.users for each row execute function private.new_user();

-- policies/functions tied to customer accounts
drop policy c_read on customers; drop policy shop_read on shops; drop policy ref_read on referrals; drop policy red_read on redemptions;
drop policy r on shop_customers; drop policy r on visits; drop policy r on rewards; drop policy r on game_attempts;
drop function public.join_shop(text), public.issue_visit_pin(uuid), public.redeem_visit_pin(uuid,text,uuid),
  public.search_customers(uuid,text), public.create_shop(text,text,text), public.confirm_visit(uuid,uuid,uuid);
drop table private.visit_pins;

-- customers becomes the per-shop customer record (existing rows are kept and back-filled)
alter table shops add next_client_no int not null default 1;
alter table customers add shop_id uuid references shops, add first_name text, add last_name text, add phone text,
  add client_code text, add qr_token text not null default encode(extensions.gen_random_bytes(24),'hex');
update customers c set shop_id=s.shop_id from (select distinct on(customer_id) customer_id,shop_id from shop_customers order by customer_id,created_at) s where s.customer_id=c.id;
update customers c set first_name=coalesce(nullif(split_part(p.full_name,' ',1),''),'-'),
  last_name=coalesce(nullif(trim(substr(p.full_name,length(split_part(p.full_name,' ',1))+1)),''),'-'), phone=p.phone
  from profiles p where p.id=c.user_id;
delete from customers where shop_id is null;   -- empty rows auto-created for staff accounts
update customers c set client_code='BR-'||lpad(n.rn::text,5,'0') from
  (select id,row_number() over(partition by shop_id order by created_at,id) rn from customers) n where n.id=c.id;
update shops s set next_client_no=coalesce((select count(*)+1 from customers c where c.shop_id=s.id),1);
alter table customers drop column user_id, alter column shop_id set not null, alter column first_name set not null,
  alter column last_name set not null, alter column client_code set not null,
  add unique(shop_id,client_code), add unique(shop_id,id), add unique(qr_token),
  add check(phone is null or phone ~ '^[0-9+ ()-]{6,20}$');
alter table shop_customers add foreign key(shop_id,customer_id) references customers(shop_id,id);
alter table visits drop constraint visits_method_check, add check(method in('dashboard','qr','pin'));
create index on customers(shop_id,last_name,first_name);
create index customers_name_trgm on customers using gin((lower(first_name||' '||last_name)) extensions.gin_trgm_ops);

drop function private.my_customer() cascade;
grant update(first_name,last_name,phone) on customers to authenticated;
create policy c_read on customers for select to authenticated using(private.has_role(shop_id,'{owner,employee}') or private.is_admin());
create policy c_upd on customers for update to authenticated
  using(private.has_role(shop_id,'{owner,employee}')) with check(private.has_role(shop_id,'{owner,employee}'));
create policy shop_read on shops for select to authenticated using(private.is_admin()
  or exists(select 1 from shop_members m where m.shop_id=shops.id and m.user_id=auth.uid() and m.active));
do $$ declare t text; begin
  foreach t in array array['shop_customers','visits','rewards','game_attempts','referrals','redemptions'] loop
    execute format($f$create policy r on public.%I for select to authenticated
      using(private.has_role(shop_id,'{owner,employee}') or private.is_admin())$f$,t);
  end loop;
end$$;

create function public.create_shop(p_name text,p_slug text,p_owner_email text) returns uuid
language plpgsql security definer set search_path='' as $$
declare s uuid; o uuid;
begin
  if not private.is_admin() then raise exception 'forbidden'; end if;
  select id into o from auth.users where lower(email)=lower(p_owner_email);
  if o is null then raise exception 'owner_not_found'; end if;
  insert into public.shops(name,slug) values(p_name,p_slug) returning id into s;
  insert into public.shop_members(shop_id,user_id,role) values(s,o,'owner');
  insert into public.audit_logs(shop_id,actor_id,action) values(s,auth.uid(),'shop.created');
  return s;
end$$;

create function public.find_similar_customers(p_shop uuid,p_first text,p_last text,p_phone text default null)
returns table(id uuid,first_name text,last_name text,phone text,client_code text)
language plpgsql stable security definer set search_path='' as $$
begin
  if not private.has_role(p_shop,'{owner,employee}') then raise exception 'forbidden'; end if;
  return query select c.id,c.first_name,c.last_name,c.phone,c.client_code from public.customers c
    where c.shop_id=p_shop and (
      extensions.similarity(lower(c.first_name||' '||c.last_name),lower(trim(p_first)||' '||trim(p_last)))>=0.6
      or (nullif(p_phone,'') is not null and regexp_replace(c.phone,'\D','','g')=regexp_replace(p_phone,'\D','','g')))
    order by c.last_name limit 10;
end$$;

-- first call (p_force=false) may return {status:'duplicates'}; the barber then picks one or calls again with p_force=true
create function public.create_customer(p_shop uuid,p_first text,p_last text,p_phone text default null,p_force boolean default false)
returns jsonb language plpgsql security definer set search_path='' as $$
declare f text:=trim(p_first); l text:=trim(p_last); ph text:=nullif(trim(coalesce(p_phone,'')),''); n int; c public.customers; m jsonb;
begin
  if not private.has_role(p_shop,'{owner,employee}') then raise exception 'forbidden'; end if;
  if f='' or l='' or length(f)>60 or length(l)>60 or (ph is not null and ph !~ '^[0-9+ ()-]{6,20}$') then raise exception 'invalid_input'; end if;
  if not private.hit('cust:'||auth.uid(),30,'1 minute') then raise exception 'rate_limited'; end if;
  if not p_force then
    select coalesce(jsonb_agg(to_jsonb(s)),'[]') into m from public.find_similar_customers(p_shop,f,l,ph) s;
    if m<>'[]'::jsonb then return jsonb_build_object('status','duplicates','matches',m); end if;
  end if;
  update public.shops set next_client_no=next_client_no+1 where id=p_shop returning next_client_no-1 into n;
  insert into public.customers(shop_id,first_name,last_name,phone,client_code)
    values(p_shop,f,l,ph,'BR-'||lpad(n::text,5,'0')) returning * into c;
  insert into public.shop_customers(shop_id,customer_id) values(p_shop,c.id);
  insert into public.audit_logs(shop_id,actor_id,action,entity_id) values(p_shop,auth.uid(),'customer.created',c.id);
  return jsonb_build_object('status','created','customer',
    jsonb_build_object('id',c.id,'client_code',c.client_code,'qr_token',c.qr_token));
end$$;

create function public.search_customers(p_shop uuid,p_q text)
returns table(id uuid,first_name text,last_name text,phone text,client_code text,visit_count int,points int)
language plpgsql stable security definer set search_path='' as $$
begin
  if not private.has_role(p_shop,'{owner,employee}') then raise exception 'forbidden'; end if;
  return query select c.id,c.first_name,c.last_name,c.phone,c.client_code,s.visit_count,s.points
    from public.customers c join public.shop_customers s on s.customer_id=c.id
    where c.shop_id=p_shop and (strpos(lower(c.first_name),lower(trim(p_q)))>0 or strpos(lower(c.last_name),lower(trim(p_q)))>0
      or strpos(coalesce(c.phone,''),trim(p_q))>0 or strpos(lower(c.client_code),lower(trim(p_q)))>0)
    order by c.last_name,c.first_name limit 50;
end$$;

-- QR holds only the random token; returns nothing unless the caller is staff of that customer's shop
create function public.find_customer_by_qr(p_token text)
returns table(id uuid,shop_id uuid,first_name text,last_name text,phone text,client_code text,visit_count int,points int)
language sql stable security definer set search_path='' as $$
  select c.id,c.shop_id,c.first_name,c.last_name,c.phone,c.client_code,s.visit_count,s.points
  from public.customers c join public.shop_customers s on s.customer_id=c.id
  where c.qr_token=p_token and private.has_role(c.shop_id,'{owner,employee}')$$;

create or replace function private.record_visit(s uuid,c uuid,staff uuid,m text,k uuid) returns uuid
language plpgsql security definer set search_path='' as $$
declare sc public.shop_customers; h int; v uuid;
begin
  select * into sc from public.shop_customers where shop_id=s and customer_id=c for update;
  if not found then raise exception 'not_a_customer'; end if;
  select id into v from public.visits where shop_id=s and idempotency_key=k and customer_id=c;
  if v is not null then return v; end if;
  select min_visit_hours into h from public.shops where id=s;
  if sc.last_visit_at > now()-make_interval(hours=>h) then raise exception 'too_soon'; end if;
  insert into public.visits(shop_id,customer_id,confirmed_by,method,idempotency_key) values(s,c,staff,m,k) returning id into v;
  update public.shop_customers set visit_count=visit_count+1,last_visit_at=now() where id=sc.id;
  insert into public.audit_logs(shop_id,actor_id,action,entity_id) values(s,staff,'visit.'||m,v);
  return v;
end$$;
create function public.confirm_visit(p_shop uuid,p_customer uuid,p_key uuid,p_method text default 'qr') returns uuid
language plpgsql security definer set search_path='' as $$
begin
  if not private.has_role(p_shop,'{owner,employee}') then raise exception 'forbidden'; end if;
  if not private.hit('visit:'||auth.uid(),30,'1 minute') then raise exception 'rate_limited'; end if;
  return private.record_visit(p_shop,p_customer,auth.uid(),p_method,p_key);
end$$;

revoke execute on all functions in schema public from public, anon, authenticated;
grant execute on function public.create_shop(text,text,text), public.find_similar_customers(uuid,text,text,text),
  public.create_customer(uuid,text,text,text,boolean), public.search_customers(uuid,text), public.find_customer_by_qr(text),
  public.confirm_visit(uuid,uuid,uuid,text) to authenticated;
grant execute on function public.get_public_shop(text) to anon, authenticated;
grant execute on function private.is_admin(), private.has_role(uuid,public.shop_role[]) to authenticated;
