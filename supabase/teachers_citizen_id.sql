-- ============================================================================
--  เลขบัตรประชาชนของบุคลากร (พาร์ท 0 ของ "ล็อกอินด้วยเลขบัตร + รหัสผ่าน")
--
--  วิธีรัน: Supabase Dashboard > SQL Editor > วางทั้งไฟล์ > Run
--  รันซ้ำได้ ไม่พัง · ต้องรัน multi_school_step3_rls.sql, staff_status.sql,
--  school_web_security_fix1.sql (can_manage_school) มาก่อนแล้ว
--
--  ทำไมแยกตาราง ไม่เพิ่มคอลัมน์ใน Teachers:
--    policy teachers_select ให้ "ทุกคนในโรงเรียน" อ่านแถว Teachers ได้ทั้งแถว
--    ถ้าใส่เลขบัตรไว้ใน Teachers ครูทุกคนจะเห็นเลขบัตรของทุกคน (ผิด PDPA)
--    และการ revoke สิทธิ์รายคอลัมน์จะทำให้ app ที่ select('*') พัง
--    → เก็บในตาราง "TeacherCitizenIds" แยก (1 แถวต่อ id_user)
--    → ไม่แตะตาราง / policy / ฟังก์ชันเดิมของระบบวันลาเลย app เดิมทำงานเหมือนเดิม
--
--  ใครเห็น / แก้ได้:
--    อ่าน  : เจ้าของบัญชี (ตัวเอง) · แอดมินโรงเรียนนั้น · super admin
--    เขียน : ผ่านฟังก์ชัน set_teacher_citizen_id() เท่านั้น (ไม่มี policy insert/update ตรง)
--            เจ้าของตั้งของตัวเองได้ · แอดมินโรงเรียน / super admin ตั้งให้คนในโรงเรียนได้
--    เว็บสาธารณะ / anon : ไม่เห็นเลย
--
--  เลขซ้ำ: 1 เลขบัตร = 1 บัญชี (ใช้เป็นตัวล็อกอิน)
--    ถ้าเลขนี้ผูกกับบัญชีที่ "พ้นสภาพแล้ว" (ย้าย / ลาออก / เกษียณ) จะย้ายมาบัญชีใหม่ให้อัตโนมัติ
--    (กรณีครูย้ายโรงเรียน: แถวเก่าเป็น transferred แถวใหม่ใช้เลขเดิมได้)
--    ถ้าผูกกับบัญชีที่ยังปฏิบัติงานอยู่ → ปฏิเสธ (ไม่บอกว่าเป็นของใคร / โรงเรียนไหน)
--
--  โรงเรียนทดลอง: ข้อมูลสมมุติใช้ demo_fake_citizen_id ซึ่งหลักตรวจสอบผิดเสมอ
--    จึงบันทึกเป็นเลขบัตรบุคลากรไม่ได้ (ตั้งใจ) ผู้ทดลองล็อกอินด้วยชื่อผู้ใช้ demo_ ต่อไป
-- ============================================================================


-- ----------------------------------------------------------------------------
-- 1) ตรวจเลขบัตร 13 หลัก + หลักตรวจสอบ (mod 11)
-- ----------------------------------------------------------------------------
create or replace function public.is_valid_thai_citizen_id(value text)
returns boolean
language sql
immutable
as $$
  select case
    when value is null or value !~ '^[0-9]{13}$' then false
    else (
      select ((11 - (sum(substr(value, i, 1)::int * (14 - i)) % 11)) % 10)
             = substr(value, 13, 1)::int
      from generate_series(1, 12) as g(i)
    )
  end;
$$;

grant execute on function public.is_valid_thai_citizen_id(text) to anon, authenticated;


-- ----------------------------------------------------------------------------
-- 2) ตาราง
-- ----------------------------------------------------------------------------
create table if not exists public."TeacherCitizenIds" (
  id_user     bigint primary key references public."Teachers"(id_user) on delete cascade,
  citizen_id  text not null,
  updated_at  timestamptz not null default now(),
  updated_by  bigint
);

alter table public."TeacherCitizenIds"
  drop constraint if exists teacher_citizen_ids_valid;
alter table public."TeacherCitizenIds"
  add constraint teacher_citizen_ids_valid
  check (public.is_valid_thai_citizen_id(citizen_id));

create unique index if not exists teacher_citizen_ids_citizen_uq
  on public."TeacherCitizenIds"(citizen_id);

comment on table public."TeacherCitizenIds" is
  'เลขบัตรประชาชนของบุคลากร (ข้อมูลส่วนบุคคล) — อ่านได้เฉพาะเจ้าของ / แอดมินโรงเรียน / super admin · เขียนผ่าน set_teacher_citizen_id()';


-- ----------------------------------------------------------------------------
-- 3) RLS — อ่านอย่างเดียว เขียนผ่านฟังก์ชัน
-- ----------------------------------------------------------------------------
alter table public."TeacherCitizenIds" enable row level security;

revoke all on public."TeacherCitizenIds" from anon;
revoke insert, update, delete on public."TeacherCitizenIds" from authenticated;
grant select on public."TeacherCitizenIds" to authenticated;

drop policy if exists teacher_citizen_ids_select on public."TeacherCitizenIds";
create policy teacher_citizen_ids_select on public."TeacherCitizenIds"
  for select to authenticated
  using (
    id_user = public.current_teacher_id()
    or exists (
      select 1 from public."Teachers" t
      where t.id_user = "TeacherCitizenIds".id_user
        and public.can_manage_school(t.id_school)
    )
  );


-- ----------------------------------------------------------------------------
-- 4) ตั้ง / ล้างเลขบัตร
--    p_citizen_id ว่าง / null = ลบเลขบัตรของคนนี้
--    รับเลขที่มีขีด / ช่องว่างได้ (ตัดทิ้งก่อนตรวจ)
-- ----------------------------------------------------------------------------
create or replace function public.set_teacher_citizen_id(p_id_user bigint, p_citizen_id text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_school   bigint;
  v_clean    text := regexp_replace(coalesce(p_citizen_id, ''), '[^0-9]', '', 'g');
  v_holder   bigint;
  v_holder_active boolean;
begin
  select id_school into v_school from "Teachers" where id_user = p_id_user;
  if not found then
    raise exception 'ไม่พบบุคลากร';
  end if;

  if not (p_id_user = public.current_teacher_id() or public.can_manage_school(v_school)) then
    raise exception 'ไม่มีสิทธิ์แก้เลขบัตรประชาชนของบุคลากรคนนี้';
  end if;

  if v_clean = '' then
    delete from "TeacherCitizenIds" where id_user = p_id_user;
    return;
  end if;

  if not public.is_valid_thai_citizen_id(v_clean) then
    raise exception 'เลขบัตรประชาชนไม่ถูกต้อง (ต้องเป็นตัวเลข 13 หลัก และหลักสุดท้ายถูกต้อง)';
  end if;

  select c.id_user, (t.employment_status = 'active')
    into v_holder, v_holder_active
  from "TeacherCitizenIds" c
  join "Teachers" t on t.id_user = c.id_user
  where c.citizen_id = v_clean;

  if v_holder is not null and v_holder <> p_id_user then
    if v_holder_active then
      raise exception 'เลขบัตรประชาชนนี้มีผู้ใช้งานอยู่แล้ว';
    end if;
    -- เจ้าของเดิมพ้นสภาพแล้ว (เช่น ย้ายโรงเรียน) → ย้ายเลขมาบัญชีนี้
    delete from "TeacherCitizenIds" where id_user = v_holder;
  end if;

  insert into "TeacherCitizenIds"(id_user, citizen_id, updated_at, updated_by)
  values (p_id_user, v_clean, now(), public.current_teacher_id())
  on conflict (id_user) do update
    set citizen_id = excluded.citizen_id,
        updated_at = now(),
        updated_by = excluded.updated_by;
end;
$$;

revoke all on function public.set_teacher_citizen_id(bigint, text) from public, anon;
grant execute on function public.set_teacher_citizen_id(bigint, text) to authenticated;


-- ----------------------------------------------------------------------------
-- 5) ตรวจผล
-- ----------------------------------------------------------------------------
select
  public.is_valid_thai_citizen_id('1101700203453') as ok_should_be_true,
  public.is_valid_thai_citizen_id('1101700203452') as bad_should_be_false,
  (select count(*) from public."TeacherCitizenIds") as rows_now;

insert into "SchemaMigrations"(name) values ('teachers_citizen_id.sql') on conflict do nothing;
