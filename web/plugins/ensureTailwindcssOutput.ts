import { spawnSync } from 'child_process';
import fs from 'fs';
import path from 'path';
import type { IApi } from 'umi';

export default (api: IApi) => {
  api.onBeforeCompiler(() => {
    if (api.env !== 'development') {
      return;
    }

    const generatedPath = path.join(
      api.paths.absTmpPath,
      'plugin-tailwindcss',
      'tailwind.css',
    );

    try {
      fs.mkdirSync(path.dirname(generatedPath), { recursive: true });
      if (!fs.existsSync(generatedPath)) {
        fs.writeFileSync(generatedPath, '');
      }

      const needGenerate = fs.statSync(generatedPath).size === 0;
      if (!needGenerate) {
        return;
      }

      const inputPath = path.join(api.cwd, 'tailwind.css');
      const configPath = path.join(api.cwd, 'tailwind.config.js');

      if (!fs.existsSync(inputPath) || !fs.existsSync(configPath)) {
        api.logger.warn(
          `[ensureTailwindcssOutput] 缺少 tailwind.css 或 tailwind.config.js，已跳过预生成（input=${inputPath}, config=${configPath}）`,
        );
        return;
      }

      const pkgPath = require.resolve('tailwindcss/package.json', {
        paths: [api.cwd],
      });
      const binMap = require(pkgPath).bin || {};
      const tailwindBinRel = binMap['tailwind'] || binMap['tailwindcss'];
      if (!tailwindBinRel) {
        api.logger.warn(
          `[ensureTailwindcssOutput] 未找到 tailwindcss bin（pkg=${pkgPath}），已跳过预生成`,
        );
        return;
      }
      const tailwindBinAbs = path.join(path.dirname(pkgPath), tailwindBinRel);

      const result = spawnSync(
        process.execPath,
        [
          tailwindBinAbs,
          '-c',
          configPath,
          '-i',
          inputPath,
          '-o',
          generatedPath,
        ],
        {
          cwd: process.env.APP_ROOT || api.cwd,
          stdio: 'pipe',
          encoding: 'utf-8',
        },
      );

      if (result.status !== 0) {
        api.logger.warn(
          `[ensureTailwindcssOutput] Tailwind 预生成失败（exit=${result.status}）：${String(result.stderr || result.stdout || '')}`,
        );
      }
    } catch (error) {
      api.logger.warn(
        `[ensureTailwindcssOutput] 预创建 Tailwind 输出失败：${String(error)}`,
      );
    }
  });
};
