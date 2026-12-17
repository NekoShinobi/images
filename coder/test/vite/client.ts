// Prints what one WebSocket through the dev server's proxy received: "hello|echo:ping" when it works.
const [port, path] = process.argv.slice(2);
const ws = new WebSocket(`ws://127.0.0.1:${port}${path}`);
const got: string[] = [];
ws.onmessage = (event) => {
  got.push(String(event.data));
  if (got.length === 1) ws.send('ping');
  if (got.length === 2) finish();
};
ws.onerror = () => {};
ws.onclose = () => finish();
setTimeout(finish, 5000);
function finish() {
  console.log(got.join('|') || 'nothing');
  process.exit(0);
}
