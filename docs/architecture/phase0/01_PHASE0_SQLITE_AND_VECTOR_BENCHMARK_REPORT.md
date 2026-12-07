# Phase 0 Report 01 — SQLite FTS5/WAL Audit, Windows Lexical Parity & Pure Dart Vector Scan Benchmark

- **Date:** `2026-12-06` (Revision 3 — Verified Clean Integrity Pass; No Broken Tables or Links)
- **Isolation Compliance:** Executed strictly in isolated scratch directory (`scratch/phase0/`) using the existing resolved `sqlite3: ^2.9.4` package and pre-built `app-debug.apk` binary. Zero edits to `mobile/`.

---

## Correction History (Audit Trail)

| Prior Claim (Rev 1) | Issue Identified in Audit | Corrected Status (Rev 2) |
|---|---|---|
| Claimed SQLite `FTS5` and `WAL` were confirmed on Android based on inspecting `libsqlite3.so`. | Static ASCII string inspection of an `.so` binary does **not** prove Android runtime behavior for `FTS5` queries or `PRAGMA journal_mode = WAL`. | Separated **Android binary static inspection** (`Confirmed` string presence only) from **Android runtime verification** (`PENDING — NOT EXECUTED`). |
| Presented `5/5` BM25 parity without highlighting platform scope prominently. | Parity test ran exclusively on Windows (`sqlite3 3.51.0`). | Explicitly scoped to **Windows Test Runtime ONLY**; Android runtime parity remains `PENDING`. |
| Titled Section 3 as `Flexible Embedding Spaces Scan Latency & Storage Benchmark` and concluded it proved Android performance without native extensions. | Raw in-memory `Float32List` dot-product on Windows CPU does **not** measure SQLite BLOB I/O, decoding, memory/GC overhead, or real Android ARM64 performance. | Renamed to **`Pure Dart Float32 Vector Scan Benchmark (Windows Host)`** and explicitly separated raw math latency from end-to-end Android device performance (`PENDING`). |
| Rev 3 Integrity Pass | Audited every line for table alignment, formatting, and cross-references. | `0` Markdown defects found; Android runtime `FTS5`/`WAL` verification remains explicitly `PENDING` Phase 1 physical-device execution. |

---

## 1. SQLite `FTS5` & `WAL` Evidence (Binary Inspection vs. Runtime Execution)

### 1.1 Android Production Target (`arm64-v8a`) — Static Binary Inspection ONLY
- **Artifact Inspected:** `lib/arm64-v8a/libsqlite3.so` (`1,526,536` bytes) extracted from pre-existing `mobile/build/app/outputs/flutter-apk/app-debug.apk` (`sqlite3_flutter_libs: ^0.5.42`).
- **Observed Static Findings:**
  - `ANDROID_HAS_ENABLE_FTS5=True` (ASCII compile-option string present in binary).
  - `ANDROID_HAS_BM25=True` (ASCII symbol/string present in binary).
  - `ANDROID_HAS_SQLITE3_FTS5_INIT=False` (stripped or non-exported symbol name).
- **Android Runtime Verification Status (`FTS5` & `WAL`):** **`PENDING — NOT EXECUTED ON ANDROID`**.
  - No `CREATE VIRTUAL TABLE ... USING fts5(...)`, no `bm25()` query, and no `PRAGMA journal_mode = WAL` execution was run on the physical Android device (`SM-S928B` / `R5CWC4KJJ2F`) during Phase 0.
  - **Required Verification Gate:** Must execute an actual Android runtime test (Phase 1 device verification) confirming `sqlite_compileoption_used('ENABLE_FTS5') == 1`, Arabic/English `FTS5` `MATCH` + `bm25()`, and `PRAGMA journal_mode = WAL` on `SM-S928B`.

### 1.2 Windows Dev/Test Runtime (`sqlite3 3.51.0`) — Executed Runtime Probe
- **Command Environment:** Windows host via `dart --packages="E:\Flashcard Quiz App\mobile\.dart_tool\package_config.json"`.
- **Observed Runtime Output:**
  - `WINDOWS_SQLITE_VERSION=3.51.0`
  - `WINDOWS_ENABLE_FTS5=1`
  - `WINDOWS_FTS5_BM25_MATCH_COUNT=1` (English query `primary`)
  - `WINDOWS_FTS5_ARABIC_MATCH_COUNT=1` (Arabic query `قواعد`)
  - `WINDOWS_WAL_MODE=wal` (file-backed SQLite DB)
- **Status:** **`VERIFIED ON WINDOWS DEV/TEST RUNTIME ONLY`**.

---

## 2. Bilingual AR/EN/Mixed Lexical Parity Test (`Windows Only`)

Executed exclusively on **Windows (`sqlite3 3.51.0` in-memory)** across 5 synthetic bilingual/mixed documents containing Arabic diacritics (`قَوَاعِدُ البَيَانَاتِ العَلَاقِيَّةُ`), Alef/Hamza variants, and code-switching queries after `ArabicNormalizer`:

| Query | `SqliteFts5LexicalEngine` Top-1 | `DartBm25TableLexicalEngine` (`k1=1.2, b=0.75`) Top-1 | Parity (Windows) |
|---|---|---|---|
| `المفتاح الاساسي Primary Key` | `c1` | `c1` | **MATCH** |
| `قواعد البيانات العلاقية` | `c5` | `c5` | **MATCH** |
| `Foreign Key التكامل المرجعي` | `c2` | `c2` | **MATCH** |
| `FSRS-5 التباعد` | `c3` | `c3` | **MATCH** |
| `Normalization redundancy` | `c4` | `c4` | **MATCH** |

- **Observed Result:** **`5 / 5` (`100%`) Top-1 Parity on Windows** (small 5-document synthetic sanity fixture).
- **Pending Verification:** Full-scale bilingual corpus parity and **Android on-device runtime parity** remain `PENDING` (Phase 2).

---

## 3. Pure Dart Float32 Vector Scan Benchmark (`Windows Host Only`)

> **Scope Warning:** This micro-benchmark measures **pure in-memory `Float32List` dot-product arithmetic on a Windows x64 development CPU ONLY**. It does **NOT** prove Android device performance.

| Vector Dimensions | Raw In-Memory Scan (`10,000` vectors, Windows CPU) | Raw Uncompressed `Float32` Payload (`10,000` vectors) |
|---|---|---|
| `768` | `15 ms` | `29.3 MB` |
| `1536` | `28 ms` | `58.6 MB` |
| `3072` | `58 ms` | `117.2 MB` |

### What This Benchmark Does NOT Measure (Remaining Verification Requirements for Phase 6 on Android)
1. **SQLite BLOB Retrieval I/O:** Time to read `10,000` `vector_blob` rows from SQLite storage on Android flash (`UFS`).
2. **Decoding & Copy Overhead:** Converting `Uint8List` BLOBs into aligned `Float32List` views or copying across `Isolate` message boundaries (`TransferableTypedData`).
3. **Peak RAM & GC Pressure:** Holding `30–117 MB` of vector buffers in memory on mid-range Android devices (`4–6 GB RAM`) alongside Flutter's UI/Impeller heap.
4. **Real Android ARM64 CPU Timing:** Actual end-to-end query latency (SQLite read + decode + score + top-K sort) on physical Android hardware.
