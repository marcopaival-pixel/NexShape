import axios from 'axios';
window.axios = axios;

window.axios.defaults.headers.common['X-Requested-With'] = 'XMLHttpRequest';

/**
 * Echo / Reverb — só com broadcast ativo (evita WebSocket sem php artisan reverb:start).
 */
const broadcastDriver = import.meta.env.VITE_BROADCAST_CONNECTION ?? 'log';

if (broadcastDriver === 'reverb' && import.meta.env.VITE_REVERB_APP_KEY) {
    import('./echo');
}