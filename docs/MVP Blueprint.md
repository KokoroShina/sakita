# **MVP Blueprint: Aplikasi Pencatat Keuangan Otomatis (Android \- Flutter)**

* **Versi Dokumen:** 1.0 (MVP)  
* **Tanggal:** 12 Desember 2026  
* **Platform Target:** Android (Offline-First)  
* **Tech Stack Utama:** Flutter, SQLite, Kotlin (NotificationListenerService), LLM API (BYOK)  
* **Tujuan Proyek:** Penggunaan Pribadi & Studi Kasus Portofolio Software Engineering

# **PILAR 1: PRODUCT REQUIREMENTS DOCUMENT (PRD RINGKAS)**

## **1.1 Latar Belakang & Masalah**

Pencatatan keuangan personal secara manual menuntut disiplin tinggi yang sering kali gagal dipertahankan oleh pengguna harian. Friksi utama mencakup keharusan membuka aplikasi, memilih kategori, menentukan akun dompet, dan mengetik angka setiap kali transaksi berlangsung.

Akibat friksi tersebut, pengguna kerap melewatkan pencatatan transaksi berskala kecil (mikro/receh). Akumulasi transaksi tak tercatat ini memicu inkonsistensi antara saldo riil pada rekening atau e-wallet dengan catatan aplikasi. Kondisi ini melahirkan fenomena psikologis hilangnya uang secara misterius ("bocor halus"), di mana pengguna tidak memahami alokasi pengeluarannya. Selain itu, aplikasi keuangan konvensional umumnya tidak menyajikan komparasi langsung antara laju pengeluaran bulan berjalan terhadap bulan sebelumnya, sehingga pengguna kehilangan konteks apakah gaya hidupnya saat ini membaik atau memburuk.

## **1.2 Validasi Masalah (Hasil Riset Pengguna, N \= 13 Responden)**

Validasi kuantitatif dan kualitatif dilakukan menggunakan Google Form terhadap 13 responden target guna memetakan perilaku finansial serta preferensi otomatisasi pencatatan.

| Metrik Penelitian | Hasil Survei (N \= 13\) | Implikasi & Analisis Teknis |
| :---- | :---- | :---- |
| **Profil Responden** | Mahasiswa/Pelajar: 53,8% (7)Karyawan: 30,8% (4)Freelancer/Wiraswasta: 15,4% (2) | Mayoritas segmen berorientasi pada kemudahan operasional dan efisiensi waktu pemakaian harian. |
| **Friksi Input Manual** | Malas/lupa input: 84,6% (11)Kehilangan jejak receh: 38,5% (5) | Solusi harus meminimalisasi interaksi layar secara signifikan (zero/single-tap interaction). |
| **Fenomena Uang Menipis** | Skor 4–5: 61,5% (8 responden)Rata-rata: 3,85 / 5.0 | Menegaskan kebutuhan fitur deteksi bocor halus dan visualisasi jatah harian. |
| **Metode Pencatatan Saat Ini** | Notes HP / Chat WA pribadi: 46,2% (6)Aplikasi Keuangan Khusus: 15,4% (2) | Kompetitor nyata adalah kepraktisan aplikasi catatan instan, bukan kompleksitas aplikasi akuntansi. |
| **Metode Pembayaran** | QRIS: 84,6% (11)Uang Tunai (Cash): 84,6% (11) | Notification listener menangani QRIS, sedangkan transaksi tunai wajib didukung input teks natural bebas. |
| **Aplikasi Finansial Dominan** | Dana (76,9%), GoPay (53,8%), BCA/myBCA (38,5%), SeaBank/Jago/Blu (38,5%), ShopeePay (23,1%) | Menentukan prioritas package name filter pada parser service level native. |
| **Preferensi Otomatisasi** | Baca Notifikasi: 76,9% (10)Ketik/Suara Santai: 30,8% (4)Scan Struk: 30,8% (4) | Memvalidasi model parsing berbasis LLM untuk teks notifikasi dan input teks bebas harian. |
| **Prioritas Informasi Beranda** | (1) Jatah aman jajan hari ini: 53,8%(2) Komparasi pengeluaran bulanan: 46,2%(3) Total saldo gabungan: 38,5%(4) Deteksi bocor halus (\< Rp25rb): 23,1%(5) Ringkasan analitik AI: 7,7% | Hirarki antarmuka beranda harus menonjolkan guardrail limit harian dan delta performa bulanan dibanding ringkasan naratif. |

Tingkat kenyamanan terhadap penyimpanan data lokal (offline-first) mencatat skor rata-rata 3,46/5 (61,5% memilih skor 4–5). Tabel mitigasi keraguan responden dijabarkan sebagai berikut:

| Kekhawatiran Responden | Akar Masalah | Strategi Mitigasi Desain Produk |
| :---- | :---- | :---- |
| **Risiko Kehilangan Data** | Ketakutan data terhapus saat ganti perangkat atau aplikasi di-uninstall. | Fitur Export/Import mandiri terenkripsi ke file JSON/SQLite lokal dan integrasi manual Google Drive. |
| **Kapasitas Penyimpanan HP** | Asumsi database lokal akan menghabiskan ruang memori internal perangkat. | Edukasi transparan pada onboarding: arsitektur teks SQLite hanya memakan ruang \< 10 MB per 10.000 transaksi. |
| **Kebocoran Privasi Finansial** | Risiko pembacaan SMS perbankan, OTP, atau data chat sensitif. | Whitelist eksplisit package name aplikasi keuangan dan Regex pre-filter level lokal pembersih OTP sebelum kirim ke LLM. |

* **Masukan Tambahan & Kesiapan Tester:** Responden menuntut antarmuka yang bersih tanpa visualisasi yang membebani alur kerja harian, integrasi persentase komparasi bulanan, serta kesediaan 2 responden survei sebagai penguji awal berkas APK internal.

## **1.3 Batasan Scope MVP (Metode MoSCoW)**

Pemisahan cakupan dilakukan secara ketat untuk memfokuskan pengerjaan pada pembuktian arsitektur otomatisasi dasar.

| Kategori | Fitur & Komponen Teknis |
| :---- | :---- |
| **Must-Have***(Rilis v1.0)* | \* Manajemen akun dompet multi-kategori (Bank, e-Wallet, Tunai).\* Penyimpanan lokal SQLite dengan relasi foreign key terintegritas.\* Parser input teks natural berbasis LLM API (BYOK) untuk transaksi tunai.\* Native Android `NotificationListenerService` (Dana, GoPay, BCA, SeaBank, Jago, Blu, ShopeePay).\* Pre-filter lokal proteksi privasi (Anti-OTP, Anti-PIN, Anti-Promo).\* Offline Queue berbasis SQLite untuk antrean transaksi tanpa koneksi internet.\* Kotak Masuk Verifikasi ("Perlu Cek") untuk konfirmasi manual entri ambigu.\* Dashboard analitik: Metrik Jatah Aman Harian, Total Saldo, Delta Pengeluaran MoM.\* Pengaturan API Key personal terenkripsi (`flutter_secure_storage`).\* Pencadangan dan pemulihan data manual format JSON & CSV. |
| **Should-Have***(Rilis v1.1)* | \* Scan struk belanja berbasis multimodal vision parser.\* Algoritma deteksi otomatis perpindahan saldo internal (Self-Transfer).\* Analisis widget agregasi transaksi "Bocor Halus" (\< Rp25.000).\* Ringkasan evaluasi finansial bulanan bergaya percakapan santai. |
| **Could-Have***(Rilis v1.2)* | \* Modul input transaksi menggunakan suara (Speech-to-Text).\* Penjadwalan transaksi rutin berulang (Auto-recurring transactions).\* Mekanisme visual reconciliasi saldo fisik dan catatan sistem secara cepat. |
| **Won't-Have***(Di luar Scope)* | \* Porting platform ke iOS (terkendala pembatasan privasi iOS pada akses notifikasi).\* Infrastruktur backend terpusat dan manajemen akun/login pengguna.\* Konversi multi-mata uang dinamis.\* Integrasi integrasi Open Banking API resmi atau scraping inbox email via OAuth. |

## **1.4 User Flow Utama**

* **Alur 1: Onboarding & Setup Awal**  
  Pemasangan APK \-\> Pengguna menetapkan saldo awal untuk dompet dasar (Tunai, Bank, e-Wallet) \-\> Konfigurasi budget bulanan dan biaya pengeluaran tetap \-\> Input Gemini API Key mandiri (BYOK) \-\> Pemberian izin akses Android Notification Listener \-\> Aktivasi checklist whitelist aplikasi finansial target.  
* **Alur 2: Pencatatan Otomatis Notifikasi Transaksi**  
  Notifikasi masuk ke Android OS \-\> Native Kotlin Listener menyaring `package_name` dan memeriksa regex Anti-OTP \-\> Data diteruskan ke Flutter \-\> Jika koneksi daring aktif, muatan dikirim ke LLM Parser; jika luring, disimpan ke `offline_queue` \-\> Transaksi dimasukkan ke tabel SQLite dengan status `needs_review = 1` bila entri tidak lengkap \-\> Saldo dompet terpotong dan dasbor terbarui secara instan.  
* **Alur 3: Pencatatan Cepat Input Teks Bebas (Tunai)**  
  Pengguna menekan pintasan input \-\> Mengetik string bebas (contoh: "nasi padang 24rb tunai") \-\> LLM mengubah string menjadi JSON terstruktur \-\> Penampilan modal konfirmasi 1 ketuk \-\> Transaksi disimpan ke SQLite \-\> Metrik Safe-to-Spend berkurang secara aktual.  
* **Alur 4: Evaluasi Finansial & Pencadangan Data**  
  Pengguna mengakses tab Analisis \-\> Mengamati performa komparasi pengeluaran terhadap bulan lalu \-\> Melakukan validasi pada transaksi di tab "Perlu Cek" \-\> Masuk ke Pengaturan \-\> Menekan "Export Backup" untuk menyimpan berkas JSON/CSV ke direktori lokal perangkat.

# **PILAR 2: TECHNICAL DESIGN DOCUMENT (TECH SPEC)**

## **2.1 Arsitektur Aplikasi & Tech Stack**

Aplikasi menerapkan arsitektur *Offline-First* berbasis *Feature-First Modular Structure*. Struktur ini memisahkan layer domain, presentasi, dan infrastruktur data secara terisolasi.

* **Framework:** Flutter (Channel Stable)  
* **Penyimpanan Lokal:** SQLite melalui plugin `sqflite` dan `path`  
* **Manajemen State:** Riverpod (`flutter_riverpod`) untuk isolasi dependensi dan kemudahan *unit testing*  
* **Konektivitas & Parser:** `dio` untuk transmisi data ke endpoint Gemini REST API via `flutter_secure_storage`  
* **Jembatan Platform:** Kotlin `NotificationListenerService` terhubung ke Flutter melalui `MethodChannel` dan `EventChannel` background  
* **Visualisasi Metrik:** `fl_chart` untuk grafik tren linier dan komparasi batang  
* **Manajemen File & Ekspor:** `path_provider`, `file_picker`, dan `share_plus`

```
lib/
├── core/
│   ├── constants/
│   ├── database/
│   ├── security/
│   └── utils/
├── features/
│   ├── ai_parser/
│   │   ├── data/
│   │   ├── domain/
│   │   └── presentation/
│   ├── analytics/
│   ├── dashboard/
│   ├── notifications/
│   ├── settings/
│   ├── transactions/
│   └── wallets/
└── main.dart
```

## **2.2 Skema Database SQLite (ERD & Struktur Tabel)**

Semua nominal moneter disimpan dalam satuan integer terkecil untuk menghilangkan galat pembulatan nilai pecahan.

### **Tabel: wallets**

Menyimpan entri rekening, akun dompet digital, dan kas fisik.

| Nama Kolom | Tipe Data | Keterangan & Constraint |
| :---- | :---- | :---- |
| `id` | INTEGER | PRIMARY KEY AUTOINCREMENT |
| `name` | TEXT | NOT NULL (Contoh: "BCA Tahapan", "GoPay") |
| `type` | TEXT | NOT NULL (Nilai: 'bank', 'ewallet', 'cash') |
| `balance` | INTEGER | NOT NULL DEFAULT 0 |
| `package_name_hint` | TEXT | NULLABLE (Contoh: "com.bca") |
| `created_at` | TEXT | NOT NULL (ISO-8601 UTC) |
| `updated_at` | TEXT | NOT NULL (ISO-8601 UTC) |

### **Tabel: categories**

Daftar pengelompokan transaksi untuk klasifikasi anggaran.

| Nama Kolom | Tipe Data | Keterangan & Constraint |
| :---- | :---- | :---- |
| `id` | INTEGER | PRIMARY KEY AUTOINCREMENT |
| `name` | TEXT | NOT NULL (Contoh: "Makanan & Minuman") |
| `type` | TEXT | NOT NULL (Nilai: 'expense', 'income') |
| `icon` | TEXT | NOT NULL (Material Icons identifier) |
| `color_hex` | TEXT | NOT NULL DEFAULT '\#64748B' |
| `is_default` | INTEGER | NOT NULL DEFAULT 0 (Boolean: 0/1) |

### **Tabel: transactions**

Entri utama catatan keuangan yang masuk melalui ragam kanal integrasi.

| Nama Kolom | Tipe Data | Keterangan & Constraint |
| :---- | :---- | :---- |
| `id` | INTEGER | PRIMARY KEY AUTOINCREMENT |
| `wallet_id` | INTEGER | NOT NULL, FOREIGN KEY REFERENCES wallets(id) |
| `category_id` | INTEGER | NULLABLE, FOREIGN KEY REFERENCES categories(id) |
| `type` | TEXT | NOT NULL (Nilai: 'expense', 'income', 'transfer') |
| `amount` | INTEGER | NOT NULL |
| `merchant_name` | TEXT | NULLABLE |
| `note` | TEXT | NULLABLE |
| `source` | TEXT | NOT NULL (Nilai: 'notification', 'natural\_text', 'manual') |
| `needs_review` | INTEGER | NOT NULL DEFAULT 0 (Boolean: 0/1) |
| `transaction_date` | TEXT | NOT NULL (ISO-8601 UTC) |
| `raw_payload` | TEXT | NULLABLE (String notifikasi / input mentah) |
| `created_at` | TEXT | NOT NULL (ISO-8601 UTC) |

### **Tabel: offline\_queue**

Antrean sinkronisasi teks mentah saat perangkat tidak memiliki akses jaringan internet.

| Nama Kolom | Tipe Data | Keterangan & Constraint |
| :---- | :---- | :---- |
| `id` | INTEGER | PRIMARY KEY AUTOINCREMENT |
| `source` | TEXT | NOT NULL (Nilai: 'notification', 'natural\_text') |
| `raw_text` | TEXT | NOT NULL |
| `image_path` | TEXT | NULLABLE |
| `package_name` | TEXT | NULLABLE |
| `status` | TEXT | NOT NULL DEFAULT 'pending' ('pending', 'processing', 'failed') |
| `retry_count` | INTEGER | NOT NULL DEFAULT 0 |
| `created_at` | TEXT | NOT NULL (ISO-8601 UTC) |

### **Tabel: monthly\_budgets**

Konfigurasi batas alokasi pengeluaran bulanan pengguna.

| Nama Kolom | Tipe Data | Keterangan & Constraint |
| :---- | :---- | :---- |
| `id` | INTEGER | PRIMARY KEY AUTOINCREMENT |
| `year_month` | TEXT | NOT NULL UNIQUE (Format: 'YYYY-MM') |
| `total_limit` | INTEGER | NOT NULL |
| `fixed_expenses` | INTEGER | NOT NULL DEFAULT 0 |
| `created_at` | TEXT | NOT NULL (ISO-8601 UTC) |

## **2.3 Kontrak Pipeline LLM ("Satu Otak, Tiga Pintu Masuk")**

Sistem parsing menggunakan satu controller terpusat (`AiParsingService`). Teks dari notifikasi Android, teks bebas manual, maupun format input masa depan diarahkan ke kontrak prompt terpadu dengan keluaran JSON deterministik.

```
Anda adalah sistem ekstraksi transaksi keuangan personal berbahasa Indonesia.
Tugas Anda adalah membaca teks masukan (notifikasi bank/e-wallet atau catatan santai) lalu mengekstraknya ke format JSON murni tanpa markdown, tanpa backtick, dan tanpa teks pembuka/penutup.

Instruksi Parsing:
1. Identifikasi apakah teks berkaitan dengan mutasi finansial riil. Jika bukan (misal info OTP, promo, spam), set "is_financial_transaction": false.
2. Tangani terminologi nominal gaul Indonesia: "k" = 000, "rb" = 000, "jt" = 000000, "goceng" = 5000, "ceban" = 10000, "pego" = 150000, "seceng" = 1000.
3. Tentukan "type": "expense" (pengeluaran), "income" (pemasukan), atau "transfer".
4. Ekstrak nama dompet jika disebutkan atau kenali dari teks bank/e-wallet ("GoPay", "BCA", "Dana", "ShopeePay", "Tunai").
5. Tentukan kategori relevan: "Makanan & Minuman", "Transportasi", "Belanja", "Tagihan", "Hiburan", atau "Lain-lain".
6. Tandai "needs_review": true jika nama merchant tidak spesifik, transfer masuk dari perorangan tanpa keterangan, atau kategori meragukan.
```

Contoh Skema JSON Output Standar:

```
{
  "is_financial_transaction": true,
  "type": "expense",
  "amount": 25000,
  "wallet_hint": "GoPay",
  "category_hint": "Makanan & Minuman",
  "merchant": "Warung Kopi",
  "note": "Beli kopi",
  "needs_review": false
}
```

* **Manajemen Kegagalan & Offline Queue:** Jika permintaan API mengalami kegagalan akibat jaringan terputus, timeout, atau kuota habis (HTTP 429), muatan teks mentah dialihkan ke tabel `offline_queue` dengan status `pending`. Sebuah background runner memeriksa antrean ini setiap kali perangkat mendeteksi status konektivitas aktif melalui paket `connectivity_plus`.

## **2.4 Desain Native Android, Privasi & Logika Bisnis**

### **Integrasi Native Kotlin NotificationListenerService**

Layanan background didaftarkan melalui AndroidManifest dengan permission `android.permission.BIND_NOTIFICATION_LISTENER_SERVICE`. Layanan hanya memproses aplikasi yang tercantum pada daftar whitelist:

* `id.dana` (DANA)  
* `com.gojek.app` (GoPay)  
* `com.bca` & `com.bca.mybca` (BCA mobile / myBCA)  
* `com.seabank.id` (SeaBank)  
* `com.btpn.jago` (Bank Jago)  
* `id.co.bca.digital.blu` (Blu by BCA Digital)  
* `com.shopee.id` (ShopeePay)

### **Pre-LLM Privacy Gate (Filter Lokal)**

Sebelum teks keluar dari perangkat pengguna menuju LLM API, fungsi lokal native/Dart melakukan validasi string regex. Jika payload mengandung kata kunci berikut, string langsung dimusnahkan dari memori tanpa proses lanjut:

```
\b(otp|kode\sverifikasi|rahasia|pin|password|promo|diskon|cashback\shingga|voucher|berhadiah)\b
```

### **Pengaturan Efisiensi Baterai (OEM Battery Saver Mitigation)**

Pada saat onboarding, aplikasi mendeteksi pabrikan perangkat (Xiaomi/MIUI/HyperOS, OPPO/ColorOS, Vivo/Funtouch). Pengguna diarahkan ke intent eksplisit:  
`android.settings.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` guna menjamin Android OS tidak mematikan service background listener saat perangkat masuk ke mode siaga (*Doze Mode*).

### **Logika Deteksi Self-Transfer (Pindah Kantong)**

Untuk mencegah pencatatan berganda pada transaksi pemindahan saldo antar rekening pribadi:

1. Sistem mendeteksi entri `expense` pada Dompet A dan entri `income` pada Dompet B.  
2. Rentang waktu kedua transaksi berada dalam toleransi \$\\le 300\$ detik (5 menit).  
3. Selisih nominal transaksi berada pada angka nol atau ekuivalen dengan toleransi biaya transfer kliring perbankan/e-wallet (Rp1.000 hingga Rp2.500).  
4. Jika kriteria terpenuhi, kedua entri digabungkan menjadi satu baris transaksi bertipe `transfer` dengan penyesuaian mutasi saldo internal.

### **Formula Metrik Dasbor**

* **Jatah Aman Jajan Hari Ini (Safe-to-Spend):**

\$\$\\text{Jatah Aman} \= \\frac{\\text{Target Anggaran} \- \\text{Pengeluaran Tetap} \- \\text{Total Belanja Bulan Berjalan}}{\\text{Jumlah Hari Tersisa di Bulan Ini (termasuk hari ini)}}\$\$

* **Perbandingan Bulanan (Month-over-Month Delta):**

\$\$\\Delta% \= \\left( \\frac{\\text{Pengeluaran sd Tanggal } X \\text{ Bulan Ini} \- \\text{Pengeluaran sd Tanggal } X \\text{ Bulan Lalu}}{\\text{Pengeluaran sd Tanggal } X \\text{ Bulan Lalu}} \\right) \\times 100\$\$

Perhitungan ini menjamin evaluasi berimbang (*apple-to-apple*) terhadap laju pengeluaran pada titik tanggal yang sama, bukan membandingkan bulan berjalan yang belum tuntas dengan total akumulasi satu bulan penuh sebelumnya.

# **PILAR 3: EXECUTION ROADMAP (MILESTONE & TESTING)**

## **3.1 Tahapan Pengerjaan (5 Milestone)**

Tahapan eksekusi disusun secara modular untuk menjamin validitas fungsional di setiap rilis internal.

| Milestone | Durasi Estimasi | Fokus Pekerjaan Utama | Deliverables / Output Nyata |
| :---- | :---- | :---- | :---- |
| **Milestone 1**Fondasi & SQLite | Minggu 1 | Inisialisasi arsitektur modul Flutter, implementasi schema database SQLite, operasi CRUD dompet dan transaksi standar. | Engine lokal SQLite fungsional, UI form input manual, state management dompet terpasang. |
| **Milestone 2**Integrasi LLM & Queue | Minggu 2 | Integrasi Secure Storage untuk BYOK, implementasi `AiParsingService`, skema fallback `offline_queue`, dan layar inbox "Perlu Cek". | Parsing teks input santai ke JSON terstruktur, mekanisme auto-retry antrean offline aktif. |
| **Milestone 3**Native Notification | Minggu 3 | Implementasi Kotlin `NotificationListenerService`, integrasi MethodChannel, filter Regex Anti-OTP, rule engine Self-Transfer. | Notifikasi transaksi dari aplikasi whitelist otomatis tertangkap dan tercatat di SQLite. |
| **Milestone 4**Analitik & Backup | Minggu 4 | Pembangunan kartu Safe-to-Spend, grafik komparasi periode tanggal MoM via `fl_chart`, sistem ekspor/impor JSON dan CSV. | Dasbor finansial komprehensif selesai, modul backup & restore lokal dapat digunakan mandiri. |
| **Milestone 5**Testing & Portofolio | Minggu 5 | Distribusi APK internal kepada 2 responden relawan, pengujian stabilitas background service pada bermacam varian OS, penyusunan dokumentasi teknis. | Hasil uji coba perangkat riil, repository GitHub siap publikasi, dokumentasi studi kasus teknis. |

## **3.2 Definition of Done (Kriteria MVP Siap Uji)**

Aplikasi dinyatakan selesai pada tahap MVP v1.0 dan siap didistribusikan ke penguji eksternal jika memenuhi kriteria berikut:

- [ ] Seluruh skema database SQLite berhasil dibangun tanpa migrasi yang merusak integritas foreign key dan indeks.  
- [ ] Background service `NotificationListenerService` terbukti stabil menerima payload transaksi dari minimal dua aplikasi uji (Dana & GoPay) saat layar perangkat terkunci.  
- [ ] Filter privasi lokal berhasil memblokir dan memusnahkan 100% notifikasi simulasi yang mengandung string kode OTP atau pesan promosi sebelum masuk ke jaringan.  
- [ ] Transaksi yang dipicu saat perangkat dalam mode pesawat (*Airplane Mode*) masuk ke `offline_queue` dan otomatis terproses saat jaringan tersambung kembali.  
- [ ] Formula metrik Safe-to-Spend dan kalkulasi perbandingan pengeluaran MoM menghasilkan kalkulasi akurat pada skenario pergantian bulan kabisat dan hari libur.
- [ ] Pengguna dapat mengekspor seluruh basis data ke dalam file JSON/CSV dan mengimpornya kembali pada perangkat bersih tanpa data yang hilang.

