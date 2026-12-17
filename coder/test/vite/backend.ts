// A backend that echoes WebSocket messages, and refuses upgrades on /api/deny.
Bun.serve({
  port: Number(process.env.BACKEND_PORT),
  hostname: '127.0.0.1',
  fetch(request, server) {
    if (new URL(request.url).pathname.includes('deny')) return new Response('no', { status: 401 });
    return server.upgrade(request) ? undefined : new Response('not a WebSocket', { status: 400 });
  },
  websocket: {
    open(ws) {
      ws.send('hello');
    },
    message(ws, message) {
      ws.send(`echo:${message}`);
    },
  },
});
