import { supabase } from './supabase';

// ═══════════════════════════════════════════════════════════════
// เลขบัตรประชาชนบุคลากร — ตาราง TeacherCitizenIds (supabase/teachers_citizen_id.sql)
// อ่านได้เฉพาะเจ้าของ / แอดมินโรงเรียน / super admin · เขียนผ่าน set_teacher_citizen_id()
// กติกาตรวจเลขต้องตรงกับ is_valid_thai_citizen_id() ในฐานข้อมูล
// ═══════════════════════════════════════════════════════════════

/** ตัดทุกอย่างที่ไม่ใช่ตัวเลข */
export const cleanCitizenId = (value: string) => value.replace(/\D/g, '');

/** 13 หลัก + หลักตรวจสอบ mod 11 */
export function isValidCitizenId(value: string): boolean {
  const d = cleanCitizenId(value);
  if (!/^\d{13}$/.test(d)) return false;
  let sum = 0;
  for (let i = 0; i < 12; i++) sum += Number(d[i]) * (13 - i);
  return (11 - (sum % 11)) % 10 === Number(d[12]);
}

/** 1101700203453 → 1-1017-00203-45-3 (พิมพ์ไม่ครบก็จัดเท่าที่มี) */
export function formatCitizenId(value: string): string {
  const d = cleanCitizenId(value).slice(0, 13);
  const parts = [d.slice(0, 1), d.slice(1, 5), d.slice(5, 10), d.slice(10, 12), d.slice(12, 13)];
  return parts.filter(Boolean).join('-');
}

/** แสดงในตาราง: 1-1017-xxxxx-xx-3 */
export function maskCitizenId(value: string | null | undefined): string {
  const d = cleanCitizenId(value ?? '');
  if (d.length !== 13) return '';
  return `${d[0]}-${d.slice(1, 5)}-xxxxx-xx-${d[12]}`;
}

/** ข้อความเตือนระหว่างพิมพ์ ('' = ใช้ได้ / ยังว่าง) */
export function citizenIdProblem(value: string): string {
  const d = cleanCitizenId(value);
  if (!d) return '';
  if (d.length !== 13) return `ต้องมี 13 หลัก (ตอนนี้ ${d.length} หลัก)`;
  if (!isValidCitizenId(d)) return 'เลขบัตรไม่ถูกต้อง (หลักสุดท้ายไม่ตรง)';
  return '';
}

export type CitizenIdMap = Map<number, string>;

/**
 * เลขบัตรของบุคลากรตาม id_user — คืน null ถ้ายังไม่ได้รัน SQL (ไม่มีตาราง)
 * RLS คืนเฉพาะแถวที่ผู้ใช้มีสิทธิ์เห็น
 */
export async function fetchCitizenIds(ids: number[]): Promise<CitizenIdMap | null> {
  const map: CitizenIdMap = new Map();
  for (let i = 0; i < ids.length; i += 200) {
    const { data, error } = await supabase
      .from('TeacherCitizenIds')
      .select('id_user, citizen_id')
      .in('id_user', ids.slice(i, i + 200));
    if (error) return null;
    for (const r of data ?? []) map.set(r.id_user as number, r.citizen_id as string);
  }
  return map;
}

/** ตั้ง / ล้าง (ค่าว่าง) เลขบัตร — คืนข้อความ error หรือ null */
export async function saveCitizenId(idUser: number, value: string): Promise<string | null> {
  const { error } = await supabase.rpc('set_teacher_citizen_id', {
    p_id_user: idUser,
    p_citizen_id: cleanCitizenId(value),
  });
  return error ? error.message : null;
}
