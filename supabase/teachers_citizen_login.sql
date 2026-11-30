-- ============================================================================
--  ล็อกอินด้วยเลขบัตรประชาชน + รหัสผ่าน (พาร์ท 3) — ตารางกันเดา
--
--  วิธีรัน: Supabase Dashboard > SQL Editor > วางทั้งไฟล์ > Run
--  รันซ้ำได้ ไม่พัง · ต้องรัน teachers_citizen_id.sql มาก่อน
--  ใช้คู่กับ Edge Function citizen-login (supabase/functions/citizen-login)
--
--  เก็บเฉพาะครั้งที่ "ล็อกอินไม่ผ่าน" เพื่อจำกัด:
--    • เลขบัตรเดียวกัน ผิดได้ 5 ครั้ง / 15 นาที
--    • IP เดียวกัน ผิดได้ 20 ครั้ง / 15 นาที
--  ไม่เก็บเลขบัตรตรงๆ — เก็บเป็น sha256 (citizen_hash) ที่ Edge Function คำนวณ
--  ไม่มี policy = ผู้ใช้ทั่วไป / anon อ่านเขียนไม่ได้ (Edge Function ใช้ service_role)
-- ============================================================================

create table if not exists public."CitizenLoginAttempts" (
  id            bigint generated always as identity primary key,
  citizen_hash  text not null,
  ip            text not null default '',
  attempted_at  timestamptz not null default now()
);

create index if not exists citizen_login_attempts_hash_idx
  on public."CitizenLoginAttempts"(citizen_hash, attempted_at desc);
create index if not exists citizen_login_attempts_ip_idx
  on public."CitizenLoginAttempts"(ip, attempted_at desc);

alter table public."CitizenLoginAttempts" enable row level security;
revoke all on public."CitizenLoginAttempts" from anon, authenticated;

comment on table public."CitizenLoginAttempts" is
  'ครั้งที่ล็อกอินด้วยเลขบัตรไม่ผ่าน (เลขบัตรเป็น sha256) — ใช้กันเดา · เขียน/อ่านโดย Edge Function citizen-login เท่านั้น';

insert into "SchemaMigrations"(name) values ('teachers_citizen_login.sql') on conflict do nothing;
