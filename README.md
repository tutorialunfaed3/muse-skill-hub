# Muse Skill Hub

Aplikasi Android (APK) katalog & pengelola skill Muse milik tuan murad
(GitHub: tutorialunfaed3, kredit skill: abdmurad).

## Cara kerja

- Daftar skill diambil dari `skills.json` di repo ini
  (`https://raw.githubusercontent.com/tutorialunfaed3/muse-skill-hub/main/skills.json`).
- Skill baru cukup ditambahkan ke `skills.json` — aplikasi langsung
  menampilkannya, tanpa update APK.
- Tombol **Pasang Skill** menyalin perintah pasang; tempel perintah itu di
  chat Muse dan Muse memasang skill-nya.
- Tab **Tambah** membuatkan entri katalog untuk skill baru; kirim entri itu
  ke Muse untuk ditambahkan ke `skills.json`.

## Build APK

APK dibangun otomatis oleh GitHub Actions (`.github/workflows/build-apk.yml`)
setiap push ke `main`. Unduh hasilnya di tab **Actions** → artifact
`muse-skill-hub-apk`, atau buat tag versi (mis. `v1.0.0`) untuk menerbitkannya
ke **Releases**.

## Struktur

- `lib/main.dart` — seluruh aplikasi Flutter
- `pubspec.yaml` — dependensi
- `skills.json` — katalog skill online (sumber utama)
- `assets/skills.json` — katalog bawaan (cadangan offline)
