//This also came from the ai when queried, I'm unsure if the other file needs this or not

import http from 'k6/http';
import { check } from 'k6';
import { Trend } from 'k6/metrics';

const inferenceTime = new Trend('ai_inference_time');

const BASE_URL = __ENV.BASE_URL || 'http://localhost:11434';
const MODEL = __ENV.MODEL || 'llama3.2:1b';

const payload = JSON.stringify({
    model: MODEL,
    prompt: 'Explain what artificial intelligence is in 100 words.',
    stream: false,
    options: {
        temperature: 0.7,
        num_predict: 100
    }
});

export const options = {
    vus: Number(__ENV.VUS || 1),
    duration: __ENV.DURATION || '60s',

    thresholds: {
        http_req_failed: ['rate<0.01'],
        checks: ['rate>0.99']
    }
};

export default function () {
    const start = Date.now();

    const response = http.post(
        `${BASE_URL}/api/generate`,
        payload,
        {
            headers: {
                'Content-Type': 'application/json'
            },
            timeout: '180s'
        }
    );

    const elapsed = Date.now() - start;

    inferenceTime.add(elapsed);

    check(response, {
        'HTTP status is 200': (r) => r.status === 200,
        'Response contains generated text': (r) => {
            if (r.status !== 200) return false;

            try {
                const body = r.json();
                return typeof body.response === 'string'
                    && body.response.length > 0;
            } catch (e) {
                return false;
            }
        }
    });
}
