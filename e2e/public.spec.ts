import { mkdirSync } from 'node:fs';
import { test, expect } from '@playwright/test';

test('public storefront and protected routes fail closed', async ({ page }, testInfo) => {
  const pageErrors: string[] = [];
  page.on('pageerror', (err) => pageErrors.push(err.message));

  await page.goto('/');
  await expect(page.getByRole('heading', { name: /Your everyday essentials/ })).toBeVisible();

  // Stage 16 layout guard: ensure no horizontal overflow on desktop or mobile viewports
  const hasHorizontalOverflow = await page.evaluate(
    () => document.documentElement.scrollWidth > document.documentElement.clientWidth + 1
  );
  expect(hasHorizontalOverflow).toBe(false);

  mkdirSync('docs/qa-evidence', { recursive: true });
  await page.screenshot({ path: `docs/qa-evidence/home-${testInfo.project.name}.png`, fullPage: true });

  // Verify EN / TE / HI language switcher updates navigation text live
  const langSelect = page.locator('select[aria-label="Language"]');
  await expect(langSelect).toBeVisible();
  await langSelect.selectOption('hi');
  await expect(page.locator('select[aria-label="भाषा"]')).toBeVisible();
  await page.locator('select[aria-label="भाषा"]').selectOption('te');
  await expect(page.locator('select[aria-label="భాష"]')).toBeVisible();
  await page.locator('select[aria-label="భాష"]').selectOption('en');
  await expect(page.locator('select[aria-label="Language"]')).toBeVisible();

  // Public pages load cleanly without uncaught client errors
  for (const pubUrl of ['/shop', '/deals', '/login', '/employee/login', '/admin/login']) {
    await page.goto(pubUrl);
    await expect(page.locator('main')).toBeVisible();
  }
  await page.screenshot({ path: `docs/qa-evidence/admin-login-${testInfo.project.name}.png` });

  // Protected routes fail closed without live authenticated session
  for (const url of ['/account', '/employee/dashboard', '/admin/dashboard']) {
    await page.goto(url);
    await expect(page.getByRole('heading', { name: 'Access unavailable' })).toBeVisible();
  }

  expect(pageErrors).toEqual([]);
});
