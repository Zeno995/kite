#!/usr/bin/env python3
"""Estrae il testo completo di un task del piano in un file di brief.

Uso: python3 tool/sdd_task_brief.py E0.3 [out_dir]
Stampa il percorso del file scritto.
"""
import os, re, sys

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PLAN_DIR = os.path.join(REPO, 'docs/superpowers/plans/2026-09-04-kite-release-readiness')
WS = os.path.join(REPO, '.superpowers/sdd/2026-09-04-kite-release-readiness')

task_id = sys.argv[1]
out_dir = sys.argv[2] if len(sys.argv) > 2 else WS
epic = task_id.split('.')[0]
matches = [f for f in os.listdir(PLAN_DIR) if f.startswith(epic + '-')]
if not matches:
    sys.exit(f'nessuna sezione per {epic}')
path = os.path.join(PLAN_DIR, matches[0])
text = open(path).read()

m = re.search(rf'^#+\s*Task\s+{re.escape(task_id)}\s*[:—-].*$', text, re.M)
if not m:
    sys.exit(f'task {task_id} non trovato in {matches[0]}')
nxt = re.search(r'^#+\s*Task\s+E\d+\.\d+\s*[:—-]', text[m.end():], re.M)
body = text[m.start(): m.end() + nxt.start()] if nxt else text[m.start():]
body = re.sub(r'\n---\s*$', '', body.rstrip())

head_end = text.find('\n### Task')
header = text[:head_end] if head_end != -1 else ''

out = os.path.join(out_dir, f'{task_id}-brief.md')
with open(out, 'w') as f:
    f.write(f'# Brief — Task {task_id}\n\n')
    f.write('> Requisiti vincolanti: usa i valori, i nomi e il codice qui sotto alla lettera.\n')
    f.write(f'> Sezione completa dell\'epic (per contesto, NON leggerla tutta): `{os.path.relpath(path, REPO)}`\n\n')
    f.write('## Contesto dell\'epic\n\n')
    f.write(header.strip() + '\n\n')
    f.write('## Il task\n\n')
    f.write(body + '\n')
print(out)
