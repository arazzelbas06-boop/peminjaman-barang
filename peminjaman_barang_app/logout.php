<?php require 'config/app.php';if(user())log_activity($pdo,user()['id_user'],'LOGOUT','Pengguna keluar dari sistem');$_SESSION=[];session_destroy();header('Location: login.php');exit;
