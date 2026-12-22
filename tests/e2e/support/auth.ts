/** Login through the form of the site. */
import type { Page } from '@playwright/test';

export async function loginForm(page: Page, name: string, pass: string): Promise<void> {
  await page.goto('/user/login');
  const form = page.locator('form#user-login-form');
  await form.locator('input[name="name"]').fill(name);
  await form.locator('input[name="pass"]').fill(pass);
  // Enter, not a click: a cookie banner may cover the button.
  await Promise.all([page.waitForURL((u) => !u.pathname.endsWith('/user/login'), { timeout: 15_000 }), form.locator('input[name="pass"]').press('Enter')]);
}
