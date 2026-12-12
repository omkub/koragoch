import { useState, type FormEvent } from "react";
import { Link } from "react-router-dom";
import { Building2, FlaskConical, Globe } from "lucide-react";
import {
  authEmailForUsername,
  rememberedNewLogin,
  supabase,
} from "../supabase";
import { Field } from "../ui/components";
import {
  citizenIdProblem,
  cleanCitizenId,
  formatCitizenId,
} from "../citizenId";

type LoginMode = "citizen" | "username";

/**
 * แบบล็อกอินเริ่มต้น = ตามรูปแบบหน้าจอมือถือของโรงเรียนที่จำไว้ในเครื่อง
 * (แบบใหม่ → เลขบัตร · แบบเดิม / เครื่องที่ยังไม่เคยล็อกอิน → ชื่อผู้ใช้)
 * ลิงก์สลับด้านล่างฟอร์มเปลี่ยนเฉพาะครั้งนี้ ไม่จำ
 */
function readLoginMode(): LoginMode {
  return rememberedNewLogin() ? "citizen" : "username";
}

/** ข้อความแจ้งเมื่อถูกออกจากระบบเพราะไม่มีข้อมูลบุคลากรแล้ว (App.tsx ตั้งค่าไว้) */
export const DELETED_USER_NOTICE_KEY = "central_deleted_user_notice";

function takeDeletedUserNotice(): string | null {
  try {
    const msg = window.sessionStorage.getItem(DELETED_USER_NOTICE_KEY);
    if (msg) window.sessionStorage.removeItem(DELETED_USER_NOTICE_KEY);
    return msg;
  } catch {
    return null;
  }
}

export default function LoginPage() {
  // ระบบใหม่: เลขบัตรประชาชน + รหัสผ่าน (ค่าเริ่มต้น) · แบบเดิม: ชื่อผู้ใช้ + รหัสผ่าน
  const [mode, setModeState] = useState<LoginMode>(readLoginMode);
  const [citizenId, setCitizenId] = useState("");
  const [username, setUsername] = useState("");
  const [password, setPassword] = useState("");
  const [error, setError] = useState<string | null>(() =>
    takeDeletedUserNotice(),
  );
  const [busy, setBusy] = useState(false);
  /**
   * เลขบัตร: เริ่มด้วยเลขบัตรอย่างเดียว — server ตอบ need_password (แอดมิน / ผู้บริหาร /
   * โรงเรียนยังไม่เปิดสวิตช์) จึงขึ้นช่องรหัสผ่าน · แก้เลขบัตรแล้วกลับไปไม่มีช่องรหัส
   */
  const [needPassword, setNeedPassword] = useState(false);
  const showPassword = mode === "username" || needPassword;
  // ลืมรหัสผ่าน: กรอกชื่อผู้ใช้ / เลขบัตร → ส่งคำขอให้เจ้าหน้าที่ (Edge Function password-reset)
  const [forgotOpen, setForgotOpen] = useState(false);
  const [forgotId, setForgotId] = useState("");
  const [forgotMsg, setForgotMsg] = useState<string | null>(null);
  const [forgotError, setForgotError] = useState<string | null>(null);

  async function submitForgot(e: FormEvent) {
    e.preventDefault();
    setForgotError(null);
    const raw = forgotId.trim();
    const digits = raw.replace(/[\s-]/g, "");
    if (!raw) {
      setForgotError("กรุณากรอกชื่อผู้ใช้ หรือเลขบัตรประชาชน");
      return;
    }
    if (/^\d{13}$/.test(digits) && citizenIdProblem(digits)) {
      setForgotError(citizenIdProblem(digits));
      return;
    }
    setBusy(true);
    const { data, error: fnError } = await supabase.functions.invoke(
      "password-reset",
      {
        body: { action: "request", identifier: raw },
      },
    );
    setBusy(false);
    if (fnError) {
      let message = "ส่งคำขอไม่สำเร็จ กรุณาลองใหม่";
      try {
        const body = await (fnError as { context?: Response }).context?.json();
        if (body?.error) message = body.error;
      } catch {
        /* ใช้ข้อความกลาง */
      }
      setForgotError(message);
      return;
    }
    setForgotMsg(data?.message ?? "ส่งคำขอแล้ว กรุณารอเจ้าหน้าที่ติดต่อกลับ");
  }

  function openForgot(open: boolean) {
    setForgotOpen(open);
    setForgotId("");
    setForgotMsg(null);
    setForgotError(null);
    setError(null);
  }

  async function submit(e: FormEvent) {
    e.preventDefault();
    setError(null);
    if (mode === "citizen") {
      const problem = citizenIdProblem(citizenId);
      if (problem || !cleanCitizenId(citizenId)) {
        setError(problem || "กรุณากรอกเลขบัตรประชาชน");
        return;
      }
      setBusy(true);
      // citizen-login หาบัญชีจากเลขบัตรแล้ว sign in ให้ (supabase/functions/citizen-login)
      const { data, error: fnError } = await supabase.functions.invoke(
        "citizen-login",
        {
          body: {
            citizen_id: cleanCitizenId(citizenId),
            password: needPassword ? password : "",
          },
        },
      );
      let message: string | null = null;
      if (fnError) {
        try {
          const body = await (
            fnError as { context?: Response }
          ).context?.json();
          message = body?.error ?? null;
        } catch {
          /* ใช้ข้อความกลาง */
        }
        setError(message ?? "เลขบัตรประชาชนหรือรหัสผ่านไม่ถูกต้อง");
        setBusy(false);
        return;
      }
      if (data?.need_password) {
        setNeedPassword(true);
        setError(
          needPassword
            ? "เลขบัตรประชาชนหรือรหัสผ่านไม่ถูกต้อง"
            : "กรุณากรอกรหัสผ่านเพื่อเข้าสู่ระบบ",
        );
        setBusy(false);
        return;
      }
      const { error: sessionError } = await supabase.auth.setSession({
        access_token: data.access_token,
        refresh_token: data.refresh_token,
      });
      if (sessionError) setError("เข้าสู่ระบบไม่สำเร็จ กรุณาลองใหม่");
      setBusy(false);
      return;
    }

    setBusy(true);
    const { error: authError } = await supabase.auth.signInWithPassword({
      email: authEmailForUsername(username),
      password,
    });
    if (authError) {
      setError("ชื่อผู้ใช้หรือรหัสผ่านไม่ถูกต้อง");
      setBusy(false);
      return;
    }

    setBusy(false);
  }

  function setMode(next: LoginMode) {
    setModeState(next);
    setNeedPassword(false);
    setError(null);
  }

  return (
    <div className="grid min-h-screen place-items-center bg-canvas px-4 py-12">
      <div className="w-full max-w-[400px]">
        <div className="mb-6 flex flex-col items-center text-center">
          <div className="grid h-12 w-12 place-items-center rounded-xl bg-brand-600 text-white">
            <Building2 className="h-5 w-5" strokeWidth={1.5} />
          </div>
          <p className="mt-3 text-xs font-medium text-brand-600">
            ระบบงานโรงเรียน
          </p>
          <h1 className="mt-1 text-2xl font-semibold tracking-tight text-ink">
            เข้าสู่ระบบโรงเรียน
          </h1>
          <p className="mt-1 text-xs text-slate-500">
            {mode === "citizen"
              ? needPassword
                ? "บัญชีนี้ต้องใส่รหัสผ่านเดียวกับระบบวันลาของโรงเรียน"
                : "กรอกเลขบัตรประชาชนเพื่อเข้าสู่ระบบ"
              : "ใช้ชื่อผู้ใช้และรหัสผ่านเดียวกับระบบวันลาของโรงเรียน"}
          </p>
        </div>

        {forgotOpen ? (
          <form
            className="surface-card flex flex-col gap-4 p-6"
            onSubmit={submitForgot}
          >
            <div>
              <h2 className="text-base font-semibold text-ink">ลืมรหัสผ่าน</h2>
              <p className="mt-1 text-xs text-slate-500">
                กรอกชื่อผู้ใช้ หรือเลขบัตรประชาชนของคุณ แล้วรอเจ้าหน้าที่ติดต่อกลับ
              </p>
            </div>
            {forgotMsg ? (
              <div className="alert-ok whitespace-pre-line">{forgotMsg}</div>
            ) : (
              <>
                <Field label="ชื่อผู้ใช้ หรือเลขบัตรประชาชน 13 หลัก">
                  <input
                    className="input"
                    value={forgotId}
                    placeholder="กรอกชื่อผู้ใช้ หรือเลขบัตรประชาชน"
                    onChange={(e) => setForgotId(e.target.value)}
                    autoFocus
                    required
                  />
                </Field>
                {forgotError && (
                  <div className="alert-error">{forgotError}</div>
                )}
                <button
                  type="submit"
                  className="btn-primary w-full py-2.5 text-sm"
                  disabled={busy}
                >
                  {busy ? "กำลังส่ง..." : "บันทึก"}
                </button>
              </>
            )}
            <button
              type="button"
              className="text-center text-xs font-semibold text-brand-700 hover:underline"
              onClick={() => openForgot(false)}
            >
              กลับไปหน้าเข้าสู่ระบบ
            </button>
          </form>
        ) : (
          <form
            className="surface-card flex flex-col gap-4 p-6"
            onSubmit={submit}
          >
            {mode === "citizen" ? (
              <Field label="เลขบัตรประชาชน 13 หลัก">
                <input
                  className="input font-mono"
                  value={citizenId}
                  inputMode="numeric"
                  placeholder="x-xxxx-xxxxx-xx-x"
                  onChange={(e) => {
                    const next = formatCitizenId(e.target.value);
                    if (next !== citizenId) {
                      setNeedPassword(false);
                      setPassword("");
                    }
                    setCitizenId(next);
                  }}
                  autoComplete="username"
                  autoFocus
                  required
                />
              </Field>
            ) : (
              <Field label="ชื่อผู้ใช้ (Username)">
                <input
                  className="input"
                  value={username}
                  placeholder="กรอกชื่อผู้ใช้"
                  onChange={(e) => setUsername(e.target.value)}
                  autoComplete="username"
                  autoFocus
                  required
                />
              </Field>
            )}
            {showPassword && (
              <Field label="รหัสผ่าน (Password)">
                <input
                  className="input"
                  type="password"
                  value={password}
                  placeholder="กรอกรหัสผ่าน"
                  onChange={(e) => setPassword(e.target.value)}
                  autoComplete="current-password"
                  autoFocus={mode === "citizen"}
                  required
                />
              </Field>
            )}
            {error && <div className="alert-error">{error}</div>}
            <button
              type="submit"
              className="btn-primary mt-1 w-full py-2.5 text-sm"
              disabled={busy}
            >
              {busy ? "กำลังตรวจสอบสิทธิ์..." : "เข้าสู่ระบบ"}
            </button>
            <button
              type="button"
              className="text-center text-xs font-semibold text-brand-700 hover:underline"
              onClick={() =>
                setMode(mode === "citizen" ? "username" : "citizen")
              }
            >
              {mode === "citizen"
                ? "เข้าด้วยชื่อผู้ใช้ (แบบเดิม)"
                : "เข้าด้วยเลขบัตรประชาชน"}
            </button>
            <button
              type="button"
              className="text-center text-xs text-slate-500 hover:text-brand-700 hover:underline"
              onClick={() => openForgot(true)}
            >
              ลืมรหัสผ่าน?
            </button>
          </form>
        )}

        <div className="mt-4 text-center">
          <Link
            to="/public"
            className="inline-flex w-full items-center justify-center gap-2 rounded-xl border border-brand-200 bg-white px-4 py-2.5 text-xs font-semibold text-brand-700 shadow-sm transition-colors hover:bg-brand-50"
          >
            <Globe className="h-4 w-4 text-brand-600" strokeWidth={1.75} />
            <span>เข้าชมหน้าเว็บโรงเรียน (สำหรับบุคคลภายนอก · ไม่ต้องล็อกอิน)</span>
          </Link>
          <Link
            to="/register"
            className="mt-2 inline-flex w-full items-center justify-center gap-2 rounded-xl px-4 py-2 text-xs font-semibold text-slate-600 transition-colors hover:bg-white hover:text-brand-700"
          >
            <FlaskConical className="h-4 w-4" strokeWidth={1.75} />
            <span>สมัครทดลองใช้งานระบบ (โรงเรียนทดลอง)</span>
          </Link>
        </div>
      </div>
    </div>
  );
}
