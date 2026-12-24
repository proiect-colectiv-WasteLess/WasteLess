import http from 'k6/http';
import { check } from 'k6';
import exec from 'k6/execution';

const base = __ENV.BASE_URL || 'http://127.0.0.1:18080';
const headers = { 'Content-Type': 'application/json' };

export const options = {
  scenarios: {
    discovery: {
      executor: 'constant-arrival-rate', exec: 'discover', rate: 50,
      timeUnit: '1s', duration: '60s', preAllocatedVUs: 20, maxVUs: 100,
    },
    orders: {
      executor: 'constant-arrival-rate', exec: 'orderAndCancel', rate: 10,
      timeUnit: '1s', duration: '60s', preAllocatedVUs: 15, maxVUs: 50,
    },
  },
  thresholds: {
    'http_req_duration{flow:discovery}': ['p(95)<300'],
    'http_req_duration{flow:order}': ['p(95)<500'],
    http_req_failed: ['rate<0.01'],
    checks: ['rate>0.99'],
    dropped_iterations: ['count<1'],
  },
  summaryTrendStats: ['avg', 'med', 'p(95)', 'p(99)', 'max'],
};

export function setup() {
  if (__ENV.ALLOW_SYNTHETIC_LOAD !== 'yes') {
    throw new Error('Set ALLOW_SYNTHETIC_LOAD=yes only for the isolated performance environment');
  }
  const login = http.post(base + '/api/v1/auth/login', JSON.stringify({
    email: 'noa@wasteless.app', password: 'WasteLess-Dev-Only-2026!'
  }), { headers });
  if (login.status !== 200) throw new Error('Demo login failed: ' + login.status);
  const token = login.json('accessToken');
  const deals = http.get(base + '/api/v1/offers/nearby?latitude=44.4268&longitude=26.1025&radiusKm=10&query=Perf%20bag&size=50');
  if (deals.status !== 200 || !deals.json('content')?.length) throw new Error('No synthetic offers');
  const offers = deals.json('content').map(item => item.id);
  // Warm the database, HTTP stack, and JIT before starting timed scenarios.
  for (let round = 0; round < 3; round++) {
    http.batch(Array.from({ length: 10 }, () => ({
      method: 'GET', url: base + '/api/v1/offers/nearby?latitude=44.4268&longitude=26.1025&radiusKm=10&category=bakery&size=20',
    })));
  }
  for (let index = 0; index < 5; index++) {
    const key = 'perf-warm-' + index + '-' + Date.now();
    const auth = { ...headers, Authorization: 'Bearer ' + token, 'Idempotency-Key': key };
    const order = http.post(base + '/api/v1/orders', JSON.stringify({
      offerId: offers[index % offers.length], quantity: 1, paymentMethod: 'CARD',
    }), { headers: auth });
    if (order.status !== 201) throw new Error('Warm-up order failed: ' + order.status);
    const cancel = http.post(base + '/api/v1/orders/' + encodeURIComponent(order.json('id')) + '/cancel',
      JSON.stringify({ reason: 'Performance warm-up' }),
      { headers: { ...auth, 'Idempotency-Key': key + '-cancel' } });
    if (cancel.status !== 200) throw new Error('Warm-up cancellation failed: ' + cancel.status);
  }
  return { token, offers };
}

export function discover() {
  const response = http.get(base + '/api/v1/offers/nearby?latitude=44.4268&longitude=26.1025&radiusKm=10&category=bakery&size=20',
    { tags: { flow: 'discovery' } });
  check(response, { 'nearby 200': r => r.status === 200 });
}

export function orderAndCancel(data) {
  const iteration = exec.scenario.iterationInTest;
  const key = 'perf-' + exec.vu.idInTest + '-' + iteration + '-' + Date.now();
  const auth = { ...headers, Authorization: 'Bearer ' + data.token, 'Idempotency-Key': key };
  const order = http.post(base + '/api/v1/orders', JSON.stringify({
    offerId: data.offers[iteration % data.offers.length], quantity: 1, paymentMethod: 'CARD',
  }), { headers: auth, tags: { flow: 'order' } });
  if (!check(order, { 'order 201': r => r.status === 201 })) return;
  const reference = order.json('id');
  const canceled = http.post(base + '/api/v1/orders/' + encodeURIComponent(reference) + '/cancel',
    JSON.stringify({ reason: 'Performance smoke' }),
    { headers: { ...auth, 'Idempotency-Key': key + '-cancel' }, tags: { flow: 'order' } });
  check(canceled, { 'cancel 200': r => r.status === 200 });
}

export function handleSummary(data) {
  // setup_data contains the ephemeral test access token; never include it in reports.
  const report = JSON.stringify({ metrics: data.metrics, state: data.state }, null, 2);
  return { stdout: report, 'performance-result.json': report };
}
