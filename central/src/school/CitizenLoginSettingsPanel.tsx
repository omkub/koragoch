import { useEffect, useState } from 'react';
import { KeyRound, ShieldAlert } from 'lucide-react';
import { supabase } from '../supabase';

// ═══════════════════════════════════════════════════════════════
// สวิตช์ "เข้าด้วยเลขบัตรประชาชนอย่างเดียว" ของโรงเรียน + ประวัติการเข้าด้วยเลขบัตร
// ตาราง SchoolCitizenLoginSettings / CitizenLoginLog (supabase/teachers_citizen_only_login.sql)
// ฐานข้อมูลบังคับสิทธิ์เอง (set_citizen_only_login → can_manage_school) หน้านี้แค่ซ่อน/แสดง
// ═══════════════════════════════════════════════════════════════

interface LogRow {
  id: number;
  id_user: number;
  method: 'citizen_only' | 'citizen_password';
  ip: string;
  user_agent: string;
  logged_at: string;
}

const METHOD_LABEL: Record<LogRow['method'], string> = {
  citizen_only: 'เลขบัตรอย่างเดียว',
  citizen_password: 'เลขบัตร + รหัสผ่าน',
};

function device(ua: string) {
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
  return [os, browser].filter(Boolean).join(' · ') || '-';
}

const thaiDateTime = (iso: string) =>
  new Date(iso).toLocaleString('th-TH', {
    day: 'numeric',
    month: 'short',
    year: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
  });

export default function CitizenLoginSettingsPanel({
  schoolId,
  canEdit,
}: {
  schoolId: number | null;
  canEdit: boolean;
}) {
  /** null = ยังไม่ได้รัน SQL */
  const [enabled, setEnabled] = useState<boolean | null>(false);
  const [ack, setAck] = useState(false);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState<{ text: string; error?: boolean } | null>(null);
  const [logs, setLogs] = useState<LogRow[]>([]);
  const [names, setNames] = useState<Map<number, string>>(new Map());

  async function load(id: number) {
    const setting = await supabase
      .from('SchoolCitizenLoginSettings')
      .select('citizen_only_enabled')
      .eq('id_school', id)
      .maybeSingle();
    if (setting.error) {
      setEnabled(null);
      return;
    }
    setEnabled(!!setting.data?.citizen_only_enabled);

    const log = await supabase
      .from('CitizenLoginLog')
      .select('id, id_user, method, ip, user_agent, logged_at')
      .eq('id_school', id)
      .order('logged_at', { ascending: false })
      .limit(50);
    const rows = (log.data ?? []) as LogRow[];
    setLogs(rows);
    const ids = [...new Set(rows.map((r) => r.id_user))];
    if (ids.length) {
      const t = await supabase.from('Teachers').select('id_user, fullName').in('id_user', ids);
      setNames(new Map((t.data ?? []).map((r) => [r.id_user as number, (r.fullName as string) ?? ''])));
    }
  }

  useEffect(() => {
    setMessage(null);
    setAck(false);
    if (schoolId) load(schoolId);
  }, [schoolId]);

  async function save(next: boolean) {
    if (!schoolId) return;
    setBusy(true);
    const { error } = await supabase.rpc('set_citizen_only_login', {
      p_id_school: schoolId,
      p_enabled: next,
    });
    setBusy(false);
    if (error) {
      setMessage({ text: `บันทึกไม่สำเร็จ: ${error.message}`, error: true });
      return;
    }
    setEnabled(next);
    setAck(false);
    setMessage({
      text: next
        ? 'เปิดแล้ว — ครูในโรงเรียนเข้าด้วยเลขบัตรอย่างเดียวได้ (แอดมิน / ผู้บริหารยังต้องใส่รหัสผ่าน)'
        : 'ปิดแล้ว — ทุกคนต้องใส่รหัสผ่านเหมือนเดิม',
    });
  }

  return (
    <section className="surface-card p-6">
      <div className="flex items-start gap-3">
        <div className="grid h-9 w-9 shrink-0 place-items-center rounded-lg bg-brand-50 text-brand-700">
          <KeyRound className="h-4 w-4" strokeWidth={1.75} />
        </div>
        <div className="min-w-0 flex-1">
          <h2 className="text-base font-semibold text-ink">เข้าสู่ระบบด้วยเลขบัตรประชาชนอย่างเดียว</h2>
          <p className="mt-0.5 text-xs text-slate-500">
            ระบบใหม่ (เว็บนี้ + แอปมือถือแบบใหม่) · ระบบเดิมยังใช้ชื่อผู้ใช้ + รหัสผ่านเหมือนเดิม
          </p>
        </div>
        {enabled !== null && (
          <span className={enabled ? 'badge-amber' : 'badge-slate'}>{enabled ? 'เปิดอยู่' : 'ปิดอยู่'}</span>
        )}
      </div>

      {enabled === null ? (
        <div className="alert-error mt-4">ยังใช้ไม่ได้ — ต้องรัน supabase/teachers_citizen_only_login.sql ก่อน</div>
      ) : (
        <>
          <div className="mt-4 rounded-lg border border-amber-200 bg-amber-50/60 p-4 text-xs leading-relaxed text-amber-900">
            <p className="flex items-center gap-1.5 font-semibold">
              <ShieldAlert className="h-4 w-4" strokeWidth={1.75} />
              ความเสี่ยง
            </p>
            <ul className="mt-1.5 list-disc space-y-0.5 pl-5">
              <li>เลขบัตรประชาชนไม่ใช่ความลับ — ใครรู้เลขบัตรของครู เข้าระบบเป็นครูคนนั้นได้ (ยื่นใบลา / ดูข้อมูลนักเรียนในความดูแล)</li>
              <li>แอดมินโรงเรียน ผู้บริหาร และผู้ดูแลส่วนกลาง ต้องใส่รหัสผ่านเสมอ แม้เปิดสวิตช์นี้</li>
              <li>เข้าจากอุปกรณ์ใหม่ เจ้าของบัญชีจะได้แจ้งเตือน และกด "ออกจากระบบทุกเครื่อง" ได้</li>
              <li>ทุกครั้งที่เข้าด้วยเลขบัตรถูกบันทึกไว้ด้านล่าง</li>
            </ul>
          </div>

          {canEdit && (
            <div className="mt-4 flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
              {enabled ? (
                <span className="text-xs text-slate-500">ปิดแล้วทุกคนต้องใส่รหัสผ่านทันที</span>
              ) : (
                <label className="flex items-start gap-2 text-xs text-slate-700">
                  <input
                    type="checkbox"
                    className="mt-0.5"
                    checked={ack}
                    onChange={(e) => setAck(e.target.checked)}
                  />
                  <span>รับทราบความเสี่ยงข้างต้นในนามโรงเรียน และต้องการเปิดใช้</span>
                </label>
              )}
              <button
                type="button"
                className={enabled ? 'btn-secondary' : 'btn-primary'}
                disabled={busy || (!enabled && !ack)}
                onClick={() => save(!enabled)}
              >
                {busy ? 'กำลังบันทึก...' : enabled ? 'ปิดการเข้าด้วยเลขบัตรอย่างเดียว' : 'เปิดใช้'}
              </button>
            </div>
          )}

          {message && (
            <div className={`mt-3 ${message.error ? 'alert-error' : 'alert-ok'}`}>{message.text}</div>
          )}

          <h3 className="mt-6 text-sm font-semibold text-ink">ประวัติการเข้าด้วยเลขบัตร (50 ครั้งล่าสุด)</h3>
          {logs.length === 0 ? (
            <p className="mt-2 text-xs text-slate-500">ยังไม่มีการเข้าด้วยเลขบัตร</p>
          ) : (
            <div className="mt-2 overflow-x-auto">
              <table className="table">
                <thead>
                  <tr>
                    <th>เวลา</th>
                    <th>บุคลากร</th>
                    <th>วิธี</th>
                    <th>อุปกรณ์</th>
                    <th>IP</th>
                  </tr>
                </thead>
                <tbody>
                  {logs.map((r) => (
                    <tr key={r.id}>
                      <td className="whitespace-nowrap text-xs tabular-nums">{thaiDateTime(r.logged_at)}</td>
                      <td className="text-sm">{names.get(r.id_user) || `#${r.id_user}`}</td>
                      <td>
                        <span className={r.method === 'citizen_only' ? 'badge-amber' : 'badge-slate'}>
                          {METHOD_LABEL[r.method]}
                        </span>
                      </td>
                      <td className="text-xs">{device(r.user_agent)}</td>
                      <td className="font-mono text-xs">{r.ip || '-'}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </>
      )}
    </section>
  );
}
