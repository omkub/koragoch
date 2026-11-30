-- ============================================================================
--  เข้าระบบด้วยเลขบัตรประชาชนอย่างเดียว (ไม่ใช้รหัสผ่าน) — พาร์ท 0: SQL ตั้งค่า
--
--  วิธีรัน: Supabase Dashboard > SQL Editor > วางทั้งไฟล์ > Run
--  รันซ้ำได้ ไม่พัง · ต้องรัน teachers_citizen_id.sql, teachers_citizen_login.sql,
--  school_web_security_fix1.sql (can_manage_school) มาก่อนแล้ว
--
--  ⚠️ ความเสี่ยง (เจ้าของระบบรับทราบแล้ว 2026-12-01):
--     เลขบัตรประชาชนไม่ใช่ความลับ — ใครรู้เลขบัตรของครู เข้าเป็นครูคนนั้นได้
--     จึงมีตัวกันดังนี้:
--     1) สวิตช์รายโรงเรียน ค่าเริ่มต้น "ปิด" — แอดมินโรงเรียนต้องเปิดเอง
--     2) แอดมิน (22) / ผู้บริหาร (24) / super admin ต้องใส่รหัสผ่านเสมอ
--        แม้โรงเรียนเปิดสวิตช์ (citizen_only_login_allowed คืน false)
--     3) บันทึกทุกครั้งที่เข้าด้วยเลขบัตร (CitizenLoginLog) ให้แอดมินตรวจย้อนหลัง
--
--  ใช้เฉพาะ "ระบบใหม่" (web central/ + app มือถือแบบใหม่) ผ่าน Edge Function
--  citizen-login — ระบบเดิม (ชื่อผู้ใช้ + รหัสผ่าน) ไม่เปลี่ยน ไม่แตะตารางเดิม
-- ============================================================================


-- ----------------------------------------------------------------------------
-- 1) สวิตช์รายโรงเรียน (ไม่มีแถว = ปิด)
-- ----------------------------------------------------------------------------
create table if not exists public."SchoolCitizenLoginSettings" (
  id_school             bigint primary key,
  citizen_only_enabled  boolean not null default false,
  updated_at            timestamptz not null default now(),
  updated_by            bigint
);

comment on table public."SchoolCitizenLoginSettings" is
  'สวิตช์ "เข้าด้วยเลขบัตรอย่างเดียว" ของแต่ละโรงเรียน (ไม่มีแถว = ปิด) · แก้ผ่าน set_citizen_only_login()';

alter table public."SchoolCitizenLoginSettings" enable row level security;
revoke all on public."SchoolCitizenLoginSettings" from anon;
revoke insert, update, delete on public."SchoolCitizenLoginSettings" from authenticated;
grant select on public."SchoolCitizenLoginSettings" to authenticated;

drop policy if exists school_citizen_login_settings_select on public."SchoolCitizenLoginSettings";
create policy school_citizen_login_settings_select on public."SchoolCitizenLoginSettings"
  for select to authenticated
  using (public.can_see_school(id_school));


create or replace function public.set_citizen_only_login(p_id_school bigint, p_enabled boolean)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.can_manage_school(p_id_school) then
    raise exception 'ไม่มีสิทธิ์ตั้งค่าการเข้าระบบของโรงเรียนนี้';
  end if;

  insert into "SchoolCitizenLoginSettings"(id_school, citizen_only_enabled, updated_at, updated_by)
  values (p_id_school, coalesce(p_enabled, false), now(), public.current_teacher_id())
  on conflict (id_school) do update
    set citizen_only_enabled = excluded.citizen_only_enabled,
        updated_at = now(),
        updated_by = excluded.updated_by;
end;
$$;

revoke all on function public.set_citizen_only_login(bigint, boolean) from public, anon;
grant execute on function public.set_citizen_only_login(bigint, boolean) to authenticated;


-- ----------------------------------------------------------------------------
-- 2) คนนี้เข้าด้วยเลขบัตรอย่างเดียวได้ไหม — ใช้โดย Edge Function (service_role) เท่านั้น
--    ได้เมื่อ: ยังปฏิบัติงาน + โรงเรียนเปิดสวิตช์ + ไม่ใช่แอดมิน / ผู้บริหาร / super admin
-- ----------------------------------------------------------------------------
create or replace function public.citizen_only_login_allowed(p_id_user bigint)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce((
    select public.staff_is_working(t.employment_status, t.left_date)
       and coalesce(t.is_super_admin, false) = false
       and coalesce(t.id_role, 0) not in (22, 24)
       and coalesce(s.citizen_only_enabled, false)
    from "Teachers" t
    left join "SchoolCitizenLoginSettings" s on s.id_school = t.id_school
    where t.id_user = p_id_user
  ), false);
$$;

revoke all on function public.citizen_only_login_allowed(bigint) from public, anon, authenticated;


-- ----------------------------------------------------------------------------
-- 3) ประวัติการเข้าด้วยเลขบัตร (สำเร็จเท่านั้น — ครั้งที่ไม่ผ่านอยู่ใน CitizenLoginAttempts)
--    method: citizen_only = ไม่ใช้รหัสผ่าน · citizen_password = เลขบัตร + รหัสผ่าน
-- ----------------------------------------------------------------------------
create table if not exists public."CitizenLoginLog" (
  id          bigint generated always as identity primary key,
  id_user     bigint not null,
  id_school   bigint,
  method      text not null check (method in ('citizen_only', 'citizen_password')),
  ip          text not null default '',
  user_agent  text not null default '',
  logged_at   timestamptz not null default now()
);

create index if not exists citizen_login_log_school_idx
  on public."CitizenLoginLog"(id_school, logged_at desc);
create index if not exists citizen_login_log_user_idx
  on public."CitizenLoginLog"(id_user, logged_at desc);

comment on table public."CitizenLoginLog" is
  'ประวัติการเข้าระบบด้วยเลขบัตร — Edge Function citizen-login เขียน · แอดมินโรงเรียนอ่านของโรงเรียนตัวเอง · เจ้าของอ่านของตัวเอง';

alter table public."CitizenLoginLog" enable row level security;
revoke all on public."CitizenLoginLog" from anon;
revoke insert, update, delete on public."CitizenLoginLog" from authenticated;
grant select on public."CitizenLoginLog" to authenticated;

drop policy if exists citizen_login_log_select on public."CitizenLoginLog";
create policy citizen_login_log_select on public."CitizenLoginLog"
  for select to authenticated
  using (id_user = public.current_teacher_id() or public.can_manage_school(id_school));


-- ----------------------------------------------------------------------------
-- 4) ตรวจผล
-- ----------------------------------------------------------------------------
select
  (select count(*) from public."SchoolCitizenLoginSettings" where citizen_only_enabled) as schools_enabled_should_be_0,
  (select count(*) from public."CitizenLoginLog") as log_rows;

insert into "SchemaMigrations"(name) values ('teachers_citizen_only_login.sql') on conflict do nothing;
