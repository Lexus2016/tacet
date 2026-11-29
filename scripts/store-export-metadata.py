#!/usr/bin/env python3
"""Export editable store copy and check Apple's field limits.
Вивести редаговані тексти магазину й перевірити обмеження полів Apple.
"""
from pathlib import Path
import json
repo=Path(__file__).resolve().parents[1]
root=repo/'marketing/app-store84'
locales=json.loads((root/'locales.json').read_text())
checks=[]
for language,copy in locales.items():
    limits={'subtitle':30,'keywords':100,'promo':170,'description':4000}
    for field,limit in limits.items():
        if len(copy[field])>limit:raise ValueError(f'{language}/{field} exceeds {limit}')
    if len(copy['headline'])!=6 or len(copy['caption'])!=6:raise ValueError(f'{language}: six cards required')
    destination=root/'metadata'/copy['storeLocale'];destination.mkdir(parents=True,exist_ok=True)
    for field,name in [('description','description.txt'),('subtitle','subtitle.txt'),('keywords','keywords.txt'),('promo','promotional-text.txt')]:
        (destination/name).write_text(copy[field]+'\n')
    (destination/'name.txt').write_text('Tacet\n')
    checks.append({'language':language,'store_locale':copy['storeLocale'],'lengths':{field:len(copy[field]) for field in limits},'limits_passed':True})
(root/'evidence').mkdir(exist_ok=True)
(root/'evidence/metadata.json').write_text(json.dumps(checks,ensure_ascii=False,indent=2)+'\n')
print(json.dumps({'locales':len(checks),'fields':len(checks)*5,'limit_failures':0}))
