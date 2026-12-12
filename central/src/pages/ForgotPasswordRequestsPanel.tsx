import { useCallback, useEffect, useState } from 'react';
import { supabase } from '../supabase';

interface ResetRequest {
  id: number;
  id_user: number;
  username: string | null;
  fullName: string | null;
  has_citizen_id: boolean;
  requested_at: string;
}

async function invokeError(err: unknown, fallback: string) {
  try {
    const body = await (err as { context?: Response }).context?.json();
    return (body?.error as string) || fallback;
  } catch {
    return fallback;
  }
}

/**
 * คำขอ "ลืมรหัสผ่าน" ที่รออนุมัติ (supabase/password_reset_requests.sql)
 * อนุมัติแล้วรหัส = เลข 6 หลักท้ายของเลขบัตรประชาชน (Edge Function password-reset)
 * อนุมัติได้เฉพาะคนที่มีเลขบัตรในระบบแล้ว — ยังไม่มีให้กรอกเลขบัตรในตารางด้านล่างก่อน
 * ไม่มีคำขอ / ไม่มีสิทธิ์ / ยังไม่ได้รัน SQL → ไม่แสดงอะไร
 */
export default function ForgotPasswordRequestsPanel({
  schoolId,
  refreshKey,
}: {
  schoolId: number | null;
  /** เปลี่ยนเมื่อมีการบันทึกเลขบัตร → โหลดใหม่ (has_citizen_id อาจเปลี่ยน) */
  refreshKey?: unknown;
}) {
  const [rows, setRows] = useState<ResetRequest[]>([]);
  const [busyId, setBusyId] = useState<number | null>(null);
  const [message, setMessage] = useState<{ ok: boolean; text: string } | null>(null);

  const load = useCallback(async () => {
    if (schoolId == null) return setRows([]);
    const { data, error } = await supabase.rpc('pending_password_resets', { p_school: schoolId });
    setRows(error ? [] : ((data as ResetRequest[] | null) ?? []));
  }, [schoolId]);

  useEffect(() => {
    void load();
  }, [load, refreshKey]);

  // แจ้งลืมรหัสใหม่ / อนุมัติจากเครื่องอื่น → เด้งขึ้นเองไม่ต้องรีเฟรช
  // (supabase/password_reset_realtime.sql · RLS กรองเฉพาะโรงเรียนที่เป็นแอดมิน)
  useEffect(() => {
    if (schoolId == null) return;
    let timer: ReturnType<typeof setTimeout> | undefined;
    const channel = supabase
      .channel(`pw-reset-${schoolId}-${Date.now()}`)
      .on(
        'postgres_changes',
        { event: '*', schema: 'public', table: 'PasswordResetRequests' },
        () => {
          clearTimeout(timer);
          timer = setTimeout(() => void load(), 400);
        },
      )
      .subscribe();
    return () => {
      clearTimeout(timer);
      void supabase.removeChannel(channel);
    };
  }, [schoolId, load]);

  async function act(row: ResetRequest, action: 'approve' | 'cancel') {
    const name = row.fullName || row.username || '-';
    const ok = window.confirm(
      action === 'approve'
        ? `อนุมัติลืมรหัสผ่านของ "${name}"?\nรหัสผ่านจะเปลี่ยนเป็นเลข 6 หลักท้ายของเลขบัตรประชาชน`
        : `ยกเลิกคำขอลืมรหัสผ่านของ "${name}"? (รหัสผ่านเดิมไม่เปลี่ยน)`,
    );
    if (!ok) return;
    setBusyId(row.id);
    setMessage(null);
    const { error } = await supabase.functions.invoke('password-reset', {
      body: { action, request_id: row.id },
    });
    setBusyId(null);
    if (error) {
      setMessage({ ok: false, text: await invokeError(error, 'ดำเนินการไม่สำเร็จ') });
    } else {
      setMessage({
        ok: true,
        text:
          action === 'approve'
            ? `อนุมัติแล้ว — แจ้ง ${name} ให้เข้าระบบด้วยชื่อผู้ใช้ และเลข 6 หลักท้ายของเลขบัตรประชาชน`
            : `ยกเลิกคำขอของ ${name} แล้ว`,
      });
    }
    await load();
  }

  if (rows.length === 0 && !message) return null;

  return (
    <div className="surface-card mb-6 p-4">
      <h2 className="text-sm font-semibold text-ink">
        แจ้งลืมรหัสผ่าน {rows.length > 0 && `(${rows.length} รายการ)`}
      </h2>
      <p className="mt-0.5 text-xs text-slate-500">
        อนุมัติแล้วรหัสผ่าน = เลข 6 หลักท้ายของเลขบัตรประชาชน · ต้องมีเลขบัตรในระบบก่อน
        (ยังไม่มีให้กรอกในตารางบุคลากรด้านล่าง)
      </p>
      {message && (
        <div className={`mt-3 ${message.ok ? 'alert-ok' : 'alert-error'}`}>{message.text}</div>
      )}
      {rows.length > 0 && (
        <ul className="mt-3 divide-y divide-slate-100">
          {rows.map((r) => (
            <li key={r.id} className="flex flex-wrap items-center gap-3 py-2.5">
              <div className="min-w-0 flex-1">
                <p className="truncate text-sm font-medium text-ink">{r.fullName || '-'}</p>
                <p className="text-xs text-slate-500">
                  {r.username || '-'} ·{' '}
                  {new Date(r.requested_at).toLocaleString('th-TH', {
                    dateStyle: 'medium',
                    timeStyle: 'short',
                  })}
                  {' · '}
                  {r.has_citizen_id ? (
                    <span className="text-emerald-700">มีเลขบัตรแล้ว</span>
                  ) : (
                    <span className="text-rose-700">ยังไม่มีเลขบัตร — บันทึกก่อนจึงอนุมัติได้</span>
                  )}
                </p>
              </div>
              <button
                type="button"
                className="btn-ghost btn-sm"
                disabled={busyId === r.id}
                onClick={() => void act(r, 'cancel')}
              >
                ยกเลิกคำขอ
              </button>
              <button
                type="button"
                className="btn-primary btn-sm"
                disabled={busyId === r.id || !r.has_citizen_id}
                title={r.has_citizen_id ? undefined : 'ต้องบันทึกเลขบัตรประชาชนก่อน'}
                onClick={() => void act(r, 'approve')}
              >
                {busyId === r.id ? 'กำลังดำเนินการ...' : 'อนุมัติ'}
              </button>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}
