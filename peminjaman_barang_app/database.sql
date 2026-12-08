-- phpMyAdmin SQL Dump
-- version 5.2.1
-- https://www.phpmyadmin.net/
--
-- Host: 127.0.0.1
-- Generation Time: Dec 07, 2026 at 05:30 AM
-- Server version: 10.4.32-MariaDB
-- PHP Version: 8.2.12

SET SQL_MODE = "NO_AUTO_VALUE_ON_ZERO";
START TRANSACTION;
SET time_zone = "+00:00";


/*!40101 SET @OLD_CHARACTER_SET_CLIENT=@@CHARACTER_SET_CLIENT */;
/*!40101 SET @OLD_CHARACTER_SET_RESULTS=@@CHARACTER_SET_RESULTS */;
/*!40101 SET @OLD_COLLATION_CONNECTION=@@COLLATION_CONNECTION */;
/*!40101 SET NAMES utf8mb4 */;

--
-- Database: `db_peminjaman_barang`
--

DELIMITER $$
--
-- Procedures
--
CREATE DEFINER=`root`@`localhost` PROCEDURE `sp_ajukan_peminjaman` (IN `p_id_user` INT, IN `p_id_barang` INT, IN `p_jumlah` INT, IN `p_tgl_pinjam` DATE, IN `p_tgl_kembali` DATE)   BEGIN
    DECLARE v_aktif INT DEFAULT 0;
    DECLARE v_stok INT DEFAULT 0;

    IF p_jumlah <= 0 THEN
      SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Jumlah peminjaman harus lebih dari nol';
    END IF;

    IF p_tgl_kembali < p_tgl_pinjam THEN
      SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Tanggal kembali harus sama atau setelah tanggal pinjam';
    END IF;

    SELECT fn_pinjam_aktif(p_id_user) INTO v_aktif;
    IF v_aktif >= 3 THEN
      SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Maksimal 3 peminjaman aktif';
    END IF;

    SELECT stok INTO v_stok
    FROM barang WHERE id_barang = p_id_barang;

    IF v_stok < p_jumlah THEN
      SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Stok barang tidak mencukupi';
    END IF;

    INSERT INTO peminjaman
      (id_user,id_barang,jumlah,tgl_pinjam,tgl_kembali_rencana,status)
    VALUES
      (p_id_user,p_id_barang,p_jumlah,p_tgl_pinjam,p_tgl_kembali,'menunggu');

    SELECT LAST_INSERT_ID() AS id_peminjaman_baru;
END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `sp_proses_pengembalian` (IN `p_id_peminjaman` INT, IN `p_id_petugas` INT, IN `p_tgl_kembali` DATE, IN `p_kondisi` ENUM('baik','rusak ringan','rusak berat'))   BEGIN
    DECLARE v_status VARCHAR(20);
    DECLARE v_rencana DATE;
    DECLARE v_jumlah INT;
    DECLARE v_hari INT DEFAULT 0;
    DECLARE v_denda DECIMAL(10,2) DEFAULT 0;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
      ROLLBACK;
      RESIGNAL;
    END;

    START TRANSACTION;

    SELECT status,tgl_kembali_rencana,jumlah
      INTO v_status,v_rencana,v_jumlah
    FROM peminjaman
    WHERE id_peminjaman = p_id_peminjaman
    FOR UPDATE;

    IF v_status <> 'disetujui' THEN
      SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Peminjaman belum disetujui atau sudah dikembalikan';
    END IF;

    SET v_hari = GREATEST(DATEDIFF(p_tgl_kembali,v_rencana),0);
    SET v_denda = fn_hitung_denda(v_rencana,p_tgl_kembali,v_jumlah);

    INSERT INTO pengembalian
      (id_peminjaman,id_petugas,tgl_kembali,kondisi_kembali,hari_terlambat,denda)
    VALUES
      (p_id_peminjaman,p_id_petugas,p_tgl_kembali,p_kondisi,v_hari,v_denda);

    COMMIT;
    SELECT v_hari AS hari_terlambat, v_denda AS denda;
END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `sp_setujui_peminjaman` (IN `p_id_peminjaman` INT, IN `p_id_petugas` INT)   BEGIN
    DECLARE v_barang INT;
    DECLARE v_jumlah INT;
    DECLARE v_status VARCHAR(20);
    DECLARE v_stok INT;
    DECLARE v_unit_tersedia INT;
    DECLARE v_selesai INT DEFAULT 0;
    DECLARE v_id_unit INT;

    DECLARE cur_unit CURSOR FOR
      SELECT id_unit FROM unit_barang
      WHERE id_barang = v_barang AND status = 'tersedia'
      ORDER BY id_unit
      LIMIT 1000
      FOR UPDATE;
    DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_selesai = 1;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
      ROLLBACK;
      RESIGNAL;
    END;

    START TRANSACTION;

    SELECT id_barang,jumlah,status
      INTO v_barang,v_jumlah,v_status
    FROM peminjaman
    WHERE id_peminjaman = p_id_peminjaman
    FOR UPDATE;

    IF v_status <> 'menunggu' THEN
      SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Peminjaman bukan berstatus menunggu';
    END IF;

    SELECT stok INTO v_stok
    FROM barang WHERE id_barang = v_barang FOR UPDATE;

    SELECT COUNT(*) INTO v_unit_tersedia
    FROM unit_barang
    WHERE id_barang = v_barang AND status = 'tersedia'
    FOR UPDATE;

    IF v_stok < v_jumlah OR v_unit_tersedia < v_jumlah THEN
      SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Stok/unit tersedia tidak mencukupi';
    END IF;

    UPDATE barang SET stok = stok - v_jumlah
    WHERE id_barang = v_barang;

    SET v_selesai = 0;
    OPEN cur_unit;
    baca_unit: LOOP
      FETCH cur_unit INTO v_id_unit;
      IF v_selesai = 1 THEN
        LEAVE baca_unit;
      END IF;

      IF (SELECT COUNT(*) FROM detail_peminjaman
          WHERE id_peminjaman = p_id_peminjaman) < v_jumlah THEN
        INSERT INTO detail_peminjaman(id_peminjaman,id_unit)
        VALUES(p_id_peminjaman,v_id_unit);
        UPDATE unit_barang SET status = 'dipinjam'
        WHERE id_unit = v_id_unit;
      ELSE
        LEAVE baca_unit;
      END IF;
    END LOOP;
    CLOSE cur_unit;

    UPDATE peminjaman
    SET status = 'disetujui', id_petugas = p_id_petugas
    WHERE id_peminjaman = p_id_peminjaman;

    COMMIT;
    SELECT 'BERHASIL' AS hasil, p_id_peminjaman AS id_peminjaman;
END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `sp_tolak_peminjaman` (IN `p_id_peminjaman` INT, IN `p_id_petugas` INT, IN `p_catatan` VARCHAR(255))   BEGIN
    UPDATE peminjaman
    SET status = 'ditolak',
        id_petugas = p_id_petugas,
        catatan = p_catatan
    WHERE id_peminjaman = p_id_peminjaman
      AND status = 'menunggu';

    SELECT ROW_COUNT() AS jumlah_baris_diubah;
END$$

--
-- Functions
--
CREATE DEFINER=`root`@`localhost` FUNCTION `fn_hitung_denda` (`p_rencana` DATE, `p_kembali` DATE, `p_jumlah` INT) RETURNS DECIMAL(10,2) DETERMINISTIC BEGIN
    DECLARE v_hari INT DEFAULT 0;
    SET v_hari = GREATEST(DATEDIFF(p_kembali,p_rencana),0);
    RETURN v_hari * p_jumlah * 2000;
END$$

CREATE DEFINER=`root`@`localhost` FUNCTION `fn_pinjam_aktif` (`p_id_user` INT) RETURNS INT(11) READS SQL DATA BEGIN
    DECLARE v_total INT DEFAULT 0;
    SELECT COUNT(*) INTO v_total
    FROM peminjaman
    WHERE id_user = p_id_user
      AND status IN ('menunggu','disetujui');
    RETURN v_total;
END$$

DELIMITER ;

-- --------------------------------------------------------

--
-- Table structure for table `barang`
--

CREATE TABLE `barang` (
  `id_barang` int(11) NOT NULL,
  `id_kategori` int(11) NOT NULL,
  `kode_barang` varchar(20) NOT NULL,
  `nama_barang` varchar(100) NOT NULL,
  `stok` int(11) NOT NULL DEFAULT 0,
  `kondisi` enum('baik','rusak ringan','rusak berat') NOT NULL DEFAULT 'baik',
  `keterangan` varchar(255) DEFAULT NULL,
  `prefix_aset` varchar(5) DEFAULT NULL
) ;

--
-- Dumping data for table `barang`
--

INSERT INTO `barang` (`id_barang`, `id_kategori`, `kode_barang`, `nama_barang`, `stok`, `kondisi`, `keterangan`, `prefix_aset`) VALUES
(1, 1, 'BRG-001', 'Laptop Praktik', 10, 'baik', 'Laptop untuk praktik RPL', 'LPT'),
(2, 1, 'BRG-002', 'Mouse USB', 15, 'baik', 'Mouse komputer', 'MSE'),
(3, 2, 'BRG-003', 'Router MikroTik', 5, 'baik', 'Router praktik jaringan', 'RTR'),
(4, 2, 'BRG-004', 'Switch 8 Port', 6, 'baik', 'Switch jaringan', 'SWT'),
(5, 2, 'BRG-005', 'Crimping Tool', 8, 'baik', 'Tang crimping kabel UTP', 'TLS'),
(6, 3, 'BRG-006', 'Multimeter Digital', 6, 'baik', 'Multimeter praktik', 'MTR'),
(7, 3, 'BRG-007', 'Solder Set', 5, 'rusak ringan', 'Peralatan solder', 'TLS'),
(8, 4, 'BRG-008', 'Proyektor', 3, 'baik', 'Proyektor kelas/lab', 'PRJ');

--
-- Triggers `barang`
--
DELIMITER $$
CREATE TRIGGER `trg_barang_bu_cek_stok` BEFORE UPDATE ON `barang` FOR EACH ROW BEGIN
    IF NEW.stok < 0 THEN
      SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Stok barang tidak boleh negatif';
    END IF;
END
$$
DELIMITER ;

-- --------------------------------------------------------

--
-- Table structure for table `detail_peminjaman`
--

CREATE TABLE `detail_peminjaman` (
  `id_detail` int(11) NOT NULL,
  `id_peminjaman` int(11) NOT NULL,
  `id_unit` int(11) NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `detail_peminjaman`
--

INSERT INTO `detail_peminjaman` (`id_detail`, `id_peminjaman`, `id_unit`) VALUES
(1, 1, 1);

-- --------------------------------------------------------

--
-- Table structure for table `kategori`
--

CREATE TABLE `kategori` (
  `id_kategori` int(11) NOT NULL,
  `nama_kategori` varchar(50) NOT NULL,
  `deskripsi` varchar(255) DEFAULT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `kategori`
--

INSERT INTO `kategori` (`id_kategori`, `nama_kategori`, `deskripsi`) VALUES
(1, 'Komputer', 'Perangkat komputer dan periferal'),
(2, 'Jaringan', 'Perangkat jaringan komputer'),
(3, 'Elektronika', 'Peralatan praktik elektronika'),
(4, 'Presentasi', 'Perangkat presentasi');

-- --------------------------------------------------------

--
-- Table structure for table `log_aktivitas`
--

CREATE TABLE `log_aktivitas` (
  `id_log` int(11) NOT NULL,
  `id_user` int(11) DEFAULT NULL,
  `aktivitas` varchar(100) NOT NULL,
  `keterangan` text DEFAULT NULL,
  `waktu` timestamp NOT NULL DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `log_aktivitas`
--

INSERT INTO `log_aktivitas` (`id_log`, `id_user`, `aktivitas`, `keterangan`, `waktu`) VALUES
(1, 4, 'PENGAJUAN PEMINJAMAN', 'Peminjaman ID 1, barang ID 3, jumlah 1', '2026-12-07 02:50:37'),
(2, 2, 'STATUS DISETUJUI', 'Peminjaman ID 1 berubah dari menunggu menjadi disetujui', '2026-12-07 02:51:46'),
(3, 2, 'STATUS DIKEMBALIKAN', 'Peminjaman ID 1 berubah dari disetujui menjadi dikembalikan', '2026-12-07 02:53:28');

-- --------------------------------------------------------

--
-- Table structure for table `peminjaman`
--

CREATE TABLE `peminjaman` (
  `id_peminjaman` int(11) NOT NULL,
  `id_user` int(11) NOT NULL,
  `id_barang` int(11) NOT NULL,
  `id_petugas` int(11) DEFAULT NULL,
  `jumlah` int(11) NOT NULL DEFAULT 1,
  `tgl_pengajuan` datetime NOT NULL DEFAULT current_timestamp(),
  `tgl_pinjam` date NOT NULL,
  `tgl_kembali_rencana` date NOT NULL,
  `status` enum('menunggu','disetujui','ditolak','dikembalikan') NOT NULL DEFAULT 'menunggu',
  `catatan` varchar(255) DEFAULT NULL
) ;

--
-- Dumping data for table `peminjaman`
--

INSERT INTO `peminjaman` (`id_peminjaman`, `id_user`, `id_barang`, `id_petugas`, `jumlah`, `tgl_pengajuan`, `tgl_pinjam`, `tgl_kembali_rencana`, `status`, `catatan`) VALUES
(1, 4, 3, 2, 1, '2026-12-07 09:50:37', '2026-12-07', '2026-12-09', 'dikembalikan', NULL);

--
-- Triggers `peminjaman`
--
DELIMITER $$
CREATE TRIGGER `trg_peminjaman_ai_log` AFTER INSERT ON `peminjaman` FOR EACH ROW BEGIN
    INSERT INTO log_aktivitas(id_user,aktivitas,keterangan)
    VALUES(NEW.id_user,'PENGAJUAN PEMINJAMAN',
      CONCAT('Peminjaman ID ',NEW.id_peminjaman,
             ', barang ID ',NEW.id_barang,
             ', jumlah ',NEW.jumlah));
END
$$
DELIMITER ;
DELIMITER $$
CREATE TRIGGER `trg_peminjaman_au_log` AFTER UPDATE ON `peminjaman` FOR EACH ROW BEGIN
    IF OLD.status <> NEW.status THEN
      INSERT INTO log_aktivitas(id_user,aktivitas,keterangan)
      VALUES(COALESCE(NEW.id_petugas,NEW.id_user),
        CONCAT('STATUS ',UPPER(NEW.status)),
        CONCAT('Peminjaman ID ',NEW.id_peminjaman,
               ' berubah dari ',OLD.status,' menjadi ',NEW.status));
    END IF;
END
$$
DELIMITER ;

-- --------------------------------------------------------

--
-- Table structure for table `pengembalian`
--

CREATE TABLE `pengembalian` (
  `id_pengembalian` int(11) NOT NULL,
  `id_peminjaman` int(11) NOT NULL,
  `id_petugas` int(11) NOT NULL,
  `tgl_kembali` date NOT NULL,
  `kondisi_kembali` enum('baik','rusak ringan','rusak berat') NOT NULL DEFAULT 'baik',
  `hari_terlambat` int(11) NOT NULL DEFAULT 0,
  `denda` decimal(10,2) NOT NULL DEFAULT 0.00,
  `catatan` varchar(255) DEFAULT NULL
) ;

--
-- Dumping data for table `pengembalian`
--

INSERT INTO `pengembalian` (`id_pengembalian`, `id_peminjaman`, `id_petugas`, `tgl_kembali`, `kondisi_kembali`, `hari_terlambat`, `denda`, `catatan`) VALUES
(1, 1, 2, '2026-12-07', 'baik', 0, 0.00, NULL);

--
-- Triggers `pengembalian`
--
DELIMITER $$
CREATE TRIGGER `trg_pengembalian_ai` AFTER INSERT ON `pengembalian` FOR EACH ROW BEGIN
    DECLARE v_barang INT;
    DECLARE v_jumlah INT;

    SELECT id_barang,jumlah INTO v_barang,v_jumlah
    FROM peminjaman
    WHERE id_peminjaman = NEW.id_peminjaman;

    UPDATE barang
    SET stok = stok + v_jumlah
    WHERE id_barang = v_barang;

    UPDATE unit_barang ub
    JOIN detail_peminjaman dp ON dp.id_unit = ub.id_unit
    SET ub.status = 'tersedia',
        ub.kondisi = NEW.kondisi_kembali
    WHERE dp.id_peminjaman = NEW.id_peminjaman;

    UPDATE peminjaman
    SET status = 'dikembalikan'
    WHERE id_peminjaman = NEW.id_peminjaman;
END
$$
DELIMITER ;

-- --------------------------------------------------------

--
-- Table structure for table `unit_barang`
--

CREATE TABLE `unit_barang` (
  `id_unit` int(11) NOT NULL,
  `id_barang` int(11) NOT NULL,
  `kode_aset` varchar(20) NOT NULL,
  `barcode_pabrik` varchar(50) DEFAULT NULL,
  `nomor_seri` varchar(100) DEFAULT NULL,
  `tahun_perolehan` year(4) DEFAULT NULL,
  `lokasi` varchar(100) DEFAULT NULL,
  `kode_kelompok` varchar(30) DEFAULT NULL,
  `kondisi` enum('baik','rusak ringan','rusak berat') NOT NULL DEFAULT 'baik',
  `status` enum('tersedia','dipinjam','perbaikan','hilang','dihapus') NOT NULL DEFAULT 'tersedia',
  `created_at` timestamp NOT NULL DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `unit_barang`
--

INSERT INTO `unit_barang` (`id_unit`, `id_barang`, `kode_aset`, `barcode_pabrik`, `nomor_seri`, `tahun_perolehan`, `lokasi`, `kode_kelompok`, `kondisi`, `status`, `created_at`) VALUES
(1, 3, 'RTR-0001', '8806095012345', 'RTR-SN-001', '2025', 'Lab TKJ', 'TKJ-R01', 'baik', 'tersedia', '2026-12-07 02:44:10'),
(2, 3, 'RTR-0002', '8806095012345', 'RTR-SN-002', '2025', 'Lab TKJ', 'TKJ-R01', 'baik', 'tersedia', '2026-12-07 02:44:10'),
(3, 1, 'LPT-0001', '8806095012345', 'LPT-SN-001', '2025', 'Lab RPL 1', 'RPL1-M07', 'baik', 'tersedia', '2026-12-07 02:44:10'),
(4, 2, 'MSE-0001', '4901234567890', 'MSE-SN-001', '2025', 'Lab RPL 1', 'RPL1-M07', 'baik', 'tersedia', '2026-12-07 02:44:10'),
(5, 8, 'PRJ-0001', '8999999999999', 'PRJ-SN-001', '2024', 'Lab RPL 1', 'RPL1-DEPAN', 'baik', 'tersedia', '2026-12-07 02:44:10');

-- --------------------------------------------------------

--
-- Table structure for table `urutan_kode_aset`
--

CREATE TABLE `urutan_kode_aset` (
  `prefix` varchar(5) NOT NULL,
  `nomor_terakhir` int(11) NOT NULL DEFAULT 0
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `urutan_kode_aset`
--

INSERT INTO `urutan_kode_aset` (`prefix`, `nomor_terakhir`) VALUES
('KBD', 0),
('LPT', 0),
('MON', 0),
('MSE', 0),
('MTR', 0),
('PC', 0),
('PRJ', 0),
('RTR', 0),
('SWT', 0),
('TLS', 0);

-- --------------------------------------------------------

--
-- Table structure for table `users`
--

CREATE TABLE `users` (
  `id_user` int(11) NOT NULL,
  `nama_lengkap` varchar(100) NOT NULL,
  `username` varchar(50) NOT NULL,
  `password` varchar(255) NOT NULL,
  `role` enum('admin','petugas','peminjam') NOT NULL DEFAULT 'peminjam',
  `no_telp` varchar(15) DEFAULT NULL,
  `status` enum('aktif','nonaktif') NOT NULL DEFAULT 'aktif',
  `created_at` timestamp NOT NULL DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- Dumping data for table `users`
--

INSERT INTO `users` (`id_user`, `nama_lengkap`, `username`, `password`, `role`, `no_telp`, `status`, `created_at`) VALUES
(1, 'Administrator', 'admin', '240be518fabd2724ddb6f04eeb1da5967448d7e831c08c8fa822809f74c720a9', 'admin', '081200000001', 'aktif', '2026-12-07 02:44:10'),
(2, 'Budi Petugas', 'petugas1', '2dad904f71aa0dcf6ea1addaa084a5865ffe448e4d3f900668e1cc7e7b6153d7', 'petugas', '081200000002', 'aktif', '2026-12-07 02:44:10'),
(3, 'Siti Aminah', 'siswa1', 'ca82d8a67832679fdc39c9156f087e31236b833ee7371eb3d6e081aeb90016c9', 'peminjam', '081200000003', 'aktif', '2026-12-07 02:44:10'),
(4, 'Andi Pratama', 'siswa2', 'ca82d8a67832679fdc39c9156f087e31236b833ee7371eb3d6e081aeb90016c9', 'peminjam', '081200000004', 'aktif', '2026-12-07 02:44:10');

-- --------------------------------------------------------

--
-- Stand-in structure for view `v_inventaris_barang`
-- (See below for the actual view)
--
CREATE TABLE `v_inventaris_barang` (
`id_barang` int(11)
,`kode_barang` varchar(20)
,`nama_barang` varchar(100)
,`nama_kategori` varchar(50)
,`kondisi` enum('baik','rusak ringan','rusak berat')
,`stok_tersedia` int(11)
,`sedang_dipinjam` decimal(32,0)
,`total_aset` decimal(33,0)
);

-- --------------------------------------------------------

--
-- Stand-in structure for view `v_inventaris_unit`
-- (See below for the actual view)
--
CREATE TABLE `v_inventaris_unit` (
`id_unit` int(11)
,`kode_aset` varchar(20)
,`barcode_pabrik` varchar(50)
,`nomor_seri` varchar(100)
,`kode_barang` varchar(20)
,`nama_barang` varchar(100)
,`nama_kategori` varchar(50)
,`tahun_perolehan` year(4)
,`lokasi` varchar(100)
,`kode_kelompok` varchar(30)
,`kondisi` enum('baik','rusak ringan','rusak berat')
,`status` enum('tersedia','dipinjam','perbaikan','hilang','dihapus')
);

-- --------------------------------------------------------

--
-- Stand-in structure for view `v_laporan_peminjaman`
-- (See below for the actual view)
--
CREATE TABLE `v_laporan_peminjaman` (
`id_peminjaman` int(11)
,`peminjam` varchar(100)
,`nama_barang` varchar(100)
,`nama_kategori` varchar(50)
,`jumlah` int(11)
,`tgl_pinjam` date
,`tgl_kembali_rencana` date
,`tgl_kembali` date
,`denda` decimal(10,2)
,`status` enum('menunggu','disetujui','ditolak','dikembalikan')
);

-- --------------------------------------------------------

--
-- Structure for view `v_inventaris_barang`
--
DROP TABLE IF EXISTS `v_inventaris_barang`;

CREATE ALGORITHM=UNDEFINED DEFINER=`root`@`localhost` SQL SECURITY DEFINER VIEW `v_inventaris_barang`  AS SELECT `b`.`id_barang` AS `id_barang`, `b`.`kode_barang` AS `kode_barang`, `b`.`nama_barang` AS `nama_barang`, `k`.`nama_kategori` AS `nama_kategori`, `b`.`kondisi` AS `kondisi`, `b`.`stok` AS `stok_tersedia`, coalesce(`x`.`sedang_dipinjam`,0) AS `sedang_dipinjam`, `b`.`stok`+ coalesce(`x`.`sedang_dipinjam`,0) AS `total_aset` FROM ((`barang` `b` join `kategori` `k` on(`k`.`id_kategori` = `b`.`id_kategori`)) left join (select `peminjaman`.`id_barang` AS `id_barang`,sum(`peminjaman`.`jumlah`) AS `sedang_dipinjam` from `peminjaman` where `peminjaman`.`status` = 'disetujui' group by `peminjaman`.`id_barang`) `x` on(`x`.`id_barang` = `b`.`id_barang`)) ;

-- --------------------------------------------------------

--
-- Structure for view `v_inventaris_unit`
--
DROP TABLE IF EXISTS `v_inventaris_unit`;

CREATE ALGORITHM=UNDEFINED DEFINER=`root`@`localhost` SQL SECURITY DEFINER VIEW `v_inventaris_unit`  AS SELECT `ub`.`id_unit` AS `id_unit`, `ub`.`kode_aset` AS `kode_aset`, `ub`.`barcode_pabrik` AS `barcode_pabrik`, `ub`.`nomor_seri` AS `nomor_seri`, `b`.`kode_barang` AS `kode_barang`, `b`.`nama_barang` AS `nama_barang`, `k`.`nama_kategori` AS `nama_kategori`, `ub`.`tahun_perolehan` AS `tahun_perolehan`, `ub`.`lokasi` AS `lokasi`, `ub`.`kode_kelompok` AS `kode_kelompok`, `ub`.`kondisi` AS `kondisi`, `ub`.`status` AS `status` FROM ((`unit_barang` `ub` join `barang` `b` on(`ub`.`id_barang` = `b`.`id_barang`)) join `kategori` `k` on(`b`.`id_kategori` = `k`.`id_kategori`)) ;

-- --------------------------------------------------------

--
-- Structure for view `v_laporan_peminjaman`
--
DROP TABLE IF EXISTS `v_laporan_peminjaman`;

CREATE ALGORITHM=UNDEFINED DEFINER=`root`@`localhost` SQL SECURITY DEFINER VIEW `v_laporan_peminjaman`  AS SELECT `p`.`id_peminjaman` AS `id_peminjaman`, `u`.`nama_lengkap` AS `peminjam`, `b`.`nama_barang` AS `nama_barang`, `k`.`nama_kategori` AS `nama_kategori`, `p`.`jumlah` AS `jumlah`, `p`.`tgl_pinjam` AS `tgl_pinjam`, `p`.`tgl_kembali_rencana` AS `tgl_kembali_rencana`, `pg`.`tgl_kembali` AS `tgl_kembali`, coalesce(`pg`.`denda`,0) AS `denda`, `p`.`status` AS `status` FROM ((((`peminjaman` `p` join `users` `u` on(`u`.`id_user` = `p`.`id_user`)) join `barang` `b` on(`b`.`id_barang` = `p`.`id_barang`)) join `kategori` `k` on(`k`.`id_kategori` = `b`.`id_kategori`)) left join `pengembalian` `pg` on(`pg`.`id_peminjaman` = `p`.`id_peminjaman`)) ;

--
-- Indexes for dumped tables
--

--
-- Indexes for table `barang`
--
ALTER TABLE `barang`
  ADD PRIMARY KEY (`id_barang`),
  ADD UNIQUE KEY `kode_barang` (`kode_barang`),
  ADD KEY `fk_barang_kategori` (`id_kategori`),
  ADD KEY `idx_barang_nama` (`nama_barang`);

--
-- Indexes for table `detail_peminjaman`
--
ALTER TABLE `detail_peminjaman`
  ADD PRIMARY KEY (`id_detail`),
  ADD KEY `idx_detail_unit` (`id_unit`),
  ADD KEY `idx_detail_peminjaman` (`id_peminjaman`);

--
-- Indexes for table `kategori`
--
ALTER TABLE `kategori`
  ADD PRIMARY KEY (`id_kategori`),
  ADD UNIQUE KEY `nama_kategori` (`nama_kategori`);

--
-- Indexes for table `log_aktivitas`
--
ALTER TABLE `log_aktivitas`
  ADD PRIMARY KEY (`id_log`),
  ADD KEY `fk_log_user` (`id_user`),
  ADD KEY `idx_log_waktu` (`waktu`);

--
-- Indexes for table `peminjaman`
--
ALTER TABLE `peminjaman`
  ADD PRIMARY KEY (`id_peminjaman`),
  ADD KEY `fk_peminjaman_user` (`id_user`),
  ADD KEY `fk_peminjaman_barang` (`id_barang`),
  ADD KEY `fk_peminjaman_petugas` (`id_petugas`),
  ADD KEY `idx_peminjaman_status` (`status`),
  ADD KEY `idx_peminjaman_tanggal` (`tgl_pinjam`);

--
-- Indexes for table `pengembalian`
--
ALTER TABLE `pengembalian`
  ADD PRIMARY KEY (`id_pengembalian`),
  ADD UNIQUE KEY `id_peminjaman` (`id_peminjaman`),
  ADD KEY `fk_pengembalian_petugas` (`id_petugas`);

--
-- Indexes for table `unit_barang`
--
ALTER TABLE `unit_barang`
  ADD PRIMARY KEY (`id_unit`),
  ADD UNIQUE KEY `kode_aset` (`kode_aset`),
  ADD KEY `idx_unit_status` (`status`),
  ADD KEY `idx_unit_lokasi` (`lokasi`),
  ADD KEY `idx_unit_barang` (`id_barang`),
  ADD KEY `idx_unit_nomor_seri` (`nomor_seri`);

--
-- Indexes for table `urutan_kode_aset`
--
ALTER TABLE `urutan_kode_aset`
  ADD PRIMARY KEY (`prefix`);

--
-- Indexes for table `users`
--
ALTER TABLE `users`
  ADD PRIMARY KEY (`id_user`),
  ADD UNIQUE KEY `username` (`username`);

--
-- AUTO_INCREMENT for dumped tables
--

--
-- AUTO_INCREMENT for table `barang`
--
ALTER TABLE `barang`
  MODIFY `id_barang` int(11) NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `detail_peminjaman`
--
ALTER TABLE `detail_peminjaman`
  MODIFY `id_detail` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=2;

--
-- AUTO_INCREMENT for table `kategori`
--
ALTER TABLE `kategori`
  MODIFY `id_kategori` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=5;

--
-- AUTO_INCREMENT for table `log_aktivitas`
--
ALTER TABLE `log_aktivitas`
  MODIFY `id_log` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=4;

--
-- AUTO_INCREMENT for table `peminjaman`
--
ALTER TABLE `peminjaman`
  MODIFY `id_peminjaman` int(11) NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `pengembalian`
--
ALTER TABLE `pengembalian`
  MODIFY `id_pengembalian` int(11) NOT NULL AUTO_INCREMENT;

--
-- AUTO_INCREMENT for table `unit_barang`
--
ALTER TABLE `unit_barang`
  MODIFY `id_unit` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=6;

--
-- AUTO_INCREMENT for table `users`
--
ALTER TABLE `users`
  MODIFY `id_user` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=5;

--
-- Constraints for dumped tables
--

--
-- Constraints for table `barang`
--
ALTER TABLE `barang`
  ADD CONSTRAINT `fk_barang_kategori` FOREIGN KEY (`id_kategori`) REFERENCES `kategori` (`id_kategori`) ON UPDATE CASCADE;

--
-- Constraints for table `detail_peminjaman`
--
ALTER TABLE `detail_peminjaman`
  ADD CONSTRAINT `fk_detail_peminjaman` FOREIGN KEY (`id_peminjaman`) REFERENCES `peminjaman` (`id_peminjaman`) ON UPDATE CASCADE,
  ADD CONSTRAINT `fk_detail_unit` FOREIGN KEY (`id_unit`) REFERENCES `unit_barang` (`id_unit`) ON UPDATE CASCADE;

--
-- Constraints for table `log_aktivitas`
--
ALTER TABLE `log_aktivitas`
  ADD CONSTRAINT `fk_log_user` FOREIGN KEY (`id_user`) REFERENCES `users` (`id_user`) ON DELETE SET NULL ON UPDATE CASCADE;

--
-- Constraints for table `peminjaman`
--
ALTER TABLE `peminjaman`
  ADD CONSTRAINT `fk_peminjaman_barang` FOREIGN KEY (`id_barang`) REFERENCES `barang` (`id_barang`) ON UPDATE CASCADE,
  ADD CONSTRAINT `fk_peminjaman_petugas` FOREIGN KEY (`id_petugas`) REFERENCES `users` (`id_user`) ON DELETE SET NULL ON UPDATE CASCADE,
  ADD CONSTRAINT `fk_peminjaman_user` FOREIGN KEY (`id_user`) REFERENCES `users` (`id_user`) ON UPDATE CASCADE;

--
-- Constraints for table `pengembalian`
--
ALTER TABLE `pengembalian`
  ADD CONSTRAINT `fk_pengembalian_peminjaman` FOREIGN KEY (`id_peminjaman`) REFERENCES `peminjaman` (`id_peminjaman`) ON UPDATE CASCADE,
  ADD CONSTRAINT `fk_pengembalian_petugas` FOREIGN KEY (`id_petugas`) REFERENCES `users` (`id_user`) ON UPDATE CASCADE;

--
-- Constraints for table `unit_barang`
--
ALTER TABLE `unit_barang`
  ADD CONSTRAINT `fk_unit_barang_barang` FOREIGN KEY (`id_barang`) REFERENCES `barang` (`id_barang`) ON UPDATE CASCADE;
COMMIT;

/*!40101 SET CHARACTER_SET_CLIENT=@OLD_CHARACTER_SET_CLIENT */;
/*!40101 SET CHARACTER_SET_RESULTS=@OLD_CHARACTER_SET_RESULTS */;
/*!40101 SET COLLATION_CONNECTION=@OLD_COLLATION_CONNECTION */;
