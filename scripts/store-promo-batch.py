#!/usr/bin/env python3
"""Run independent localized video checks, snapshots or renders with explicit receipts.
Виконати незалежні мовні перевірки, перегляди чи складання з явними результатами.
"""
from pathlib import Path
from concurrent.futures import ThreadPoolExecutor,as_completed
import subprocess,json,argparse,time,shutil
repo=Path(__file__).resolve().parents[1];root=repo/'marketing/app-store84/promo-v2';evidence=root/'evidence';evidence.mkdir(exist_ok=True)
parser=argparse.ArgumentParser();parser.add_argument('phase',choices=['check','snapshot','render']);parser.add_argument('languages',nargs='*');parser.add_argument('--workers',type=int,default=2);parser.add_argument('--finished',action='store_true');args=parser.parse_args()
languages=args.languages or list(json.loads((root/'copy.json').read_text()))
cli=['node',str(Path.home()/'.agents/skills/hyperframes/scripts/plugin-cli.mjs'),'--cli-version','0.9.106']
def run(lang):
 assert lang in json.loads((root/'copy.json').read_text())
 work=Path('/tmp')/f'tacet-premium-{lang}' if args.finished else Path('/tmp')/f'tacet-promo-v2-{lang}';out=evidence/'finished'/lang if args.finished else evidence/lang;out.mkdir(exist_ok=True)
 if args.phase=='check':
  deadline=time.monotonic()+300
  while not all((root/f'assets/raw/{lang}-{k}.png').exists() for k in ['raw','long','selected','short','translate-selected','translated']):
   if time.monotonic()>deadline:raise RuntimeError('Native captures missing: '+lang)
   time.sleep(1)
  if not args.finished:subprocess.run(['python3',str(repo/'scripts/store-promo-build.py'),lang,'--output',str(work)],check=True,capture_output=True,text=True)
  else:assert (work/'index.html').exists(),'Run store-promo-finish.py first'
  command=['check','--json'];result=out/'check.json'
 elif args.phase=='snapshot':command=['snapshot','--review','--json'];result=out/'snapshot.json'
 else:
  check=json.loads((out/'check.json').read_text());assert check['ok'],lang+' check failed'
  assert (out/'review-phone.jpg').exists(),lang+' snapshot missing'
  (root/'renders').mkdir(exist_ok=True);command=['render','--fps','30','--quality','delivery','-o',str(root/('renders/tacet-'+lang+'-'+('timed.mp4' if args.finished else 'promo-v2.mp4')))];result=out/'render.log'
 with result.open('w') as stdout,(out/(args.phase+'-stderr.log')).open('w') as stderr:
  p=subprocess.run(cli+command,cwd=work,stdout=stdout,stderr=stderr,timeout=300)
 if p.returncode:raise RuntimeError(lang+' '+args.phase+' failed; '+str(result))
 if args.phase=='check':
  r=json.loads(result.read_text());assert r['ok'],lang+' check returned false'
 if args.phase=='snapshot':
  r=json.loads(result.read_text());assert r['ok'];source=Path(r['outputDir'])
  for p in source.glob('review-*.jpg'):shutil.copy(p,out/p.name)
 return {'language':lang,'phase':args.phase,'ok':True,'receipt':str(result.relative_to(root))}
results=[]
with ThreadPoolExecutor(max_workers=(1 if args.phase=='render' else args.workers)) as pool:
 futures={pool.submit(run,k):k for k in languages}
 for f in as_completed(futures):
  try:r=f.result()
  except Exception as err:r={'language':futures[f],'phase':args.phase,'ok':False,'error':str(err)}
  results.append(r);print(json.dumps(r),flush=True)
((evidence/'finished' if args.finished else evidence)/(args.phase+'-batch.json')).write_text(json.dumps(results,ensure_ascii=False,indent=2)+'\n')
if not all(r['ok'] for r in results):raise SystemExit(1)
