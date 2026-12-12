-- ============================================================================
--  ลืมรหัสผ่าน → เจ้าหน้าที่อนุมัติ → รหัส = เลขท้าย 6 หลักของเลขบัตรประชาชน (พาร์ท 0)
--
--  วิธีรัน: Supabase Dashboard > SQL Editor > วางทั้งไฟล์ > Run
--  รันซ้ำได้ ไม่พัง · ต้องรัน teachers_citizen_id.sql มาก่อน
--  ใช้คู่กับ Edge Function (พาร์ท 1) ซึ่งเขียนตารางเหล่านี้ด้วย service_role
--
--  ขั้นตอน:
--    1. ผู้ใช้กด "ลืมรหัสผ่าน" กรอกชื่อผู้ใช้หรือเลขบัตร → แถว status='pending'
--    2. เจ้าหน้าที่ (แอดมินโรงเรียน) เห็นรายการ → อนุมัติได้เฉพาะคนที่มีเลขบัตรในระบบแล้ว
--       → รหัสใน Auth = เลขท้าย 6 หลัก + Teachers."forgotPasswordStatus" = 'cid_reset'
--    3. ผู้ใช้เข้าด้วยเลขท้าย 6 หลัก → หน้าล็อกอินถาม "ใช้รหัสนี้ต่อ / ตั้งรหัสใหม่"
--       เลือกแล้วล้าง forgotPasswordStatus เป็น null
--
--  ไม่แตะโครงตารางเดิมของระบบวันลา — ใช้คอลัมน์ forgotPasswordStatus ที่มีอยู่แล้ว
--  (ค่าใหม่ 'cid_reset' — app เดิมเช็กแค่ 'reset_by_admin' จึงไม่กระทบ)
-- ============================================================================

-- ── 1. คำขอลืมรหัสผ่าน ───────────────────────────────────────────────────
create table if not exists public."PasswordResetRequests" (
  id            bigint generated always as identity primary key,
  id_user       bigint not null references public."Teachers"(id_user) on delete cascade,
  id_school     bigint,
  status        text not null default 'pending'
                  check (status in ('pending', 'approved', 'cancelled')),
  requested_at  timestamptz not null default now(),
  handled_at    timestamptz,
  handled_by    bigint
);

-- คำขอที่รออยู่ได้คนละ 1 รายการ (กดซ้ำ = อัปเดตเวลาแถวเดิม)
create unique index if not exists password_reset_requests_one_pending
  on public."PasswordResetRequests"(id_user) where status = 'pending';
create index if not exists password_reset_requests_school_idx
  on public."PasswordResetRequests"(id_school, status, requested_at desc);

alter table public."PasswordResetRequests" enable row level security;
revoke all on public."PasswordResetRequests" from anon, authenticated;
grant select on public."PasswordResetRequests" to authenticated;

-- อ่านได้: แอดมินของโรงเรียนนั้น / super admin · เขียน: Edge Function เท่านั้น
drop policy if exists password_reset_requests_select on public."PasswordResetRequests";
create policy password_reset_requests_select on public."PasswordResetRequests"
  for select to authenticated
  using (public.can_manage_school(id_school) or public.is_super_admin());

comment on table public."PasswordResetRequests" is
  'คำขอลืมรหัสผ่าน — เจ้าหน้าที่อนุมัติแล้วรหัส = เลขท้าย 6 หลักของเลขบัตร · เขียนโดย Edge Function เท่านั้น';

-- ── 2. กันการกดส่งคำขอรัวๆ (คนที่ยังไม่ล็อกอินส่งได้) ──────────────────────
--  เก็บทุกครั้งที่ส่งคำขอ (เจอหรือไม่เจอชื่อ) · ชื่อ/เลขบัตรเก็บเป็น sha256
create table if not exists public."PasswordResetRequestAttempts" (
  id            bigint generated always as identity primary key,
  key_hash      text not null,
  ip            text not null default '',
  attempted_at  timestamptz not null default now()
);
create index if not exists password_reset_attempts_key_idx
  on public."PasswordResetRequestAttempts"(key_hash, attempted_at desc);
create index if not exists password_reset_attempts_ip_idx
  on public."PasswordResetRequestAttempts"(ip, attempted_at desc);

alter table public."PasswordResetRequestAttempts" enable row level security;
revoke all on public."PasswordResetRequestAttempts" from anon, authenticated;

-- ── 3. รายการคำขอที่รออนุมัติ (หน้าเจ้าหน้าที่ — web + app) ──────────────
--  has_citizen_id = false → ปุ่มอนุมัติกดไม่ได้ ต้องบันทึกเลขบัตรก่อน
--  ไม่ส่งเลขบัตรออกไป ส่งแค่ว่ามี/ไม่มี
create or replace function public.pending_password_resets(p_school bigint)
returns table (
  id             bigint,
  id_user        bigint,
  username       text,
  "fullName"     text,
  has_citizen_id boolean,
  requested_at   timestamptz
)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if not (public.can_manage_school(p_school) or public.is_super_admin()) then
    raise exception 'ไม่มีสิทธิ์ดูคำขอลืมรหัสผ่านของโรงเรียนนี้';
  end if;

  return query
    select r.id, r.id_user, t.username::text, t."fullName"::text,
           exists (select 1 from "TeacherCitizenIds" c where c.id_user = r.id_user),
           r.requested_at
      from "PasswordResetRequests" r
      join "Teachers" t on t.id_user = r.id_user
     where r.id_school = p_school
       and r.status = 'pending'
     order by r.requested_at;
end;
$$;

revoke all on function public.pending_password_resets(bigint) from public, anon;
grant execute on function public.pending_password_resets(bigint) to authenticated;

insert into "SchemaMigrations"(name) values ('password_reset_requests.sql') on conflict do nothing;
