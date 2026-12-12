#!/usr/bin/env python3
"""Select weekly packages for published releases and record delivery outcomes."""
import argparse
import base64
import json
import os
import re
import sys
import weekly_release_smoke as legacy


def ready_target(api, item):
    if api.repo.lower().endswith('/fillr') and item['target'].startswith('windows'):
        source = api.request(f"{api.root}/contents/script/release_windows.ps1?ref={item['sha']}")
        if source.get('encoding') != 'base64':
            raise legacy.GateError('Unexpected packaging script encoding')
        content = base64.b64decode(source['content'], validate=False).decode('utf-8')
        return bool(re.search(r'\[switch\]\s*\$SmokeOnly', content))
    return True


def select(api, pattern, targets, baseline):
    gate = legacy.Gate(api)
    legacy.validate_baseline(baseline, api.repo)
    published_tags = set()
    for release in api.pages(f'{api.root}/releases'):
        if release.get('draft') is not False:
            continue
        tag = release.get('tag_name')
        if tag in published_tags:
            raise legacy.GateError('Ambiguous release tag')
        published_tags.add(tag)
    matrix, _ = gate.select(pattern, targets, baseline=baseline)
    selected = []
    deferred = 0
    for item in matrix['include']:
        if item['tag'] not in published_tags or not ready_target(api, item):
            deferred += 1
            print(f"Waiting for release prerequisites: {item['tag']} ({item['target']})", file=sys.stderr)
            continue
        selected.append(item)
    return {'include': selected}, {'new': len(selected), 'deferred': deferred}


def matching_jobs(jobs, phase, item):
    name = f"{phase} {item['tag']} ({item['target']})"
    return [job for job in jobs if job.get('name') == name]


def smoke_allows_publish(api, item, run, attempt):
    item = legacy.validate_item(item)
    smoke = matching_jobs(
        api.pages(f'{api.root}/actions/runs/{run}/attempts/{attempt}/jobs', key='jobs'),
        'Smoke', item,
    )
    if len(smoke) != 1 or smoke[0].get('status') != 'completed':
        raise legacy.GateError('Expected exactly one completed matching Smoke job')
    result = smoke[0].get('conclusion')
    if not isinstance(result, str) or not result:
        raise legacy.GateError('Matching Smoke job has no conclusion')
    if result != 'success':
        print(f"Skipping publication for {item['tag']} ({item['target']}): native smoke {result}.")
    return result == 'success'


def finalize(api, matrix, run, attempt, url):
    jobs = list(api.pages(f'{api.root}/actions/runs/{run}/attempts/{attempt}/jobs', key='jobs'))
    gate = legacy.Gate(api)
    failures = 0
    for item in legacy.validate_matrix(matrix):
        smoke = matching_jobs(jobs, 'Smoke', item)
        if not smoke or (len(smoke) == 1 and legacy.job_proven_unstarted(smoke[0])):
            # Keep original pending provenance so the established gate can
            # recover provably unexecuted work, not retry an attempted build.
            failures += 1
            continue
        matches = matching_jobs(jobs, 'Publish', item)
        success = (len(smoke) == 1 and smoke[0].get('status') == 'completed'
                   and smoke[0].get('conclusion') == 'success' and len(matches) == 1 and matches[0].get('status') == 'completed' and matches[0].get('conclusion') == 'success')
        gate.mark(item, 'success' if success else 'failure',
                  'Verified native package published' if success else 'Delivery incomplete; inspect before any explicit retry', url)
        failures += not success
    return failures


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('command', choices=['select', 'check-smoke', 'finalize'])
    parser.add_argument('--pattern')
    parser.add_argument('--targets')
    parser.add_argument('--baseline-file')
    parser.add_argument('--claim', action='store_true')
    args = parser.parse_args()
    api = legacy.GitHub(os.environ['GITHUB_REPOSITORY'])
    if args.command == 'select':
        matrix, summary = select(api, args.pattern, legacy.parse_targets(args.targets),
                                 legacy.load_baseline(args.baseline_file, api.repo))
        if args.claim:
            if os.environ.get('GITHUB_EVENT_NAME') != 'schedule' or os.environ.get('GITHUB_RUN_ATTEMPT') != '1':
                raise legacy.GateError('Claims require a first scheduled attempt')
            _, _, url = legacy.current_run(api)
            for item in matrix['include']:
                legacy.Gate(api).mark(item, 'pending', 'Claimed for native package delivery', url)
        legacy.emit_outputs(matrix, summary)
        return 0
    run, attempt, url = legacy.current_run(api)
    if os.environ.get('GITHUB_EVENT_NAME') != 'schedule' or attempt != 1:
        raise legacy.GateError('Delivery checks require a first scheduled attempt')
    if args.command == 'check-smoke':
        item = {'tag': os.environ['PACKAGE_TAG'], 'sha': os.environ['PACKAGE_SHA'],
                'target': os.environ['PACKAGE_TARGET']}
        publish = smoke_allows_publish(api, item, run, attempt)
        with open(os.environ['GITHUB_OUTPUT'], 'a', encoding='utf-8') as output:
            output.write(f"publish={str(publish).lower()}\n")
        return 0
    return int(bool(finalize(api, json.loads(os.environ['SMOKE_MATRIX']), run, attempt, url)))


if __name__ == '__main__':
    try:
        sys.exit(main())
    except (legacy.GateError, ValueError, KeyError) as error:
        print(f'Delivery gate failed: {error}', file=sys.stderr)
        sys.exit(1)
