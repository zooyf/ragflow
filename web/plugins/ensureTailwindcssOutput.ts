import fs from 'fs';
import path from 'path';
import type { IApi } from 'umi';

export default (api: IApi) => {
  api.onBeforeCompiler(() => {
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
    } catch (error) {
      api.logger.warn(
        `[ensureTailwindcssOutput] 预创建 Tailwind 输出失败：${String(error)}`,
      );
    }
  });
};
