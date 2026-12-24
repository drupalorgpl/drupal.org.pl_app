/**
 * Health of the site as drush reports it, and the status report as admin. A failure here is
 * a hard fail: requirements with errors, a pending update or a config drift.
 */
import { expect, test } from '@playwright/test';
import { loginForm } from '../support/auth';
import { watchPhpLog } from '../support/log';
import { drush, expectNoErrorText } from '../support/site';

watchPhpLog();

/**
 * Cron is no verdict on the code: the database is a copy of production and its last cron run
 * gets older than 14 days, which core:requirements reports as an error.
 */
const LOCAL_REPORTS = ['cron'];

test('core requirements have no error (severity 2)', () => {
  const out = drush(['core:requirements', '--severity=2', '--format=json']);
  const errors = out === '' ? {} : (JSON.parse(out) as Record<string, { title: string; description: string }>);
  const own = Object.entries(errors).filter(([key]) => !LOCAL_REPORTS.includes(key)).map(([, e]) => e.title);
  expect(own, 'core:requirements errors').toEqual([]);
});

test('no pending database updates', () => {
  const out = drush(['updatedb:status', '--format=json']);
  expect(out === '' ? [] : Object.keys(JSON.parse(out) as object), 'pending updates').toEqual([]);
});

test('config is in sync with drupal_config/sync', () => {
  const out = drush(['config:status', '--format=json']);
  const diff = out === '' ? [] : (JSON.parse(out) as unknown[]);
  expect(Array.isArray(diff) ? diff : Object.keys(diff), 'config drift (ddev drush config:status)').toEqual([]);
});

test('/admin/reports/status loads for admin', async ({ page }) => {
  await loginForm(page, 'admin', '123');
  const res = await page.goto('/admin/reports/status');
  expect(res?.status()).toBe(200);
  await expectNoErrorText(page);
});
