import json
import unittest
from unittest.mock import patch, MagicMock
import weekly_delivery as d

ITEM = {'tag':'v1.0.7','sha':'a'*40,'target':'linux-x64'}
RELEASE = {'tag_name':'v1.0.7','draft':False,'assets':[]}
BASE = {'schema':1,'repository':'tlolabs/ewaf','captured_at':'2026-11-13T00:00:00Z','entries':[]}

class DeliveryTests(unittest.TestCase):
    def test_requires_matching_published_release(self):
        api = MagicMock(repo='tlolabs/ewaf', root='repos/tlolabs/ewaf')
        for releases in ([], [dict(RELEASE, draft=True)], [dict(RELEASE, tag_name='v0.1.0')]):
            with self.subTest(releases=releases):
                api.pages.return_value = releases
                with patch.object(d.legacy.Gate, 'select', return_value=({'include': [ITEM]}, {})):
                    matrix, summary = d.select(api, 'v.*', ['linux-x64'], BASE)
                self.assertEqual(matrix, {'include': []})
                self.assertEqual(summary['deferred'], 1)
        api.request.assert_not_called()

    def test_linux_can_queue_without_other_platform_assets(self):
        api=MagicMock(repo='tlolabs/ewaf',root='repos/tlolabs/ewaf')
        api.pages.return_value=[dict(RELEASE,draft=True), RELEASE]
        with patch.object(d.legacy.Gate,'select',return_value=({'include':[ITEM]},{})) as select:
            self.assertEqual(d.select(api,'v.*',['linux-x64'],BASE)[0],{'include':[ITEM]})
            select.assert_called_once_with('v.*',['linux-x64'],baseline=BASE)
    def test_publication_uses_only_the_exact_smoke_job(self):
        api = MagicMock(repo='tlolabs/fillr', root='repos/tlolabs/fillr')
        failed = dict(ITEM, target='windows-arm64')
        api.pages.return_value = [
            dict(name='Smoke v1.0.7 (windows-arm64)', status='completed', conclusion='failure'),
            dict(name='Smoke v1.0.7 (linux-x64)', status='completed', conclusion='success'),
            dict(name='Smoke v1.0.8 (windows-arm64)', status='completed', conclusion='success'),
        ]
        self.assertFalse(d.smoke_allows_publish(api, failed, 42, 1))
        self.assertTrue(d.smoke_allows_publish(api, ITEM, 42, 1))
        api.pages.assert_called_with('repos/tlolabs/fillr/actions/runs/42/attempts/1/jobs', key='jobs')

    def test_publication_fails_closed_without_exact_completed_smoke(self):
        api = MagicMock(repo='tlolabs/fillr', root='repos/tlolabs/fillr')
        job = dict(name='Smoke v1.0.7 (linux-x64)', status='completed', conclusion='success')
        for jobs in ([], [job, job], [dict(job, status='in_progress')], [dict(job, conclusion=None)]):
            with self.subTest(jobs=jobs):
                api.pages.return_value = jobs
                with self.assertRaises(d.legacy.GateError):
                    d.smoke_allows_publish(api, ITEM, 42, 1)

    def test_skipped_publication_does_not_mark_failed_smoke_as_delivered(self):
        api = MagicMock(repo='tlolabs/fillr', root='repos/tlolabs/fillr')
        api.pages.return_value = [
            dict(name='Smoke v1.0.7 (linux-x64)', status='completed', conclusion='failure'),
            dict(name='Publish v1.0.7 (linux-x64)', status='completed', conclusion='success'),
        ]
        with patch.object(d.legacy.Gate, 'mark') as mark:
            self.assertEqual(d.finalize(api, {'include': [ITEM]}, 42, 1, 'url'), 1)
            self.assertEqual(mark.call_args.args[1], 'failure')

    def test_publish_not_smoke_controls_completion(self):
        api=MagicMock(repo='tlolabs/ewaf',root='repos/tlolabs/ewaf')
        for outcome in ('success','failure',None):
            api.pages.return_value=[{'name':'Smoke v1.0.7 (linux-x64)','status':'completed','conclusion':'success'},
                                    {'name':'Publish v1.0.7 (linux-x64)','status':'completed','conclusion':outcome}]
            with patch.object(d.legacy.Gate,'mark') as mark:
                self.assertEqual(d.finalize(api,{'include':[ITEM]},1,1,'url'),int(outcome!='success'))
                self.assertEqual(mark.call_args.args[1], 'success' if outcome=='success' else 'failure')
    def test_unstarted_work_keeps_recoverable_claim(self):
        api=MagicMock(repo='tlolabs/ewaf',root='repos/tlolabs/ewaf')
        api.pages.return_value=[]
        with patch.object(d.legacy.Gate,'mark') as mark:
            self.assertEqual(d.finalize(api,{'include':[ITEM]},1,1,'url'),1)
            mark.assert_not_called()
    def test_fillr_windows_requires_packaging_support(self):
        import base64
        api=MagicMock(repo='tlolabs/fillr',root='repos/tlolabs/fillr')
        for script,expected in [('param([switch]$SmokeOnly)',True),('old script',False)]:
            api.request.return_value={'encoding':'base64','content':base64.b64encode(script.encode()).decode()}
            self.assertEqual(d.ready_target(api,dict(ITEM,target='windows-x64')),expected)

    def test_fillr_stable_release_can_queue_windows_without_other_platform_assets(self):
        import base64
        item=dict(ITEM,target='windows-x64')
        api=MagicMock(repo='tlolabs/fillr',root='repos/tlolabs/fillr')
        api.pages.return_value=[dict(RELEASE, prerelease=False, name='FILLR 1.0.7')]
        api.request.return_value={'encoding':'base64','content':base64.b64encode(b'param([switch]$SmokeOnly)').decode()}
        with patch.object(d.legacy.Gate,'select',return_value=({'include':[item]},{})):
            self.assertEqual(d.select(api,'v.*',['windows-x64'],dict(BASE,repository=api.repo))[0],{'include':[item]})

if __name__=='__main__': unittest.main()
