import { expect, test } from '@playwright/test';

test.describe('聊天含图展示（UI e2e）', () => {
  test('问题要求只返回图片时，页面能渲染引用图片', async ({ page }) => {
    const dialogId = process.env.E2E_DIALOG_ID || '';
    const question =
      process.env.E2E_QUESTION ||
      '一种封闭式核酸检测耗材及检测方法，只返回内容里的图片';

    const keepOpenEnv = (process.env.E2E_KEEP_OPEN || '').toLowerCase().trim();
    const keepOpen = ['1', 'true', 'yes', 'y', 'on'].includes(keepOpenEnv);
    if (keepOpen) {
      test.setTimeout(0);
    }

    const authorization = process.env.E2E_AUTHORIZATION || '';
    const accessToken = process.env.E2E_TOKEN || '';
    const userInfo = process.env.E2E_USER_INFO || '';

    test.skip(!dialogId, '缺少必要环境变量：E2E_DIALOG_ID');

    if (authorization) {
      await page.addInitScript(
        ({ authorization, accessToken, userInfo }) => {
          localStorage.setItem('Authorization', authorization);
          if (accessToken) {
            localStorage.setItem('token', accessToken);
          }
          if (userInfo) {
            localStorage.setItem('userInfo', userInfo);
          }
        },
        { authorization, accessToken, userInfo },
      );
    }

    await page.goto(`/next-chat/${dialogId}`, {
      waitUntil: 'domcontentloaded',
    });

    const textarea = page.locator('textarea.field-sizing-content').first();
    await expect(textarea).toBeVisible({ timeout: 180_000 });

    const twTranslateX = await page.evaluate(() =>
      getComputedStyle(document.documentElement)
        .getPropertyValue('--tw-translate-x')
        .trim(),
    );
    expect(twTranslateX).toBe('0');

    await textarea.fill(question);
    await textarea.press('Enter');

    const refImage = page.locator('img[src*="/v1/document/image/"]').first();
    await expect(refImage).toBeVisible({ timeout: 180_000 });
    const { w, h } = await refImage.evaluate((el) => {
      const img = el as HTMLImageElement;
      return { w: img.naturalWidth, h: img.naturalHeight };
    });
    expect(w).toBeGreaterThan(h);
    expect(w).toBeGreaterThan(200);
    if (keepOpen) {
      // eslint-disable-next-line no-console
      console.log('[e2e] 已验证图片渲染，保持浏览器打开（按 Ctrl+C 退出脚本）');
      await page.waitForTimeout(24 * 60 * 60 * 1000);
    }
  });
});
