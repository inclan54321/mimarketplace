import http from 'k6/http';
import { check, sleep } from 'k6';
import exec from 'k6/execution';

const base = __ENV.MM_TEST_URL.replace(/\/+$/, '');
let productos = [];

export const options = {
  vus: 100,
  duration: '4m30s',
  thresholds: {
    'http_req_failed{pantalla:inicio}': ['rate==0'],
    'http_req_failed{pantalla:destacados}': ['rate==0'],
    'http_req_failed{pantalla:detalle}': ['rate==0'],
    'http_req_duration{pantalla:inicio}': ['p(95)<1000'],
    'http_req_duration{pantalla:destacados}': ['p(95)<1000'],
    'http_req_duration{pantalla:detalle}': ['p(95)<1000'],
  },
};

function consultar(ruta, pantalla) {
  const respuesta = http.get(`${base}${ruta}`, {
    tags: { pantalla },
  });

  check(respuesta, {
    [`${pantalla} devuelve HTTP 200`]: (r) => r.status === 200,
  });

  if (respuesta.status !== 200) {
    console.warn(`${pantalla}: HTTP ${respuesta.status}`);
  }

  return respuesta;
}

export default function () {
  if (exec.vu.iterationInScenario === 0) {
    const usuario = exec.vu.idInTest - 1;
    const espera = (usuario % 50) * 0.2;
    sleep(usuario < 50 ? espera : 70 + espera);

    const inicio = consultar('/api/productos', 'inicio');
    sleep(1 + Math.random() * 2);
    const destacados = consultar('/api/productos/impulsados', 'destacados');

    const catalogo = inicio.status === 200 ? inicio.json() : [];
    const impulsados = destacados.status === 200 ? destacados.json() : [];
    productos = [...new Set([...catalogo, ...impulsados].map((p) => p.id))];
  }

  if (productos.length > 0) {
    const id = productos[Math.floor(Math.random() * productos.length)];
    consultar(`/api/productos/${id}`, 'detalle');
  }

  sleep(2 + Math.random() * 4);
}
