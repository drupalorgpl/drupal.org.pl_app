/**
 * Helpers of the smoke tests: drush in the web container and the PHP error check.
 */
import { execFileSync } from 'node:child_process';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { expect, type Page } from '@playwright/test';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../..');

/** One value of a SQL query through drush. */
export function sqlValue(query: string): string {
  return execFileSync('drush', ['sqlq', query], { cwd: ROOT, encoding: 'utf8' }).trim();
}

/** The newest entry of the log of the site. */
export function lastLogId(): number {
  return Number(sqlValue('SELECT COALESCE(MAX(wid), 0) FROM watchdog'));
}

/** No PHP error, exception or worse in the log since `since`. Warnings and notices pass. */
export function expectNoPhpErrors(since: number): void {
  const errors = sqlValue(`SELECT COUNT(*) FROM watchdog WHERE wid > ${since} AND type = 'php' AND severity <= 3`);
  expect(Number(errors), 'PHP errors in the log of the site (ddev drush watchdog:show --type=php)').toBe(0);
}

/** The page shows no PHP error and no error page of Drupal. */
export async function expectNoErrorText(page: Page): Promise<void> {
  const text = await page.locator('body').innerText();
  for (const marker of ['The website encountered an unexpected error', 'Fatal error:', 'Uncaught ', 'PDOException']) {
    expect(text, `the page shows "${marker}"`).not.toContain(marker);
  }
}
