create function public.admin_list_shops()
returns table(id uuid,name text,slug text,status text,owner_email text,clients bigint,visits bigint,created_at timestamptz)
language plpgsql stable security definer set search_path='' as $$
begin
  if not private.is_admin() then raise exception 'forbidden'; end if;
  return query select s.id,s.name,s.slug,s.status,
    (select u.email::text from public.shop_members m join auth.users u on u.id=m.user_id
       where m.shop_id=s.id and m.role='owner' order by m.created_at limit 1),
    (select count(*) from public.customers c where c.shop_id=s.id),
    (select count(*) from public.visits v where v.shop_id=s.id), s.created_at
  from public.shops s order by s.created_at desc;
end$$;
create function public.admin_set_shop_status(p_shop uuid,p_status text) returns void
language plpgsql security definer set search_path='' as $$
begin
  if not private.is_admin() then raise exception 'forbidden'; end if;
  if p_status not in('active','suspended') then raise exception 'invalid_status'; end if;
  update public.shops set status=p_status where id=p_shop;
  insert into public.audit_logs(shop_id,actor_id,action) values(p_shop,auth.uid(),'shop.'||p_status);
end$$;
revoke execute on function public.admin_list_shops(), public.admin_set_shop_status(uuid,text) from public, anon, authenticated;
grant execute on function public.admin_list_shops(), public.admin_set_shop_status(uuid,text) to authenticated;
