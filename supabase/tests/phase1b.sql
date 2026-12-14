\set ON_ERROR_STOP 0
reset role;
alter table auth.users add column if not exists email text;
update auth.users set email='u'||right(id::text,1)||'@x.tn';
select id as a from shops where slug='shop-a' \gset
\echo EXPECT migrated customer BR-00001, 2 visits
select client_code,first_name,last_name from customers;
set test.uid='00000000-0000-0000-0000-000000000002'; set role authenticated;
\echo EXPECT created (no phone), duplicates, created (forced, same name), created (with phone)
select create_customer(:'a','Ali','Ben')->>'status';
select create_customer(:'a','Ali','Ben')->>'status';
select create_customer(:'a','Ali','Ben',null,true)->>'status';
select create_customer(:'a','Sami','Trabelsi','22 333 444')->>'status';
\echo EXPECT 2 (search ali) ; 1 (by phone) ; BR-00004 for code search
select count(*) from search_customers(:'a','ali');
select count(*) from search_customers(:'a','333');
select first_name from search_customers(:'a','br-00004');
select qr_token as tok from customers where first_name='Sami' \gset
select id as cid from find_customer_by_qr(:'tok') \gset
\echo EXPECT visit uuid, then visit_count 1
select confirm_visit(:'a',:'cid',gen_random_uuid()) is not null;
select visit_count from search_customers(:'a','sami');
\echo ---- other shop owner
set test.uid='00000000-0000-0000-0000-000000000003';
\echo EXPECT 0 customers visible, 0 QR rows, forbidden, forbidden, UPDATE 0
select count(*) from customers;
select count(*) from find_customer_by_qr(:'tok');
select create_customer(:'a','Hack','Er');
select confirm_visit(:'a',:'cid',gen_random_uuid());
update customers set first_name='X';
\echo EXPECT permission denied (delete), (changing shop_id)
delete from customers;
update customers set shop_id=gen_random_uuid();
