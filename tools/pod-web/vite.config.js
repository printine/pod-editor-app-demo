import { defineConfig } from 'vite';
import { fileURLToPath } from 'node:url';

export default defineConfig({
  base: './',
  build: {
    outDir: '../../assets/pod', emptyOutDir: true,
    target: 'es2020',
    rolldownOptions: { input: {
      'full-editor': fileURLToPath(new URL('./full-editor.html', import.meta.url)),
      'semi-preview': fileURLToPath(new URL('./semi-preview.html', import.meta.url)),
    } },
  },
});
