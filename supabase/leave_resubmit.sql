-- ============================================================================
--  ใบลาที่ไม่อนุมัติ: ผู้ลาแก้ไขแล้ว "ส่งใหม่" ได้ (app มือถือแบบใหม่)
--
--  วิธีรัน: Supabase Dashboard > SQL Editor > วางทั้งไฟล์ > Run  (รันซ้ำได้)
--  ต้องรัน admin_role_by_id.sql และ push_for_everyone.sql มาก่อนแล้ว
--
--  1) guard_leave_approval — เพิ่มข้อยกเว้นเดียว: ผู้ลาเปลี่ยนสถานะจาก
--     "ยังไม่ส่ง" → "รอพิจารณา" ได้ ที่เหลือห้ามเหมือนเดิม
--     (อนุมัติเอง / ใส่เลขรับเอง / แตะใบที่อนุมัติแล้ว ยังทำไม่ได้)
--     แก้ได้เฉพาะใบของตัวเองตาม policy leaves_update เดิม
--  2) notify_leave_resubmit — ส่งใหม่แล้วแจ้งกระดิ่งผู้ดูแลระบบของโรงเรียน
--
--  app PC และมือถือแบบเดิมไม่ได้ส่งค่าสถานะตอนแก้ไข จึงทำงานเหมือนเดิม
-- ============================================================================

create or replace function public.guard_leave_approval()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  pending constant text[] := array['รอพิจารณา', 'ยังไม่ส่ง'];
  row_status text;
  col text;
begin
  if auth.uid() is null or public.is_admin() then
    return coalesce(new, old);
  end if;

  if tg_op = 'INSERT' then
    row_status := to_jsonb(new) ->> 'status';
    if row_status is not null and not (row_status = any (pending)) then
      raise exception 'สถานะ "%" ตั้งได้เฉพาะผู้ดูแลระบบ', row_status;
    end if;
    foreach col in array array['receiveNumber', 'receiveDate', 'receiveTime'] loop
      if coalesce(to_jsonb(new) ->> col, '') <> '' then
        raise exception 'เลขรับใบลากำหนดได้เฉพาะผู้ดูแลระบบ';
      end if;
    end loop;
    return new;
  end if;

  -- UPDATE / DELETE: ใบที่อนุมัติแล้วแตะไม่ได้
  row_status := to_jsonb(old) ->> 'status';
  if row_status is not null and not (row_status = any (pending)) then
    raise exception 'ใบลาที่ดำเนินการแล้ว แก้ไขหรือลบได้เฉพาะผู้ดูแลระบบ';
  end if;

  if tg_op = 'UPDATE' then
    foreach col in array array['status', 'receiveNumber', 'receiveDate', 'receiveTime'] loop
      if (to_jsonb(new) -> col) is distinct from (to_jsonb(old) -> col) then
        -- ข้อยกเว้นเดียว: ส่งใบที่ไม่อนุมัติกลับไปพิจารณาใหม่
        if col = 'status'
           and row_status = 'ยังไม่ส่ง'
           and (to_jsonb(new) ->> 'status') = 'รอพิจารณา' then
          continue;
        end if;
        raise exception 'อนุมัติหรือเปลี่ยนสถานะใบลาได้เฉพาะผู้ดูแลระบบ';
      end if;
    end loop;
    return new;
  end if;

  return old;
end;
$$;


create or replace function public.notify_leave_resubmit()
returns trigger
language plpgsql security definer set search_path = public
as $$
declare
  leave     jsonb := to_jsonb(new);
  owner     record;
  type_name text;
  start_d   date;
  end_d     date;
  actor     bigint := public.current_teacher_id();
begin
  -- เฉพาะเจ้าของส่งใบที่ไม่อนุมัติกลับมาใหม่
  if (to_jsonb(old) ->> 'status') is distinct from 'ยังไม่ส่ง'
     or (leave ->> 'status') is distinct from 'รอพิจารณา'
     or actor is distinct from new.id_user then
    return new;
  end if;

  select id_user, id_school, coalesce(to_jsonb(t) ->> 'fullName', '-') as name
    into owner
  from "Teachers" t where t.id_user = new.id_user;
  if not found then
    return new;
  end if;

  select coalesce(to_jsonb(lt) ->> 'leaveName', to_jsonb(lt) ->> 'Value')
    into type_name
  from "LeaveTypes" lt
  where (to_jsonb(lt) ->> 'id_leaveType') = leave ->> 'id_leaveType'
  limit 1;

  start_d := nullif(leave ->> 'startDate', '')::date;
  end_d   := coalesce(nullif(leave ->> 'endDate', '')::date, start_d);

  insert into "AppNotifications"
    (id_school, recipient_id, type, title, body, ref_table, ref_id, actor_id)
  select owner.id_school,
         a.id_user,
         'leave_new',
         owner.name || ' แก้ไขและส่ง' || coalesce(type_name, 'ใบลา') || 'ใหม่',
         concat_ws(' · ',
           case
             when start_d is null then null
             when end_d = start_d then public.thai_short_date(start_d)
             else public.thai_short_date(start_d) || ' – ' || public.thai_short_date(end_d)
           end,
           nullif(leave ->> 'reason', '')),
         'Leaves',
         (leave ->> 'id_leaves')::bigint,
         actor
  from "Teachers" a
  where a.id_school = owner.id_school
    and a.id_role = 22
    and a.id_user <> owner.id_user;

  return new;
exception when others then
  raise warning 'notify_leave_resubmit: %', sqlerrm;
  return new;
end;
$$;

drop trigger if exists notify_leave_resubmit on public."Leaves";
create trigger notify_leave_resubmit
  after update of status on public."Leaves"
  for each row execute function public.notify_leave_resubmit();

-- ฟังก์ชันของ trigger ไม่ต้องให้ใครเรียกตรง
revoke all on function public.notify_leave_resubmit() from public, anon, authenticated;

insert into "SchemaMigrations"(name) values ('leave_resubmit.sql') on conflict do nothing;

-- ตรวจผล — ทั้งสองช่องต้องเป็น 1
select (select count(*) from pg_trigger
         where tgname = 'guard_leave_approval' and not tgisinternal)  as trigger_กันอนุมัติเอง,
       (select count(*) from pg_trigger
         where tgname = 'notify_leave_resubmit' and not tgisinternal) as trigger_แจ้งส่งใหม่;
