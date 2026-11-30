# Home Wi-Fi — Nokia G-1425G-B

Aplikasi Flutter untuk mengelola WiFi rumah dari HP, sebagai pengganti panel
admin web router **Nokia G-1425G-B** (192.168.1.254).

## Yang bisa dilakukan

- **Dasbor & peta jaringan** — status internet, IP publik, uptime WAN,
  perangkat terhubung per pita (2,4 GHz / 5 GHz / kabel), kartu trafik hari ini.
- **Perangkat terhubung** — nama yang bisa diganti (disimpan lokal),
  grup perangkat (bebas / anak / tamu), penanda perangkat baru dan VPN.
- **Kelola WiFi** — ubah SSID & kata sandi 2,4 GHz dan 5 GHz (dengan
  verifikasi baca-balik dari router), kode QR untuk berbagi WiFi ke tamu,
  jadwal WiFi.
- **Aksi cepat** — reboot router dengan hitung mundur, tes kecepatan.
- **Kontrol orang tua** — batas durasi harian per grup, jadwal tidur
  per grup, jeda internet per grup/perangkat.
- **Filter & keamanan** — filter URL, saklar anti-VPN, status AdGuard Home.
- **Statistik** — riwayat trafik dan wawasan DNS AdGuard (kueri, % terblokir,
  domain teratas).

## Cara kerja

- **Fitur inti** berbicara langsung ke router lewat HTTP di LAN — tetap
  jalan walau PC rumah mati.
- **Kontrol orang tua, statistik, dan filter** berjalan lewat layanan
  pendamping di PC rumah, terhubung lewat LAN atau Tailscale. Bila PC mati,
  fitur-fitur ini menampilkan status tidak terjangkau.

## Menjalankan

```bash
flutter pub get
flutter run
```

Saat pertama dibuka, aplikasi menemukan router sendiri di jaringan lokal
(alamat bawaan 192.168.1.254 dicoba pertama). Masukkan kredensial admin
router **sekali** — kredensial disimpan di penyimpanan aman perangkat
(Keystore), bukan teks polos.

## Keamanan

- Kredensial admin hanya di Keystore perangkat; tidak ada telemetri.
- Lalu lintas ke router berbentuk HTTP polos — keterbatasan perangkat,
  diterima sadar karena hanya di LAN rumah.
- Aksi berisiko (reboot, ubah kata sandi, blokir) selalu dua langkah:
  ketuk, lalu konfirmasi yang menyebut dampaknya.

## Batasan yang diketahui

- Sebagian fitur router terkunci firmware provider — aplikasi tidak bisa
  membukanya (bahkan aplikasi WiFi resmi Nokia pun tidak bisa mengakses
  unit ini).
- Bukan pengganti panel admin untuk pekerjaan teknisi (diagnostik optik
  mendalam, factory default, konfigurasi WAN tingkat lanjut tetap di
  panel asli).
- Hanya router Nokia G-1425G-B yang didukung.
