import http from 'k6/http';
import { check, sleep } from 'k6';

const base = __ENV.MM_TEST_URL.replace(/\/+$/, '');
const ids = __ENV.MM_TEST_IDS.split(',').map((id) => id.trim());

export const options = {
  stages: [
    { duration: '30s', target: 10 },
    { duration: '30s', target: 50 },
    { duration: '3m', target: 50 },
    { duration: '30s', target: 0 },
  ],
};

export default function () {
  const id = ids[Math.floor(Math.random() * ids.length)];
  const respuesta = http.get(`${base}/api/productos/${id}`);
  check(respuesta, { 'el detalle devuelve HTTP 200': (r) => r.status === 200 });
  sleep(2 + Math.random() * 4);
}
