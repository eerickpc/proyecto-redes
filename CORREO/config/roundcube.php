<?php
$config['product_name'] = 'Webmail Proyecto Redes';
$config['imap_conn_options'] = [
  'ssl' => ['verify_peer' => false, 'verify_peer_name' => false, 'allow_self_signed' => true],
];
$config['smtp_conn_options'] = [
  'ssl' => ['verify_peer' => false, 'verify_peer_name' => false, 'allow_self_signed' => true],
];

$config['smtp_user'] = '%u';
$config['smtp_pass'] = '%p';

$config['drafts_mbox'] = 'Drafts';
$config['junk_mbox']   = 'Junk';
$config['sent_mbox']   = 'Sent';
$config['trash_mbox']  = 'Trash';
$config['create_default_folders'] = true;
