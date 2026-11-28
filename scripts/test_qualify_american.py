#!/usr/bin/env python3
"""Failure controls for the American qualification replay comparison."""
import json
from pathlib import Path
import tempfile
import unittest
from qualify_american import compare_scorer, jobs, key, IV_SETTINGS


def write(directory, stdout='a\tpass\n', stderr='', rows=None, counts=None):
    directory.mkdir(parents=True)
    (directory / 'stdout.tsv').write_text(stdout)
    (directory / 'stdout.tsv.stderr').write_text(stderr)
    (directory / 'results.json').write_text(json.dumps(dict(
        complete=True, rows=rows if rows is not None else [dict(id='a')],
        counts=counts if counts is not None else dict(passed=1))))


class Controls(unittest.TestCase):
    def test_complete_campaign_inventory(self):
        names = [key(f, m, g) for f, _, _, m, g in jobs()]
        self.assertEqual(len(names), 20)
        self.assertEqual(len(set(names)), 20)
        self.assertEqual([label for label, _, _ in IV_SETTINGS], ['initial', 'refined', 'tight'])

    def test_identity_and_rejections(self):
        with tempfile.TemporaryDirectory() as tmp:
            base, out = Path(tmp) / 'base', Path(tmp) / 'out'
            write(base / 'x-candidate')
            write(out / 'x')
            self.assertEqual(compare_scorer(out, base, 'x'), [])
            variants = [
                (dict(stdout='a\tfail\n'), 'stdout.tsv bytes differ'),
                (dict(stderr='warning\n'), 'stdout.tsv.stderr bytes differ'),
                (dict(rows=[dict(id='b')]), 'scored rows differ'),
                (dict(counts=dict(passed=0)), 'counts differ'),
            ]
            for index, (change, reason) in enumerate(variants):
                name = f'y{index}'
                write(base / (name + '-candidate'))
                write(out / name, **change)
                with self.subTest(reason=reason):
                    self.assertIn(reason, compare_scorer(out, base, name))
            write(out / 'missing')
            self.assertIn('missing retained stdout.tsv', compare_scorer(out, base, 'missing'))
            write(base / 'absent-candidate')
            self.assertIn('missing replay results.json', compare_scorer(out, base, 'absent'))


if __name__ == '__main__':
    unittest.main()
