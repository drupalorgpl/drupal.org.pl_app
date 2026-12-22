/** Partners listing (view partner_list): renders with no error. Read-only. */
import { expect, test } from '@playwright/test';
import { watchPhpLog } from '../support/log';
import { expectNoErrorText } from '../support/site';

watchPhpLog();

test('the partners page shows the partner_list view', async ({ page }) => {
  const res = await page.goto('/partners');
  expect(res?.status()).toBe(200);
  await expectNoErrorText(page);
  await expect(page.locator('.view-id-partner_list')).toBeAttached();
});
