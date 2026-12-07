# Final Release Build Report — Flashcard Quiz App

**Build Date:** 2026-12-07 07:47 AST (UTC+3)  
**Artifact Path:** `E:\Flashcard Quiz App\mobile\build\app\outputs\flutter-apk\app-release.apk`  
**Build Status:** **SUCCEEDED & VERIFIED (Awaiting Owner Approval to Install & Run Live Tests C–G)**

---

## 1. Pre-Build Verification Summary
1. **Migration `v6 → v7` Registered:** Verified in `mobile/lib/core/database/app_database.dart` (`schemaVersion => 7`, `if (from < 7)` inside `onUpgrade`, evidence-only backfill of `conversation_documents`, zero impact on FSRS-5 or Flashcards).
2. **Production Configuration Preserved:**
   - `AI_GATEWAY_BASE_URL` default: `https://flashcardquiz.dpdns.org` (`mobile/lib/app/providers.dart`)
   - `requirePlayIntegrity`: `false` (`ATTESTATION_MODE = "DIRECT_APK"`)
   - `GATEWAY_MODE`: `FREE_ONLY_MODE` (`gateway/wrangler.toml`, `ENVIRONMENT = "production"`)
3. **No Secrets in Build Files:** Scanned `pubspec.yaml`, `build.gradle.kts`, `gradle.properties`, `providers.dart` → **`0` secret hits**.
4. **Approved Keystore Preserved:** Reused existing `E:\FlashcardQuizReleaseKeys\flashcard-quiz-release.jks` via untracked `mobile/android/key.properties` (zero new keys generated).
5. **Pre-Build Automated Gates:**
   - `flutter analyze --no-pub`: **PASS (`No issues found!`)**
   - `flutter test --no-pub -j 1`: **PASS (`105 / 105` All tests passed!)**
   - Gateway `npx tsc --noEmit`: **PASS (`0` errors)**
   - Gateway `npx vitest run`: **PASS (`15 / 15` tests passed)**

---

## 2. Release Build Details
- **Command:** `.\gradlew.bat :app:assembleRelease --no-daemon --max-workers=1 -Ptarget-platform=android-arm64`
- **Build Outcome:** `BUILD SUCCESSFUL in 1m 32s` (424 actionable tasks)
- **File Size:** `30.39 MB` (`31,866,355` bytes)
- **APK SHA-256:** `13C7B24A6595460D9DD483AEDE3FE823F14269DB0E7C0CFCCFCE968880A8ADF1`

---

## 3. Stop-Condition Compliance
- Release APK was **NOT** installed on `SM-S928B` or any other device.
- Live device tests C–G were **NOT** executed.
- Device database migration was **NOT** triggered on phone, and no Cloudflare production data was modified.
