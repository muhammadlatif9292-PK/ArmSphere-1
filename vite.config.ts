import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';
import tailwindcss from '@tailwindcss/vite';
import { fileURLToPath, URL } from 'node:url';

export default defineConfig({
  plugins: [react(), tailwindcss()],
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
