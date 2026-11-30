/**
 * Edge Function: citizen-login
 * ============================================================
 * ล็อกอิน "ระบบใหม่" ด้วยเลขบัตรประชาชน + รหัสผ่าน
 * เรียกจากหน้าล็อกอินของ web (central/) และ app มือถือแบบใหม่ โดยยังไม่ล็อกอิน
 * ระบบเดิม (ชื่อผู้ใช้ + รหัสผ่าน) ไม่เปลี่ยน — บัญชีเดียวกัน แค่หาบัญชีจากเลขบัตร
 *
 * ขั้นตอน:
 *   1. ตรวจรูปแบบเลขบัตร (13 หลัก + หลักตรวจสอบ) และรหัสผ่านไม่ว่าง
 *   2. กันเดา: เลขบัตรเดียวกันผิดได้ 5 ครั้ง / 15 นาที, IP เดียวกัน 20 ครั้ง / 15 นาที
 *      (CitizenLoginAttempts — เลขบัตรเก็บเป็น sha256)
 *   3. หาบัญชีจาก TeacherCitizenIds → Teachers.auth_uid → อีเมลของบัญชี Auth (service_role)
 *   4. sign in ด้วยอีเมลนั้น + รหัสผ่าน (anon key — ตรวจรหัสโดย Supabase Auth ตามปกติ)
 *   5. คืน access_token / refresh_token ให้หน้าล็อกอินเรียก setSession
 *
 * ทุกกรณีที่ไม่ผ่าน (ไม่มีเลขบัตรนี้ / รหัสผิด / ไม่มีบัญชี Auth) ตอบข้อความเดียวกัน
 * เพื่อไม่ให้ใช้ตรวจว่าเลขบัตรไหนมีในระบบ
 * สถานะพ้นสภาพ / ถูกลบ ให้หน้าล็อกอินตรวจต่อแบบเดียวกับล็อกอินชื่อผู้ใช้
 *
 * deploy (ไม่ตรวจ JWT เพราะผู้ใช้ยังไม่ล็อกอิน):
 *   npx supabase@2 functions deploy citizen-login --no-verify-jwt --project-ref uziajblqlbrvqmxvizsi
 */

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.45.4';

const SUPABASE_URL = Deno.env.get('SUPABASE_URL')!;
const SERVICE_ROLE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const ANON_KEY = Deno.env.get('SUPABASE_ANON_KEY')!;

const WINDOW_MINUTES = 15;
const MAX_FAILS_PER_CITIZEN = 5;
const MAX_FAILS_PER_IP = 20;
const GENERIC_FAIL = 'เลขบัตรประชาชนหรือรหัสผ่านไม่ถูกต้อง';

const CORS_HEADERS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

function reply(status: number, body: Record<string, unknown>) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS_HEADERS, 'Content-Type': 'application/json' },
  });
}

/** ต้องตรงกับ is_valid_thai_citizen_id() ในฐานข้อมูล */
function isValidCitizenId(d: string): boolean {
  if (!/^\d{13}$/.test(d)) return false;
  let sum = 0;
  for (let i = 0; i < 12; i++) sum += Number(d[i]) * (13 - i);
  return (11 - (sum % 11)) % 10 === Number(d[12]);
}

async function sha256(text: string): Promise<string> {
  const buf = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text));
  return Array.from(new Uint8Array(buf))
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS_HEADERS });
  if (req.method !== 'POST') return reply(405, { error: 'method not allowed' });

  let payload: Record<string, unknown> = {};
  try {
    payload = await req.json();
  } catch {
    return reply(400, { error: 'ข้อมูลไม่ถูกต้อง' });
  }

  const citizenId = String(payload.citizen_id ?? '').replace(/\D/g, '');
  const password = String(payload.password ?? '');
  if (!isValidCitizenId(citizenId)) {
    return reply(400, { error: 'เลขบัตรประชาชนไม่ถูกต้อง (ต้องเป็นตัวเลข 13 หลัก)' });
  }
  if (!password) return reply(400, { error: 'กรุณากรอกรหัสผ่าน' });

  const admin = createClient(SUPABASE_URL, SERVICE_ROLE_KEY, {
    auth: { autoRefreshToken: false, persistSession: false },
  });

  const ip =
    (req.headers.get('x-forwarded-for') ?? '').split(',')[0].trim() ||
    req.headers.get('cf-connecting-ip') ||
    '';
  const citizenHash = await sha256(citizenId);
  const since = new Date(Date.now() - WINDOW_MINUTES * 60_000).toISOString();

  // ── กันเดา ──────────────────────────────────────────────
  const [byCitizen, byIp] = await Promise.all([
    admin
      .from('CitizenLoginAttempts')
      .select('id', { count: 'exact', head: true })
      .eq('citizen_hash', citizenHash)
      .gt('attempted_at', since),
    ip
      ? admin
          .from('CitizenLoginAttempts')
          .select('id', { count: 'exact', head: true })
          .eq('ip', ip)
          .gt('attempted_at', since)
      : Promise.resolve({ count: 0, error: null }),
  ]);
  if (byCitizen.error) {
    return reply(500, { error: 'ระบบล็อกอินด้วยเลขบัตรยังไม่พร้อม (ยังไม่ได้รัน teachers_citizen_login.sql)' });
  }
  if ((byCitizen.count ?? 0) >= MAX_FAILS_PER_CITIZEN || (byIp.count ?? 0) >= MAX_FAILS_PER_IP) {
    return reply(429, {
      error: `ล็อกอินผิดหลายครั้งเกินไป กรุณารอ ${WINDOW_MINUTES} นาทีแล้วลองใหม่`,
    });
  }

  const fail = async () => {
    await admin.from('CitizenLoginAttempts').insert({ citizen_hash: citizenHash, ip });
    // เก็บกวาดของเก่า (ไม่ต้องรอ)
    admin
      .from('CitizenLoginAttempts')
      .delete()
      .lt('attempted_at', new Date(Date.now() - 86_400_000).toISOString())
      .then(() => {});
    return reply(401, { error: GENERIC_FAIL });
  };

  // ── หาบัญชี ─────────────────────────────────────────────
  const { data: link } = await admin
    .from('TeacherCitizenIds')
    .select('id_user')
    .eq('citizen_id', citizenId)
    .maybeSingle();
  if (!link) return await fail();

  const { data: teacher } = await admin
    .from('Teachers')
    .select('id_user, username, auth_uid')
    .eq('id_user', link.id_user)
    .maybeSingle();
  if (!teacher?.auth_uid) return await fail();

  const { data: authUser } = await admin.auth.admin.getUserById(teacher.auth_uid as string);
  const email = authUser?.user?.email;
  if (!email) return await fail();

  // ── sign in ตามปกติ (Supabase Auth ตรวจรหัสผ่าน) ───────────
  const anon = createClient(SUPABASE_URL, ANON_KEY, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const { data: signed, error: signErr } = await anon.auth.signInWithPassword({ email, password });
  if (signErr || !signed.session) return await fail();

  await admin.from('CitizenLoginAttempts').delete().eq('citizen_hash', citizenHash);

  return reply(200, {
    access_token: signed.session.access_token,
    refresh_token: signed.session.refresh_token,
    username: teacher.username,
    id_user: teacher.id_user,
  });
});
