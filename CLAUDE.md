# CLAUDE.md

รายละเอียดโปรเจค วิธีรัน และวิธี deploy ดูที่ `README.md`

## คำเรียกส่วนต่างๆ ของระบบ

ใช้คำเหล่านี้ทุกครั้งที่คุย สรุป วางแผน หรือแก้งาน

| คำเรียก | คืออะไร | โค้ด |
|---|---|---|
| **web** | เว็บโรงเรียน + ส่วนดูแลระบบวันลา (React + TypeScript + Vite) เสิร์ฟที่ `/central/` | `central/` |
| ├ **web โรงเรียน** | ฝ่าย 4 ฝ่าย → Module ย่อย (`/`, `/division/:divisionKey/:moduleKey`) | `central/src/school/` |
| └ **web ดูแลระบบ** | ตั้งค่าระบบวันลา / โรงเรียน / สิทธิ์ (`/leave-admin`, `/schools`, `/forms`, `/admin/*` …) | `central/src/pages/` |
| **app** | แอป Flutter ระบบวันลา (build เป็นเว็บ) | `lib/` |
| ├ **app PC** | จอกว้าง ≥ 1100px → `MainLayout` | `lib/screens/main_layout.dart` + หน้าจอใน `lib/screens/` |
| └ **app มือถือ** | จอแคบกว่า 1100px | — |
| &nbsp;&nbsp;&nbsp;• แบบใหม่ | `MobileShell` (ค่าเริ่มต้น) | `lib/screens/mobile_v2/` |
| &nbsp;&nbsp;&nbsp;• แบบเดิม | `MobileMainLayout` (โรงเรียนเลือกได้ — `SchoolInfo.useOldMobileUi`) | `lib/screens/mobile/` |

- ตัวเลือกหน้าจอ PC / มือถือ อยู่ที่ `lib/screens/responsive_layout.dart`
- ⚠️ **app มือถือแบบเดิม ห้ามแก้** (เจ้าของสั่ง) งานมือถือทำเฉพาะ `lib/screens/mobile_v2/` · ไฟล์ที่ใช้ร่วมกัน (เช่น `login_screen.dart`, หน้าไปราชการ / บุคลากร / ผู้ใช้, widget และ service กลาง) แก้แล้วกระทบแบบเดิมและ PC ต้องถามเจ้าของก่อน
- โฟลเดอร์ `web/` ที่ root เป็นไฟล์ประกอบของ Flutter (`index.html`, ไอคอน) **ไม่ใช่** "web"
- `school-web/` (เว็บโรงเรียนแยกที่ `/school/`) **เลิกใช้แล้ว** — รวมเข้า `central/src/school/` ตั้งแต่ commit `20d67d8`
- ถ้าสั่งงาน "app" โดยไม่ระบุ และงานกระทบหน้าจอ ให้ระบุให้ชัดว่าแก้ app PC, app มือถือ (แบบใหม่ / แบบเดิม) หรือทั้งหมด

## web โรงเรียน: โรงเรียน → ฝ่าย → Module

- ฝ่ายเริ่มต้น 4 ฝ่าย (`division_key`): `hr` บุคคล · `academic` วิชาการ · `admin` บริหารทั่วไป · `finance` งบประมาณ
  ตาราง `SchoolWebDivisions` (ต่อโรงเรียน) + `SchoolWebDivisionModules` (Module ในฝ่าย) + `SchoolWebModuleCatalog` (ทะเบียน Module กลาง)
  นิยามฝั่งโค้ด + ค่าสำรองเมื่อยังไม่มีตาราง: `central/src/school/mapping.ts` (`FALLBACK_CATALOG`)
- Module มาตรฐาน (`module_key`): `leave-system`, `staff-registry`, `departments` (hr) · `students-classrooms`, `curriculum-schedule` (academic) · `documents`, `announcements` (admin) · `finance-budget` (finance) · `appointment-orders` (ทุกฝ่าย)
- เพิ่ม Module ใหม่: เพิ่มใน `FALLBACK_CATALOG` + แถวใน `SchoolWebModuleCatalog` (SQL) + หน้าใน `central/src/school/` + ผูกเส้นทางใน `central/src/App.tsx`
- โครงหน้า (เมนูฝ่าย / Module): `central/src/school/UnifiedShell.tsx`

## สิทธิ์ 4 ระดับ (web โรงเรียน)

นิยามที่ `central/src/school/staffDivisionMapping.ts` (`SchoolRoleTier`)

| ระดับ | เห็นอะไร |
|---|---|
| `user` ผู้ใช้งาน | เฉพาะฝ่ายที่ตัวเองสังกัด และ Module ในฝ่ายนั้น |
| `executive` ผู้บริหาร | ทุกฝ่ายในโรงเรียน (ดูรายงาน / อนุมัติ) |
| `school_admin` Admin โรงเรียน | ทุกฝ่าย ทุก Module ในโรงเรียนตัวเอง + จัดการได้ |
| `super_admin` | ทุกโรงเรียน + กำหนดเพดานสิทธิ์ระดับโรงเรียน |

- ตัวตัดสินสิทธิ์ฝ่าย / ระบบงานชุดเดียวของ web: `resolveDivisionAccess` / `resolveModuleAccess` ใน `staffDivisionMapping.ts` (เมนูซ้าย + หน้าดูตัวอย่างเมนูใช้ร่วมกัน) ลำดับ: แอดมิน → สังกัดฝ่าย → ตามบทบาท → ผู้บริหารเห็นทุกฝ่าย → **ไม่เห็น**
- ครูที่ไม่สังกัดฝ่าย = ครูผู้สอน เห็นเฉพาะ "งานของฉัน" (`/school/my-work`, `MyWorkPage.tsx` / `MyGradesPage.tsx`) — ข้อมูลผูกกับ `teacher_id` / `advisor_teacher_id` / `SchoolWebOrderMembers.id_user` · กรอกคะแนนกันในฐานข้อมูลด้วย `is_teacher_of_student_subject` (`supabase/school_web_teacher_grades.sql`)
- สังกัดฝ่ายของบุคลากร (บุคลากร ↔ ฝ่าย ↔ Module): หน้า `/admin/mapping` (`DivisionMappingPage.tsx`)
- สิทธิ์ฝ่าย / Module / แท็บ "เว็บโรงเรียน" ตามบทบาท + รายบุคคล: `/admin/division-permissions`, `/user-permissions` — โค้ด `roleModulePermissions.ts`
- เพดานระดับโรงเรียน (แพ็กเกจ + Module ที่อนุญาต) โดย Super Admin: `schoolPackage.ts`
- สิทธิ์ "แก้ไข" ฝ่าย / ระบบงาน บังคับในฐานข้อมูลด้วย `can_edit_school_web(id_school, division_key, module_key)` (`supabase/school_web_division_edit.sql`) — แก้ลำดับตัดสินสิทธิ์ใน web ต้องแก้ฟังก์ชันนี้ให้ตรงกันด้วย
- ตาราง `SchoolWebRoleDivisionAccess` เลิกใช้แล้ว (ย้ายเข้า `Permissions`)
- **ไม่มีตารางสิทธิ์ใหม่** — สิทธิ์ทั้งหมดเก็บในตาราง `Permissions` เดิม `(id_school, id_role, menu_id, status)` ด้วย `menu_id` พิเศษ (ดูค่าคงที่ใน `schoolPackage.ts` / `roleModulePermissions.ts`) เพื่อผ่าน RLS เดิมได้ทันที ห้ามใช้ `menu_id` ชนกับเมนูของ app
- ตัวกันสิทธิ์จริงคือ RLS ในฐานข้อมูล ฝั่งเว็บแค่ซ่อนเมนู

## ล็อกอินด้วยเลขบัตรประชาชน (ระบบใหม่เท่านั้น)

- ระบบใหม่ = web (`central/`) + app จอแคบ < 1100px · app PC ใช้ชื่อผู้ใช้ + รหัสผ่านเหมือนเดิม
- หน้าล็อกอินเริ่มแบบไหน = รูปแบบหน้าจอมือถือของโรงเรียน (ค่ารายสิทธิ์ก่อน) ที่จำไว้ในเครื่อง key `schoolMobileUiOld` (app: SharedPreferences, web: localStorage `flutter.schoolMobileUiOld` — ใช้ร่วมกัน) แบบใหม่ = เลขบัตร · แบบเดิม / เครื่องที่ยังไม่เคยล็อกอิน = ชื่อผู้ใช้ · ลิงก์สลับไม่จำ
- app เลือกหน้าล็อกอินที่ `LoginGate` (`mobile_v2/mobile_login_gate.dart`): จอ < 1100px + เครื่องจำว่าเป็นแบบใหม่ (`schoolMobileUiOld = false`) = `MobileLoginScreen` สีเขียว · นอกนั้น (PC / แบบเดิม / เครื่องที่ยังไม่เคยล็อกอิน) = `LoginScreen` เดิม · เปิดหน้าล็อกอินของแบบใหม่ให้เรียก `LoginGate` ไม่เรียกหน้าใดหน้าหนึ่งตรงๆ
- ⚠️ ขั้นตอนล็อกอินใน app มี 2 ชุดที่ต้องตรงกัน: `login_screen.dart` (เดิม) และ `mobile_v2/mobile_login_service.dart` (แบบใหม่) — แก้ด่านตรวจ / ค่าที่จำในเครื่องที่หนึ่งต้องแก้อีกที่ · เทสต์ `test/mobile_login_test.dart`
- เลขบัตรเก็บใน `TeacherCitizenIds` แยกจาก `Teachers` (ห้ามย้ายเข้า `Teachers` — ทุกคนในโรงเรียนอ่านแถว `Teachers` ได้) · เขียนผ่าน `set_teacher_citizen_id()` · ตัวตรวจเลขมี 3 ที่ต้องตรงกัน: `is_valid_thai_citizen_id` (SQL), `citizenId.ts`, `citizen_id_service.dart`
- Edge Function `citizen-login`: เลขบัตร + รหัสผ่าน หรือเลขบัตรอย่างเดียว (`citizen_only_login_allowed`: โรงเรียนเปิดสวิตช์ `SchoolCitizenLoginSettings` + **ไม่ใช่แอดมิน 22 / ผู้บริหาร 24 / super admin**) ไม่ผ่าน = `{ need_password: true }` · ประวัติ `CitizenLoginLog` · เข้าจากอุปกรณ์ใหม่แจ้งเจ้าของผ่าน `AppNotifications`
- ⚠️ เลขบัตรอย่างเดียว = ใครรู้เลขบัตรเข้าแทนได้ (เจ้าของรับทราบ) — ห้ามผ่อนเงื่อนไขแอดมิน / ผู้บริหาร · สวิตช์ค่าเริ่มต้นปิด ตั้งที่ `/school/settings/general`
- SQL: `teachers_citizen_id.sql` · `teachers_citizen_login.sql` · `teachers_citizen_only_login.sql`

## ลืมรหัสผ่าน (รหัส = เลขท้ายบัตร 6 หลัก)

- ไม่มีปุ่ม "รีเซ็ตรหัสผ่าน" ของแอดมินแล้ว · ผู้ใช้กด "ลืมรหัสผ่าน" (app ทุกจอ + web) กรอกชื่อผู้ใช้หรือเลขบัตร → คำขอใน `PasswordResetRequests`
- เจ้าหน้าที่อนุมัติ (web หน้าบุคลากร `ForgotPasswordRequestsPanel.tsx` · app PC จัดการผู้ใช้ · app มือถือ `mobile_password_reset_screen.dart` — ขั้นตอนร่วม `lib/widgets/forgot_password_approval.dart`) ได้เฉพาะคนที่มีเลขบัตรใน `TeacherCitizenIds` แล้ว
- อนุมัติ → รหัสใน Auth = 6 หลักท้ายเลขบัตร + `Teachers.forgotPasswordStatus = 'cid_reset'` → เข้าระบบครั้งแรกต้องเลือก "ใช้ต่อ" / "ตั้งรหัสเอง" (app `_promptCidResetChoice` ใน `login_screen.dart` · แบบใหม่ `mobile_v2/widgets/m_login_sheets.dart`, web `CidPasswordChoice.tsx`) แล้วล้างสถานะ
- Edge Function `password-reset` (request / approve / cancel / choose) · SQL `password_reset_requests.sql` · สถานะเดิม `waiting` / `reset_by_admin` + `clever-responder` เหลือไว้รองรับข้อมูลเก่าเท่านั้น

## ผู้ใช้งาน / บุคลากร บน app มือถือแบบใหม่

- หน้าของตัวเองใน `mobile_v2/` ไม่ใช้ `user_management_screen.dart` / `personnel_screen.dart` แล้ว (สองไฟล์นี้เหลือใช้ที่ app PC และแบบเดิม): `mobile_users.dart` → รายชื่อ `mobile_user_list.dart` → เมนูรายคน `mobile_user_actions.dart` → ฟอร์ม `mobile_user_form.dart` · `mobile_personnel.dart`
- ⚠️ กติกามี 2 ชุดที่ต้องตรงกัน — แก้ที่หนึ่งต้องแก้อีกที่:
  - บันทึกผู้ใช้: `_saveUser` ใน `user_management_screen.dart` ↔ `saveUserForm` ใน `mobile_v2/user_form_data.dart` (เทสต์ `test/mobile_user_form_test.dart`)
  - ตัวกรอง / ลำดับรายชื่อผู้ใช้: `user_management_screen.dart` ↔ `mobile_v2/user_list_data.dart`
  - เพิ่ม / แก้ / ลบข้อมูลพื้นฐาน: `user_management_screen.dart` ↔ `mobile_v2/master_data_edit.dart` (เทสต์ `test/mobile_master_data_test.dart`)
  - จัดกลุ่มบุคลากร / ทำเนียบ: `personnel_screen.dart` ↔ `mobile_v2/personnel_data.dart`
- ตำแหน่งบริหาร: เรียก `assignAdminPosition` **ก่อน** แก้ทะเบียน และห้ามเขียน `ตำแหน่งงานบริหาร` ลงทะเบียนเองเมื่อมีระบบประวัติ ไม่งั้นชื่อผู้ลงนามในใบลาเก่าจะผิด
- ข้อมูลพื้นฐาน (`mobile_master_data.dart`) บนมือถือแบบใหม่: เพิ่ม / แก้ชื่อ / ลบได้**เฉพาะแอดมิน** (เจ้าของสั่ง) หมวดที่ใช้ร่วมทุกโรงเรียนเฉพาะส่วนกลาง · รอบปีงบ (`mobile_rounds.dart`) **ดูได้อย่างเดียว** · นำเข้าข้อมูล สิทธิ์ LINE วันหยุด ทำที่ app PC เท่านั้น

## SSO ระหว่าง app ↔ web (2 ทาง)

ทั้งสองอยู่โดเมนเดียวกัน (`rbp-chanikarnn.web.app` และ `/central/`) ใช้ Supabase Auth ชุดเดียวกัน
- **app → web**: app PC มีแท็บ "เว็บโรงเรียน" (`lib/screens/school_web_tab_screen.dart`) ฝัง `/central/` (`lib/widgets/school_web_frame*.dart`) และส่ง `sso_access_token` / `sso_refresh_token` ทาง URL hash (`lib/utils/web_platform_web.dart`) — web รับที่ `hydrateSsoSession()` ใน `central/src/supabase.ts`
- **web → app**: app อ่าน `sso_refresh_token` จาก URL หรือ session ของ web ใน localStorage (`consumeIncomingSsoRefreshToken()`) แล้ว `setSession` ใน `lib/main.dart` และเติมข้อมูลผู้ใช้ลง SharedPreferences
- การเห็นแท็บ "เว็บโรงเรียน" ใน app คุมด้วยสิทธิ์เมนู `6` / `เว็บโรงเรียน`
- แก้ชื่อ key ของ token ต้องแก้ทั้งสองฝั่งพร้อมกัน

## คำสั่งแต่งตั้ง (Module `appointment-orders`)

- หน้า 2 ฝั่ง: ฟอร์มซ้าย + ตัวอย่าง A4 ขวา (`AppointmentOrdersPage.tsx`, `OrderWordPreviewPane.tsx`)
- ข้อมูล: `appointmentOrders.ts` → ตาราง `SchoolWebOrders`, `SchoolWebOrderGroups`, `SchoolWebOrderMembers`
- หัวข้อ 3 ชนิด (`kind`): `section` หัวข้อกลุ่ม · `committee` คณะ/งาน + ตาราง · `person` รายบุคคล · ชั้น `level` 1 = ๖. 2 = ๖.๑ · เลขข้อคำนวณที่ `computeHeadingLabels()` ที่เดียว (นับใหม่ทุกหัวข้อกลุ่ม) · `sign_first` = ลงนามหน้าแรก + แนบท้าย
- รูปแบบอ้างอิง: ไฟล์ต้นฉบับคำสั่งแต่งตั้งของโรงเรียน (ตาราง 4 คอลัมน์ ลำดับ | ชื่อ | ตำแหน่ง | หน้าที่ในคณะ, หน้าที่ในคณะใช้คำว่า "กรรมการ")
- ส่งออก .docx สร้างเองในเบราว์เซอร์ (ZIP + OpenXML, ฝังตราครุฑ, ตัวเลขไทย/อารบิกต่อส่วน): `exportOrderDocx.ts`

## ฐานข้อมูลของ web โรงเรียน

SQL อยู่ใน `supabase/school_web_*.sql` (รันซ้ำได้ · สร้างตารางใหม่ขึ้นต้น `SchoolWeb…` ไม่แตะตารางของระบบวันลา · RLS ใช้ `can_see_school` / `is_admin` / `is_super_admin` / `current_school_id` ที่มีอยู่แล้ว) ลำดับรันอยู่ใน `README.md`

## โรงเรียนทดลองใช้ (Demo)

- โรงเรียนทดลอง = แถวใน `SchoolWebDemoConfig` (ตอนนี้ id 3) · ตรวจด้วย `is_demo_school(id)` · ไม่เพิ่มคอลัมน์ในตาราง `Schools`
- ผู้ทดลอง = "ครู" ของโรงเรียนทดลอง (`trial_role_id`, ระดับผู้ใช้งาน) + editor ทั้ง 4 ฝ่าย · ห้ามให้สิทธิ์แอดมิน (id 22) และชื่อบทบาทห้ามมีคำว่า "ผู้ดูแลระบบ" (app บังคับเปิดเมนูแอดมินจากชื่อ)
- สิ่งที่ผ่อนให้เฉพาะโรงเรียนทดลองต้องเช็ก `is_demo_school` ทุกครั้ง (เช่น `can_write_student_guardian`) · เว็บสาธารณะไม่แสดงรายชื่อบุคลากรของโรงเรียนทดลอง
- สมัครทดลอง: หน้า `/register` (`RegisterPage.tsx`, เปิดได้โดยไม่ล็อกอิน) → Edge Function `trial-register` (service_role) → ล็อกอินอัตโนมัติ · ชื่อผู้ใช้ขึ้นต้น `demo_` · บัญชีอยู่ใน `SchoolWebDemoAccounts`
- ผู้ทดลองไม่ส่ง LINE / ไม่อัปโหลด Google Drive (`school-bridge`) · บัญชีหมดอายุลบอัตโนมัติ (`cleanup_expired_demo_accounts`, pg_cron) · ส่วนกลางจัดการที่ `/admin/demo`
- SQL: `supabase/school_web_demo_setup.sql` (ตั้งค่า) · `school_web_demo_seed.sql` (ข้อมูลตั้งต้น + `reset_demo_school_data`) · `school_web_demo_signup.sql` (สมัคร)

## ดีไซน์

ชุดสี / ตัวอักษรกลางของ app อยู่ที่ `lib/theme/app_tokens.dart` (สีหลักน้ำเงินกรมท่า `#1E3A8A`, Sarabun, สถานะเป็นตรายาง `StatusStamp`) — web ใช้ชุดเดียวกันใน `central/tailwind.config.js` (`brand`) ห้ามเพิ่มสี hex เองในหน้าจอ

**ข้อยกเว้น: app มือถือแบบใหม่** (`lib/screens/mobile_v2/`) ใช้ชุดสีเขียวของตัวเองที่ `mobile_v2/theme/m_tokens.dart` (`MColors` สีหลัก `#005139`, `MText` หัวข้อ IBM Plex Sans Thai / เนื้อความ Noto Sans Thai, ป้ายสถานะ `MStatusPill`) หน้าใหม่ครอบด้วย `buildMobileTheme()` · ห้ามแก้ `app_tokens.dart` เพื่อปรับหน้าตาแบบใหม่ และห้ามใช้ชุดเขียวนอก `mobile_v2/` · หน้าที่ใช้ไฟล์ร่วมกับ PC / แบบเดิมยังเป็นสีเดิม · แก้หน้าจอแล้วต้องแก้คู่มือ `docs/manual/new-*-manual` ด้วย

**ข้อยกเว้น: หน้าเว็บสาธารณะ** (`/public`, `PublicSchoolWebPage.tsx`) ใช้ชุดสี / ฟอนต์ตามแบบ `webschool.html` (สี `surface-*` `primary-*` `secondary-*` ฯลฯ ใน `tailwind.config.js`, ฟอนต์ Noto Sans Thai / Prompt, ไอคอน Material Symbols) ใช้ได้เฉพาะหน้านี้ หน้าอื่นของ web ยังใช้ `brand` + Sarabun

## เว็บสาธารณะ (`/public`)

- ข้อมูลหน้าเว็บ: `SchoolPublicWebConfigs` (jsonb แถวเดียวต่อโรงเรียน, **ทุกคนอ่านได้** — ห้ามใส่ข้อมูลส่วนตัว) · ข้อความติดต่อ: `SchoolPublicWebMessages` (anon insert ได้อย่างเดียว) · โค้ด `publicWebConfig.ts`
- สิทธิ์ตั้งค่า: `can_manage_public_school_web` (`supabase/school_public_web.sql`) ↔ `canUserManagePublicSchoolWeb` ใน `roleModulePermissions.ts` — แก้ที่หนึ่งต้องแก้อีกที่
