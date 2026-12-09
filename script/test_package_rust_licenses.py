import json
import pathlib
import tempfile
import unittest
from unittest.mock import patch

from package_rust_licenses import collect


class RustLicenseCollectionTests(unittest.TestCase):
    def collect(self, name, version, bundled_notice=None):
        with tempfile.TemporaryDirectory() as temporary:
            root = pathlib.Path(temporary)
            if bundled_notice is not None:
                (root / 'LICENSE').write_text(bundled_notice, encoding='utf-8')
            package = {
                'id': name,
                'name': name,
                'version': version,
                'source': 'registry+https://github.com/rust-lang/crates.io-index',
                'repository': 'https://github.com/madsmtm/objc2',
                'license': 'Zlib OR Apache-2.0 OR MIT',
                'manifest_path': str(root / 'Cargo.toml'),
            }
            metadata = {
                'packages': [package],
                'workspace_members': [name],
                'resolve': {'nodes': [{'id': name, 'deps': []}]},
            }
            with patch('package_rust_licenses.subprocess.check_output',
                       return_value=json.dumps(metadata)):
                return collect([root / 'Cargo.toml'], ['aarch64-apple-darwin'])

    def test_known_archives_include_upstream_licenses(self):
        for name in ('objc2-core-foundation', 'objc2-core-services'):
            with self.subTest(name=name):
                result = self.collect(name, '0.3.2')
                self.assertIn('Apache License', result)
                self.assertIn('7b1abfd750a2cacaea71d6a56ecfb83cb7de560b', result)

    def test_new_versions_without_notices_fail(self):
        with self.assertRaisesRegex(ValueError, 'Missing license declaration/text'):
            self.collect('objc2-core-foundation', '0.3.3')

    def test_bundled_notice_takes_precedence(self):
        result = self.collect('objc2-core-foundation', '0.3.2', bundled_notice='Archive notice')
        self.assertIn('Archive notice', result)
        self.assertNotIn('LICENSE-APACHE-2.0.txt', result)
