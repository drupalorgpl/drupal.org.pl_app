/**
 * Helpers of the smoke tests: drush in the web container and the PHP error check.
 */
import { execFileSync } from 'node:child_process';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { expect, type Page } from '@playwright/test';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../..');

/** Output of one drush command (the runner is in the web container, drush is on the PATH). */
export function drush(args: string[]): string {
  return execFileSync('drush', args, { cwd: ROOT, encoding: 'utf8' }).trim();
}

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

/**
 * The text of the page without <pre> and <code>: an article may quote a PHP error there, PHP
 * and the error messages of Drupal never print one inside.
 */
export async function pageText(page: Page): Promise<string> {
  return page.evaluate(() => {
    let text = document.body.innerText;
    for (const el of document.querySelectorAll<HTMLElement>('pre, code')) {
      // The backtrace <pre> of a Drupal error message stays: the message around it is the fault.
      if (el.innerText !== '' && !el.classList.contains('backtrace')) text = text.replace(el.innerText, '');
    }
    return text;
  });
}

/** The page shows no PHP error and no error page of Drupal. */
export async function expectNoErrorText(page: Page): Promise<void> {
  const text = await pageText(page);
  for (const marker of ['The website encountered an unexpected error', 'Fatal error:', 'Uncaught ', 'PDOException']) {
    expect(text, `the page shows "${marker}"`).not.toContain(marker);
  }
}

/** Every row of a one-column SQL query as a list. */
export function sqlList(query: string): string[] {
  const out = sqlValue(query);
  return out === '' ? [] : out.split('\n').map((l) => l.trim());
}

/** Prefix of every user and node the tests create. */
export const E2E = 'e2e_';
export const E2E_TITLE = 'E2E ';

export type TestUser = { uid: string; name: string; mail: string; pass: string };

/** A user with one role, named e2e_<role>_<time>. Delete it with deleteUser(uid). */
export function createUser(role: string): TestUser {
  const name = `${E2E}${role}_${Date.now().toString(36)}`;
  const mail = `${name}@example.invalid`;
  const pass = `E2e-${Date.now().toString(36)}-Pw1!`;
  drush(['user:create', name, `--mail=${mail}`, `--password=${pass}`]);
  drush(['user:role:add', role, name]);
  const uid = sqlValue(`SELECT uid FROM users_field_data WHERE name = '${name}'`);
  return { uid, name, mail, pass };
}

/** Deletes the user by uid (never uid 0 or 1). */
export function deleteUser(uid: string): void {
  if (!/^\d+$/.test(uid) || Number(uid) < 2) throw new Error(`refusing to delete uid "${uid}"`);
  drush(['entity:delete', 'user', uid]);
}

export function deleteNode(nid: string): void {
  if (/^\d+$/.test(nid)) drush(['entity:delete', 'node', nid]);
}

/** Start-of-run sweeper: what a dead run left behind (users e2e_*, nodes "E2E *"). */
export function sweepLeftovers(): void {
  for (const nid of sqlList("SELECT nid FROM node_field_data WHERE title LIKE 'E2E %'")) deleteNode(nid);
  for (const uid of sqlList("SELECT uid FROM users_field_data WHERE name LIKE 'e2e\\_%'")) deleteUser(uid);
}
