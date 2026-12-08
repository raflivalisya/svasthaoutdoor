# Svastha Outdoor — Website, Admin Dashboard, dan Flutter Admin

Pengembangan ini melanjutkan website statis yang dikirimkan. Halaman katalog pelanggan, warna, tipografi, kartu produk, keranjang, dan susunan hero dipertahankan. Perubahan utama ada pada checkout dan penambahan halaman `/admin`.

## Arsitektur

- **Website pelanggan:** HTML, Tailwind CDN, JavaScript yang sudah ada.
- **Admin website:** `admin.html` + `js/admin.js`.
- **Hosting:** Vercel (termasuk serverless endpoint `api/config.js`).
- **Backend / database / auth / storage:** Supabase.
- **Admin Android:** project Flutter di `flutter_admin/`.
- Website dan Flutter memakai project Supabase serta tabel yang sama.

## Fitur yang disiapkan

### Website pelanggan
- Katalog dibaca dari tabel `products` setelah Supabase dikonfigurasi. Sembilan produk dari source awal disiapkan sebagai seed SQL.
- Form pemesanan mempertahankan data penyewaan yang telah tersedia dan menambahkan nomor WhatsApp pelanggan.
- Metode pembayaran QRIS statis atau cash.
- QRIS meminta DP sesuai persentase yang diatur admin (default 50%) dan upload bukti pembayaran.
- Cash dicatat sebagai pembayaran saat pengambilan.
- Harga dihitung kembali oleh fungsi database berdasarkan harga produk saat order dibuat; total yang dikirim browser tidak dipercaya.
- Pesanan mendapat kode `SO-...` dan muncul di admin website serta aplikasi Flutter.

### Admin website (`/admin`)
- Login melalui Supabase Auth.
- Ringkasan pesanan, produk, dan pembayaran.
- Tambah/edit/arsip produk, harga, kategori, pilihan ukuran, gambar, stok, status aktif.
- Detail pesanan dan item pesanan.
- Buka bukti pembayaran QRIS melalui signed URL, lalu ubah status pembayaran menjadi terverifikasi atau ditolak.
- Perbarui status penyewaan.
- Undang admin baru via Supabase Edge Function `admin-invite`.
- Unggah QRIS statis serta atur persentase DP dan instruksi.

### Flutter (`flutter_admin/`)
- Login admin.
- Dashboard ringkasan.
- Lihat dan cari pesanan, buka detail, periksa bukti QRIS, ubah status pesanan/pembayaran.
- Tambah/edit/arsip produk, harga, stok, ukuran, dan URL gambar.
- Lihat daftar admin dan undang admin melalui Edge Function.

## Setup Supabase

1. Buat project Supabase.
2. Buka **SQL Editor**, lalu jalankan seluruh file `sql/schema.sql`.
3. Pastikan tabel, fungsi, policy RLS, dan storage bucket berikut terbentuk:
   - Tabel: `profiles`, `products`, `store_settings`, `orders`, `order_items`.
   - Storage: `product-images` (publik), `qris-codes` (publik), `payment-proofs` (privat).
   - RPC: `create_public_order`, `attach_payment_proof`.
4. Buat akun pemilik pertama melalui **Authentication → Users** (Add user). Setelah akun dibuat, jalankan SQL berikut dengan email pemilik yang benar:

   ```sql
   update public.profiles
   set role = 'super_admin', full_name = 'Nama Pemilik'
   where email = 'email-pemilik@example.com';
   ```

5. Login di website pada `/admin` menggunakan akun tersebut.
6. Buka **Pengaturan** dan unggah gambar QRIS statis resmi milik usaha. Atur DP (default 50%) dan instruksi pembayaran.
7. Buka **Produk** dan masukkan stok fisik yang sebenarnya untuk setiap produk sebelum menerima booking otomatis.

### Catatan inventaris

Produk awal disiapkan dengan `stock_total = NULL` karena jumlah unit fisik tidak tersedia pada source code yang diberikan. Pesanan untuk produk dengan stok belum diisi tetap dapat dibuat, tetapi akan ditandai `stock_review_required`; admin harus memeriksa stok secara manual sebelum mengonfirmasi. Setelah stok diisi, fungsi checkout memeriksa benturan tanggal penyewaan terhadap pesanan yang masih aktif. Jangan menganggap angka stok awal sebagai jumlah fisik usaha.

## Setup Vercel

1. Push isi folder ini ke repository GitHub, lalu import repository tersebut di Vercel. Gunakan root directory yang berisi `index.html`, `admin.html`, `api/`, `css/`, `js/`, `img/`, dan `vercel.json`.
2. Tambahkan Environment Variables berikut di Vercel Project Settings → Environment Variables:
   - `SUPABASE_URL` = Project URL dari Supabase.
   - `SUPABASE_ANON_KEY` = publishable/anon key dari Supabase.
   - `WHATSAPP_NUMBER` = nomor admin format internasional tanpa `+`, contoh `628...`.
3. Redeploy project.
4. Buka website utama dan `/admin`. Endpoint `/api/config` mengirim hanya URL dan anon key ke browser. Itu memang konfigurasi publik; **jangan pernah memasukkan `service_role` key ke Vercel frontend, `js/config.js`, atau aplikasi Flutter**.
5. Di Supabase Authentication → URL Configuration, atur Site URL ke domain Vercel produksi dan tambahkan domain preview yang dipakai untuk uji coba bila diperlukan.

File `js/config.js` berisi konfigurasi kosong sebagai fallback untuk pengembangan lokal. Pada deployment Vercel, `api/config.js` mengisi konfigurasi berdasarkan environment variables. Untuk menjalankan situs secara lokal tanpa Vercel Functions, isi nilai URL dan anon key pada `js/config.js`.

## Deploy Edge Function untuk undangan admin

Admin website dan Flutter memanggil function `admin-invite`. Function ini menggunakan `SUPABASE_SERVICE_ROLE_KEY` hanya di sisi server Supabase, tidak pernah di browser.

Dengan Supabase CLI yang sudah login:

```bash
supabase link --project-ref PROJECT_REF
supabase secrets set SUPABASE_SERVICE_ROLE_KEY=SERVICE_ROLE_KEY_ANDA
supabase functions deploy admin-invite
```

Project Supabase menyediakan `SUPABASE_URL` dan `SUPABASE_ANON_KEY` untuk Edge Functions. Jika project menggunakan konfigurasi secret khusus, pastikan dua nilai itu juga tersedia. Uji undangan dari halaman Admin setelah function selesai di-deploy.

## Build aplikasi Flutter Android

Perlu Flutter SDK terpasang pada komputer pengembang. Karena source yang disiapkan di sini berisi `pubspec.yaml` dan kode aplikasi (SDK Flutter tidak tersedia di lingkungan penyusunan), buat scaffold platform Android terlebih dahulu. Dari folder `flutter_admin/`:

```bash
flutter create . --platforms=android
flutter pub get
flutter run \
  --dart-define=SUPABASE_URL=https://PROJECT_REF.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=SUPABASE_ANON_KEY_ANDA
```

Untuk APK rilis:

```bash
flutter build apk --release \
  --dart-define=SUPABASE_URL=https://PROJECT_REF.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=SUPABASE_ANON_KEY_ANDA
```

APK akan dibuat di `build/app/outputs/flutter-apk/app-release.apk`. Gunakan anon key saja; RLS dan role admin menjadi pembatas akses.

## Alur pembayaran

- **QRIS:** pelanggan scan QRIS statis → membayar DP sesuai persentase yang ditetapkan → mengunggah gambar/PDF bukti pembayaran → status menjadi `pending_verification` → admin membuka bukti dan mencatat jumlah yang diterima sebagai `partially_paid` (DP) atau `paid` (lunas).
- **Pelunasan:** admin mengubah jumlah diterima dan status menjadi `paid` setelah sisa pembayaran diterima. Sistem membatasi jumlah diterima agar tidak melebihi total sewa.
- **Cash:** pesanan dicatat dengan status `pay_on_pickup` → pelanggan membayar saat mengambil alat → admin mengubah status menjadi `paid` dan jumlah diterima menjadi total sewa.

**Asumsi kebijakan yang perlu dikonfirmasi sebelum transaksi produksi:** source awal menyebut DP minimal 50% untuk mengamankan booking, tetapi tidak menjelaskan kapan DP tunai diterima. Implementasi ini menetapkan QRIS untuk DP (default 50%) dan Cash untuk pelunasan penuh saat pengambilan. Admin dapat mengubah persentase DP QRIS di Pengaturan.
- Status pesanan: `pending`, `confirmed`, `ready_for_pickup`, `ongoing`, `returned`, `cancelled`.

## Pengujian sebelum produksi

- Isi stok fisik setiap produk, periksa ukuran dan harga.
- Unggah QRIS resmi dan lakukan transaksi percobaan bernilai kecil.
- Uji upload bukti (JPG/PNG/WEBP/PDF, maksimum 5 MB), signed URL privat, verifikasi, dan penolakan.
- Uji cash dan perubahan status pada website serta Flutter.
- Buat pesanan yang tanggal sewanya saling tumpang tindih untuk memeriksa batas stok.
- Uji login sebagai customer/non-admin untuk memastikan halaman `/admin` ditolak dan data pesanan tidak dapat dibaca.
- Pastikan Site URL dan email invitation Supabase sesuai domain produksi.

## Batasan yang belum dapat diselesaikan dari source awal

Entri katalog `Burung Murai` dipertahankan persis dari data source awal meskipun deskripsi dan fotonya menyerupai headlamp; periksa dan edit melalui Admin bila itu merupakan salah input. Source zip tidak menyertakan kredensial/proyek Supabase, gambar QRIS usaha, jumlah stok fisik, atau konfigurasi akun Vercel. Karena itu, koneksi produksi dan transaksi nyata baru aktif setelah pemilik mengisi konfigurasi tersebut. Flutter SDK juga tidak tersedia pada lingkungan penyusunan ini, sehingga source Flutter disiapkan tetapi belum dapat diverifikasi dengan `flutter analyze` atau dibuild menjadi APK di sini.
