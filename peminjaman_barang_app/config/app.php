<?php
if (session_status() === PHP_SESSION_NONE) session_start();
date_default_timezone_set('Asia/Jakarta');
require_once __DIR__.'/database.php';
function e($v){return htmlspecialchars((string)$v, ENT_QUOTES, 'UTF-8');}
function rupiah($v){return 'Rp '.number_format((float)$v,0,',','.');}
function redirect($url){header('Location: '.$url);exit;}
function flash($type,$message){$_SESSION['flash']=['type'=>$type,'message'=>$message];}
function csrf_token(){if(empty($_SESSION['csrf']))$_SESSION['csrf']=bin2hex(random_bytes(32));return $_SESSION['csrf'];}
function csrf_check(){if($_SERVER['REQUEST_METHOD']==='POST' && !hash_equals($_SESSION['csrf']??'',$_POST['_csrf']??'')){http_response_code(419);exit('Sesi formulir tidak valid. Muat ulang halaman.');}}
function user(){return $_SESSION['user']??null;}
function require_login(){if(!user())redirect('../login.php');}
function require_role($roles){require_login();if(!in_array(user()['role'],(array)$roles,true)){http_response_code(403);exit('Akses ditolak.');}}
function log_activity($pdo,$id,$activity,$description){$s=$pdo->prepare('INSERT INTO log_aktivitas(id_user,aktivitas,keterangan) VALUES(?,?,?)');$s->execute([$id,$activity,$description]);}
function status_badge($s){$map=['menunggu'=>'warning','disetujui'=>'info','ditolak'=>'danger','dikembalikan'=>'success'];$c=$map[$s]??'muted';return '<span class="badge '.$c.'">'.e(ucfirst($s)).'</span>';}
