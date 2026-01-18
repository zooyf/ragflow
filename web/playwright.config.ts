import { defineConfig } from '@playwright/test';

const UI_BASE_URL = process.env.UI_BASE_URL || 'http://127.0.0.1:8000';

const headlessEnv = (process.env.E2E_HEADLESS || '').toLowerCase().trim();
const headless = headlessEnv
  ? !['0', 'false', 'no'].includes(headlessEnv)
  : false; // 默认有头，方便“看到效果”

export default defineConfig({
  testDir: './e2e',
  fullyParallel: false,
  workers: 1,
  retries: 0,
  timeout: 3 * 60 * 1000,
  expect: {
    timeout: 60 * 1000,
  },
  use: {
    baseURL: UI_BASE_URL,
    headless,
    screenshot: 'only-on-failure',
    trace: 'retain-on-failure',
    video: 'retain-on-failure',
  },
  reporter: [['list'], ['html', { open: 'never' }]],
  webServer: {
    command: 'npm run dev',
    url: UI_BASE_URL,
    reuseExistingServer: true,
    timeout: 2 * 60 * 1000,
  },
});
