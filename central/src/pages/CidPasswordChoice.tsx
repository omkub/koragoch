import { useState, type FormEvent } from 'react';
import { KeyRound } from 'lucide-react';
import { supabase } from '../supabase';
import { Field } from '../ui/components';

/**
 * หลังเจ้าหน้าที่อนุมัติ "ลืมรหัสผ่าน" รหัสของผู้ใช้ = เลข 6 หลักท้ายของเลขบัตร
 * (Teachers.forgotPasswordStatus = 'cid_reset') — เข้าระบบครั้งแรกต้องเลือกก่อนว่า
 *   • ใช้รหัสเลขท้ายบัตรต่อ (ไม่เปลี่ยน) หรือ
 *   • ตั้งรหัสผ่านใหม่ (รหัสผ่าน + ยืนยัน · บันทึก / ย้อนกลับ)
 * บันทึกผ่าน Edge Function password-reset (action choose) ซึ่งล้างสถานะให้
 */
export default function CidPasswordChoice({
  onDone,
  onSignOut,
}: {
  onDone: () => void;
  onSignOut: () => void;
}) {
  const [step, setStep] = useState<'choose' | 'new'>('choose');
  const [password, setPassword] = useState('');
  const [confirm, setConfirm] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  async function save(mode: 'keep' | 'new') {
    setError(null);
    if (mode === 'new') {
      if (password.trim().length < 6) {
        setError('รหัสผ่านใหม่ต้องยาวอย่างน้อย 6 ตัว');
        return;
      }
      if (password !== confirm) {
        setError('รหัสผ่านและยืนยันรหัสผ่านไม่ตรงกัน');
        return;
      }
    }
    setBusy(true);
    const { error: fnError } = await supabase.functions.invoke('password-reset', {
      body: { action: 'choose', mode, new_password: mode === 'new' ? password : undefined },
    });
    if (fnError) {
      let message = 'บันทึกไม่สำเร็จ กรุณาลองใหม่';
      try {
        const body = await (fnError as { context?: Response }).context?.json();
        if (body?.error) message = body.error;
      } catch {
        /* ใช้ข้อความกลาง */
      }
      setError(message);
      setBusy(false);
      return;
    }
    setBusy(false);
    onDone();
  }

  function submitNew(e: FormEvent) {
    e.preventDefault();
    void save('new');
  }

  return (
    <div className="grid min-h-screen place-items-center bg-canvas px-4 py-12">
      <div className="surface-card w-full max-w-[420px] p-6">
        <div className="mb-4 flex items-center gap-3">
          <div className="grid h-10 w-10 place-items-center rounded-xl bg-brand-50 text-brand-700">
            <KeyRound className="h-5 w-5" strokeWidth={1.75} />
          </div>
          <div>
            <h1 className="text-lg font-semibold text-ink">
              {step === 'choose' ? 'เลือกรหัสผ่านที่จะใช้ต่อ' : 'ตั้งรหัสผ่านใหม่'}
            </h1>
            <p className="text-xs text-slate-500">
              ตอนนี้คุณเข้าระบบด้วยเลข 6 หลักท้ายของเลขบัตรประชาชน
            </p>
          </div>
        </div>

        {step === 'choose' ? (
          <div className="flex flex-col gap-3">
            <button
              type="button"
              className="btn-primary w-full py-2.5 text-sm"
              disabled={busy}
              onClick={() => void save('keep')}
            >
              {busy ? 'กำลังบันทึก...' : 'ใช้รหัสผ่านเลขท้ายบัตร 6 หลักต่อ'}
            </button>
            <button
              type="button"
              className="btn-secondary w-full py-2.5 text-sm"
              disabled={busy}
              onClick={() => {
                setError(null);
                setStep('new');
              }}
            >
              ตั้งรหัสผ่านเอง
            </button>
            {error && <div className="alert-error">{error}</div>}
          </div>
        ) : (
          <form className="flex flex-col gap-4" onSubmit={submitNew}>
            <Field label="รหัสผ่านใหม่">
              <input
                className="input"
                type="password"
                value={password}
                placeholder="อย่างน้อย 6 ตัว"
                onChange={(e) => setPassword(e.target.value)}
                autoComplete="new-password"
                autoFocus
                required
              />
            </Field>
            <Field label="ยืนยันรหัสผ่าน">
              <input
                className="input"
                type="password"
                value={confirm}
                placeholder="กรอกรหัสผ่านอีกครั้ง"
                onChange={(e) => setConfirm(e.target.value)}
                autoComplete="new-password"
                required
              />
            </Field>
            {error && <div className="alert-error">{error}</div>}
            <div className="flex gap-2">
              <button
                type="button"
                className="btn-secondary flex-1 py-2.5 text-sm"
                disabled={busy}
                onClick={() => {
                  setError(null);
                  setStep('choose');
                }}
              >
                ย้อนกลับ
              </button>
              <button type="submit" className="btn-primary flex-1 py-2.5 text-sm" disabled={busy}>
                {busy ? 'กำลังบันทึก...' : 'บันทึก'}
              </button>
            </div>
          </form>
        )}

        <button
          type="button"
          className="mt-4 w-full text-center text-xs text-slate-500 hover:underline"
          onClick={onSignOut}
        >
          ออกจากระบบ
        </button>
      </div>
    </div>
  );
}
