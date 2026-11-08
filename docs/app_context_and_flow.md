# Konteks, Arsitektur & Alur Aplikasi — MyDuitGweh (`v1.0.18+1`)

Dokumen ini menyimpan peta arsitektur, alur bisnis (flow), skema database, dan indeks file utama **MyDuitGweh** agar setiap pengembangan berikutnya dapat langsung merujuk ke file dan baris yang tepat tanpa membaca ulang seluruh proyek dari awal.

---

## 1. Gambaran Umum & Tech Stack
- **Framework**: Flutter (Dart SDK `^3.6.0`, Material 3 + Cupertino iOS-style modern).
- **Backend & Auth**: Firebase (`firebase_core`, `firebase_auth`, `cloud_firestore`, `google_sign_in`).
- **AI & OCR**:
  - `google_generative_ai` (Default model: `gemini-3.1-pro-preview`) & dukungan multi-platform API (`gemini` / `groq` via `http`/`dio`).
  - `google_mlkit_text_recognition` + `camera` (`AndroidCamera` Camera2 dipaksa aktif di Android untuk menghindari bug CameraX di Xiaomi/device tertentu).
- **Background & Local Storage**:
  - `sqflite` (`NotifLocalDbService`) untuk antrean log notifikasi lokal.
  - `workmanager` (`NotifSyncService`) untuk sinkronisasi latar belakang.
  - `shared_preferences` untuk cache pengaturan lokal (Tone, Theme, Onboarding, AI API Key, Budget, Biometrik).
- **Keamanan**: `safe_device` (Root/Jailbreak/Mock Location detection), `local_auth` (Biometric App Lock).

---

## 2. Alur Masuk Aplikasi (Startup & Gatekeeping Flow)

```mermaid
flowchart TD
    A["main() - lib/main.dart"] --> B["Init DateFormatting, Camera2, Firebase, ToneManager, NotifSync, ThemeManager"]
    B --> C["MyDuitGwehApp (ValueListenable: ToneManager & ThemeManager)"]
    C --> D["AuthGate"]
    D --> E{"SecurityService.isDeviceSafe()?"}
    E -- "Tidak Aman (Root/Emulator/dsb)" --> F["SecurityGateScreen"]
    E -- "Aman" --> G{"FirebaseAuth user != null?"}
    G -- "Belum Login" --> H{"SharedPreferences: onboarding_completed?"}
    H -- "Belum" --> I["OnboardingScreen"]
    H -- "Sudah" --> J["LoginScreen"]
    G -- "Sudah Login" --> K["UserGateWrapper (Stream: users/{uid})"]
    K --> L{"isDeactivated == true & belum lewat deactivatedUntil?"}
    L -- "Ya" --> M["SuspensionGateScreen"]
    L -- "Tidak" --> N["MaintenanceGateWrapper (Stream: app_config/global)"]
    N --> O{"isMaintenance == true & bukan Admin?"}
    O -- "Ya" --> P["MaintenanceGateScreen"]
    O -- "Tidak" --> Q["MainNav (UpdateService check + SecurityListener jika Admin)"]
```

- **Entry Point**: `lib/main.dart`
- **Global Reactivity**: `MyDuitGwehApp` membungkus `MaterialApp` dengan dua `ValueListenableBuilder`:
  1. `ToneManager.notifier` (`lib/utils/tone_dictionary.dart`): Mengubah gaya bahasa seluruh aplikasi secara instan (`normal`, `genZ`, `milenial`, `boomer`, `pasangan`).
  2. `ThemeManager.notifier` (`lib/utils/theme_manager.dart`): Mengubah tema Light / Dark (OLED Black).

---

## 3. Navigasi Utama (`MainNav`) & 4 Tab Inti
File: `lib/screens/main_nav.dart`
Menggunakan `IndexedStack` dengan floating pill bottom navigation bar + overlay `NotificationPermissionFloatingCard`.

| Index | Tab | Screen File | Fungsi Utama |
| :--- | :--- | :--- | :--- |
| `0` | **Home** | `lib/screens/home_screen.dart` | Ringkasan total saldo, Bento Grid (Pemasukan/Pengeluaran/Sisa Budget/dll), daftar dompet cepat, transaksi terbaru, notifikasi & broadcast banner, akses profil, biometrik, & Admin Tools. |
| `1` | **Wallet** | `lib/screens/wallet_screen.dart` | Memiliki 4 Sub-Tab (`TabController`): **1. Pribadi (`personal`)**, **2. Bersama (`colab`)**, **3. Utang/Piutang (`DebtModel`)**, **4. Langganan (`SubscriptionModel`)**. Mendukung pencarian & aksi tambah (`+`). |
| `2` | **Report** | `lib/screens/report_screen.dart` | Analitik visual (`fl_chart` Pie/Donut & Bar/Line), filter rentang tanggal preset/kustom, perbandingan periode sebelumnya, ekspor PDF/CSV (`lib/services/pdf_service.dart`), dan **AI Financial Advisor (Archen)**. |
| `3` | **Collab** | `lib/screens/colab_screen.dart` | Manajemen khusus dompet kolaborasi (`type == 'colab'`), gabung via 6-digit `inviteCode`, undang via email, kelola member, dan ruang diskusi real-time (`lib/screens/wallet_chat_screen.dart`). |

> **Tambah Transaksi & Scan Struk (OCR)**:
> - Modal tambah transaksi dibuka melalui `lib/screens/add_transaction_screen.dart` (mendukung `expense`, `income`, dan `transfer` antar dompet, serta auto-match kategori via `lib/utils/category_matcher.dart`).
> - Scan struk dibuka via `MainNav.of(context)?.startOCRScan()` → membuka kamera kustom `lib/screens/receipt_scanner_screen.dart` → diproses oleh `lib/services/receipt_ocr_service.dart` (Hybrid: Spatial MLKit parsing lokal + fallback/refinement ke `AIService.extractReceiptData`) → membuka `AddTransactionScreen` dengan data terisi otomatis.

---

## 4. Alur Bisnis & Integritas Data (Firestore Schema & Services)

### A. Koleksi Firestore Utama
1. **`users/{uid}`** (`lib/models/user_model.dart`)
   - Menyimpan profil, `role` (`user`, `admin`, `superadmin`), status penangguhan (`isDeactivated`, `deactivatedUntil`, `deactivatedReason`), kuota AI (`aiCount`, `aiCycleStart`), `surveyDone`, dan `lastTransactionAt`.
   - Sub-koleksi:
     - `debts/{debtId}` (`lib/models/debt_model.dart`)
     - `subscriptions/{subId}` (`lib/models/subscription_model.dart`)
     - `notifications/{notifId}` (undangan kolaborasi & notifikasi personal)
     - `notif_config/sync` & log sinkronisasi notifikasi.
2. **`wallets/{walletId}`** (`lib/models/wallet_model.dart`)
   - Format ID: `WLT-...`
   - Field: `walletName`, `balance`, `type` (`personal` / `colab` / `debt`), `members` (Array UID), `owner` (UID), `inviteCode` (6 karakter untuk `colab`).
   - Sub-koleksi (khusus Colab):
     - `messages/{msgId}` (`lib/models/chat_message_model.dart`) — fitur chat, edit, & unsend (< 15 menit).
     - `readReceipts/{uid}` — melacak `lastRead` untuk badge pesan belum dibaca.
3. **`transactions/{txId}`** (`lib/models/transaction_model.dart`)
   - Format ID: `TX-...`
   - Field: `walletId`, `amount`, `type` (`income`, `expense`, `transfer`), `category`, `note`, `createdBy`, `createdByName`, `date`, `debtId` (opsional), `targetWalletId` (untuk transfer), `subscriptionId` (opsional).
4. **`app_config/{doc}` & `app_settings/ai_config` & `broadcasts/{id}` & `user_feedbacks/{id}`**
   - `app_config/global`: Mode pemeliharaan (`isMaintenance`), info versi update (`UpdateService`), dan sub-koleksi `history` (audit log admin).
   - `app_config/notification_listener`: Sakelar global fitur listener notifikasi.
   - `app_config/survey`: Konfigurasi survei kepuasan pengguna (`lib/models/survey_config_model.dart`).

### B. Prinsip Mutasi Saldo (Atomic WriteBatch)
Semua perubahan transaksi wajib memperbarui `balance` di dokumen `wallets` secara atomik menggunakan `WriteBatch` dan `FieldValue.increment`:
- **Transaksi Biasa & Transfer** (`lib/services/firestore_service.dart` — `addTransaction` & `deleteTransaction`):
  - `income`: `+amount` pada `walletId`.
  - `expense`: `-amount` pada `walletId`.
  - `transfer`: `-amount` pada `walletId` (asal) dan `+amount` pada `targetWalletId` (tujuan).
- **Utang & Piutang** (`lib/services/debt_service.dart`):
  - Buat `utang` (meminjam uang): Saldo dompet bertambah (`income`, kategori `Pinjaman`). Bayar cicilan utang: Saldo dompet berkurang (`expense`, kategori `Cicilan`).
  - Buat `piutang` (meminjamkan uang): Saldo dompet berkurang (`expense`, kategori `Hutang`). Terima cicilan piutang: Saldo dompet bertambah (`income`, kategori `Cicilan`).
  - Hapus/edit utang atau transaksi cicilan otomatis merekonsiliasi (`reverse`) saldo dompet dan status `active` / `mencicil` / `completed`.
- **Langganan Bulanan** (`lib/services/subscription_service.dart`):
  - Bayar tagihan bulan `YYYY-MM`: Menambahkan `YYYY-MM` ke `paidMonths`, membuat transaksi `expense`, dan memotong saldo `walletId`. Mendukung rollback pembayaran.
- **Rekonsiliasi Total**: `FirestoreService.syncAllBalances(uid)` menghitung ulang seluruh saldo dompet dari nol berdasarkan histori transaksi (`walletId` & `targetWalletId`) sebagai *Source of Truth*.

### C. Sistem Auto-Sync Notifikasi Android (`NotifListenerBridge`)
File: `lib/services/notif_listener_bridge.dart`, `lib/services/notif_recognition_service.dart`
- Berkomunikasi dengan native Android melalui `MethodChannel('com.myduitgweh/notif_control')` & `EventChannel('com.myduitgweh/notif_stream')`.
- Memiliki **2 Jalur (Dual-Track)**:
  1. **Track A (Aplikasi Finansial/Perbankan/E-Wallet)**: Jika dikenali oleh `NotifRecognitionService.isFinancialApp` dan berhasil di-parse nominalnya, langsung dicatat sebagai transaksi otomatis (`FirestoreService().addAutoTransaction`) ke dompet `"Financial Apps"` dan **tidak** disimpan ke log SQLite admin demi privasi finansial.
  2. **Track B (Sosial/Lainnya)**: Disimpan ke SQLite lokal (`lib/services/notif_local_db_service.dart`) dan disinkronkan secara berkala ke Firestore via `Workmanager` (`lib/services/notif_sync_service.dart`).

---

## 5. Sistem Desain & Komponen UI Khas
- **Palet Warna** (`lib/utils/app_theme.dart` & `COLOR_PALETTE.md`):
  - Primary Blue: `#007AFF` / Pastel Blue `#60A5FA`
  - Income: `#34D399` / Pastel Green `#80EF80`
  - Expense: `#F87171` / Pastel Red `#FF746C`
  - Warning / Budget: `#FBBF24` / `#FFEE8C` / `#FFC067`
  - Dark Mode: OLED True Black (`#000000`) dengan surface `#1C1C1E` / `#1C1C22`.
- **Komponen Kustom Penting**:
  - `NotchedSectionCard` (`lib/widgets/notched_section_card.dart`): Kartu seksi ikonik dengan lekukan atas (*shallow top-center notch cutout*) dan aksen kapsul senyum (*tapered smile pill*).
  - `UIHelper` (`lib/utils/ui_helper.dart`): Menyediakan toast kapsul blur di bagian atas layar (`showSuccessSnackBar`, `showErrorSnackBar`, `showInfoSnackBar`), dialog konfirmasi bergaya iOS/glassmorphism (`showConfirmDialog`, `showPremiumDialog`, `showPremiumBottomSheet`), pemilih kepribadian bahasa (`showToneSelector`), dan banner offline otomatis.

---

## 6. Indeks Direktori Lengkap (`lib/`)
- **`models/`**: `wallet_model.dart`, `transaction_model.dart`, `debt_model.dart`, `subscription_model.dart`, `user_model.dart`, `chat_message_model.dart`, `feedback_model.dart`, `survey_config_model.dart`.
- **`services/`**: `firestore_service.dart`, `auth_service.dart`, `debt_service.dart`, `subscription_service.dart`, `ai_service.dart`, `receipt_ocr_service.dart`, `pdf_service.dart`, `notification_service.dart`, `notif_listener_bridge.dart`, `notif_recognition_service.dart`, `notif_local_db_service.dart`, `notif_sync_service.dart`, `security_service.dart`, `security_listener_service.dart`, `connectivity_service.dart`, `update_service.dart`.
- **`screens/`**: `main_nav.dart`, `home_screen.dart`, `wallet_screen.dart`, `report_screen.dart`, `colab_screen.dart`, `wallet_chat_screen.dart`, `add_transaction_screen.dart`, `receipt_scanner_screen.dart`, `notifications_screen.dart`, `edit_profile_screen.dart`, `login_screen.dart`, `onboarding_screen.dart`, `help_screen.dart`, `about_screen.dart`, `security_gate_screen.dart`, `suspension_gate_screen.dart`, `maintenance_gate_screen.dart`, serta layar `admin/*` (`admin_tools_screen.dart`, `admin_dashboard_screen.dart`, `user_management_screen.dart`, `broadcast_center_screen.dart`, `global_insights_screen.dart`, `ai_trend_analysis_screen.dart`, `notification_listener_admin_screen.dart`, `security_monitor_screen.dart`, `survey_data_screen.dart`, `app_config_screen.dart`, `admin_logs_screen.dart`).
- **`widgets/`**:
  - `home/`: `home_sliver_app_bar.dart`, `home_balance_card.dart`, `home_bento_grid.dart`, `home_wallet_list.dart`, `home_recent_transactions.dart`, `home_recent_transactions_header.dart`, `home_budget_tracker.dart`, `home_observer_card.dart`.
  - `wallet/`: `unified_wallet_group_card.dart`, `expandable_transaction_tile.dart`, `slidable_delete_tile.dart`, `debt_card.dart`, `subscription_card.dart`, `keep_alive_wrapper.dart`.
  - Umum: `notched_section_card.dart`, `transaction_card.dart`, `shimmer_loading.dart`, `loading_widget.dart`, `empty_state_widget.dart`, `common_widgets.dart`, `connection_badge.dart`, `notification_permission_floating_card.dart`, `notification_permission_sliver.dart`, `report/animated_heartbeat.dart`, `bottom_sheets/create_wallet_sheet.dart`, `bottom_sheets/experience_survey_sheet.dart`.

