-- Removes ONLY units whose code starts with DEMO- and the rows linked to them.
-- One DO block = one transaction. Documents and storage are never touched.
do $$
declare ids uuid[]; n_pay int; n_bill int; n_unit int;
begin
  lock table units, collections, payments, documents in share row exclusive mode;
  select coalesce(array_agg(id),'{}') into ids from units where code like 'DEMO-%';
  if exists(select 1 from documents where unit_id=any(ids)) then
    raise exception 'A demo unit has an uploaded document. Nothing was removed; ask for help before continuing.';
  end if;
  delete from payments where collection_id in (select id from collections where unit_id=any(ids));
  get diagnostics n_pay = row_count;
  delete from collections where unit_id=any(ids);
  get diagnostics n_bill = row_count;
  delete from unit_history where unit_id=any(ids);
  delete from units where id=any(ids);
  get diagnostics n_unit = row_count;
  raise notice 'Removed % units, % bills, % payments', n_unit, n_bill, n_pay;
end $$;

select count(*) as demo_units_left from units where code like 'DEMO-%';
