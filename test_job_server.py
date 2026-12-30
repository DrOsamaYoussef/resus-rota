"""The service and the engine, tested as the pair that ships.

On 30 December 2026 a pair was handed over that did not work together: the server
called `normalize_previous_family` and passed `previous_family=` into `solve`, and
the engine had neither - the field had been removed from the API on purpose. Every
POST /solve answered 400, and the deploy was rolled back.

So this test does not call a function: it starts the service, POSTs a month to it
the way the app does, and waits for the result. A pair that cannot build a month
through its own HTTP surface is not a pair, however green the unit tests are.
"""
import json
import threading
import time
import unittest
import urllib.request
from http.server import ThreadingHTTPServer

import job_server


def tiny_department():
    return {
        'shiftCodes': [{'code': 'D', 'start': '07:00', 'end': '19:00'},
                       {'code': 'E', 'start': '19:00', 'end': '07:00'}],
        'weekendDays': [5, 6],
        'coverage': {str(d): ['D'] for d in range(1, 29)},
        'rules': {'minRestHours': 11, 'searchBudgetMinutes': 0.1,
                  'searchBudgetAttempts': 2},
        'doctors': [{'id': 'a1', 'targetShifts': 14},
                    {'id': 'a2', 'targetShifts': 14}],
    }


class ServicePairTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.server = ThreadingHTTPServer(('127.0.0.1', 0), job_server.Handler)
        cls.port = cls.server.server_address[1]
        cls.thread = threading.Thread(target=cls.server.serve_forever, daemon=True)
        cls.thread.start()

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()

    def url(self, path):
        return f'http://127.0.0.1:{self.port}{path}'

    def test_health_reports_the_engine_the_app_compares(self):
        with urllib.request.urlopen(self.url('/health'), timeout=10) as response:
            body = json.load(response)
        self.assertTrue(body.get('ok'))
        self.assertIn('engineDigest', body)
        self.assertEqual(len(body['engineDigest']), 12)

    def test_a_month_is_built_through_the_service(self):
        payload = {'config': tiny_department(), 'year': 2027, 'month': 2,
                   'seed': 202702}
        request = urllib.request.Request(
            self.url('/solve'), data=json.dumps(payload).encode(),
            headers={'content-type': 'application/json'})
        with urllib.request.urlopen(request, timeout=20) as response:
            self.assertEqual(response.status, 202)
            job = json.load(response)['jobId']
        deadline = time.time() + 90
        body = {}
        while time.time() < deadline:
            with urllib.request.urlopen(self.url(f'/solve/{job}'), timeout=20) as r:
                body = json.load(r)
            if body.get('status') in ('done', 'error'):
                break
            time.sleep(0.5)
        self.assertEqual(body.get('status'), 'done', body.get('error'))
        self.assertIn('result', body)
        self.assertGreater(len(body['result'].get('assignments') or []), 0)


    def test_every_engine_name_the_server_calls_exists(self):
        # The mismatch that shipped was a name: the server called a function the
        # engine had stopped having. A pair that ships together is checked for
        # that here, so the next removal from the engine's API fails this test
        # instead of a deploy.
        import re
        source = open(job_server.__file__, encoding='utf-8').read()
        names = sorted(set(re.findall(r'cpsat_engine\.([A-Za-z_][A-Za-z0-9_]*)', source)))
        self.assertTrue(names)
        missing = [n for n in names if not hasattr(job_server.cpsat_engine, n)]
        self.assertEqual(missing, [], f'the server calls what the engine does not have: {missing}')

if __name__ == '__main__':
    unittest.main()
