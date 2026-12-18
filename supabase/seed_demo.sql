-- DEMO DATA: 130 shops + 70 houses, 12 monthly bills each, with payments.
-- Inserts only. One DO block = one transaction: any error rolls everything back.
do $$
declare cur date := cur_month(); r_units int; r_bills int; bad int;
begin
  lock table units, collections, payments in share row exclusive mode;
  if exists(select 1 from units where code like 'DEMO-%') then
    raise exception 'Demo data already exists. Run cleanup_demo.sql first.';
  end if;

  -- 1. Units (codes do not use up your real unit number sequence)
  insert into units(code,type,name,contact,district,area,ward,address,details,charge,period,created_at)
  select code, t, nm, phone, (array['Almora','Ranikhet','Someshwar'])[1+n%3], area, 1+n%8,
    'Demo address '||n||', '||area,
    case when t='SHOP' then jsonb_build_object('demo',true,'shop-name',nm,'shop-owner-name',person,'shop-number','S-'||n,'shop-contact',phone)
         else jsonb_build_object('demo',true,'ho-owner-name',person,'ho-property-number','H-'||n,'ho-contact',phone) end,
    charge,'Monthly', ((cur - interval '11 months')::timestamp + n*interval '1 minute') at time zone 'Asia/Kolkata'
  from (
    select n, t, person, phone, area, charge,
      case when t='SHOP' then split_part(person,' ',2)||' '||(array['General Store','Sweets','Medical Hall','Hardware','Cloth House','Electricals','Tea Stall'])[1+n%7] else person end nm,
      'DEMO-'||t||'-'||lpad((case when t='SHOP' then n else n-130 end)::text,4,'0') code
    from (
      select n, case when n<=130 then 'SHOP' else 'HOU' end t,
        (array['Ramesh','Sunita','Mohan','Kamla','Deepak','Geeta','Harish','Pushpa','Naveen','Bhavna','Girish','Meena','Kishan','Rekha','Lalit','Hema'])[1+n%16]||' '||
        (array['Joshi','Pant','Bisht','Negi','Tiwari','Rawat','Pandey','Mehra','Adhikari','Bora','Sah'])[1+n%11] person,
        '00000'||lpad(n::text,5,'0') phone,
        (array['Masi','Dwarahat','Chaukhutia','Ranikhet','Bhikiyasain','Sult'])[1+n%6] area,
        case when n<=130 then 2000+(n%31)*100 else 300+(n%9)*50 end charge
      from generate_series(1,200) n) a) b;

  -- 2. Bills for the 12 months ending this month (Jan–Jun at the older 75% tariff)
  insert into collections(unit_id,month,charge)
  select u.id, (cur - (11-m)*interval '1 month')::date, case when m<6 then round(u.charge*0.75) else u.charge end
  from units u cross join generate_series(0,11) m where u.code like 'DEMO-%';

  -- 3. Payments, inserted in date order so receipt numbers follow the dates
  insert into payments(collection_id,amount,mode,paid_at)
  select id, case when part then round(charge/2) else charge end, (array['Cash','UPI','NetBanking'])[1+n%3],
    least(now()-interval '1 minute',
      (month::timestamp + (case when month=cur then (n*7)%extract(day from now() at time zone 'Asia/Kolkata')::int else (n*7)%25 end)*interval '1 day'
        + interval '10 hours' + n*interval '1 minute') at time zone 'Asia/Kolkata') as at
  from (
    select c.id, c.month, c.charge, s.n, s.age,
      (s.age=0 and s.n%29=3) or (s.age=3 and s.n%41=7) as part,
      (s.age=0 and s.n%8=0) or (s.age in(1,2) and s.n%37=5) as unpaid
    from collections c join units u on u.id=c.unit_id
    cross join lateral (select right(u.code,4)::int + case when u.type='HOU' then 130 else 0 end as n,
      ((extract(year from cur)-extract(year from c.month))*12+extract(month from cur)-extract(month from c.month))::int as age) s
    where u.code like 'DEMO-%') x
  where not unpaid
  order by at;

  -- 4. Verify before committing
  select count(*) into r_units from units where code like 'DEMO-%';
  select count(*) into r_bills from collections c join units u on u.id=c.unit_id where u.code like 'DEMO-%';
  select count(*) into bad from (select c.id from collections c join units u on u.id=c.unit_id join payments p on p.collection_id=c.id
    where u.code like 'DEMO-%' group by c.id,c.charge having sum(p.amount)>c.charge) z;
  if r_units<>200 or r_bills<>2400 or bad>0 then
    raise exception 'Verification failed (units %, bills %, overpaid %). Nothing was saved.', r_units, r_bills, bad;
  end if;
end $$;

-- Summary of DEMO data only
select count(distinct u.id) units, count(distinct c.id) bills, count(p.id) payments, sum(p.amount) total_collected
from units u join collections c on c.unit_id=u.id left join payments p on p.collection_id=c.id where u.code like 'DEMO-%';
