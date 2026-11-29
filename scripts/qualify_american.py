#!/usr/bin/env python3
"""Replay the complete American/Bermudan qualification corpus at one revision.

Runs every frozen scorer campaign (American, cash, Bermudan, piecewise and
Greek families; primary/loose criteria; initial/refined grids) and the three
30-row implied-volatility settings with already-built test executables, then
compares complete runtime payloads with a retained qualification directory.

Scorers read committed reference evidence; no reference is regenerated here.
Payload identity is a replay/provenance control over the retained independent
scores, not a new accuracy proof. Every comparison is recorded; any mismatch,
incomplete scorer or missing retained file makes the run fail after the record
is written. The output directory must not exist.
"""
import argparse
import concurrent.futures
import hashlib
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[1]
FAMILIES = [
    ('american', 'check_american_runtime.py', 'american_pricing'),
    ('cash', 'check_american_cash.py', 'american_cash'),
    ('bermudan', 'check_bermudan.py', 'bermudan'),
    ('piecewise', 'check_american_piecewise.py', 'american_piecewise'),
    ('greeks', 'check_american_greeks.py', 'american_greeks'),
]
MODES = ('primary', 'loose')
GRIDS = (False, True)
IV_SETTINGS = [('initial', '0.05', '2'), ('refined', '0.05', '3'), ('tight', '0.005', '3')]
BINARIES = [b for _, _, b in FAMILIES] + ['american_iv']
TIMEOUT = 2400


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def atomic_json(path, data):
    temporary = path.with_name(path.name + '.' + str(os.getpid()) + '.tmp')
    temporary.write_text(json.dumps(data, indent=2, sort_keys=True) + '\n')
    temporary.replace(path)


def jobs():
    return [(f, s, b, m, g) for f, s, b in FAMILIES for m in MODES for g in GRIDS]


def key(family, mode, refined):
    return f'{family}-{mode}-{refined}'


def run_scorer(out, binaries, family, script, binary, mode, refined):
    name = key(family, mode, refined)
    destination = out / name
    command = ['python3', str(ROOT / 'scripts' / script), '--executable',
               str(binaries[binary]), '--mode', mode, '--output', str(destination)]
    if refined:
        command.append('--refined')
    start = time.monotonic()
    with (out / (name + '.log')).open('w') as log:
        status = subprocess.run(command, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT,
                                timeout=TIMEOUT).returncode
    elapsed = time.monotonic() - start
    report_path = destination / 'results.json'
    report = json.loads(report_path.read_text()) if report_path.is_file() else None
    return name, dict(status=status, elapsed_seconds=round(elapsed, 3),
                      complete=bool(report and report.get('complete')),
                      rows=len(report['rows']) if report else None,
                      counts=report['counts'] if report else None)


def compare_scorer(out, baseline, name):
    """Return mismatch reasons for one setting; empty means identical payloads."""
    reasons = []
    left, right = baseline / (name + '-candidate'), out / name
    for file in ('stdout.tsv', 'stdout.tsv.stderr', 'results.json'):
        if not (left / file).is_file():
            reasons.append('missing retained ' + file)
        if not (right / file).is_file():
            reasons.append('missing replay ' + file)
    if reasons:
        return reasons
    for file in ('stdout.tsv', 'stdout.tsv.stderr'):
        if (left / file).read_bytes() != (right / file).read_bytes():
            reasons.append(file + ' bytes differ')
    a = json.loads((left / 'results.json').read_text())
    b = json.loads((right / 'results.json').read_text())
    if a['rows'] != b['rows']:
        reasons.append('scored rows differ')
    if a['counts'] != b['counts']:
        reasons.append('counts differ')
    return reasons


def run_iv(out, baseline, binary, label, width, expansions):
    log, err = out / f'iv-{label}.log', out / f'iv-{label}.stderr'
    start = time.monotonic()
    with log.open('w') as o, err.open('w') as e:
        status = subprocess.run([str(binary), str(ROOT / 'docs/evidence/american-iv/references.tsv'),
                                 'all', width, expansions], stdout=o, stderr=e,
                                timeout=TIMEOUT).returncode
    elapsed = time.monotonic() - start
    retained = baseline / f'iv-{label}-candidate.log'
    record = dict(status=status, elapsed_seconds=round(elapsed, 3), width=width,
                  expansions=expansions, log_sha256=sha(log))
    if not retained.is_file():
        record['mismatch'] = ['missing retained log']
        return label, record
    # Acceptance counts differ by setting (initial retains explicit refusals);
    # identity with the retained outcomes is the gate, not a fixed minimum.
    comparison = subprocess.run(['python3', str(ROOT / 'scripts/american_iv_campaign.py'),
                                 '--same', str(retained), str(log)],
                                capture_output=True, text=True)
    (out / f'iv-{label}-comparison.json').write_text(comparison.stdout)
    record['comparison_status'] = comparison.returncode
    record['retained_sha256'] = sha(retained)
    record['bytes_identical'] = retained.read_bytes() == log.read_bytes()
    mismatch = []
    if status:
        mismatch.append(f'inverse executable status {status}')
    if comparison.returncode:
        mismatch.append('american_iv_campaign.py --same rejected: ' + comparison.stderr.strip()[-400:])
    if not record['bytes_identical']:
        mismatch.append('IV log bytes differ')
    if comparison.returncode == 0:
        record['summary'] = json.loads(comparison.stdout)
    record['mismatch'] = mismatch
    return label, record


def toolchain():
    def capture(args):
        try:
            return subprocess.check_output(args, cwd=ROOT, text=True, stderr=subprocess.STDOUT).strip()
        except (OSError, subprocess.CalledProcessError) as error:
            return 'unavailable: ' + str(error)
    return dict(platform=platform.platform(), machine=platform.machine(), python=sys.version,
                ocaml=capture(['ocamlopt', '-version']),
                flambda=capture(['ocamlopt', '-config-var', 'flambda']))


def main():
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--version', action='version', version='american qualification replay 1')
    parser.add_argument('--build', type=Path, default=ROOT / '_build/default/test',
                        help='directory containing the built test executables')
    parser.add_argument('--baseline', type=Path, required=True,
                        help='retained qualification directory with *-candidate outputs')
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--workers', type=int, default=2)
    args = parser.parse_args()
    if args.workers < 1:
        parser.error('--workers must be positive')
    if args.output.exists():
        parser.error('output directory already exists; use a fresh destination')
    if not args.baseline.is_dir():
        parser.error('baseline directory does not exist')
    missing = [b for b in BINARIES if not (args.build / (b + '.exe')).is_file()]
    if missing:
        parser.error('missing executables: ' + ', '.join(missing))
    out = args.output.resolve()
    out.mkdir(parents=True)
    # Copy binaries first so a concurrent rebuild cannot change the replayed program.
    binaries = {}
    directory = out / 'bin'
    directory.mkdir()
    for name in BINARIES:
        destination = directory / (name + '.exe')
        shutil.copyfile(args.build / (name + '.exe'), destination)
        destination.chmod(0o755)
        binaries[name] = destination
    identity = dict(commit=subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=ROOT, text=True).strip(),
                    worktree_clean=subprocess.check_output(['git', 'status', '--porcelain', '--untracked-files=no'],
                                                           cwd=ROOT, text=True) == '',
                    binaries={n: sha(p) for n, p in binaries.items()},
                    baseline=str(args.baseline.resolve()), toolchain=toolchain(),
                    load_before=os.getloadavg(), started=time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime()))
    atomic_json(out / 'manifest.json', identity)
    scorers = {}
    with concurrent.futures.ThreadPoolExecutor(max_workers=args.workers) as pool:
        pending = [pool.submit(run_scorer, out, binaries, *job) for job in jobs()]
        for future in concurrent.futures.as_completed(pending):
            name, record = future.result()
            scorers[name] = record
            print(name, 'complete' if record['complete'] else 'INCOMPLETE', flush=True)
    failures = []
    for name in sorted(scorers):
        record = scorers[name]
        reasons = [] if record['complete'] and record['status'] == 0 else [
            f"scorer status {record['status']}, complete={record['complete']}"]
        reasons += compare_scorer(out, args.baseline, name)
        record['mismatch'] = reasons
        failures += [f'{name}: {r}' for r in reasons]
    inverses = {}
    for label, width, expansions in IV_SETTINGS:
        label, record = run_iv(out, args.baseline, binaries['american_iv'], label, width, expansions)
        inverses[label] = record
        failures += [f'iv-{label}: {r}' for r in record['mismatch']]
        print('iv', label, 'identical' if not record['mismatch'] else 'MISMATCH', flush=True)
    for name, path in binaries.items():
        if sha(path) != identity['binaries'][name]:
            failures.append(name + ': replayed binary changed during the run')
    price_rows = sum(r['rows'] or 0 for n, r in scorers.items() if not n.startswith('greeks-'))
    greek_rows = sum(r['rows'] or 0 for n, r in scorers.items() if n.startswith('greeks-'))
    summary = dict(complete=not failures, failures=failures, scorers=scorers, inverses=inverses,
                   price_outcomes=price_rows, greek_rows=greek_rows, inverse_settings=len(inverses),
                   load_after=os.getloadavg(),
                   finished=time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime()))
    atomic_json(out / 'complete.json', summary)
    print(json.dumps(dict(complete=summary['complete'], price_outcomes=price_rows,
                          greek_rows=greek_rows, failures=len(failures))))
    return 0 if not failures else 1


if __name__ == '__main__':
    sys.exit(main())
