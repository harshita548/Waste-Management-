create type app_role as enum ('admin','collector','viewer');
create table profiles(id uuid primary key references auth.users on delete cascade, full_name text not null default 'User', role app_role not null default 'viewer');
create table units(
 id uuid primary key default gen_random_uuid(), code text unique not null,
 type text not null check(type in('SHOP','HOU','TEN','INS')),
 name text not null check(length(trim(name))>0),
 contact text not null check(length(regexp_replace(contact,'\D','','g'))>=10),
 district text not null, area text not null, ward int not null check(ward between 1 and 8),
 address text not null check(length(trim(address))>0), details jsonb not null default '{}',
 charge numeric(12,2) not null check(charge>0), period text not null default 'Monthly',
 created_by uuid references profiles, created_at timestamptz not null default now(), deleted_at timestamptz);
create table collections(id uuid primary key default gen_random_uuid(), unit_id uuid not null references units, month date not null, charge numeric(12,2) not null, unique(unit_id,month));
create table payments(id uuid primary key default gen_random_uuid(), receipt_seq bigint generated always as identity, collection_id uuid not null references collections, amount numeric(12,2) not null check(amount<>0), mode text not null default 'Cash', paid_at timestamptz not null default now(), collected_by uuid references profiles);
create table documents(id uuid primary key default gen_random_uuid(), unit_id uuid not null references units, name text not null, path text not null unique, category text, size bigint, uploaded_at timestamptz default now());
create table unit_history(id bigint generated always as identity primary key, unit_id uuid references units, action text, old_data jsonb, new_data jsonb, changed_by uuid, changed_at timestamptz default now());
create index on payments(collection_id);
create sequence unit_code_seq;

create function my_role() returns app_role language sql stable security definer set search_path=public as $$select role from profiles where id=auth.uid()$$;
create function cur_month() returns date language sql stable as $$select date_trunc('month',now() at time zone 'Asia/Kolkata')::date$$;
create function new_user() returns trigger language plpgsql security definer set search_path=public as $$begin insert into profiles(id,full_name) values(new.id,coalesce(new.raw_user_meta_data->>'full_name',new.email,'User'));return new;end$$;
create trigger on_auth_user after insert on auth.users for each row execute function new_user();
create function log_unit() returns trigger language plpgsql security definer set search_path=public as $$begin insert into unit_history(unit_id,action,old_data,new_data,changed_by) values(new.id,tg_op,case when tg_op='UPDATE' then to_jsonb(old) end,to_jsonb(new),auth.uid());return new;end$$;
create trigger units_log after insert or update on units for each row execute function log_unit();

create function open_month() returns void language plpgsql security definer set search_path=public as $$begin
 if coalesce(my_role() in('admin','collector'),false) then
  insert into collections(unit_id,month,charge) select id,cur_month(),charge from units where deleted_at is null on conflict do nothing;
 end if;end$$;

-- create (p_id null) or update a unit; p_paid = total paid for the current month
create function save_unit(p_id uuid, p jsonb, p_paid numeric) returns uuid language plpgsql security definer set search_path=public as $$
declare u units; c collections; had numeric;
begin
 if not coalesce(my_role() in('admin','collector'),false) then raise exception 'You do not have permission to edit records'; end if;
 if p_paid<0 or p_paid>(p->>'charge')::numeric then raise exception 'Amount paid must be between 0 and the charge'; end if;
 if p_id is null then
  insert into units(code,type,name,contact,district,area,ward,address,details,charge,period,created_by)
  values((p->>'type')||'-'||lpad(nextval('unit_code_seq')::text,4,'0'),p->>'type',p->>'name',p->>'contact',p->>'district',p->>'area',(p->>'ward')::int,p->>'address',p->'details',(p->>'charge')::numeric,p->>'period',auth.uid()) returning * into u;
 else
  update units set name=p->>'name',contact=p->>'contact',district=p->>'district',area=p->>'area',ward=(p->>'ward')::int,address=p->>'address',details=p->'details',charge=(p->>'charge')::numeric,period=p->>'period'
  where id=p_id and deleted_at is null returning * into u;
  if not found then raise exception 'Record not found'; end if;
 end if;
 insert into collections(unit_id,month,charge) values(u.id,cur_month(),u.charge) on conflict(unit_id,month) do update set charge=excluded.charge returning * into c;
 select coalesce(sum(amount),0) into had from payments where collection_id=c.id;
 if p_paid<had and my_role()<>'admin' then raise exception 'Only an admin can reverse a payment'; end if;
 if p_paid<>had then insert into payments(collection_id,amount,collected_by) values(c.id,p_paid-had,auth.uid()); end if;
 return u.id;
end$$;

create function mark_done(p_id uuid) returns void language plpgsql security definer set search_path=public as $$
declare c collections; due numeric;
begin
 if not coalesce(my_role() in('admin','collector'),false) then raise exception 'You do not have permission to record payments'; end if;
 perform 1 from units where id=p_id and deleted_at is null; if not found then raise exception 'Record not found'; end if;
 perform open_month();
 select * into c from collections where unit_id=p_id and month=cur_month() for update;
 select c.charge-coalesce(sum(amount),0) into due from payments where collection_id=c.id;
 if due>0 then insert into payments(collection_id,amount,collected_by) values(c.id,due,auth.uid()); end if;
end$$;

create function delete_unit(p_id uuid) returns void language plpgsql security definer set search_path=public as $$begin
 if my_role() is distinct from 'admin' then raise exception 'Only an admin can delete records'; end if;
 update units set deleted_at=now() where id=p_id;end$$;

do $$declare t text;begin foreach t in array array['profiles','units','collections','payments','documents','unit_history'] loop
 execute format('alter table %I enable row level security',t);
 execute format('revoke all on %I from anon, authenticated',t);
 execute format('grant select on %I to authenticated',t);
end loop;end$$;
create policy p_read on profiles for select to authenticated using(id=auth.uid() or my_role()='admin');
create policy u_read on units for select to authenticated using(my_role() is not null and deleted_at is null);
create policy c_read on collections for select to authenticated using(my_role() is not null);
create policy pay_read on payments for select to authenticated using(my_role() is not null);
create policy d_read on documents for select to authenticated using(my_role() is not null);
create policy h_read on unit_history for select to authenticated using(my_role() in('admin','collector'));
grant insert on documents to authenticated;
create policy d_add on documents for insert to authenticated with check(my_role() in('admin','collector'));
revoke execute on function save_unit,mark_done,delete_unit,open_month from public, anon;
grant execute on function save_unit,mark_done,delete_unit,open_month to authenticated;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('documents','documents',false,5242880,array['application/pdf']);
create policy doc_get on storage.objects for select to authenticated using(bucket_id='documents' and public.my_role() is not null);
create policy doc_put on storage.objects for insert to authenticated with check(bucket_id='documents' and public.my_role() in('admin','collector'));
