/**
 * Edge Function: password-reset
 * ============================================================
 * ลืมรหัสผ่าน → เจ้าหน้าที่อนุมัติ → รหัส = เลขท้าย 6 หลักของเลขบัตรประชาชน
 * ใช้คู่กับ supabase/password_reset_requests.sql (ต้องรันก่อน)
 *
 * action:
 *   request  (ไม่ต้องล็อกอิน)  { identifier }  ชื่อผู้ใช้ หรือเลขบัตร 13 หลัก
 *            → สร้าง/ต่ออายุคำขอ status='pending' · ตอบเหมือนกันทุกกรณี (ไม่บอกว่ามีชื่อนี้ไหม)
 *            → กันกดรัว: ชื่อ/เลขเดียวกัน 3 ครั้ง / 15 นาที, IP เดียวกัน 10 ครั้ง / 15 นาที
 *   approve  (แอดมินโรงเรียน / super admin)  { request_id }
 *            → ต้องมีเลขบัตรใน TeacherCitizenIds แล้ว ไม่งั้นตอบ need_citizen_id
 *            → รหัสใน Auth = 6 หลักท้าย · Teachers.forgotPasswordStatus = 'cid_reset'
 *   cancel   (แอดมินโรงเรียน / super admin)  { request_id }
 *   choose   (เจ้าของบัญชีที่ล็อกอินอยู่ และสถานะ 'cid_reset')
 *            { mode: 'keep' }                       ใช้เลขท้ายบัตรต่อ
 *            { mode: 'new', new_password }          ตั้งรหัสใหม่ (อย่างน้อย 6 ตัว)
 *            → ล้าง forgotPasswordStatus เป็น null
 *
 * deploy (request เรียกตอนยังไม่ล็อกอิน จึงไม่ตรวจ JWT ที่ gateway — ตรวจเองในฟังก์ชัน):
 *   npx supabase@2 functions deploy password-reset --no-verify-jwt --project-ref uziajblqlbrvqmxvizsi
 */

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.45.4';

const SUPABASE_URL = Deno.env.get('SUPABASE_URL')!;
const SERVICE_ROLE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const ANON_KEY = Deno.env.get('SUPABASE_ANON_KEY')!;

const WINDOW_MINUTES = 15;
const MAX_PER_KEY = 3;
const MAX_PER_IP = 10;
const CID_STATUS = 'cid_reset';
const REQUEST_OK =
  'ส่งคำขอแล้ว กรุณารอเจ้าหน้าที่ติดต่อกลับ\n' +
  'เมื่ออนุมัติแล้ว ให้เข้าสู่ระบบด้วยชื่อผู้ใช้ และรหัสผ่าน = เลข 6 หลักท้ายของเลขบัตรประชาชน';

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

const emailFor = (username: string) => `${username.trim().toLowerCase()}@leave.local`;

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS_HEADERS });
  if (req.method !== 'POST') return reply(405, { error: 'method not allowed' });

  let payload: Record<string, unknown> = {};
  try {
    payload = await req.json();
  } catch {
    return reply(400, { error: 'ข้อมูลไม่ถูกต้อง' });
  }
  const action = String(payload.action ?? '');

  const admin = createClient(SUPABASE_URL, SERVICE_ROLE_KEY, {
    auth: { autoRefreshToken: false, persistSession: false },
  });

  // ══ request: ไม่ต้องล็อกอิน ═══════════════════════════════════════════
  if (action === 'request') {
    const raw = String(payload.identifier ?? '').trim();
    if (!raw) return reply(400, { error: 'กรุณากรอกชื่อผู้ใช้ หรือเลขบัตรประชาชน' });
    const digits = raw.replace(/[\s-]/g, '');
    const isCid = /^\d{13}$/.test(digits);
    if (isCid && !isValidCitizenId(digits)) {
      return reply(400, { error: 'เลขบัตรประชาชนไม่ถูกต้อง' });
    }
    const key = isCid ? `cid:${digits}` : `user:${raw.toLowerCase()}`;

    const ip =
      (req.headers.get('x-forwarded-for') ?? '').split(',')[0].trim() ||
      req.headers.get('cf-connecting-ip') ||
      '';
    const keyHash = await sha256(key);
    const since = new Date(Date.now() - WINDOW_MINUTES * 60_000).toISOString();

    const [byKey, byIp] = await Promise.all([
      admin
        .from('PasswordResetRequestAttempts')
        .select('id', { count: 'exact', head: true })
        .eq('key_hash', keyHash)
        .gt('attempted_at', since),
      ip
        ? admin
            .from('PasswordResetRequestAttempts')
            .select('id', { count: 'exact', head: true })
            .eq('ip', ip)
            .gt('attempted_at', since)
        : Promise.resolve({ count: 0, error: null }),
    ]);
    if (byKey.error) {
      return reply(500, { error: 'ระบบลืมรหัสผ่านยังไม่พร้อม (ยังไม่ได้รัน password_reset_requests.sql)' });
    }
    if ((byKey.count ?? 0) >= MAX_PER_KEY || (byIp.count ?? 0) >= MAX_PER_IP) {
      return reply(429, { error: `ส่งคำขอบ่อยเกินไป กรุณารอ ${WINDOW_MINUTES} นาทีแล้วลองใหม่` });
    }
    await admin.from('PasswordResetRequestAttempts').insert({ key_hash: keyHash, ip });
    admin
      .from('PasswordResetRequestAttempts')
      .delete()
      .lt('attempted_at', new Date(Date.now() - 86_400_000).toISOString())
      .then(() => {});

    // หาบัญชี
    let idUser: number | null = null;
    if (isCid) {
      const { data } = await admin
        .from('TeacherCitizenIds')
        .select('id_user')
        .eq('citizen_id', digits)
        .maybeSingle();
      idUser = (data?.id_user as number) ?? null;
    } else {
      const escaped = raw.replace(/[\\%_]/g, (m) => `\\${m}`);
      const { data } = await admin
        .from('Teachers')
        .select('id_user')
        .ilike('username', escaped)
        .limit(1);
      idUser = (data?.[0]?.id_user as number) ?? null;
    }
    if (idUser == null) return reply(200, { ok: true, message: REQUEST_OK });

    const { data: teacher } = await admin
      .from('Teachers')
      .select('id_user, id_school')
      .eq('id_user', idUser)
      .maybeSingle();
    if (!teacher) return reply(200, { ok: true, message: REQUEST_OK });

    // มีคำขอรออยู่แล้ว = ต่ออายุเวลา · ไม่มี = สร้างใหม่
    const { data: pending } = await admin
      .from('PasswordResetRequests')
      .select('id')
      .eq('id_user', idUser)
      .eq('status', 'pending')
      .maybeSingle();
    if (pending) {
      await admin
        .from('PasswordResetRequests')
        .update({ requested_at: new Date().toISOString(), id_school: teacher.id_school })
        .eq('id', pending.id);
    } else {
      await admin
        .from('PasswordResetRequests')
        .insert({ id_user: idUser, id_school: teacher.id_school });
    }
    return reply(200, { ok: true, message: REQUEST_OK });
  }

  // ══ action อื่นต้องล็อกอิน ═══════════════════════════════════════════
  const authHeader = req.headers.get('Authorization') ?? '';
  const caller = createClient(SUPABASE_URL, ANON_KEY, {
    global: { headers: { Authorization: authHeader } },
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const { data: { user: callerUser } } = await caller.auth.getUser();
  if (!callerUser) return reply(401, { error: 'กรุณาเข้าสู่ระบบก่อน' });

  // ── approve / cancel: แอดมินโรงเรียน / super admin ──────────────────
  if (action === 'approve' || action === 'cancel') {
    const requestId = Number(payload.request_id);
    if (!requestId) return reply(400, { error: 'ไม่พบคำขอ' });

    const { data: request } = await admin
      .from('PasswordResetRequests')
      .select('id, id_user, id_school, status')
      .eq('id', requestId)
      .maybeSingle();
    if (!request || request.status !== 'pending') {
      return reply(404, { error: 'ไม่พบคำขอ หรือคำขอนี้ดำเนินการไปแล้ว' });
    }

    const [{ data: canManage }, { data: isSuper }] = await Promise.all([
      caller.rpc('can_manage_school', { target: request.id_school }),
      caller.rpc('is_super_admin'),
    ]);
    if (canManage !== true && isSuper !== true) {
      return reply(403, { error: 'ไม่มีสิทธิ์อนุมัติคำขอของโรงเรียนนี้' });
    }

    const { data: me } = await caller.rpc('current_teacher_id');
    const handled = {
      handled_at: new Date().toISOString(),
      handled_by: typeof me === 'number' ? me : null,
    };

    if (action === 'cancel') {
      await admin
        .from('PasswordResetRequests')
        .update({ status: 'cancelled', ...handled })
        .eq('id', requestId);
      return reply(200, { ok: true });
    }

    const { data: cid } = await admin
      .from('TeacherCitizenIds')
      .select('citizen_id')
      .eq('id_user', request.id_user)
      .maybeSingle();
    if (!cid?.citizen_id) {
      return reply(409, {
        error: 'ยังไม่มีเลขบัตรประชาชนของบุคลากรคนนี้ — บันทึกเลขบัตรก่อนจึงอนุมัติได้',
        need_citizen_id: true,
      });
    }
    const newPassword = String(cid.citizen_id).slice(-6);

    const { data: teacher } = await admin
      .from('Teachers')
      .select('id_user, username, fullName, auth_uid')
      .eq('id_user', request.id_user)
      .maybeSingle();
    if (!teacher) return reply(404, { error: 'ไม่พบบุคลากร' });

    if (teacher.auth_uid) {
      const { error } = await admin.auth.admin.updateUserById(String(teacher.auth_uid), {
        password: newPassword,
      });
      if (error) return reply(400, { error: `ตั้งรหัสผ่านไม่สำเร็จ: ${error.message}` });
    } else {
      const { data: created, error } = await admin.auth.admin.createUser({
        email: emailFor(String(teacher.username)),
        password: newPassword,
        email_confirm: true,
        user_metadata: {
          id_user: teacher.id_user,
          username: teacher.username,
          fullName: teacher.fullName,
        },
      });
      if (error) return reply(400, { error: `สร้างบัญชีไม่สำเร็จ: ${error.message}` });
      await admin.from('Teachers').update({ auth_uid: created.user.id }).eq('id_user', teacher.id_user);
    }

    // password: trigger ย้ายสำเนาไป TeacherPasswords ให้เอง (teacher_passwords.sql)
    await admin
      .from('Teachers')
      .update({
        password: newPassword,
        forgotPasswordStatus: CID_STATUS,
        resetAllowedUntil: null,
        updated_at: new Date().toISOString(),
      })
      .eq('id_user', teacher.id_user);
    await admin
      .from('TeacherPasswords')
      .update({ tempResetCode: null, tempPassword: null })
      .eq('id_user', teacher.id_user);

    await admin
      .from('PasswordResetRequests')
      .update({ status: 'approved', ...handled })
      .eq('id', requestId);

    return reply(200, { ok: true, fullName: teacher.fullName ?? teacher.username });
  }

  // ── choose: เจ้าของบัญชีเลือกใช้เลขท้ายบัตรต่อ / ตั้งรหัสใหม่ ────────
  if (action === 'choose') {
    const { data: teacher } = await admin
      .from('Teachers')
      .select('id_user, auth_uid, forgotPasswordStatus')
      .eq('auth_uid', callerUser.id)
      .maybeSingle();
    if (!teacher) return reply(404, { error: 'ไม่พบบัญชีผู้ใช้' });
    if (teacher.forgotPasswordStatus !== CID_STATUS) {
      return reply(409, { error: 'บัญชีนี้ไม่ได้อยู่ระหว่างใช้รหัสเลขท้ายบัตร' });
    }

    const mode = String(payload.mode ?? '');
    const update: Record<string, unknown> = {
      forgotPasswordStatus: null,
      updated_at: new Date().toISOString(),
    };

    if (mode === 'new') {
      const newPassword = String(payload.new_password ?? '');
      if (newPassword.trim().length < 6) {
        return reply(400, { error: 'รหัสผ่านใหม่ต้องยาวอย่างน้อย 6 ตัว' });
      }
      const { error } = await admin.auth.admin.updateUserById(callerUser.id, {
        password: newPassword,
      });
      if (error) return reply(400, { error: `ตั้งรหัสผ่านใหม่ไม่สำเร็จ: ${error.message}` });
      update.password = newPassword;
    } else if (mode !== 'keep') {
      return reply(400, { error: 'ตัวเลือกไม่ถูกต้อง' });
    }

    await admin.from('Teachers').update(update).eq('id_user', teacher.id_user);
    return reply(200, { ok: true });
  }

  return reply(400, { error: 'action ไม่ถูกต้อง' });
});
