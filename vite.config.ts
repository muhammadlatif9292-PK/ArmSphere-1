import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';
import tailwindcss from '@tailwindcss/vite';
import { readFileSync } from 'node:fs';
import { fileURLToPath, URL } from 'node:url';

const OG_IMAGE_PATH = fileURLToPath(
  new URL('./apps/admin-web/src/assets/media/armsphere-og.jpg', import.meta.url)
);

export default defineConfig({
  plugins: [
    react(),
    tailwindcss(),
    {
      name: 'emit-og-image',
      generateBundle() {
        this.emitFile({
          type: 'asset',
          fileName: 'og-image.jpg',
          source: readFileSync(OG_IMAGE_PATH),
        });
      },
    },
  ],
  // Root public/ contains 119.94 MB of unreferenced AI Studio working artifacts;
  // all website assets are ES-imported from apps/admin-web/src/assets/.
  publicDir: false,
  resolve: {
    alias: {
      '@': fileURLToPath(new URL('./apps/admin-web/src', import.meta.url)),
    },
  },
  build: {
    outDir: 'dist',
    emptyOutDir: true,
  },
  optimizeDeps: {
    entries: ['index.html'],
  },
  server: {
    port: 3000,
    host: '0.0.0.0',
    allowedHosts: true,
    hmr: process.env.DISABLE_HMR !== 'true',
    watch:
      process.env.DISABLE_HMR === 'true'
        ? null
        : {
            ignored: [
              '**/.aistudio/**',
              '**/.playwright-cli/**',
              '**/dist/**',
              '**/api/**',
              '**/netlify/**',
              '**/node_modules/**',
              '**/apps/mobile/**',
              '**/apps/api/**',
              '**/packages/**',
              '**/docs/**',
              '**/handoff/**',
              '**/infra/**',
              '**/design around them/**',
              '**/_p8_logs/**',
              '**/_p9_logs/**',
              '**/*.mp4',
              '**/*.webp',
              '**/*.png',
              '**/*.md',
              '**/*.txt',
            ],
          },
  },
  preview: {
    port: 3000,
    host: '0.0.0.0',
    allowedHosts: true,
  },
});
