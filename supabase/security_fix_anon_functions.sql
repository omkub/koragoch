-- ============================================================================
--  ปิดช่องโหว่: คนที่ไม่ได้ล็อกอินเรียกฟังก์ชันที่แก้ข้อมูลได้
--
--  วิธีรัน: Supabase Dashboard > SQL Editor > วางทั้งไฟล์ > Run
--  รันซ้ำได้ ไม่พัง · ไม่แตะข้อมูลในตาราง แก้เฉพาะสิทธิ์เรียกฟังก์ชัน
--  ต้องรัน admin_position_history.sql, teacher_role_per_school.sql และ
--  school_web_appointment_orders.sql มาก่อน (ระบบจริงรันแล้ว)
--
--  สาเหตุ:
--    1. can_manage_admin_positions() ใช้ "auth.uid() is null" แทนความหมาย
--       "รันจาก SQL Editor / service_role" แต่คนนอกที่ยังไม่ล็อกอินก็ได้ null เหมือนกัน
--       → คนนอกตั้ง / ลบตำแหน่งบริหารได้
--    2. Postgres ให้ทุกคน (PUBLIC) เรียกฟังก์ชันใหม่ได้โดยปริยาย และ Supabase
--       ให้ anon / authenticated เพิ่ม → ฟังก์ชันตั้งค่าสิทธิ์ที่ตั้งใจให้ trigger
--       เรียกภายในอย่างเดียว ถูกเรียกจากภายนอกได้
-- ============================================================================

begin;

-- ── 1. ตำแหน่งบริหาร ─────────────────────────────────────────────────────
--  คำขอผ่าน API ทุกแบบ session_user = 'authenticator' เสมอ (แม้อยู่ใน security definer)
--  จึงแยก "SQL Editor" ออกจาก "คนนอกที่ไม่ได้ล็อกอิน" ได้
create or replace function public.can_manage_admin_positions(p_id_school bigint)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select session_user <> 'authenticator'
      or coalesce(auth.role(), '') = 'service_role'
      or public.is_super_admin()
      or (public.is_admin() and p_id_school = public.current_school_id());
$$;

revoke all on function public.can_manage_admin_positions(bigint) from public, anon;
revoke all on function public.assign_admin_position(bigint, bigint, date, boolean, text) from public, anon;
revoke all on function public.delete_admin_position(bigint) from public, anon;
grant execute on function public.can_manage_admin_positions(bigint) to authenticated, service_role;
grant execute on function public.assign_admin_position(bigint, bigint, date, boolean, text) to authenticated, service_role;
grant execute on function public.delete_admin_position(bigint) to authenticated, service_role;

-- ── 2. ฟังก์ชันตั้งค่าสิทธิ์ — ใช้ภายใน trigger เท่านั้น ──────────────────
--  trigger เป็น security definer (ทำงานในสิทธิ์เจ้าของฟังก์ชัน) จึงยังเรียกได้ตามเดิม
revoke all on function public.copy_role_settings(bigint, bigint, bigint, bigint) from public, anon, authenticated;
revoke all on function public.seed_basic_role(bigint, bigint) from public, anon, authenticated;
revoke all on function public.seed_role_permissions(bigint) from public, anon, authenticated;
revoke all on function public.seed_school_menus(bigint) from public, anon, authenticated;
grant execute on function public.copy_role_settings(bigint, bigint, bigint, bigint) to service_role;
grant execute on function public.seed_basic_role(bigint, bigint) to service_role;
grant execute on function public.seed_role_permissions(bigint) to service_role;
grant execute on function public.seed_school_menus(bigint) to service_role;

-- ── 3. สร้างฝ่ายเริ่มต้น — web หน้า /admin/mapping เรียกหลังล็อกอิน ───────
revoke all on function public.seed_school_web_divisions(bigint) from public, anon;
grant execute on function public.seed_school_web_divisions(bigint) to authenticated, service_role;

insert into "SchemaMigrations"(name) values ('security_fix_anon_functions.sql') on conflict do nothing;

commit;

-- ── ตรวจผล: คอลัมน์ "คนนอกเรียกได้" ต้องเป็น false ทุกแถว ──────────────────
select p.proname                                             as "ฟังก์ชัน",
       has_function_privilege('anon', p.oid, 'execute')          as "คนนอกเรียกได้",
       has_function_privilege('authenticated', p.oid, 'execute') as "คนล็อกอินเรียกได้"
from pg_proc p
join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public'
  and p.proname in ('can_manage_admin_positions', 'assign_admin_position', 'delete_admin_position',
                    'copy_role_settings', 'seed_basic_role', 'seed_role_permissions',
                    'seed_school_menus', 'seed_school_web_divisions')
order by 1;
