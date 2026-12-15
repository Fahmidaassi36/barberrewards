-- Owner manages employees (existing accounts only: no service-role key needed in the app)
create function public.list_staff(p_shop uuid)
returns table(user_id uuid,email text,role public.shop_role,active boolean)
language plpgsql stable security definer set search_path='' as $$
begin
  if not private.has_role(p_shop,'{owner}') then raise exception 'forbidden'; end if;
  return query select m.user_id,u.email::text,m.role,m.active from public.shop_members m
    join auth.users u on u.id=m.user_id where m.shop_id=p_shop order by m.role,u.email;
end$$;
create function public.add_employee(p_shop uuid,p_email text) returns void
language plpgsql security definer set search_path='' as $$
declare u uuid;
begin
  if not private.has_role(p_shop,'{owner}') then raise exception 'forbidden'; end if;
  select id into u from auth.users where lower(email)=lower(trim(p_email));
  if u is null then raise exception 'user_not_found'; end if;
  insert into public.shop_members(shop_id,user_id,role) values(p_shop,u,'employee')
    on conflict(shop_id,user_id) do update set active=true where public.shop_members.role='employee';
  insert into public.audit_logs(shop_id,actor_id,action,entity_id) values(p_shop,auth.uid(),'employee.added',u);
end$$;
create function public.set_employee_active(p_shop uuid,p_user uuid,p_active boolean) returns void
language plpgsql security definer set search_path='' as $$
begin
  if not private.has_role(p_shop,'{owner}') then raise exception 'forbidden'; end if;
  update public.shop_members set active=p_active where shop_id=p_shop and user_id=p_user and role='employee';
  insert into public.audit_logs(shop_id,actor_id,action,entity_id) values(p_shop,auth.uid(),'employee.active='||p_active,p_user);
end$$;
revoke execute on all functions in schema public from public, anon, authenticated;
grant execute on function public.list_staff(uuid), public.add_employee(uuid,text), public.set_employee_active(uuid,uuid,boolean),
  public.create_shop(text,text,text), public.find_similar_customers(uuid,text,text,text), public.create_customer(uuid,text,text,text,boolean),
  public.search_customers(uuid,text), public.find_customer_by_qr(text), public.confirm_visit(uuid,uuid,uuid,text) to authenticated;
grant execute on function public.get_public_shop(text) to anon, authenticated;
