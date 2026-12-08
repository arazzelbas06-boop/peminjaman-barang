<?php
$host = '127.0.0.1'; $dbname = 'db_peminjaman_barang'; $username = 'root'; $password = '';
try { $pdo = new PDO("mysql:host=$host;dbname=$dbname;charset=utf8mb4", $username, $password, [PDO::ATTR_ERRMODE=>PDO::ERRMODE_EXCEPTION, PDO::ATTR_DEFAULT_FETCH_MODE=>PDO::FETCH_ASSOC, PDO::ATTR_EMULATE_PREPARES=>false]); }
catch(PDOException $e) { http_response_code(500); exit('Koneksi database gagal. Pastikan database db_peminjaman_barang sudah diimpor dan konfigurasi config/database.php benar. Detail: '.htmlspecialchars($e->getMessage())); }
