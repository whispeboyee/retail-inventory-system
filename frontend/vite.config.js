import { fileURLToPath } from 'node:url'
import { defineConfig, loadEnv } from 'vite'
import vue from '@vitejs/plugin-vue'

export default defineConfig(({ mode }) => {
  const env = loadEnv(mode, process.cwd(), '')
  const demo = mode === 'demo'
  const preview = mode === 'preview'
  const offline = demo || preview
  return {
    plugins: [vue()],
    base: './',
    cacheDir: preview ? 'node_modules/.vite-preview' : 'node_modules/.vite',
    resolve: {
      alias: {
        '#transport': fileURLToPath(new URL(offline ? './src/demo.js' : './src/http.js', import.meta.url)),
      },
    },
    define: { __DEMO__: JSON.stringify(demo) },
    server: offline ? {} : {
      proxy: { '/api': { target: env.API_PROXY_TARGET || 'http://127.0.0.1:5000' } },
    },
    build: offline ? {
      outDir: preview ? 'dist/preview' : 'dist/demo',
      assetsInlineLimit: () => true,
      cssCodeSplit: false,
      modulePreload: false,
      rollupOptions: { output: { inlineDynamicImports: true } },
    } : { outDir: 'dist/app' },
  }
})
