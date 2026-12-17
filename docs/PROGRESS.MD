# Project Progress — MVP v1.0

Referensi spesifikasi lengkap: `docs/MVP Blueprint.md`

## Milestone 1: Fondasi & SQLite
- [x] Setup project Flutter, `pubspec.yaml`, dan struktur folder feature-first
- [x] Implementasi `DatabaseHelper` + 5 tabel SQLite (`wallets`, `categories`, `transactions`, `offline_queue`, `monthly_budgets`) + seed kategori default
- [x] Setup Riverpod providers dasar
- [x] Fitur CRUD Dompet (`wallets`) & saldo awal
- [x] Fitur CRUD Transaksi manual (`transactions`) + update saldo otomatis
- [x] Kerangka UI Navigasi & Dashboard dasar

## Milestone 2: Integrasi LLM & Offline Queue
- [x] Halaman Settings: Input & simpan Gemini API Key (BYOK) via `flutter_secure_storage`
- [x] Implementasi `AiParsingService` (System Prompt + parser JSON ketat)
- [x] UI Input Teks Bebas (natural text) + modal konfirmasi 1 ketuk
- [x] Implementasi `offline_queue` & auto-retry runner saat konektivitas kembali (`connectivity_plus`)
- [x] Layar Kotak Masuk Verifikasi ("Perlu Cek" untuk `needs_review = 1`)

## Milestone 3: Native Notification Listener (Android)
- [x] Implementasi Kotlin `NotificationListenerService` & deklarasi `AndroidManifest.xml`
- [x] Bridge `MethodChannel` / `EventChannel` antara Kotlin dan Flutter
- [x] Pengaturan Whitelist aplikasi keuangan (Dana, GoPay, BCA, SeaBank, Jago, Blu, ShopeePay)
- [x] Implementasi & unit test Pre-LLM Privacy Gate (Regex Anti-OTP & Anti-Promo)
- [x] Panduan/intent `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` saat onboarding
- [x] Rule engine deteksi Self-Transfer (Pindah Kantong, rentang ≤ 300 detik, selisih Rp0–Rp2.500)

## Milestone 4: Analitik & Backup Mandiri
- [x] Setup `monthly_budgets` (target anggaran & pengeluaran tetap)
- [x] Implementasi & unit test formula **Safe-to-Spend** harian + kartu di Dashboard
- [x] Implementasi & unit test formula **Komparasi MoM** (apple-to-apple sampai tanggal X) + grafik `fl_chart`
- [x] Fitur Export & Import Backup lokal (JSON & CSV)

## Milestone 5: Testing & Portofolio
- [ ] Build APK internal & uji coba mandiri 3–5 hari
- [ ] Uji coba bersama 2 relawan survei (cek stabilitas listener di berbagai merek HP)
- [ ] Perbaikan bug hasil testing
- [x] Rapikan `README.md` GitHub & dokumentasi studi kasus portofolio

---

## Decision Log
- **2026-12-12:** Arsitektur dikunci ke Offline-First Android (SQLite + Riverpod + BYOK Gemini API).
- **2026-12-12:** Milestone 1–4 serta dokumentasi `README.md` diselesaikan secara paralel melalui kolaborasi 4 pane Herdr (`t3` Koordinator, `wallets-tx`, `ai-native`, `settings-qa`).
