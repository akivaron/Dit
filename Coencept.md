# Project Concept: Ultra-Concise AI-First Programming Language

## 1. Visi & Latar Belakang
Merancang bahasa pemrograman baru dengan kekuatan dan *memory safety* ala **Rust**, tetapi menggunakan representasi sintaks yang sangat ringkas (terinspirasi dari efisiensi kode Morse / simbol padat).

Bahasa ini menggeser paradigma dari *"manusia menulis untuk mesin"* menjadi *"AI agent menulis dalam format padat untuk mesin, lalu di-render agar tetap bisa dibaca dan di-audit oleh manusia"*.

## 2. Arsitektur Inti (Dual-View & Bidirectional)
Memisahkan **logika/AST** dari **tampilan (rendering)**:
1. **Compact Format (AI / Storage View):** Format kode super padat berbasis simbol atau token pendek yang menjadi *source of truth*. Menghemat *context window* dan token saat dibaca/ditulis oleh AI agent.
2. **Human Renderer (IDE Extension / CLI):** Menerjemahkan format padat secara *real-time* ke sintaks yang mudah dibaca manusia (mirip Rust, pseudocode, atau bahasa natural). Mendukung pengeditan dua arah (`render`: padat -> manusia, `pack`: manusia -> padat).
3. **Compiler:** Mengompilasi langsung ke LLVM IR / machine code untuk mempertahankan performa tinggi dan aturan *type safety* / *ownership* yang ketat.

## 3. Catatan Teknis Desain Sintaks
Menggunakan titik-titik murni (seperti Morse asli: `.` dan `-`) kurang optimal untuk LLM saat ini karena:
- **Efisiensi Tokenizer:** String simbol berulang sering dipecah menjadi lebih banyak token daripada kata kunci pendek.
- **Kerentanan Error:** Satu titik yang terlewat dapat merusak seluruh struktur kode di belakangnya.

**Solusi yang direkomendasikan:** Gunakan **Single-Character / Symbol Tokens** atau **Dictionary-Based Short ASCII/Unicode** (mirip konsep APL/J/BQN) agar setiap operasi tetap padat, *unambiguous*, dan hemat token.

Contoh ilustrasi:
- **Human View (Rust-like):**
  ```rust
  fn add_safe(a: i32, b: i32) -> Option<i32> {
      a.checked_add(b)
  }
  ```
- **Compact View (AI-native):**
  ```text
  ƒ+a b:i?→a⊕b
  ```

## 4. Kandidat Nama (Belum Final)
- **Nuansa Morse/Sinyal:** `Dit` (`.dt`), `Pip`, `Koda`, `Pulse`, `Blip`
- **Nuansa Dual-View/Kompresi:** `Glyph` (`.gl`), `Lens`, `Vellum`, `Foil`, `Terse`
- **Nuansa Sistem/Rust:** `Flint`, `Ore`, `Alloy`, `Kerne`, `Spire`
- **Singkat/CLI-friendly:** `Mors` (`.ms`), `Zir` (`.zr`), `Qbit` (`.qb`), `Nyx` (`.nx`)

## 5. Roadmap Eksperimen / PoC
1. Tentukan nama proyek dan *subset* fitur minimal (variabel, fungsi, *loop*, *type* dasar, *error handling*).
2. Definisikan AST sederhana beserta spesifikasi grammar padat (*compact encoding table*).
3. Bangun prototipe **Bidirectional Transpiler** (`pack` dan `render`) terlebih dahulu (misalnya menggunakan Rust atau Go).
4. Uji performa tokenisasi dan akurasi AI agent saat menulis/debugging dalam format padat dibanding Rust standar.
