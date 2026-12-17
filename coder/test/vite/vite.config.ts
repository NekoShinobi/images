import { defineConfig } from 'vite';

// Proxies WebSockets the way the SvelteKit projects' dev servers do.
export default defineConfig({
  server: {
    proxy: { '/api': { target: `http://127.0.0.1:${process.env.BACKEND_PORT}`, ws: true } },
  },
});
