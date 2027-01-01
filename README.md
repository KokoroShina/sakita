# Sakita

**Sakita** adalah aplikasi pencatat keuangan pribadi berbasis Android (Flutter) dengan prinsip **Offline-First** dan **Privacy-First**. Seluruh data saldo, dompet, anggaran, dan transaksi tersimpan secara lokal di perangkat (SQLite), dilengkapi penangkap notifikasi transaksi bank & e-wallet Indonesia otomatis, input bahasa santai berbasis AI (*Bring Your Own Key*), serta kalkulasi **Jatah Aman Hari Ini (*Safe-to-Spend*)**.

---

## Fitur Utama

- **Beranda Ringkas (Balance-First):**
  - Kartu hero **Total Saldo** terpadu dengan ringkasan arus kas bulanan (`Masuk` / `Keluar`), tombol sembunyikan saldo (*Eye Privacy Toggle*), dan indikator **Jatah Aman Hari Ini**.
  - Strip horizontal **Dompet** ber-badge warna merek bank & e-wallet Indonesia serta daftar **Transaksi Terbaru** berpaginasi.
  - Tombol cepat **FAB (`+`)** untuk memilih **Ketik Santai AI** atau **Input Manual**.
- **Pencatatan Otomatis dari Notifikasi Android (`NotificationListenerService`):**
  - Mendukung 35+ aplikasi bank & e-wallet populer di Indonesia (BCA, Mandiri, BRI, BNI, BSI, DIGI bank bjb, GoPay, DANA, OVO, ShopeePay, SeaBank, Bank Jago, blu, Allo Bank, dan lainnya) + whitelist kustom.
  - **Privacy Gate Lokal:** Otomatis memblokir pesan sensitif (OTP, kode verifikasi, PIN, promo/iklan) sebelum menyentuh jaringan.
  - **Antrean Offline Persisten:** Notifikasi tetap aman tersimpan di perangkat saat internet mati atau aplikasi ditutup, dan diproses otomatis saat koneksi kembali.
  - **Deteksi Pindah Kantong (*Self-Transfer*):** Menggabungkan mutasi keluar & masuk antar dompet pribadi secara otomatis (termasuk biaya admin).
- **Multi-Provider BYOK AI Parser:**
  - Mendukung **Google Gemini** resmi maupun **Custom Proxy OpenAI-Compatible** (OpenRouter, Groq, LiteLLM, Ollama lokal).
  - Kunci API disimpan terenkripsi menggunakan `flutter_secure_storage`, dilengkapi *auto-fetch* daftar model, **Auto-Fallback** otomatis saat terkena limit/429, serta tombol uji koneksi langsung.
- **Transaksi, Dompet & Analisis Lengkap:**
  - **Transaksi:** Navigasi bulan, ringkasan arus kas, pencarian, filter tipe & dompet, pengelompokan harian dengan subtotal, paginasi, edit/hapus transaksi, dan **Kotak Masuk Perlu Cek**.
  - **Dompet:** Ringkasan total kekayaan per kategori (`Bank`, `E-Wallet`, `Tunai`), preset 1-ketuk, riwayat mutasi per dompet, dan pintasan pindah saldo.
  - **Analisis:** Navigasi lintas bulan, **Safe-to-Spend**, **Arus Kas & Rasio Tabungan**, grafik **Komparasi Bulanan (*Month-over-Month*)**, diagram donat kategori interaktif, dan deteksi **Bocor Halus** (`< Rp25.000`).
- **Backup & Restore Mandiri:**
  - Ekspor dan impor data lokal dalam format **JSON** maupun **CSV** tanpa ketergantungan server cloud.

---

## Teknologi yang Digunakan

- **Framework:** Flutter (Dart `^3.13.5`)
- **State Management:** Riverpod (`flutter_riverpod`)
- **Database Lokal:** SQLite (`sqflite`)
- **Penyimpanan Aman:** `flutter_secure_storage` & `shared_preferences`
- **Visualisasi & Aset:** `fl_chart`, `solar_iconkit`, `flutter_svg`
- **Native Android:** Kotlin `NotificationListenerService` + `MethodChannel` / `EventChannel`

---

## Menjalankan Proyek Secara Lokal

### Prasyarat
- Flutter SDK (Dart `>= 3.13.5`)
- Android SDK & perangkat Android / Emulator (API 26+)

### Langkah Instalasi

```bash
# 1. Clone repositori
git clone https://github.com/KokoroShina/sakita.git
cd sakita

# 2. Pasang dependensi
flutter pub get

# 3. Analisis statis & jalankan pengujian
dart analyze
flutter test

# 4. Jalankan di perangkat/emulator Android
flutter run

# 5. Build APK rilis
flutter build apk --release
```

File APK hasil build akan tersedia di:
`build/app/outputs/flutter-apk/app-release.apk`

---

## Struktur Proyek Singkat

```text
sakita/
├── android/                  # Manifest, NotificationListenerService (Kotlin), ikon & splash
├── assets/
│   ├── branding/             # Logo master aplikasi
│   ├── doodles/              # Ilustrasi SVG empty state
│   └── icons/categories/     # Ikon kategori 2D SVG lokal
├── lib/
│   ├── core/                 # Theme, database SQLite, security, utils, shared widgets, providers
│   └── features/
│       ├── ai_parser/        # Privacy Gate, multi-provider LLM, offline queue, Ketik Santai AI
│       ├── analytics/        # Safe-to-Spend, MoM chart, cashflow, bocor halus
│       ├── backup/           # Export & Import JSON/CSV
│       ├── dashboard/        # Bottom navigation shell & Beranda
│       ├── notifications/    # Bridge native Android & whitelist provider
│       ├── settings/         # Pengaturan 3 tab (Umum, AI Parser, Notifikasi)
│       ├── transactions/     # Riwayat transaksi, form manual, Review Inbox
│       └── wallets/          # Manajemen dompet & mutasi
└── test/                     # Unit & widget tests (DB, Privacy Gate, Analytics, Backup, UI)
```

---

## Lisensi & Privasi

Seluruh data finansial pengguna diproses dan disimpan sepenuhnya secara lokal di perangkat. Saat fitur AI Parser diaktifkan, hanya teks transaksi yang lolos **Privacy Gate** yang dikirim menggunakan API Key milik pengguna sendiri (*BYOK*).
