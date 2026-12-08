<?php
require '../config/app.php';
require_role(['admin', 'petugas']);
$pageTitle = 'Data Barang';

$createUnits = static function ($idBarang, $prefix, $jumlah, $kondisi) use ($pdo) {
    if ($jumlah < 1) {
        return;
    }

    $pdo->prepare('INSERT IGNORE INTO urutan_kode_aset(prefix,nomor_terakhir) VALUES(?,0)')->execute([$prefix]);
    $sequence = $pdo->prepare('SELECT nomor_terakhir FROM urutan_kode_aset WHERE prefix=? FOR UPDATE');
    $sequence->execute([$prefix]);
    $last = (int) $sequence->fetchColumn();

    $maxCode = $pdo->prepare("SELECT COALESCE(MAX(CAST(SUBSTRING_INDEX(kode_aset,'-',-1) AS UNSIGNED)),0) FROM unit_barang WHERE kode_aset LIKE ?");
    $maxCode->execute([$prefix.'-%']);
    $number = max($last, (int) $maxCode->fetchColumn());

    $insert = $pdo->prepare("INSERT INTO unit_barang(id_barang,kode_aset,kondisi,status) VALUES(?,?,?,'tersedia')");
    for ($i = 0; $i < $jumlah; $i++) {
        $number++;
        $kodeAset = $prefix.'-'.str_pad((string) $number, 4, '0', STR_PAD_LEFT);
        $insert->execute([$idBarang, $kodeAset, $kondisi]);
    }

    $update = $pdo->prepare('UPDATE urutan_kode_aset SET nomor_terakhir=? WHERE prefix=?');
    $update->execute([$number, $prefix]);
};

if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    csrf_check();
    try {
        if (isset($_POST['delete'])) {
            $s = $pdo->prepare('DELETE FROM barang WHERE id_barang=?');
            $s->execute([$_POST['id']]);
            flash('success', 'Barang berhasil dihapus.');
        } elseif (isset($_POST['generate_units'])) {
            $pdo->beginTransaction();
            $s = $pdo->prepare('SELECT stok,prefix_aset,kondisi FROM barang WHERE id_barang=? FOR UPDATE');
            $s->execute([$_POST['id']]);
            $barang = $s->fetch();
            if (!$barang) {
                throw new Exception('Barang tidak ditemukan.');
            }

            $s = $pdo->prepare("SELECT COUNT(*) FROM unit_barang WHERE id_barang=? AND status='tersedia'");
            $s->execute([$_POST['id']]);
            $kurang = max(0, (int) $barang['stok'] - (int) $s->fetchColumn());
            $createUnits((int) $_POST['id'], $barang['prefix_aset'] ?: 'AST', $kurang, $barang['kondisi']);
            $pdo->commit();
            flash('success', $kurang ? $kurang.' kode unit berhasil dibuat.' : 'Jumlah barcode unit sudah sesuai dengan stok tersedia.');
        } else {
            $id = $_POST['id'] ?? '';
            if ($id) {
                $pdo->beginTransaction();
                $s = $pdo->prepare('SELECT stok,prefix_aset FROM barang WHERE id_barang=? FOR UPDATE');
                $s->execute([$id]);
                $barangLama = $s->fetch();
                if (!$barangLama) {
                    throw new Exception('Barang tidak ditemukan.');
                }

                $stokBaru = (int) $_POST['stok'];
                $prefix = $barangLama['prefix_aset'] ?: 'AST';
                $s = $pdo->prepare('UPDATE barang SET id_kategori=?,nama_barang=?,stok=?,kondisi=?,keterangan=?,prefix_aset=? WHERE id_barang=?');
                $s->execute([
                    (int) $_POST['kategori'],
                    trim($_POST['nama']),
                    $stokBaru,
                    $_POST['kondisi'],
                    trim($_POST['ket']),
                    $prefix,
                    $id,
                ]);

                $s = $pdo->prepare("SELECT id_unit FROM unit_barang WHERE id_barang=? AND status='tersedia' ORDER BY id_unit DESC FOR UPDATE");
                $s->execute([$id]);
                $availableUnits = $s->fetchAll(PDO::FETCH_COLUMN);
                $selisih = $stokBaru - count($availableUnits);
                if ($selisih > 0) {
                    $createUnits((int) $id, $prefix, $selisih, $_POST['kondisi']);
                } elseif ($selisih < 0) {
                    $retire = $pdo->prepare("UPDATE unit_barang SET status='dihapus' WHERE id_unit=? AND status='tersedia'");
                    foreach (array_slice($availableUnits, 0, abs($selisih)) as $idUnit) {
                        $retire->execute([$idUnit]);
                    }
                }
                $pdo->commit();
            } else {
                $pdo->beginTransaction();
                $pdo->prepare("INSERT IGNORE INTO urutan_kode_aset(prefix,nomor_terakhir) VALUES('BRG',0)")->execute();
                $sequence = $pdo->prepare('SELECT nomor_terakhir FROM urutan_kode_aset WHERE prefix=? FOR UPDATE');
                $sequence->execute(['BRG']);
                $lastSequence = (int) $sequence->fetchColumn();

                $maxCode = $pdo->query("SELECT COALESCE(MAX(CAST(SUBSTRING_INDEX(kode_barang,'-',-1) AS UNSIGNED)),0) FROM barang WHERE kode_barang REGEXP '^BRG-[0-9]+$'");
                $nextNumber = max($lastSequence, (int) $maxCode->fetchColumn()) + 1;
                $kode = 'BRG-'.str_pad((string) $nextNumber, 3, '0', STR_PAD_LEFT);

                $stok = (int) $_POST['stok'];
                $s = $pdo->prepare('INSERT INTO barang(id_kategori,kode_barang,nama_barang,stok,kondisi,keterangan,prefix_aset) VALUES(?,?,?,?,?,?,?)');
                $s->execute([
                    (int) $_POST['kategori'],
                    $kode,
                    trim($_POST['nama']),
                    $stok,
                    $_POST['kondisi'],
                    trim($_POST['ket']),
                    'AST',
                ]);
                $s = $pdo->prepare('UPDATE urutan_kode_aset SET nomor_terakhir=? WHERE prefix=?');
                $s->execute([$nextNumber, 'BRG']);
                $createUnits((int) $pdo->lastInsertId(), 'AST', $stok, $_POST['kondisi']);
                $pdo->commit();
            }
            flash('success', 'Data barang dan barcode unit berhasil disimpan.');
        }
    } catch (Throwable $e) {
        if ($pdo->inTransaction()) {
            $pdo->rollBack();
        }
        flash('danger', 'Gagal menyimpan: '.$e->getMessage());
    }
    redirect('barang.php');
}

$edit = null;
if (isset($_GET['edit'])) {
    $s = $pdo->prepare('SELECT * FROM barang WHERE id_barang=?');
    $s->execute([$_GET['edit']]);
    $edit = $s->fetch();
}
$cats = $pdo->query('SELECT * FROM kategori ORDER BY nama_kategori')->fetchAll();
$rows = $pdo->query('SELECT b.*,k.nama_kategori FROM barang b JOIN kategori k ON k.id_kategori=b.id_kategori ORDER BY b.id_barang DESC')->fetchAll();
$unitCounts = [];
$availableCounts = [];
foreach ($pdo->query("SELECT id_barang,COUNT(*) AS jumlah,SUM(status='tersedia') AS tersedia FROM unit_barang WHERE status<>'dihapus' GROUP BY id_barang")->fetchAll() as $unitCount) {
    $unitCounts[$unitCount['id_barang']] = (int) $unitCount['jumlah'];
    $availableCounts[$unitCount['id_barang']] = (int) $unitCount['tersedia'];
}
$unitRows = $pdo->query("SELECT id_unit,id_barang,kode_aset FROM unit_barang WHERE status<>'dihapus' ORDER BY id_barang,id_unit")->fetchAll();
require '../includes/header.php';
?>
<div class="section-head">
    <div><h1>Data Barang</h1><p>Kelola daftar inventaris dan ketersediaan barang.</p></div>
    <button class="btn light" type="button" data-print-all-barcode>Cetak Semua Label</button>
</div>
<div class="two-col">
    <div class="panel form-panel">
        <h2><?=$edit ? 'Edit Barang' : 'Tambah Barang'?></h2>
        <form method="post">
            <input type="hidden" name="_csrf" value="<?=csrf_token()?>">
            <input type="hidden" name="id" value="<?=e($edit['id_barang'] ?? '')?>">
            <label>Kategori</label>
            <select class="field" name="kategori" required>
                <option value="">Pilih kategori</option>
                <?php foreach ($cats as $c): ?>
                    <option value="<?=$c['id_kategori']?>" <?=($edit['id_kategori'] ?? '') == $c['id_kategori'] ? 'selected' : ''?>><?=e($c['nama_kategori'])?></option>
                <?php endforeach; ?>
            </select>
            <label>Kode Barang</label>
            <input class="field" name="kode" maxlength="20" readonly placeholder="Dibuat otomatis saat disimpan" value="<?=e($edit['kode_barang'] ?? '')?>">
            <p class="form-hint">Kode barang dibuat otomatis. Untuk stok 3, sistem membuat 3 kode barcode unit yang berbeda.</p>
            <label>Nama Barang</label>
            <input class="field" name="nama" required value="<?=e($edit['nama_barang'] ?? '')?>">
            <label>Stok</label>
            <input class="field" type="number" min="0" name="stok" required value="<?=e($edit['stok'] ?? 0)?>">
            <label>Kondisi</label>
            <select class="field" name="kondisi">
                <option>baik</option>
                <option <?=($edit['kondisi'] ?? '') === 'rusak ringan' ? 'selected' : ''?>>rusak ringan</option>
                <option <?=($edit['kondisi'] ?? '') === 'rusak berat' ? 'selected' : ''?>>rusak berat</option>
            </select>
            <label>Keterangan</label>
            <textarea class="field" name="ket" rows="3"><?=e($edit['keterangan'] ?? '')?></textarea>
            <button class="btn primary full">Simpan Barang</button>
            <?php if ($edit): ?><a class="btn light full" href="barang.php">Batal edit</a><?php endif; ?>
        </form>
    </div>
    <div class="panel table-panel">
        <div class="panel-head">
            <div><h2>Daftar Inventaris</h2><p><?=count($rows)?> jenis barang</p></div>
            <input class="field search" data-search="#barang-table" placeholder="Cari barang...">
        </div>
        <div class="table-scroll">
            <table id="barang-table">
                <thead><tr><th>Kode</th><th>Nama Barang</th><th>Kategori</th><th>Stok</th><th>Kondisi</th><th>Barcode Unit</th><th>Aksi</th></tr></thead>
                <tbody>
                    <?php foreach ($rows as $b): ?>
                        <tr>
                            <td><?=e($b['kode_barang'])?></td>
                            <td><b><?=e($b['nama_barang'])?></b></td>
                            <td><?=e($b['nama_kategori'])?></td>
                            <td><?=$b['stok']?></td>
                            <td><?=e($b['kondisi'])?></td>
                            <td>
                                <?=($unitCounts[$b['id_barang']] ?? 0)?> label
                                <span class="table-sub">tersedia <?=($availableCounts[$b['id_barang']] ?? 0)?> / stok <?=$b['stok']?></span>
                            </td>
                            <td class="actions">
                                <button class="link" type="button" data-print-barcode="<?=$b['id_barang']?>" <?=empty($unitCounts[$b['id_barang']]) ? 'disabled' : ''?>>Cetak <?=($unitCounts[$b['id_barang']] ?? 0)?> Label</button>
                                <?php $missingUnits = max(0, (int) $b['stok'] - ($availableCounts[$b['id_barang']] ?? 0)); ?>
                                <?php if ($missingUnits > 0): ?>
                                    <form method="post">
                                        <input type="hidden" name="_csrf" value="<?=csrf_token()?>">
                                        <input type="hidden" name="id" value="<?=$b['id_barang']?>">
                                        <button class="link" name="generate_units">Buat <?=$missingUnits?> Kode</button>
                                    </form>
                                <?php endif; ?>
                                <a href="?edit=<?=$b['id_barang']?>">Edit</a>
                                <form method="post" onsubmit="return confirm('Hapus barang ini?')">
                                    <input type="hidden" name="_csrf" value="<?=csrf_token()?>">
                                    <input type="hidden" name="id" value="<?=$b['id_barang']?>">
                                    <button name="delete" class="link danger-text">Hapus</button>
                                </form>
                            </td>
                        </tr>
                    <?php endforeach; ?>
                </tbody>
            </table>
        </div>
    </div>
</div>
<div class="barcode-print-area" aria-hidden="true">
    <?php foreach ($unitRows as $u): ?>
        <article class="barcode-label" data-label-id="<?=$u['id_unit']?>" data-product-id="<?=$u['id_barang']?>">
            <svg class="barcode barcode-print" data-barcode="<?=e($u['kode_aset'])?>" role="img" aria-label="Barcode <?=e($u['kode_aset'])?>"></svg>
            <span><?=e($u['kode_aset'])?></span>
        </article>
    <?php endforeach; ?>
</div>
<?php require '../includes/footer.php'; ?>
