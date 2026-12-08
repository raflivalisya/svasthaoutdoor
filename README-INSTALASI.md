# Svastha Outdoor — Fitur Hapus Pesanan Admin

Patch ini menambahkan penghapusan permanen pesanan dari dialog Detail Pesanan.
Desain katalog dan website pelanggan tidak diubah.

## File yang diganti di repository Vercel/GitHub

- `admin.html`
- `js/admin.js`
- `css/admin.css`

Salin tiga file tersebut ke lokasi yang sama pada repository saat ini, lalu commit/push. Jangan mengganti seluruh repository dengan ZIP patch ini.

## Migrasi Supabase

1. Buka SQL Editor pada project Supabase Svastha Outdoor.
2. Jalankan seluruh isi `sql/svasthaoutdoor-enable-order-delete.sql`.
3. Pastikan policy `orders_super_admin_delete` muncul dan role `authenticated` memiliki privilege DELETE.

## Cara menggunakan

1. Login dengan akun `super_admin`.
2. Buka Admin → Pesanan.
3. Buka Detail pada pesanan yang ingin dihapus.
4. Klik `Hapus pesanan`.
5. Ketik kode pesanan persis seperti yang ditampilkan.
6. Klik `Hapus permanen`.

Hanya `super_admin` yang dapat melakukan penghapusan permanen. Admin biasa tetap dapat melihat dan memperbarui pesanan, tetapi tidak akan melihat tombol hapus.

## Dampak penghapusan

- Baris di `orders` dihapus permanen.
- Baris terkait di `order_items` terhapus otomatis karena foreign key `ON DELETE CASCADE` pada schema proyek.
- File bukti QRIS terkait di bucket privat `payment-proofs` dicoba dihapus setelah transaksi database berhasil dihapus.
- Jika penghapusan file Storage gagal, pesanan tetap terhapus dan aplikasi menampilkan peringatan agar file yatim diperiksa oleh pemilik.

Penghapusan permanen tidak dapat dibatalkan dan dapat memengaruhi laporan riwayat transaksi. Gunakan terutama untuk pesanan duplikat atau data uji.
