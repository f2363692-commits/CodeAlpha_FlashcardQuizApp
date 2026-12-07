# APK Signature, Manifest & Security Integrity Report

**Date:** 2026-12-07 07:47 AST  
**Artifact:** `E:\Flashcard Quiz App\mobile\build\app\outputs\flutter-apk\app-release.apk`

---

## 1. Signature Verification (`apksigner verify --verbose --print-certs`)
- **Result:** **`Verifies`**
- **APK Signature Scheme v1:** `false`
- **APK Signature Scheme v2:** `true`
- **Number of Signers:** `1`
- **Signer #1 Certificate DN:** `CN=Flashcard Quiz App, OU=Mobile, O=Flashcard Quiz, L=Riyadh, ST=Riyadh, C=SA`
- **Signer #1 Key Algorithm & Size:** `RSA`, `4096` bits
- **Certificate SHA-256:** `b4b88f7e44c0e5e8503595864f063c8aa9e9429958318e23eabd57806f5041c2` (**100% match with prior Release APK — supports seamless in-place upgrade**)
- **Certificate SHA-1:** `921fc873248a85433178965ed8cf77ed23a08be1`
- **Public Key SHA-256:** `de5c6caafe8f83f16fc2be9b956878b57c736eecb2bfe26d2b3a4e413a13e0b7`

---

## 2. Package Metadata & Installability (`aapt2 dump badging`)
- **Package Name:** `com.flashcardquiz.flashcard_quiz_app`
- **Version Code:** `1`
- **Version Name:** `1.0.0`
- **Target SDK:** `36` (`compileSdkVersion='35'`)
- **Min SDK (`build.gradle.kts`):** `24`
- **Native ABIs (`aapt2`):** `'arm64-v8a'`, `'armeabi-v7a'`, `'x86_64'`
- **Declared Permissions:** `android.permission.INTERNET`, `com.flashcardquiz.flashcard_quiz_app.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`

---

## 3. Embedded URL & Secret Scan (Unpacked `app-release.apk`)
- **Embedded Gateway URL (`libapp.so`):** `https://flashcardquiz.dpdns.org` ONLY
- **Staging `workers.dev` URLs in APK:** **`0` (`CLEAN`)**
- **Embedded Secret Patterns (`AIzaSy`, `sk-or-v1-`, `gsk_`, `AQ.Ab8RN`, `JWT_SIGNING_SECRET`, `CLOUDFLARE_API_TOKEN`):** **`0` (`CLEAN` across all unpacked files)**
