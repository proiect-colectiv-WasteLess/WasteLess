import http from 'k6/http';
import { check } from 'k6';
import { Rate } from 'k6/metrics';
import exec from 'k6/execution';

const baseUrl = __ENV.BASE_URL || 'http://127.0.0.1:8080';
const failures = new Rate('scenario_errors');

export const options = {
  scenarios: {
    nearby: {
      executor: 'constant-arrival-rate', rate: 50, timeUnit: '1s',
      duration: '60s', preAllocatedVUs: 20, maxVUs: 75, exec: 'nearby',
    },
    orders: {
      executor: 'constant-arrival-rate', rate: 5, timeUnit: '1s',
      duration: '60s', preAllocatedVUs: 10, maxVUs: 30, exec: 'order',
    },
  },
  thresholds: {
    'http_req_duration{flow:nearby}': ['p(95)<300'],
    'http_req_duration{flow:order}': ['p(95)<500'],
    scenario_errors: ['rate<0.01'],
    dropped_iterations: ['count==0'],
  },
};

export function setup() {
  if (!__ENV.CLIENT_TOKEN || !__ENV.OFFER_ID || !__ENV.RUN_ID) {
    throw new Error('Provide CLIENT_TOKEN, OFFER_ID and a fresh RUN_ID for the scratch deployment.');
  }
}

export function nearby() {
  const response = http.get(
    baseUrl + '/api/v1/offers/nearby?latitude=44.4268&longitude=26.1025&radiusKm=5&category=bakery',
    { tags: { flow: 'nearby' } },
  );
  failures.add(!check(response, { 'nearby succeeded': (r) => r.status === 200 }));
}

export function order() {
  const key = __ENV.RUN_ID + '-' + exec.scenario.iterationInTest;
  const headers = {
    Authorization: 'Bearer ' + __ENV.CLIENT_TOKEN,
    'Content-Type': 'application/json',
    'Idempotency-Key': key + '-place',
  };
  const tags = { flow: 'order' };
  const placed = http.post(
    baseUrl + '/api/v1/orders',
    JSON.stringify({ offerId: __ENV.OFFER_ID, quantity: 1, paymentMethod: 'CARD' }),
    { headers, tags },
  );
  const created = check(placed, { 'order created': (r) => r.status === 201 });
  failures.add(!created);
  if (!created) return;

  const id = placed.json('id');
  if (typeof id !== 'string' || id.length === 0) {
    failures.add(true);
    return;
  }
  headers['Idempotency-Key'] = key + '-cancel';
  const canceled = http.post(
    baseUrl + '/api/v1/orders/' + encodeURIComponent(id) + '/cancel',
    JSON.stringify({ reason: 'Performance smoke fixture' }),
    { headers, tags },
  );
  failures.add(!check(canceled, { 'order canceled': (r) => r.status === 200 }));
}
