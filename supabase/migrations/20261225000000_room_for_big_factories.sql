-- ProFrame — room for big factories.
--
-- Run after 20261013000000_accounts_and_approvals.sql, whole, as it is.
--
-- 1. A design's history keeps its last three versions, not every one. The
--    application keeps a design a moment after each change, so every change
--    was a whole copy of it kept for good — thirty and more a design, which
--    was nearly all of what the database held.
-- 2. What a list of designs needs — when each was made and last changed, and
--    who it was typed for — is a column, so listing thousands of designs
--    never opens one.
-- 3. Whose factory it is is asked once a question, not once a row.
-- 4. Every change in a factory has a number, one more than the last. A device
--    remembers the number it has seen and asks only for what came after, so
--    keeping a phone, a laptop and an iPad in step costs a few letters a
--    time however many designs there are.

-- ------------------------------------------------------ 1. the history

-- The versions of one design no longer needed: every one but its last three,
-- except
--   * what an approved request made — a decision, kept for good;
--   * the version a request still waiting was drawn from, which the owner is
--     shown beside it.
create function private.trim_history(
  p_factory uuid, p_design text, p_latest integer
) returns void
language sql security definer set search_path = '' as $$
  delete from public.design_revisions v
   where v.factory_id = p_factory and v.design_id = p_design
     and v.revision <= p_latest - 3
     and v.source = 'owner'
     and not exists (
       select 1 from public.requests r
        where r.factory_id = p_factory and r.design_id = p_design
          and r.status = 'pending' and r.base_revision = v.revision);
$$;

create or replace function private.design_history() returns trigger
language plpgsql security definer set search_path = '' as $$
#variable_conflict use_column
begin
  if tg_op = 'INSERT' or new.data is distinct from old.data then
    insert into public.design_revisions
      (factory_id, design_id, revision, data, changed_by, source, request_id)
    values (new.factory_id, new.id, new.revision, new.data, auth.uid(),
            coalesce(nullif(current_setting('proframe.source', true), ''), 'owner'),
            nullif(current_setting('proframe.request', true), '')::uuid)
    on conflict do nothing;
    perform private.trim_history(new.factory_id, new.id, new.revision);
  end if;
  return new;
end $$;

revoke all on function private.trim_history(uuid, text, integer)
  from public, anon, authenticated;

-- What was kept before this was run.
select private.trim_history(factory_id, id, revision) from public.designs;

create index requests_design on public.requests (factory_id, design_id)
  where status = 'pending';

-- ------------------------------------------------------- 2. the listing

alter table public.designs
  add column made_at text generated always as (data ->> 'createdAt') stored,
  add column edited_at text generated always as (data ->> 'updatedAt') stored,
  add column made_for text generated always as (data ->> 'customer') stored;

-- ------------------------------------------------ 3. whose factory it is

alter policy customers_owner on public.customers
  using (factory_id = (select private.owned_factory()));
alter policy designs_owner on public.designs
  using (factory_id = (select private.owned_factory()));
alter policy revisions_owner on public.design_revisions
  using (factory_id = (select private.owned_factory()));
alter policy documents_owner on public.factory_documents
  using (factory_id = (select private.owned_factory()));

-- ------------------------------------------- 4. what changed since when

alter table public.factories add column changes bigint not null default 0;
alter table public.customers add column change bigint not null default 0;
alter table public.designs add column change bigint not null default 0;
alter table public.factory_documents
  add column change bigint not null default 0,
  -- Taken off rather than deleted, so another device can be told.
  add column deleted_at timestamptz;

-- The factory's row is held from here until the change is kept, so the
-- numbers are given in the order the changes are kept: a device that has
-- seen number twelve has seen everything up to twelve.
create function private.number_change() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update public.factories set changes = changes + 1
   where id = new.factory_id returning changes into new.change;
  return new;
end $$;
revoke all on function private.number_change() from public, anon, authenticated;

create trigger customers_change before insert or update on public.customers
  for each row execute function private.number_change();
create trigger designs_change before insert or update on public.designs
  for each row execute function private.number_change();
create trigger documents_change before insert or update on public.factory_documents
  for each row execute function private.number_change();

create index customers_changed on public.customers (factory_id, change);
create index designs_changed on public.designs (factory_id, change);
create index documents_changed on public.factory_documents (factory_id, change);

create or replace function public.owner_put_document(
  p_key text, p_value text, p_expected integer
) returns integer
language plpgsql volatile security definer set search_path = '' as $$
#variable_conflict use_column
declare
  o public.accounts := private.owner();
  v public.factory_documents;
begin
  select * into v from public.factory_documents
   where factory_id = o.factory_id and key = p_key for update;
  if not found then
    insert into public.factory_documents (factory_id, key, value, updated_by)
    values (o.factory_id, p_key, p_value, o.user_id);
    return 1;
  end if;
  if v.deleted_at is null and v.revision is distinct from p_expected then
    raise exception 'PF:conflict';
  end if;
  update public.factory_documents
     set value = p_value, revision = v.revision + 1, deleted_at = null,
         updated_at = now(), updated_by = o.user_id
   where factory_id = o.factory_id and key = p_key;
  return v.revision + 1;
end $$;

create or replace function public.owner_delete_document(p_key text) returns void
language plpgsql volatile security definer set search_path = '' as $$
#variable_conflict use_column
declare
  o public.accounts := private.owner();
begin
  update public.factory_documents
     set value = '', deleted_at = now(), updated_at = now(), updated_by = o.user_id
   where factory_id = o.factory_id and key = p_key and deleted_at is null;
end $$;
