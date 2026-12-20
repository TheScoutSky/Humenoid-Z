import copy
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
from bridge.service import Bridge, validate_response, strict_loads, single_instance, parse_generation
from urllib.error import HTTPError


def request():
    return {'version': 1, 'request_id': 'request_1', 'created': 1000, 'npc_id': 'npc-1',
            'player_id': 'p1', 'text': 'Thank you for helping.', 'context': {},
            'targets': {'p1': {'kind': 'player'}}}


def response():
    return {'dialogue': 'I appreciate that.', 'replace': False,
            'emotions': [{'emotion': 'happiness', 'delta': 2, 'evidence': 'Thank you'}],
            'relationship': {'delta': 1, 'evidence': 'Thank you'}, 'tasks': []}


class BridgeTests(unittest.TestCase):
    def test_new_schema_accepts_semantic_events_and_rejects_numeric_control(self):
        req=request()
        data={'dialogue':'Thank you.','replace':False,
              'emotion_events':[{'type':'felt_supported','evidence':'Thank you'}],
              'relationship':{'delta':0,'evidence':''},'tasks':[]}
        self.assertEqual(validate_response(data,req),data)
        candidate={'candidates':[{'finishReason':'STOP','content':{'parts':[{'text':json.dumps(data)}]}}]}
        self.assertEqual(parse_generation(candidate,req),data)
        data['emotion_events'][0]['delta']=50
        with self.assertRaises(ValueError):
            validate_response(data,req)

    def test_unverified_semantic_evidence_drops_only_optional_score_changes(self):
        req=request()
        data={'dialogue':'I can follow you.','replace':False,
              'emotion_events':[{'type':'felt_supported','evidence':'invented words'},
                                {'type':'shared_information','evidence':'Thank you'}],
              'relationship':{'delta':2,'evidence':'invented words'},'tasks':[]}
        candidate={'candidates':[{'finishReason':'STOP','content':{'parts':[{'text':json.dumps(data)}]}}]}
        answer=parse_generation(candidate,req)
        self.assertEqual(answer['dialogue'],'I can follow you.')
        self.assertEqual(answer['emotion_events'],[data['emotion_events'][1]])
        self.assertEqual(answer['relationship'],{'delta':0,'evidence':''})
        with self.assertRaisesRegex(ValueError,'emotion_evidence'):
            validate_response(data,req)

    def test_neutral_greeting_accepts_zero_delta_without_quote(self):
        req=request(); req['text']='Hi'
        r=response(); r['emotions'][0].update(delta=0,evidence='')
        r['relationship'].update(delta=0,evidence='')
        data={'candidates':[{'finishReason':'STOP','content':{'parts':[{'text':json.dumps(r)}]}}]}
        expected=copy.deepcopy(r); expected['emotions']=[]
        self.assertEqual(parse_generation(data,req),expected)
        r['emotions'][0]['delta']=1
        with self.assertRaisesRegex(ValueError,'emotion_evidence'):
            validate_response(r,req)

    def test_truncated_and_missing_candidates_are_distinguished(self):
        with self.assertRaisesRegex(ValueError,'output_truncated'):
            parse_generation({'candidates':[{'finishReason':'MAX_TOKENS'}]},request())
        with self.assertRaisesRegex(ValueError,'no_candidate'):
            parse_generation({'candidates':[]},request())

    def test_validation_diagnostic_excludes_untrusted_exception_text(self):
        with tempfile.TemporaryDirectory() as directory, patch.dict('os.environ', {'GEMINI_API_KEY':'test-only','GEMINI_MODEL':'test-model'}):
            folder=Path(directory); path=folder/'HumanNPC_Request.json'
            for detail,expected in [('emotion_evidence','emotion_evidence'),('private model or key text','envelope')]:
                path.write_text(json.dumps(request()))
                b=Bridge(folder,{})
                with patch.object(b,'generate',side_effect=ValueError(detail)):
                    b.step(1000)
                raw=(folder/'HumanNPC_Response.json').read_text()
                self.assertEqual(json.loads(raw)['error_detail'],expected)
                self.assertNotIn('private',raw)

    def test_single_instance_lock_and_release(self):
        with tempfile.TemporaryDirectory() as directory:
            with single_instance(directory):
                with self.assertRaises(RuntimeError):
                    with single_instance(directory):
                        pass
            with single_instance(directory):
                pass

    def test_http_failure_reports_safe_status_without_body(self):
        with tempfile.TemporaryDirectory() as directory, patch.dict('os.environ', {'GEMINI_API_KEY': 'test-only', 'GEMINI_MODEL': 'test-model'}):
            folder=Path(directory)
            (folder/'HumanNPC_Request.json').write_text(json.dumps(request()))
            for code in (429, 500, 502, 503, 504, 418):
                b=Bridge(folder,{})
                with patch.object(b,'generate',side_effect=HTTPError('https://example.invalid/secret',code,'secret detail',{},None)):
                    b.step(1000)
                raw=(folder/'HumanNPC_Response.json').read_text()
                self.assertEqual(json.loads(raw)['error_code'],'http_429' if code==429 else 'http_error')
                self.assertEqual(json.loads(raw)['http_status'],code)
                self.assertNotIn('secret',raw)
                self.assertIsNone(json.loads(raw)['result'])

    def test_missing_configuration_is_distinguished(self):
        with tempfile.TemporaryDirectory() as directory, patch.dict('os.environ', {}, clear=True):
            folder=Path(directory)
            (folder/'HumanNPC_Request.json').write_text(json.dumps(request()))
            b=Bridge(folder,{})
            b.step(1000)
            self.assertEqual(json.loads((folder/'HumanNPC_Response.json').read_text())['error_code'],'missing_key')

    def test_validate_rejects_unknown_targets_and_forged_evidence(self):
        r = response()
        self.assertEqual(validate_response(r, request()), r)
        r['emotions'][0]['evidence'] = 'fabricated'
        with self.assertRaises(ValueError):
            validate_response(r, request())
        r = response()
        r['tasks'] = [{'type': 'fetch', 'target_id': 'fake', 'npc_id': 'npc-1', 'player_id': 'p1', 'priority': 1, 'depends_on': 0}]
        with self.assertRaises(ValueError):
            validate_response(r, request())

    def test_invalid_json(self):
        for value in ('{"x":1,"x":2}', '{"x":NaN}', 'run_code()'):
            with self.assertRaises(ValueError):
                strict_loads(value)

    def test_offline_fallback_no_network_and_duplicate_suppression(self):
        with tempfile.TemporaryDirectory() as directory:
            folder = Path(directory)
            (folder / 'HumanNPC_Request.json').write_text(json.dumps(request()))
            b = Bridge(folder, {}, offline=True)
            with patch.object(b, 'generate', side_effect=AssertionError('network must not run')):
                self.assertTrue(b.step(1000))
                self.assertFalse(b.step(1001))
            answer = json.loads((folder / 'HumanNPC_Response.json').read_text())
            self.assertEqual(answer['status'], 'unavailable')
            self.assertIsNone(answer['result'])

    def test_partial_stale_and_oversized_requests_do_not_run(self):
        with tempfile.TemporaryDirectory() as directory:
            folder = Path(directory); path = folder / 'HumanNPC_Request.json'
            b = Bridge(folder, {}, offline=True)
            for text, now in (('{', 1000), (json.dumps(request()), 2000), ('x'*65537, 1000)):
                path.write_text(text)
                self.assertFalse(b.step(now))

    def test_success_rate_limit_and_timeout(self):
        with tempfile.TemporaryDirectory() as directory, patch.dict('os.environ', {'GEMINI_API_KEY': 'test-only', 'GEMINI_MODEL': 'test-model'}):
            folder = Path(directory); path = folder / 'HumanNPC_Request.json'
            b = Bridge(folder, {'requests_per_minute': 1})
            path.write_text(json.dumps(request()))
            with patch.object(b, 'generate', return_value=response()) as generate:
                self.assertTrue(b.step(1000)); self.assertEqual(generate.call_count, 1)
                r = request(); r['request_id'] = 'request_2'; path.write_text(json.dumps(r))
                b.step(1001)
                self.assertEqual(json.loads((folder / 'HumanNPC_Response.json').read_text())['status'], 'rate_limited')
            r['request_id'] = 'request_3'; r['created'] = 1100; path.write_text(json.dumps(r))
            with patch.object(b, 'generate', side_effect=TimeoutError):
                b.step(1100)
                self.assertEqual(json.loads((folder / 'HumanNPC_Response.json').read_text())['status'], 'unavailable')

    def test_default_budget_allows_quick_reply_and_more_than_100_total(self):
        with tempfile.TemporaryDirectory() as directory, patch.dict('os.environ', {'GEMINI_API_KEY': 'test-only', 'GEMINI_MODEL': 'test-model'}):
            folder = Path(directory); path = folder / 'HumanNPC_Request.json'
            b = Bridge(folder, {}); b.count = 100
            with patch.object(b, 'generate', return_value=response()) as generate:
                for i in range(2):
                    r=request(); r['request_id']=f'quick_{i}'; r['created']=1000+i*2
                    path.write_text(json.dumps(r)); b.step(1000+i*2)
                    answer=json.loads((folder/'HumanNPC_Response.json').read_text())
                    self.assertEqual(answer['status'], 'ok')
                self.assertEqual(generate.call_count, 2)

    def test_explicit_budgets_report_wait_or_session_cap_and_recover(self):
        with tempfile.TemporaryDirectory() as directory, patch.dict('os.environ', {'GEMINI_API_KEY': 'test-only', 'GEMINI_MODEL': 'test-model'}):
            folder=Path(directory); path=folder/'HumanNPC_Request.json'
            b=Bridge(folder, {'requests_per_minute': 1, 'max_requests_per_run': 2})
            with patch.object(b, 'generate', return_value=response()) as generate:
                for i,now in enumerate((1000,1002,1060,1120)):
                    r=request(); r['request_id']=f'budget_{i}'; r['created']=now
                    path.write_text(json.dumps(r)); b.step(now)
                    answer=json.loads((folder/'HumanNPC_Response.json').read_text())
                    if i==1:
                        self.assertEqual(answer['retry_after'],58)
                        self.assertEqual(answer['error_code'],'local_limit')
                    elif i==3:
                        self.assertEqual(answer['error_code'],'session_limit')
                    else:
                        self.assertEqual(answer['status'],'ok')
                self.assertEqual(generate.call_count,2)


if __name__ == '__main__':
    unittest.main()
