# Real-Device vs. Automated Testing Report
## Flashcard Quiz App — Final Verification Evidence

**Date:** 2026-12-08  
**Target Release:** `1.2.0+3` (`com.flashcardquiz.flashcard_quiz_app`)

---

## 1. Real-Device Live Verification (`Samsung Galaxy S24 Ultra`, `SM-S928B`, `R5CWC4KJJ2F`)

All checks below were executed directly on the physical connected Android device **without wiping user data**:

| Check | Method | Observed Result |
|---|---|---|
| **Non-Destructive Upgrade (`1.0.0` → `1.2.0`)** | `adb -s R5CWC4KJJ2F install -r app-release.apk` + `dumpsys package` | Succeeded (`Performing Streamed Install -> Success`). `versionCode` updated `1 → 3`, `versionName` updated `1.0.0 → 1.2.0`, `firstInstallTime` preserved (`2026-12-07 08:29:58`), `lastUpdateTime` updated (`2026-12-08 05:24:15`). |
| **User Data & Migration Survival** | `uiautomator dump` across live tabs | Existing flashcards (`Where is Thompson ELT located?`, `What year is the copyright held for the audio program?`, `11` due cards), existing uploaded documents (`ITG LEC05`, `رجال_الموانئ`, `Entrepreneurship`, `01_copyright`, `02_listening_preview_test`), and existing AI chats (`لخص`, `اشرح لي الملف`, `اشرح لي النص`) survived 100% intact. |
| **5-Tab Live Navigation & Arabic RTL UI** | `am start -W` + `input tap` + `uiautomator dump` | All 5 primary tabs (`البطاقات`, `المولّد`, `المساعد`, `اختبار`, `المحادثة`) and sub-hub chips (`الدراسة`, `المجموعات`, `الإحصائيات`) rendered cleanly in Arabic RTL. New localized status badges (`مستخرج جزئيًا`, `جاهز`) and inline `تشغيل OCR` button verified live on device. |
| **Runtime Stability & Graphics Telemetry** | `logcat -d --pid=10564` + `dumpsys gfxinfo` + `dumpsys meminfo` | `0` `FATAL`/`FlutterError`/`RenderFlex`/`SQLiteException` logs; `TOTAL PSS = 125,874 KB`; 99th percentile frame time `11 ms` under Impeller Vulkan. |

---

## 2. Automated / Simulated / Mocked Test Coverage (Not Live Hardware)

The following workflows were verified through Dart/Flutter unit, widget, and integration tests using in-memory Drift SQLite (`NativeDatabase.memory()`) and mocked HTTP/Gateway/Platform bridges (plus Cloudflare Miniflare `vitest` for the Gateway), **not** live external network calls on the phone:

- **Cloud Gateway AI Flows (`FREE_ONLY_MODE`, consent enforcement, SSE streaming, paid model rejection, Play Integrity policy):** Verified via `gateway/test/gateway_operational.test.ts` (`15/15` in Miniflare) and `phase3_privacy_and_gateway_client_test.dart`, `phase4_ai_generator_e2e_test.dart`, `professor_mode_integration_test.dart` (mock HTTP client).
- **Android `PdfRenderer` OCR Bridge & Fallback:** Verified via `pdf_ocr_and_formats_test.dart` (mock rasterizer + OCR engine) and Windows safe degradation check.
- **Google Drive Sign-In & Backup Error Wrapping:** Verified via `google_drive_backup_service_test.dart` (`2/2` unit tests) and ZIP/JSON restore in `services_e2e_audit_test.dart`.
- **Responsive Viewport Matrix (`320x640`, `360x780`, `412x915`) & Double-Tap / PopScope Regression:** Verified via `final_product_closure_test.dart` (`5/5`), `professor_mode_ui_test.dart`, and `smart_quiz_ui_test.dart`.
