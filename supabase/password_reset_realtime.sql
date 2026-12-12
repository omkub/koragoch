-- ============================================================================
--  ลืมรหัสผ่าน: เปิด Realtime ให้ตาราง PasswordResetRequests
--
--  วิธีรัน: Supabase Dashboard > SQL Editor > วางทั้งไฟล์ > Run
--  รันซ้ำได้ ไม่พัง · ต้องรัน password_reset_requests.sql มาก่อน
--
--  ผลคือ: ผู้ใช้แจ้งลืมรหัส → หน้าแอดมิน (web หน้าบุคลากร / app จัดการผู้ใช้ /
--  app มือถือ / badge เมนู) เด้งขึ้นเองทันทีโดยไม่ต้องรีเฟรช
--  RLS เดิมกรองให้: ได้ยินเฉพาะคำขอของโรงเรียนที่ตัวเองเป็นแอดมิน
-- ============================================================================

do $$
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    raise notice 'ไม่พบ publication supabase_realtime — เปิด Realtime ในโปรเจกต์ก่อน';
    return;
  end if;
  if not exists (
    select 1 from pg_publication_tables
     where pubname = 'supabase_realtime'
       and schemaname = 'public'
       and tablename = 'PasswordResetRequests'
  ) then
    alter publication supabase_realtime add table public."PasswordResetRequests";
  end if;
end $$;

insert into "SchemaMigrations"(name) values ('password_reset_realtime.sql') on conflict do nothing;
