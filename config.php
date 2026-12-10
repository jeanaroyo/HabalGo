<?php
// Database settings. Read from .env (next to this file), then real environment
// variables, then the defaults below. Never commit .env or a real password.
$env = [];
$file = __DIR__ . '/.env';
if (is_readable($file)) {
  foreach (file($file, FILE_IGNORE_NEW_LINES | FILE_SKIP_EMPTY_LINES) as $line) {
    $line = trim($line);
    if ($line === '' || $line[0] === '#' || strpos($line, '=') === false) continue;
    [$key, $value] = array_map('trim', explode('=', $line, 2));
    $env[$key] = trim($value, "\"'");
  }
}
$get = function ($key, $default) use ($env) {
  $value = getenv($key);
  if ($value !== false && $value !== '') return $value;
  return $env[$key] ?? $default;
};

return [
  'host'   => $get('DB_HOST', 'localhost'),
  'port'   => $get('DB_PORT', '5432'),
  'dbname' => $get('DB_NAME', 'grp00_habalgodb'),
  'user'   => $get('DB_USER', 'habalgo_app_user'),
  'pass'   => $get('DB_PASS', 'HabalGo2026'),
];
