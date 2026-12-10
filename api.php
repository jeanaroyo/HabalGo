<?php
// HabalGo API: JSON CRUD over the PostgreSQL schema "habalgo". All queries are prepared statements.
header('Content-Type: application/json; charset=utf-8');
$c = require __DIR__ . '/config.php';
function out($d, $code = 200) { http_response_code($code); echo json_encode($d); exit; }

try {
  $db = new PDO("pgsql:host={$c['host']};port={$c['port']};dbname={$c['dbname']}", $c['user'], $c['pass'],
    [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION, PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC]);
  $db->exec('SET search_path TO habalgo');
} catch (PDOException $e) { out(['error' => 'Database connection failed: ' . $e->getMessage()], 500); }

function q($sql, $p = []) { global $db; $s = $db->prepare($sql); $s->execute($p); return $s; }
function rows($sql, $p = []) { return q($sql, $p)->fetchAll(); }
function fail($msg) { global $db; if ($db->inTransaction()) $db->rollBack(); out(['error' => $msg], 400); }

function validPhone($phone) {
  $phone = preg_replace('/[\s().-]/', '', trim((string)$phone));
  $phone = preg_replace('/^00/', '+', $phone);
  if (preg_match('/^\+?63(9\d{9})$/', $phone, $matches)) {
    $phone = '0' . $matches[1];
  }
  if (preg_match('/^9\d{9}$/', $phone)) {
    $phone = '0' . $phone;
  }
  // Philippine mobile number: exactly 11 digits starting with 09 (ck_*_phone_format in the database).
  if (!preg_match('/^09\d{9}$/', $phone)) {
    fail('Phone number must be 11 digits starting with 09 (e.g. 09171234567).');
  }
  return $phone;
}

function validEmail($email) {
  $email = trim((string)$email);
  if (strlen($email) > 254 || !filter_var($email, FILTER_VALIDATE_EMAIL)) {
    fail('Enter a valid email address containing an @ symbol and a valid domain.');
  }
  $domain = substr(strrchr($email, '@'), 1);
  if (!preg_match('/^(?=.{1,253}$)(?:[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?\.)+[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?$/', $domain)) {
    fail('Enter an email address with a valid domain (e.g., example.com).');
  }
  return $email;
}

// Plate: exactly 3 capital letters and 3 digits, any order. "534 sds" and "534-SDS" are stored as "534SDS".
function validPlate($plate) {
  $p = strtoupper(preg_replace('/[^A-Za-z0-9]/', '', (string)$plate));
  if (!preg_match('/^[A-Z0-9]{6}$/', $p) || preg_match_all('/[A-Z]/', $p) !== 3) {
    fail('Plate number must have exactly 3 letters and 3 numbers, in any order (e.g. ABC123 or 534SDS).');
  }
  return $p;
}

function loc($a, $city) {
  $a = trim($a); $city = trim($city);
  $r = q('SELECT location_id FROM location WHERE lower(address)=lower(?) AND lower(city)=lower(?) LIMIT 1', [$a, $city])->fetchColumn();
  return $r ?: q('INSERT INTO location(address,city) VALUES(?,?) RETURNING location_id', [$a, $city])->fetchColumn();
}

function findOrCreateCustomer($name, $phone, $email) {
  $name = trim($name);
  $r = q('SELECT customer_id FROM customer WHERE lower(name)=lower(?) LIMIT 1', [$name])->fetchColumn();
  if ($r) {
    if (trim((string)$phone) !== '') validPhone($phone);
    if (trim((string)$email) !== '') validEmail($email);
    return $r;
  }
  if (trim((string)$phone) === '' || trim((string)$email) === '') {
    fail('Phone and email are required when creating a new customer.');
  }
  return q('INSERT INTO customer(name,phone,email) VALUES(?,?,?) RETURNING customer_id', [$name, validPhone($phone), validEmail($email)])->fetchColumn();
}

function assign($vid, $did) {
  q('UPDATE driver_vehicle SET assigned_to=now() WHERE vehicle_id=? AND assigned_to IS NULL AND driver_id IS DISTINCT FROM ?::int', [$vid, $did]);
  if ($did) q('INSERT INTO driver_vehicle(driver_id,vehicle_id,assigned_from) VALUES(?,?,now())
    ON CONFLICT (driver_id,vehicle_id) DO UPDATE SET assigned_from=now(), assigned_to=NULL WHERE driver_vehicle.assigned_to IS NOT NULL', [$did, $vid]);
}

function save($tbl, $pk, $cols, $in, $id) {
  $set = []; $p = [];
  foreach ($cols as $c) if (array_key_exists($c, $in)) { $set[] = $c; $p[] = ($in[$c] === '' ? null : $in[$c]); }
  if ($id) { $p[] = $id; q("UPDATE $tbl SET " . implode(',', array_map(fn($c) => "$c=?", $set)) . " WHERE $pk=?", $p); return $id; }
  return q("INSERT INTO $tbl (" . implode(',', $set) . ') VALUES (' . implode(',', array_fill(0, count($set), '?')) . ") RETURNING $pk", $p)->fetchColumn();
}

$E = [
  'customers' => ['customer', 'customer_id', ['name', 'phone', 'email']],
  'vehicles'  => ['vehicle', 'vehicle_id', ['plate_no', 'vehicle_type', 'model']],
  'bookings'  => ['booking', 'booking_id', ['customer_id', 'driver_id', 'booking_status']],
  'payments'  => ['payment', 'payment_id', ['booking_id', 'amount', 'method', 'status']],
  'ratings'   => ['rating_feedback', 'rating_id', ['booking_id', 'rating', 'feedback']],
];

$BK = "SELECT b.booking_id AS id,b.customer_id,c.name AS customer,lp.address AS pickup,lp.city AS pickup_city,ld.address AS dropoff,ld.city AS dropoff_city,b.driver_id,d.name AS driver,b.booking_status,to_char(b.booking_date,'Mon DD') AS date
  ,c.name AS customer_name,c.phone AS customer_phone,c.email AS customer_email
  FROM booking b JOIN customer c ON c.customer_id=b.customer_id JOIN location lp ON lp.location_id=b.pickup_location_id
  JOIN location ld ON ld.location_id=b.dropoff_location_id LEFT JOIN driver d ON d.driver_id=b.driver_id ORDER BY b.booking_id DESC";

$L = [
  'customers' => 'SELECT c.customer_id AS id, c.name, c.phone, c.email, COUNT(b.booking_id)::int AS bookings
                  FROM customer c
                  JOIN booking b ON b.customer_id = c.customer_id
                  GROUP BY c.customer_id, c.name, c.phone, c.email
                  HAVING COUNT(b.booking_id) > 0
                  ORDER BY c.customer_id',
  'vehicles'  => 'SELECT v.vehicle_id AS id,v.plate_no,v.vehicle_type,v.model,d.driver_id,d.name AS driver FROM vehicle v
    LEFT JOIN driver_vehicle dv ON dv.vehicle_id=v.vehicle_id AND dv.assigned_to IS NULL LEFT JOIN driver d ON d.driver_id=dv.driver_id ORDER BY v.vehicle_id',
  'bookings'  => $BK,
  'payments'  => 'SELECT p.payment_id AS id,p.booking_id,c.name AS customer,p.amount::float AS amount,p.method,p.status FROM payment p
    JOIN booking b ON b.booking_id=p.booking_id JOIN customer c ON c.customer_id=b.customer_id ORDER BY p.payment_id DESC',
  'ratings'   => 'SELECT r.rating_id AS id,r.booking_id,r.rating,r.feedback,c.name AS customer,lp.address AS pickup,ld.address AS dropoff,d.name AS driver
    FROM rating_feedback r JOIN booking b ON b.booking_id=r.booking_id JOIN customer c ON c.customer_id=r.customer_id
    JOIN location lp ON lp.location_id=b.pickup_location_id JOIN location ld ON ld.location_id=b.dropoff_location_id LEFT JOIN driver d ON d.driver_id=b.driver_id ORDER BY r.rating_id DESC',
];

$PH_CITIES = ['Manila', 'Quezon City', 'Caloocan', 'Davao City', 'Cebu City', 'Zamboanga City', 'Antipolo', 'Taguig', 'Pasig', 'Cagayan de Oro', 'Dasmarinas', 'Imus', 'Bacoor', 'General Mariano Alvarez', 'Tagaytay'];

$t = $_GET['t'] ?? ''; $id = (int)($_GET['id'] ?? 0); $m = $_SERVER['REQUEST_METHOD'];
$in = json_decode(file_get_contents('php://input'), true) ?: [];

try {
  if ($t === 'dashboard') {
    out(['stats' => rows("SELECT (SELECT count(*) FROM customer WHERE customer_id IN (SELECT DISTINCT customer_id FROM booking))::int AS customers,
        (SELECT count(*) FROM booking WHERE booking_status IN ('Pending','Confirmed','In Progress'))::int AS active,
        (SELECT COALESCE(sum(amount),0) FROM payment WHERE status='Paid')::float AS revenue,
        (SELECT round(avg(rating),1) FROM rating_feedback)::float AS avg_rating")[0],
      'byStatus' => rows('SELECT booking_status AS s,count(*)::int AS n FROM booking GROUP BY 1 ORDER BY 2 DESC'),
      'recent' => array_slice(rows($BK), 0, 5)]);
  }
  if ($t === 'options') {
    $lab = fn($r) => [$r['id'], "#{$r['id']} {$r['customer']}: {$r['pickup']} → {$r['dropoff']}"];
    $bk = rows($BK);
    // Bookings that already have an active (Pending or Paid) payment, and bookings already rated.
    $active = array_column(rows("SELECT DISTINCT booking_id FROM payment WHERE status IN ('Pending','Paid')"), 'booking_id');
    $rated  = array_column(rows('SELECT DISTINCT booking_id FROM rating_feedback'), 'booking_id');
    $completed = array_values(array_filter($bk, fn($r) => $r['booking_status'] === 'Completed'));
    out([
      'cities' => array_map(fn($city) => [$city, $city], $PH_CITIES),
      'drivers' => array_map(fn($r) => [$r['driver_id'], $r['name']], rows('SELECT driver_id,name FROM driver ORDER BY name')),
      'bookings' => array_map($lab, $bk),
      // Drivers with no current vehicle (for the vehicle form).
      'free_drivers' => array_map(fn($r) => [$r['driver_id'], $r['name']], rows('SELECT d.driver_id, d.name FROM driver d
        WHERE NOT EXISTS (SELECT 1 FROM driver_vehicle dv WHERE dv.driver_id = d.driver_id AND dv.assigned_to IS NULL) ORDER BY d.name')),
      'completed' => array_map($lab, $completed),
      // New payment: not cancelled and not already paid or awaiting payment.
      'payable' => array_map($lab, array_values(array_filter($bk, fn($r) => $r['booking_status'] !== 'Cancelled' && !in_array($r['id'], $active)))),
      // New review: completed and not reviewed yet.
      'rateable' => array_map($lab, array_values(array_filter($completed, fn($r) => !in_array($r['id'], $rated))))
    ]);
  }
  if (!isset($L[$t])) out(['error' => 'Unknown resource.'], 404);
  if ($m === 'GET') out(rows($L[$t]));

  [$tbl, $pk, $cols] = $E[$t];
  $db->beginTransaction();

  // Customers are created through New booking (findOrCreateCustomer); the list only shows customers with bookings.
  if ($t === 'customers' && $m === 'POST') fail('Customers are added through New booking.');
  if ($t === 'bookings' && $id) {
    // A completed ride is history: it can't be edited or deleted (also enforced by trg_booking_lock).
    if (q('SELECT booking_status FROM booking WHERE booking_id=?', [$id])->fetchColumn() === 'Completed') {
      fail('This booking is Completed and locked. It can no longer be edited or deleted.');
    }
  }
  if ($t === 'payments' && $id) {
    // Paid and Refunded payments are records of real money: Paid can only become Refunded,
    // Refunded cannot change at all. The database enforces the same rule (trg_payment_lock).
    $cur = q('SELECT status FROM payment WHERE payment_id=?', [$id])->fetchColumn();
    $refundOnly = $m === 'PUT' && array_keys($in) === ['status'] && $in['status'] === 'Refunded';
    if ($cur === 'Paid' && !$refundOnly) fail('This payment is already Paid, so it cannot be edited or deleted. Use Refund instead.');
    if ($cur === 'Refunded') fail('This payment was refunded and is locked.');
  }
  if ($m === 'DELETE') {
    if ($t === 'vehicles') q('DELETE FROM driver_vehicle WHERE vehicle_id=?', [$id]);
    q("DELETE FROM $tbl WHERE $pk=?", [$id]);
    $db->commit(); out(['ok' => true]);
  }
  if ($t === 'ratings') {
    $cols[] = 'customer_id';
    $b = q('SELECT customer_id,booking_status FROM booking WHERE booking_id=?', [$in['booking_id'] ?? 0])->fetch();
    if (!$b || $b['booking_status'] !== 'Completed') fail('Only completed bookings can be rated.');
    $in['customer_id'] = $b['customer_id'];
  }
  if ($t === 'vehicles' && $m !== 'DELETE') {
    // Same rules as ck_vehicle_plate_format and trg_vehicle_requires_driver, with clearer messages.
    if (array_key_exists('plate_no', $in)) $in['plate_no'] = validPlate($in['plate_no']);
    if (empty($in['driver_id'])) fail('Assigned driver is required.');
    // One vehicle per driver (uq_driver_one_active_vehicle): the driver may keep their own vehicle, not take another.
    $other = q('SELECT v.plate_no FROM driver_vehicle dv JOIN vehicle v ON v.vehicle_id = dv.vehicle_id
      WHERE dv.driver_id = ? AND dv.assigned_to IS NULL AND dv.vehicle_id <> ? LIMIT 1', [$in['driver_id'], $id])->fetchColumn();
    if ($other) fail("That driver already has vehicle $other. One driver, one vehicle.");
  }
  if ($t === 'payments') {
    // One active payment per booking: a booking that is Pending or Paid cannot get another.
    // The database enforces the same rule (uq_payment_one_active); this check gives a clearer message.
    $bid = $in['booking_id'] ?? q('SELECT booking_id FROM payment WHERE payment_id=?', [$id])->fetchColumn();
    $st  = $in['status'] ?? q('SELECT status FROM payment WHERE payment_id=?', [$id])->fetchColumn();
    if (in_array($st, ['Pending', 'Paid'], true)) {
      $bs = q('SELECT booking_status FROM booking WHERE booking_id=?', [$bid])->fetchColumn();
      if ($bs === 'Cancelled') fail('This booking was cancelled, so it cannot be paid.');
      $dup = q("SELECT status FROM payment WHERE booking_id=? AND status IN ('Pending','Paid') AND payment_id<>? LIMIT 1", [$bid, $m === 'PUT' ? $id : 0])->fetchColumn();
      if ($dup) fail("Booking #$bid already has a $dup payment. Mark it Failed or Refunded before adding another.");
    }
  }
  if ($t === 'customers') {
    if (array_key_exists('phone', $in)) $in['phone'] = validPhone($in['phone']);
    if (array_key_exists('email', $in)) $in['email'] = validEmail($in['email']);
  }
  if ($t === 'bookings') {
    // The Cancel button sends only booking_status, so customer details are optional on edits.
    if ($m === 'POST' || array_key_exists('customer_name', $in)) {
      if (trim((string)($in['customer_name'] ?? '')) === '') fail('Customer name is required.');
      $in['customer_id'] = findOrCreateCustomer($in['customer_name'], $in['customer_phone'] ?? '', $in['customer_email'] ?? '');
    }
    // New bookings always get a random AVAILABLE driver: one with a vehicle right now and no other
    // active (Pending, Confirmed, In Progress) booking. Edits can pick "Random driver" again.
    if ($m === 'POST' || (array_key_exists('driver_id', $in) && ($in['driver_id'] === '' || $in['driver_id'] === null))) {
      $in['driver_id'] = q("SELECT d.driver_id FROM driver d
        WHERE EXISTS (SELECT 1 FROM driver_vehicle dv WHERE dv.driver_id = d.driver_id AND dv.assigned_to IS NULL)
          AND NOT EXISTS (SELECT 1 FROM booking b WHERE b.driver_id = d.driver_id AND b.booking_id <> ?
                          AND b.booking_status IN ('Pending','Confirmed','In Progress'))
        ORDER BY random() LIMIT 1", [$id])->fetchColumn();
      if (!$in['driver_id']) fail('No drivers are available right now. Every driver with a vehicle is already on an active ride.');
    } elseif (!empty($in['driver_id'])) {
      // A driver picked by hand must not already be on another active ride (uq_booking_driver_active).
      $busy = q("SELECT booking_id FROM booking WHERE driver_id = ? AND booking_id <> ?
        AND booking_status IN ('Pending','Confirmed','In Progress') LIMIT 1", [$in['driver_id'], $id])->fetchColumn();
      $st = $in['booking_status'] ?? q('SELECT booking_status FROM booking WHERE booking_id=?', [$id])->fetchColumn();
      if ($busy && in_array($st, ['Pending', 'Confirmed', 'In Progress'], true)) fail("That driver is already on active booking #$busy.");
    }
    $cols = array_merge($cols, ['pickup_location_id', 'dropoff_location_id']);
    foreach (['pickup' => 'pickup_location_id', 'dropoff' => 'dropoff_location_id'] as $k => $col) {
      if (!empty($in[$k])) {
        $cityKey = $k . '_city';
        $in[$col] = loc($in[$k], $in[$cityKey] ?? 'Manila');
      }
    }
    if (isset($in['pickup_location_id'], $in['dropoff_location_id']) && $in['pickup_location_id'] == $in['dropoff_location_id']) fail('Pickup and drop-off must be different locations.');
    if (empty($in['booking_status']) && $m === 'POST') $in['booking_status'] = 'Pending';
    if (!empty($in['driver_id']) && ($in['booking_status'] ?? '') === 'Pending') $in['booking_status'] = 'Confirmed';
  }

  $rid = save($tbl, $pk, $cols, $in, $m === 'PUT' ? $id : 0);
  if ($t === 'vehicles' && array_key_exists('driver_id', $in)) assign($rid, $in['driver_id'] ?: null);
  $db->commit(); out(['ok' => true, 'id' => $rid]);
} catch (PDOException $e) {
  if ($db->inTransaction()) $db->rollBack();
  $msg = ['23503' => 'This record is linked to other records, so the change is not allowed.', '23505' => 'That value already exists.',
    '23514' => 'One of the values is not allowed.', '23502' => 'Please fill in all required fields.'][$e->getCode()] ?? null;
  // Messages raised by our own triggers (RAISE EXCEPTION) are safe to show as-is.
  if (!$msg && $e->getCode() === 'P0001' && preg_match('/ERROR:\s+(.+?)(?:\n|DETAIL|HINT|$)/', $e->getMessage(), $mm)) $msg = trim($mm[1]);
  out(['error' => $msg ?: 'Database error (SQLSTATE ' . $e->getCode() . ').'], 400);
}