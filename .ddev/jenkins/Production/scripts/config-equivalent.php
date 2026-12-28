<?php

declare(strict_types=1);

/**
 * @file
 * Tells which config items that `drush config:status` lists are only equivalent.
 *
 * Run: drush php:script .ddev/jenkins/Production/scripts/config-equivalent.php -- <name>...
 *
 * Same two sides as `drush config:status`: the active storage and the sync storage passed
 * through the import transformer (config_split). An item is equivalent only if it exists on
 * both sides, has a config schema and, with both sides cast the way Drupal casts on save
 * (StorableConfigBase::castValue), the data are equal when the key order of mappings is
 * ignored (sequences keep their order). Keys of a string-based schema type treat '' and NULL
 * as equal. Everything else (no schema, error, new or deleted item, any value difference)
 * is not printed, so it stays drift.
 *
 * Output: one line `= <name> <reasons>` per equivalent item (reasons: order, type, empty,
 * comma-joined), then `CONFIG_EQUIVALENT_DONE`. A run that does not end with the marker
 * failed and the caller must treat every item as drift.
 */

use Drupal\Core\Config\Config;
use Drupal\Core\Config\Schema\Ignore;
use Drupal\Core\Config\Schema\Mapping;
use Drupal\Core\Config\Schema\Sequence;
use Drupal\Core\Config\Schema\Undefined;
use Drupal\Core\Config\StorageInterface;
use Drupal\Core\TypedData\PrimitiveInterface;
use Drupal\Core\TypedData\Type\StringInterface;

/** @var array<int, string> $extra */
// Drush hands over the names after `--`; some versions keep the script path first.
$names = array_values(array_filter($extra ?? [], static fn ($arg) => is_string($arg) && !str_ends_with($arg, 'config-equivalent.php')));

$container = \Drupal::getContainer();
/** @var \Drupal\Core\Config\StorageInterface $active */
$active = $container->get('config.storage');
$sync = $container->get('config.import_transformer')->transform($container->get('config.storage.sync'));
/** @var \Drupal\Core\Config\TypedConfigManagerInterface $typed */
$typed = $container->get('config.typed');

// Exposes the protected cast of a config object.
$caster = new class('x', $active, $container->get('event_dispatcher'), $typed) extends Config {

  /**
   * Casts data like Config::save() does.
   */
  public function castData(string $name, array $data): array {
    $this->name = $name;
    $this->initWithData($data);
    $this->schemaWrapper = NULL;
    return $this->castValue(NULL, $data);
  }

};

/**
 * Whether an element is a string-based schema type.
 */
$is_string_type = static fn ($element): bool => $element instanceof StringInterface;
$is_empty = static fn ($value): bool => $value === NULL || $value === '';

/**
 * Compares cast data. Mappings ignore key order, sequences keep it.
 */
$equal = static function ($element, $a, $b) use (&$equal, $is_string_type, $is_empty): bool {
  if (is_array($a) || is_array($b)) {
    if (!is_array($a) || !is_array($b)) {
      return FALSE;
    }
    if ($element instanceof Undefined || $element instanceof Ignore || !($element instanceof Mapping || $element instanceof Sequence)) {
      return $a === $b;
    }
    if ($element instanceof Sequence) {
      if (array_keys($a) !== array_keys($b)) {
        return FALSE;
      }
    }
    else {
      $keys_a = array_map('strval', array_keys($a));
      $keys_b = array_map('strval', array_keys($b));
      sort($keys_a);
      sort($keys_b);
      if ($keys_a !== $keys_b) {
        return FALSE;
      }
    }
    foreach ($a as $key => $value) {
      if (!$equal($element->get((string) $key), $value, $b[$key])) {
        return FALSE;
      }
    }
    return TRUE;
  }
  if ($a === $b) {
    return TRUE;
  }
  return $is_string_type($element) && $is_empty($a) && $is_empty($b);
};

/**
 * Collects why raw data differ (order, type, empty); NULL when '' vs NULL on a non-string key.
 *
 * Both sides have the same keys here (checked on the cast data).
 */
$reasons = static function ($element, $a, $b, array &$found) use (&$reasons, $is_string_type, $is_empty): bool {
  if (is_array($a) && is_array($b)) {
    if (!($element instanceof Undefined || $element instanceof Ignore) && $element instanceof Mapping
      && array_keys($a) !== array_keys($b)) {
      $found['order'] = TRUE;
    }
    foreach ($a as $key => $value) {
      if (!$reasons($element->get((string) $key), $value, $b[$key], $found)) {
        return FALSE;
      }
    }
    return TRUE;
  }
  if ($a === $b) {
    return TRUE;
  }
  if ($is_empty($a) && $is_empty($b)) {
    if (!$is_string_type($element)) {
      return FALSE;
    }
    $found['empty'] = TRUE;
    return TRUE;
  }
  $found['type'] = TRUE;
  return TRUE;
};

$kind = static fn ($name, $data) => $typed->createFromNameAndData($name, $data);

foreach ($names as $name) {
  try {
    $raw_a = $active->read($name);
    $raw_b = $sync->read($name);
    if (!is_array($raw_a) || !is_array($raw_b) || !$typed->hasConfigSchema($name)) {
      continue;
    }
    $cast_a = $caster->castData($name, $raw_a);
    $cast_b = $caster->castData($name, $raw_b);
    $element = $kind($name, $cast_a);
    if (!$equal($element, $cast_a, $cast_b)) {
      continue;
    }
    $found = [];
    if (!$reasons($kind($name, $cast_a), $raw_a, $raw_b, $found) || !$found) {
      continue;
    }
    $order = ['order', 'type', 'empty'];
    echo '= ', $name, ' ', implode(',', array_values(array_filter($order, static fn ($r) => isset($found[$r])))), "\n";
  }
  catch (\Throwable $e) {
    // Stays drift.
    continue;
  }
}
echo "CONFIG_EQUIVALENT_DONE\n";
