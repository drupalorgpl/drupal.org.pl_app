/**
 * Editor flows of the d_editor role: a content
 * page with a paragraph and a blog post, each created, seen by anonymous, edited, deleted;
 * 403 on /admin/config and /admin/people. Node and user are deleted by id.
 */
import { expect, test } from '@playwright/test';
import { loginForm } from '../support/auth';
import { watchPhpLog } from '../support/log';
import { createUser, deleteNode, deleteUser, E2E_TITLE, sqlValue, type TestUser } from '../support/site';

watchPhpLog();

let editor: TestUser;
const nids: string[] = [];

test.beforeAll(() => {
  editor = createUser('d_editor');
});
test.afterAll(() => {
  for (const nid of nids) deleteNode(nid);
  if (editor) deleteUser(editor.uid);
});

test('editor creates, edits and deletes a content page with a paragraph; anonymous sees it', async ({ page, browser }) => {
  const title = `${E2E_TITLE}page ${Date.now().toString(36)}`;
  const heading = `${E2E_TITLE}paragraph heading`;
  await loginForm(page, editor.name, editor.pass);

  await page.goto('/node/add/content_page');
  await page.locator('input[name="title[0][value]"]').fill(title);
  await page.getByRole('link', { name: 'Page Sections' }).click();
  await page.locator('.field--name-field-page-section .dropbutton-toggle button').first().click();
  await page.locator('input[name="field_page_section_d_p_text_with_bckg_add_more"]').click();
  await page.locator('input[name="field_page_section[0][subform][field_d_main_title][0][value]"]').fill(heading);
  await page.locator('#edit-status-value').check();
  await Promise.all([page.waitForURL((u) => !u.pathname.startsWith('/node/add')), page.locator('#edit-submit').click()]);
  const nid = sqlValue(`SELECT nid FROM node_field_data WHERE title = '${title}' AND type = 'content_page'`);
  expect(nid, 'the node was saved').toMatch(/^\d+$/);
  nids.push(nid);

  const anon = await browser.newContext({ ignoreHTTPSErrors: true });
  try {
    const anonPage = await anon.newPage();
    const res = await anonPage.goto(`/node/${nid}`);
    expect(res?.status()).toBe(200);
    await expect(anonPage.locator('body')).toContainText(heading);
  } finally {
    await anon.close();
  }

  const renamed = `${title} edited`;
  await page.goto(`/node/${nid}/edit`);
  await page.locator('input[name="title[0][value]"]').fill(renamed);
  await Promise.all([page.waitForURL((u) => !u.pathname.endsWith('/edit')), page.locator('#edit-submit').click()]);
  expect(sqlValue(`SELECT title FROM node_field_data WHERE nid = ${nid}`)).toBe(renamed);

  await page.goto(`/node/${nid}/delete`);
  await Promise.all([page.waitForURL((u) => !u.pathname.endsWith('/delete')), page.locator('#edit-submit').click()]);
  expect(sqlValue(`SELECT COUNT(*) FROM node_field_data WHERE nid = ${nid}`)).toBe('0');
  nids.pop();
});

test('editor creates and deletes a blog post; anonymous sees it', async ({ page, browser }) => {
  const title = `${E2E_TITLE}blog ${Date.now().toString(36)}`;
  await loginForm(page, editor.name, editor.pass);
  await page.goto('/node/add/blog_post');
  await page.locator('input[name="title[0][value]"]').fill(title);
  // The blog teaser (CKEditor 5) is the one required field.
  const teaser = page.locator('.field--name-field-blog-teaser .ck-editor__editable');
  await teaser.click();
  await teaser.pressSequentially(`${E2E_TITLE}teaser`);
  await page.locator('#edit-status-value').check();
  await Promise.all([page.waitForURL((u) => !u.pathname.startsWith('/node/add')), page.locator('#edit-submit').click()]);
  const nid = sqlValue(`SELECT nid FROM node_field_data WHERE title = '${title}' AND type = 'blog_post'`);
  expect(nid, 'the blog post was saved').toMatch(/^\d+$/);
  nids.push(nid);

  const anon = await browser.newContext({ ignoreHTTPSErrors: true });
  try {
    const anonPage = await anon.newPage();
    const res = await anonPage.goto(`/node/${nid}`);
    expect(res?.status()).toBe(200);
    await expect(anonPage.locator('body')).toContainText(title);
  } finally {
    await anon.close();
  }

  await page.goto(`/node/${nid}/delete`);
  await Promise.all([page.waitForURL((u) => !u.pathname.endsWith('/delete')), page.locator('#edit-submit').click()]);
  expect(sqlValue(`SELECT COUNT(*) FROM node_field_data WHERE nid = ${nid}`)).toBe('0');
  nids.pop();
});

test('editor gets 403 on /admin/config', async ({ page }) => {
  await loginForm(page, editor.name, editor.pass);
  expect((await page.goto('/admin/config'))?.status()).toBe(403);
});

test('editor gets 403 on /admin/people (no user administration)', async ({ page }) => {
  await loginForm(page, editor.name, editor.pass);
  expect((await page.goto('/admin/people'))?.status()).toBe(403);
});
