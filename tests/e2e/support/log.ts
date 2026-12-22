/** The PHP log check every spec runs per test, as the smoke does. */
import { test } from '@playwright/test';
import { expectNoPhpErrors, lastLogId } from './site';

export function watchPhpLog(): void {
  let since = 0;
  test.beforeEach(() => {
    since = lastLogId();
  });
  test.afterEach(() => {
    expectNoPhpErrors(since);
  });
}
