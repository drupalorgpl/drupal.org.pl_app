<?php

declare(strict_types=1);

// Twig coding standard (vincentlanglet/twig-cs-fixer + Drupal ruleset), scoped to the
// custom theme.
$config = \TwigCsFixerDrupal\DrupalConfig::getConfig();

$config->getFinder()->in([
  __DIR__ . '/web/themes/custom',
]);

return $config;
