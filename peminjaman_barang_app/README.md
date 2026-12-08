# InventarisKu — Sistem Informasi Peminjaman Barang

Aplikasi PHP Native + MySQL/MariaDB berdasarkan database `db_peminjaman_barang`.

## Instalasi XAMPP
1. Ekstrak folder `peminjaman_barang_app` ke `C:\xampp\htdocs\`.
2. Jalankan Apache dan MySQL dari XAMPP.
3. Buka `http://localhost/phpmyadmin`.
4. Buat database bernama `db_peminjaman_barang` (jika belum ada).
5. Pilih database tersebut lalu Import file `database.sql` yang ada di folder aplikasi.
6. Periksa `config/database.php`. Default XAMPP: host `127.0.0.1`, user `root`, password kosong.
7. Buka `http://localhost/peminjaman_barang_app/`.

## Akun awal
Semua akun berikut berasal dari data seed database. Password lama berupa SHA-256; aplikasi akan memverifikasi lalu mengubah hash menjadi `password_hash()` setelah login berhasil.

| Role | Username | Password |
|---|---|---|
| Admin | admin | admin123 |
| Petugas | petugas1 | petugas123 |
| Peminjam | siswa1 | siswa123 |
| Peminjam | siswa2 | siswa123 |

## Modul
- Dashboard sesuai role.
- Barang, kategori, dan label barcode Code 39 unik untuk setiap unit fisik, dapat dicetak satuan atau sekaligus.
- Unit aset dengan pembuatan kode aset otomatis dari prefix barang.
- Pengajuan peminjaman melalui `sp_ajukan_peminjaman`.
- Persetujuan/penolakan melalui stored procedure database.
- Pengembalian melalui `sp_proses_pengembalian`; trigger database mengembalikan stok dan unit.
- Pengguna, laporan, log aktivitas, cetak laporan.

## Catatan database penting
Prosedur `sp_setujui_peminjaman` pada database memerlukan jumlah baris `unit_barang` berstatus `tersedia` yang mencukupi. Data seed saat ini hanya memasukkan beberapa unit, sedangkan angka stok pada tabel `barang` lebih banyak. Jika pengajuan ditolak oleh pesan `Stok/unit tersedia tidak mencukupi`, buka menu **Unit & Kode Aset** sebagai admin/petugas dan tambahkan unit-unit aset yang belum tercatat. Jumlah unit tersedia harus mencukupi jumlah barang yang akan disetujui.

Tarif denda yang digunakan mengikuti function database `fn_hitung_denda`: Rp2.000 per hari keterlambatan per unit.

Saat barang baru disimpan, sistem membuat satu kode aset/barcode unik untuk setiap unit stok. Contohnya, stok 3 menghasilkan 3 barcode unit yang berbeda. Perubahan stok pada formulir barang juga menyesuaikan jumlah unit tersedia. Untuk barang lama yang belum memiliki unit sebanyak stok tersedia, gunakan tombol **Buat kode** di daftar barang. Barcode label memakai kode aset unit, bukan kode jenis barang, sehingga tiap barang fisik dapat dikenali sendiri.

Label cetak berukuran ringkas 50 × 30 mm dan hanya memuat barcode serta kode unit.

## Keamanan dan pengembangan
- Query aplikasi menggunakan PDO prepared statements.
- Form POST memakai token CSRF.
- Password akun baru disimpan menggunakan `password_hash()`.
- Untuk penggunaan nyata, tambahkan HTTPS, backup berkala, pembatasan percobaan login, serta audit penghapusan data.
