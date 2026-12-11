/**
 * Edge Function: citizen-login
 * ============================================================
 * ล็อกอิน "ระบบใหม่" ด้วยเลขบัตรประชาชน + รหัสผ่าน หรือเลขบัตรอย่างเดียว
 *
 * เลขบัตรอย่างเดียว (ไม่ส่ง password): ได้เมื่อ citizen_only_login_allowed() = true
 *   (โรงเรียนเปิดสวิตช์ + ไม่ใช่แอดมิน / ผู้บริหาร / super admin) — ไม่ได้ = ตอบ
 *   { need_password: true } ให้หน้าล็อกอินขอรหัสผ่านต่อ (ตอบแบบเดียวกันแม้ไม่มีเลขบัตรนี้)
 *   ทุกครั้งที่เข้าสำเร็จบันทึกใน CitizenLoginLog (teachers_citizen_only_login.sql)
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

/** ชื่ออุปกรณ์อ่านง่ายจาก user-agent เช่น "(Android · Chrome)" */
function deviceLabel(ua: string): string {
  const os = /iPhone|iPad/.test(ua)
    ? 'iPhone/iPad'
    : /Android/.test(ua)
      ? 'Android'
      : /Windows/.test(ua)
        ? 'Windows'
        : /Mac OS/.test(ua)
          ? 'Mac'
          : '';
  const browser = /Edg\//.test(ua)
    ? 'Edge'
    : /Line\//.test(ua)
      ? 'LINE'
      : /Chrome\//.test(ua)
        ? 'Chrome'
        : /Safari\//.test(ua)
          ? 'Safari'
          : /Firefox\//.test(ua)
            ? 'Firefox'
            : '';
  const parts = [os, browser].filter(Boolean);
  return parts.length ? `(${parts.join(' · ')})` : '';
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
  // ไม่ส่งรหัสผ่าน = ขอเข้าด้วยเลขบัตรอย่างเดียว (ดู citizen_only_login_allowed)
  const passwordless = password === '';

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

  /**
   * ขอรหัสผ่านเพิ่ม — ตอบ 200 แบบเดียวกันทุกกรณี (ไม่มีเลขบัตรนี้ / แอดมิน / ผู้บริหาร /
   * โรงเรียนยังไม่เปิดสวิตช์) เพื่อไม่ให้ใช้ตรวจว่าเลขบัตรไหนมีในระบบ
   * นับเป็นครั้งที่ผิดเฉพาะกรณีไม่มีเลขบัตรนี้ (กันไล่เลข) — แอดมินกดซ้ำไม่โดนล็อก
   */
  const needPassword = async (countAsFail: boolean) => {
    if (countAsFail) {
      await admin.from('CitizenLoginAttempts').insert({ citizen_hash: citizenHash, ip });
    }
    return reply(200, { need_password: true });
  };

  // ── หาบัญชี ─────────────────────────────────────────────
  const { data: link } = await admin
    .from('TeacherCitizenIds')
    .select('id_user')
    .eq('citizen_id', citizenId)
    .maybeSingle();
  if (!link) return passwordless ? await needPassword(true) : await fail();

  const { data: teacher } = await admin
    .from('Teachers')
    .select('id_user, id_school, username, auth_uid, forgotPasswordStatus')
    .eq('id_user', link.id_user)
    .maybeSingle();
  if (!teacher?.auth_uid) return passwordless ? await needPassword(true) : await fail();

  const { data: authUser } = await admin.auth.admin.getUserById(teacher.auth_uid as string);
  const email = authUser?.user?.email;
  if (!email) return passwordless ? await needPassword(true) : await fail();

  const anon = createClient(SUPABASE_URL, ANON_KEY, {
    auth: { autoRefreshToken: false, persistSession: false },
  });

  let session: { access_token: string; refresh_token: string } | null = null;

  if (passwordless) {
    // ── เลขบัตรอย่างเดียว: ต้องผ่าน citizen_only_login_allowed ────
    //    (ปฏิบัติงานอยู่ + โรงเรียนเปิดสวิตช์ + ไม่ใช่แอดมิน / ผู้บริหาร / super admin)
    const { data: allowed, error: allowErr } = await admin.rpc('citizen_only_login_allowed', {
      p_id_user: teacher.id_user,
    });
    if (allowErr || allowed !== true) return await needPassword(false);
    // อยู่ระหว่างกู้รหัส (แอดมินออกรหัสชั่วคราว) → ต้องเข้าด้วยรหัสชั่วคราว
    // เพื่อให้หน้าล็อกอินบังคับตั้งรหัสใหม่ได้ (ตั้งรหัสใหม่ต้องใช้รหัสชั่วคราวยืนยัน)
    if (teacher.forgotPasswordStatus === 'reset_by_admin') return await needPassword(false);

    // สร้าง session โดยไม่ใช้รหัสผ่าน: ออก magic link ฝั่งเซิร์ฟเวอร์แล้วยืนยันทันที
    // (ไม่ได้ส่งอีเมลจริง — อีเมลบัญชีเป็น @leave.local)
    const { data: linkData, error: linkErr } = await admin.auth.admin.generateLink({
      type: 'magiclink',
      email,
    });
    const tokenHash = linkData?.properties?.hashed_token;
    if (linkErr || !tokenHash) {
      return reply(500, { error: 'เข้าสู่ระบบไม่สำเร็จ กรุณาลองใหม่' });
    }
    const { data: verified, error: verifyErr } = await anon.auth.verifyOtp({
      token_hash: tokenHash,
      type: 'magiclink',
    });
    if (verifyErr || !verified.session) {
      return reply(500, { error: 'เข้าสู่ระบบไม่สำเร็จ กรุณาลองใหม่' });
    }
    session = verified.session;
  } else {
    // ── เลขบัตร + รหัสผ่าน: sign in ตามปกติ (Supabase Auth ตรวจรหัสผ่าน) ──
    const { data: signed, error: signErr } = await anon.auth.signInWithPassword({ email, password });
    if (signErr || !signed.session) return await fail();
    session = signed.session;
  }

  await admin.from('CitizenLoginAttempts').delete().eq('citizen_hash', citizenHash);

  const userAgent = (req.headers.get('user-agent') ?? '').slice(0, 300);

  // เข้าด้วยเลขบัตรอย่างเดียวจาก "อุปกรณ์ที่ไม่เคยเข้า" → แจ้งเจ้าของบัญชี
  // (กระดิ่ง + Push ไปทุกเครื่องของเจ้าของ ผ่าน AppNotifications → trigger push-notify)
  // ให้รู้ตัวถ้ามีคนรู้เลขบัตรแล้วเข้าแทน · LINE รายคนยังไม่มี (LINE ส่งได้แค่กลุ่มโรงเรียน)
  if (passwordless) {
    const { count: seen } = await admin
      .from('CitizenLoginLog')
      .select('id', { count: 'exact', head: true })
      .eq('id_user', teacher.id_user)
      .eq('user_agent', userAgent);
    if ((seen ?? 0) === 0) {
      await admin.from('AppNotifications').insert({
        id_school: teacher.id_school,
        recipient_id: teacher.id_user,
        type: 'citizen_login_new_device',
        title: 'มีการเข้าใช้บัญชีของคุณจากอุปกรณ์ใหม่',
        body:
          `เข้าด้วยเลขบัตรประชาชน ${deviceLabel(userAgent)}` +
          ' — ถ้าไม่ใช่คุณ กด "ออกจากระบบทุกเครื่อง" ที่หน้าโปรไฟล์ แล้วแจ้งแอดมินโรงเรียน',
      });
    }
  }

  // บันทึกประวัติ (ยังไม่ได้รัน teachers_citizen_only_login.sql = ข้ามไป)
  await admin.from('CitizenLoginLog').insert({
    id_user: teacher.id_user,
    id_school: teacher.id_school,
    method: passwordless ? 'citizen_only' : 'citizen_password',
    ip,
    user_agent: userAgent,
  });

  return reply(200, {
    access_token: session.access_token,
    refresh_token: session.refresh_token,
    username: teacher.username,
    id_user: teacher.id_user,
  });
});
