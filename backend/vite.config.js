import { defineConfig } from 'vite';
import laravel from 'laravel-vite-plugin';

export default defineConfig({
    plugins: [
        laravel({
            input: [
                'resources/css/app.css',
                'resources/js/app.js',
                'resources/js/sidebar-toggle.js',
                'resources/js/session-timeout.js'
            ],
            refresh: true,
        }),
    ],
    server: {
        // Vite serve apenas assets/HMR na porta 5173.
        // O Laravel (php artisan serve) corre independentemente na porta 8000/8001.
        // O laravel-vite-plugin gere a integração via public/hot automaticamente.
        host: '0.0.0.0',
        port: 5173,
        hmr: {
            // localhost por padrão; para celular na LAN: VITE_DEV_HOST=192.168.x.x npm run dev
            host: process.env.VITE_DEV_HOST || 'localhost',
        },
    },
    build: {
        cssMinify: true,
    }
});
