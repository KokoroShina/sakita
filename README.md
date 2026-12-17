# Sakita — Pencatat Keuangan Otomatis Android (Offline-First + BYOK Gemini)

**Sakita** adalah aplikasi pencatat keuangan personal berbasis **Android (Flutter + Native Kotlin `NotificationListenerService`)** yang dirancang dengan filosofi **Offline-First, Zero-Friction, dan Privacy-First**. Proyek ini dibangun untuk kebutuhan pemakaian harian pribadi sekaligus sebagai **Studi Kasus Portofolio Software Engineering**.

---

## 1. Latar Belakang & Validasi Riset Pengguna ($N = 13$)

Survei validasi terhadap 13 responden (53,8% mahasiswa, 30,8% karyawan, 15,4% freelancer) mengungkap akar kegagalan aplikasi pencatat keuangan konvensional:
- **Friksi Input Manual Tinggi:** **84,6%** malas/lupa mencatat setiap transaksi; **38,5%** kehilangan jejak pengeluaran receh (*"bocor halus"* `< Rp25.000`).
- **Dominasi QRIS & Tunai:** **84,6%** bertransaksi via QRIS dan **84,6%** masih memakai uang tunai harian.
- **Kebutuhan Konteks Beranda:** Responden memprioritaskan **(1) Jatah Aman Jajan Hari Ini (*Safe-to-Spend*)** (53,8%), **(2) Komparasi Pengeluaran Bulanan (*MoM*)** (46,2%), dan **(3) Total Saldo Gabungan** (38,5%).

### Solusi Arsitektur: *"Satu Otak, Tiga Pintu Masuk"*
1. **Otomatisasi Notifikasi QRIS/Transfer (`NotificationListenerService` Kotlin):** Menangkap mutasi aplikasi finansial whitelist (DANA, GoPay, BCA mobile, myBCA, SeaBank, Bank Jago, blu by BCA Digital, ShopeePay) secara background.
2. **Input Teks Natural Santai (1-Ketuk):** Untuk transaksi tunai seperti `"nasi padang 24rb tunai"` atau `"kopi susu goceng gopay"` yang diparsing instan menggunakan **Gemini API (BYOK — Bring Your Own Key)**.
3. **Form Manual & Kotak Masuk Verifikasi ("Perlu Cek"):** Kendali penuh atas transaksi ambigu (`needs_review = 1`) serta pencatatan manual/pindah kantong.

---

## 2. Arsitektur Teknis & Desain Privasi

- **Offline-First Local Storage:** Seluruh data disimpan lokal di perangkat dalam SQLite (`sqflite`) dengan relasi `FOREIGN KEY` aktif dan penyimpanan moneter berbasis `INTEGER` murni (bebas galat *floating-point*).
- **BYOK Terenkripsi:** Kunci API Gemini pengguna disimpan secara terenkripsi di Keystore/Keychain perangkat menggunakan `flutter_secure_storage` (tanpa server backend pihak ketiga).
- **Pre-LLM Privacy Gate (Lokal Kotlin & Dart):** Sebelum teks notifikasi dikirim ke Gemini API, filter regex lokal memblokir dan langsung memusnahkan string sensitif/promosi dari memori:
  ```regex
  \b(otp|kode\s+verifikasi|rahasia|pin|password|promo|diskon|cashback\s+hingga|voucher|berhadiah)\b
  ```
- **Offline Queue & Auto-Retry Runner:** Saat perangkat *offline* (mis. *Airplane Mode*), *timeout*, atau terkena *rate limit* (`HTTP 429`), teks mentah disimpan ke tabel `offline_queue` dan otomatis diproses ketika `connectivity_plus` mendeteksi koneksi pulih.
- **Deteksi Otomatis *Self-Transfer* (Pindah Kantong):** Mencegah pencatatan ganda ketika memindahkan saldo antar dompet pribadi (`expense` di Dompet A + `income` di Dompet B dalam rentang $\le 300\text{ detik}$ dengan toleransi biaya admin $\text{Rp}0\text{–Rp}2.500$) dengan menggabungkannya menjadi satu transaksi `transfer`.

---

## 3. Formula Metrik Finansial Utama

### Jatah Aman Jajan Hari Ini (*Safe-to-Spend*)
$$\text{Jatah Aman} = \frac{\text{Target Anggaran} - \text{Pengeluaran Tetap} - \text{Total Belanja Bulan Berjalan}}{\text{Sisa Hari Bulan Ini (Termasuk Hari Ini)}}$$

### Komparasi Bulanan *Apple-to-Apple* (*Month-over-Month Delta*)
Membandingkan akumulasi pengeluaran dari tanggal $1$ s/d tanggal $X$ bulan berjalan terhadap tanggal $1$ s/d $\min(X, \text{hari bulan lalu})$ bulan sebelumnya:
$$\Delta\% = \left( \frac{\text{Belanja sd Tgl } X \text{ Bulan Ini} - \text{Belanja sd Tgl } X \text{ Bulan Lalu}}{\text{Belanja sd Tgl } X \text{ Bulan Lalu}} \right) \times 100$$

---

## 4. Struktur Modul (*Feature-First*)

```text
lib/
├── core/
│   ├── constants/      # Whitelist aplikasi finansial, channel names, regex privasi
│   ├── database/       # DatabaseHelper SQLite (5 tabel, FK, seed kategori, transaksi atomik)
│   ├── models/         # Wallet, CategoryModel, TransactionItem, OfflineQueueItem, MonthlyBudget
│   ├── providers/      # Core Riverpod 3.x providers & database revision notifier
│   ├── security/       # SecureStorageService (BYOK Gemini API Key)
│   ├── theme/          # Material 3 Fintech Light Theme
│   └── utils/          # Formatter Rupiah & mapper ikon/warna kategori
├── features/
│   ├── ai_parser/      # AiParsingService (Gemini REST), OfflineQueueRunner, Input Teks Bebas
│   ├── analytics/      # Kalkulator Safe-to-Spend & MoM, grafik fl_chart, deteksi Bocor Halus
│   ├── dashboard/      # Navigasi utama, Kartu Beranda, Quick Actions, Badge Perlu Cek
│   ├── notifications/  # PrivacyGate, SelfTransferDetector, Bridge MethodChannel/EventChannel
│   ├── settings/       # BYOK Setup, Whitelist App, Mitigasi Baterai OEM, Backup JSON & CSV
│   ├── transactions/   # CRUD Transaksi Manual & Layar Kotak Masuk Verifikasi ("Perlu Cek")
│   └── wallets/        # CRUD Dompet Multi-Kategori (Bank, e-Wallet, Tunai)
└── main.dart
```

---

## 5. Cara Menjalankan & Menguji

```bash
# 1. Pasang dependensi
flutter pub get

# 2. Jalankan analisis statik Dart
flutter analyze

# 3. Jalankan seluruh unit test (SQLite FFI, Privacy Gate, Self-Transfer, Safe-to-Spend, MoM, Backup)
flutter test

# 4. Build APK internal untuk pengujian di perangkat Android
flutter build apk --release
```

Referensi spesifikasi lengkap tersedia di [`docs/MVP Blueprint.md`](docs/MVP%20Blueprint.md) dan pelacakan milestone di [`AGENTS.md`](AGENTS.md).
