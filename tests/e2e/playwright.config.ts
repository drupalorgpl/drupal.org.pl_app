/**
 * Playwright smoke tests of the site. Run with `ddev e2e` (or `ddev tests`): the runner
 * runs in the web container, where drush is, the browser in the `playwright` DDEV service
 * (ws://playwright:3000/), always headless. Everything the run writes goes to tmp/e2e of
 * the project.
 */
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { defineConfig, devices } from '@playwright/test';

const here = path.dirname(fileURLToPath(import.meta.url));
const OUT = path.resolve(here, '../../tmp/e2e');
const CI = !!process.env.CI;

export default defineConfig({
  testDir: './specs',
  globalSetup: './support/global-setup.ts',
  outputDir: path.join(OUT, 'test-results'),
  timeout: 60_000,
  expect: { timeout: 10_000 },
  // A flaky smoke test is a bug: no retries.
  retries: 0,
  // One worker: the PHP error check of a test reads the log of the whole site.
  workers: 1,
  forbidOnly: CI,
  reporter: CI ? [['list'], ['junit', { outputFile: path.join(OUT, 'results/junit.xml') }]] : [['list']],
  use: {
    ...devices['Desktop Chrome'],
    baseURL: process.env.E2E_BASE_URL ?? process.env.DDEV_PRIMARY_URL,
    ignoreHTTPSErrors: true,
    connectOptions: { wsEndpoint: process.env.E2E_WS_ENDPOINT ?? 'ws://playwright:3000/', timeout: 30_000 },
    trace: 'retain-on-failure',
    screenshot: 'only-on-failure',
    video: 'off',
  },
});
