<p align="center">
  <img src="assets/images/logo_app.png" alt="MyDuitGweh Logo" width="112" />
</p>

<h1 align="center">MyDuitGweh</h1>

<p align="center">
  <strong>Smart Financial Tracker for personal budgeting, shared wallets, itemized receipt scanning, and AI-powered insights.</strong>
</p>

<p align="center">
  <a href="https://myduitgweh.web.app"><img src="https://img.shields.io/badge/Web-Firebase%20Hosting-FFCA28?style=flat-square&logo=firebase&logoColor=black" alt="Firebase Hosting" /></a>
  <a href="https://myusiz3.github.io/MyDuitGweh/"><img src="https://img.shields.io/badge/Pages-GitHub%20Pages-181717?style=flat-square&logo=github&logoColor=white" alt="GitHub Pages" /></a>
  <a href="https://github.com/MyusiZ3/MyDuitGweh-Releases/releases/latest"><img src="https://img.shields.io/badge/Release-v1.0.22-D9F99D?style=flat-square&logo=android&logoColor=18181B" alt="Latest Release" /></a>
  <img src="https://img.shields.io/badge/Flutter-3.6+-02569B?style=flat-square&logo=flutter&logoColor=white" alt="Flutter" />
  <img src="https://img.shields.io/badge/Language-EN%20%7C%20ID-5E54C8?style=flat-square" alt="Bilingual EN | ID" />
</p>

---

## Overview

**MyDuitGweh** is a Flutter-based personal and collaborative finance app designed with a clean **Neutral Zinc + Neo-Pastel** interface. Built on Firebase (Authentication, Cloud Firestore, Hosting), it helps you track daily cashflow, split expenses per receipt item, manage recurring bills and debts, collaborate in shared wallets with real-time chat, and analyze spending habits with an AI advisor.

- **Web Landing Page**: [myduitgweh.web.app](https://myduitgweh.web.app) | [myusiz3.github.io/MyDuitGweh](https://myusiz3.github.io/MyDuitGweh/)
- **Latest Android APK**: [GitHub Releases](https://github.com/MyusiZ3/MyDuitGweh-Releases/releases/latest)

---

## Key Features

### Dashboard & Budget Tracking
- **Real-Time Balance Overview**: Live total balance, daily expense summary, privacy toggle, and compact horizontal wallet cards.
- **Monthly Budget Tracker**: Visual 5-stop gradient progress bar with localized tip glow, remaining/over-budget alerts, and quick budget configuration.
- **Recent Transactions**: Instant search, categorized transaction tiles, and swipe-to-delete with creator permission checks.

### Multi-Wallet, Debts & Recurring Bills
- **Personal & Shared Wallets**: Create unlimited wallets for daily cash, savings, or group funds.
- **Debt & Receivable Tracking**: Record payables and receivables with due dates, installment payments, balance increases, and full payment history.
- **Recurring Bills & Subscriptions**: Track monthly bills with due-day reminders, one-tap bill payment, payment history, and rollback/refund support.

### Shared Wallets & Real-Time Chat
- **6-Digit Invite Codes & Email Invites**: Invite friends or family into shared wallets effortlessly.
- **Built-In Group Chat**: Real-time chatroom inside every collaborative wallet with unread badges, message editing, 15-minute unsend window, and member management.

### Smart Receipt Scanner & Batch Itemized Split
- **Minimalist Pro Camera & Batch Mode**: Capture a single receipt or toggle **Batch** mode to scan multiple receipts in one session, plus multi-photo gallery selection.
- **Vision + Spatial OCR Engine**: Combines Gemini Vision with spatial row-aligned ML Kit OCR to accurately separate individual line items, item-level discounts, taxes, and grand totals across different receipt layouts.
- **Itemized Receipt Review**: Review and edit every detected item (name, price, and per-item category), run an automatic math check with one-tap prorated difference adjustment, and choose to save **Per Item** or **Combined**.
- **Direct Share Intent (Android)**: Share transfer or QRIS payment screenshots straight from your banking or e-wallet app to MyDuitGweh for instant parsing and one-tap saving.

### Reports, Analytics & Export
- **Interactive Charts**: Hold-to-inspect Donut breakdown, Stacked Expense Timeline, and 28-day Activity Heatmap with quick date presets.
- **PDF & CSV Export**: Filter by category and date range to export printable PDF reports or sanitized CSV spreadsheets (with CWE-1236 formula-injection mitigation) localized in English or Indonesian.

### Archen AI Financial Advisor
- **Conversational Analytics & Health Score**: Ask questions about your spending patterns, get savings recommendations, and generate an AI Financial Health Score in your selected language.
- **Encrypted BYOK (Bring Your Own Key)**: Support for personal Gemini and Groq API keys stored securely in hardware-backed local storage (`FlutterSecureStorage`, Android Keystore / iOS Keychain) with key status validation and multi-session chat history.

### Adaptive Performance, Localization & Security
- **Adaptive Graphics Engine**: Automatically detects mid-to-low-end hardware to maintain smooth scrolling, with manual **Auto**, **Full Effects**, and **Lite** modes in Profile settings.
- **Full Bilingual Support**: Instant switching between **English** and **Indonesian** across all screens, charts, categories, AI responses, and exported PDF/CSV reports.
- **Security & Access Control**: Biometric app lock (Fingerprint / Face ID), hardened Firestore role-based security rules, trusted-host HTTPS in-app updates, and daily expense reminder notifications.

---

## Project Structure

```text
lib/
├── main.dart                          # App entry point, Firebase & theme init
├── firebase_options.dart              # Firebase platform configuration
├── l10n/                              # Modular bilingual localization (ID & EN)
│   ├── app_strings.dart               # .tr, .trParams, .trCategory extensions
│   ├── en.dart                        # English strings & category labels
│   └── id.dart                        # Indonesian strings
├── models/                            # Data models (Wallet, Transaction, Debt, Subscription, Chat)
├── screens/                           # Application screens
│   ├── main_nav.dart                  # Fluid bottom navigation & Share Intent hub
│   ├── home_screen.dart               # Dashboard, budget tracker & recent activity
│   ├── wallet_screen.dart             # Personal, Shared, Debt & Bills management
│   ├── colab_screen.dart              # Collaborative wallet hub
│   ├── wallet_chat_screen.dart        # Real-time wallet group chat
│   ├── report_screen.dart             # Analytics, Export & Archen AI Dashboard
│   ├── add_transaction_screen.dart    # Income, Expense & Transfer modal
│   ├── receipt_scanner_screen.dart    # Camera viewfinder & Batch scan
│   ├── receipt_review_screen.dart     # Itemized receipt editor & batch saver
│   ├── profile_screen.dart            # Preferences, theme, graphics & language
│   ├── notifications_screen.dart      # Notification center
│   ├── about_screen.dart              # Version info & manual update check
│   └── help_screen.dart               # Usage guide & FAQ
├── services/                          # Core services (Firestore, Auth, AI, OCR, PDF, Security, Update, Performance)
├── utils/                             # Theme tokens, currency formatter, debouncer, UI helpers
└── widgets/                           # Reusable UI components & bottom sheets
```

---

## Getting Started

### Prerequisites
- Flutter SDK `>= 3.6.0` & Dart SDK `>= 3.6.0`
- JDK 17 (for Android builds)
- Configured Firebase project (`lib/firebase_options.dart` & `android/app/google-services.json`)

### Setup & Run

```bash
# 1. Clone the repository
git clone https://github.com/MyusiZ3/MyDuitGweh.git
cd MyDuitGweh

# 2. Install dependencies
flutter pub get

# 3. Run on a connected device or emulator
flutter run
```

### Build & Release Automation

Use the included PowerShell deployment script to bump versions, build the release APK (`MyDuitGweh-vX.Y.Z-release.apk`), sync the landing page, deploy to Firebase Hosting & GitHub Pages, and publish to GitHub Releases:

```powershell
# Auto-bump patch version, build APK, deploy web & publish GitHub Release
.\deploy_app.ps1

# Bump minor version
.\deploy_app.ps1 -Bump minor

# Deploy web only (skip APK build)
firebase deploy --only hosting
```

---

## License

Private project. All rights reserved (c) 2026 MyDuitGweh | Arch Studio.
