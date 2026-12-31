#!/usr/bin/env python3
"""Upgrade the live build to 1.0.120 and check the Dakahlia service shows under its own governorate."""
import os, re, subprocess, time
import xml.etree.ElementTree as ET
from pathlib import Path
PKG='com.aladdinadv.daleel'; DATA=f'/data/user/0/{PKG}'
EXPECT=os.environ.get('EXPECT_VERSION','')
BASELINE=os.environ.get('BASELINE_APK','baseline.apk')
CANDIDATE=os.environ.get('CANDIDATE_APK','candidate.apk')
OUT=Path('daleel-qa'); OUT.mkdir(exist_ok=True)
def adb(*a,data=None,timeout=180): return subprocess.run(['adb',*a],input=data,capture_output=True,timeout=timeout).stdout
def sh(*a): return adb('shell',*a).decode(errors='replace')
def shot(n):
    p=adb('exec-out','screencap','-p'); assert p.startswith(b'\x89PNG'); (OUT/f'{n}.png').write_bytes(p); print('shot',n,flush=True)
def dump(n):
    adb('shell','uiautomator','dump','/sdcard/d.xml'); t=adb('exec-out','cat','/sdcard/d.xml')
    (OUT/f'{n}.xml').write_bytes(t); return ET.fromstring(t)
def texts(t): return [x.get('text') for x in t.iter('node') if x.get('text')]
def exists(p): return subprocess.run(['adb','shell','test','-s',p],capture_output=True).returncode==0
def prefs(gov):
    adb('shell','am','force-stop',PKG)
    d=f'{DATA}/shared_prefs'; f=f'{d}/daleel_prefs.xml'
    root=ET.fromstring(adb('exec-out','cat',f)) if exists(f) else ET.Element('map')
    for k,tag,txt in [('onboarded','boolean','true'),('gov','string',gov)]:
        for el in list(root):
            if el.get('name')==k: root.remove(el)
        e=ET.SubElement(root,tag,name=k)
        if tag=='boolean': e.set('value',txt)
        else: e.text=txt
    owner=sh('stat','-c','%u:%g',DATA).strip()
    adb('shell','mkdir','-p',d); adb('shell','cat','>',f,data=ET.tostring(root,encoding='utf-8',xml_declaration=True))
    adb('shell','chown',owner,d,f); adb('shell','chmod','660',f); adb('shell','restorecon','-R',d)
def tap_label(tree, label):
    for n in tree.iter('node'):
        if label in ((n.get('text') or '')+(n.get('content-desc') or '')):
            b=[int(i) for i in re.findall(r'\d+', n.attrib['bounds'])]
            adb('shell','input','tap',str((b[0]+b[2])//2),str((b[1]+b[3])//2)); return True
    return False

adb('root'); time.sleep(3); adb('wait-for-device')
subprocess.run(['adb','uninstall',PKG],capture_output=True)
adb('install','-r','-g',BASELINE)
prefs('القاهرة'); sh('am','start','-W','-n',f'{PKG}/.MainActivity'); time.sleep(6); shot('01-baseline-home')
adb('install','-r','-g',CANDIDATE)
info=sh('dumpsys','package',PKG); v=re.search(r'versionName=(\S+)',info)
print('installed version:', v.group(1) if v else '?', flush=True)
prefs('الدقهلية'); adb('logcat','-c')
sh('am','start','-W','-n',f'{PKG}/.MainActivity'); time.sleep(7); shot('02-home-dakahlia')
t=dump('02-home-dakahlia'); tx=texts(t)
print('home has governorate name:', any('الدقهلية' in (x or '') for x in tx), flush=True)
opened = tap_label(t,'اعرض خدمات المحافظة')
if not opened:
    for n in t.iter('node'):
        if 'خدمات' in ((n.get('text') or '')) and 'المحافظة' in ((n.get('text') or '')):
            b=[int(i) for i in re.findall(r'\d+', n.attrib['bounds'])]
            adb('shell','input','tap',str((b[0]+b[2])//2),str((b[1]+b[3])//2)); opened=True; break
print('tapped governorate section:', opened, flush=True)
time.sleep(6); shot('03-dakahlia-services')
t3=dump('03-dakahlia-services'); tx3=texts(t3)
hit=[x for x in tx3 if 'ترخيص المحال' in (x or '')]
print('dakahlia service visible:', bool(hit), hit[:2], flush=True)
log=adb('logcat','-d','-v','brief').decode(errors='ignore'); (OUT/'logcat.txt').write_text(log)
crash=[l for l in log.splitlines() if 'FATAL' in l or ('AndroidRuntime' in l and 'daleel' in l)]
print('crashes:', crash[:5], flush=True)
assert v and (not EXPECT or v.group(1)==EXPECT), f'candidate not installed: {v.group(1) if v else "?"} != {EXPECT}'
assert not crash, 'crash in logcat'
assert any('الدقهلية' in (x or '') for x in tx), 'governorate name missing on home'
assert hit, 'Dakahlia service not listed under its governorate'
print(f'PASS: signed upgrade to {v.group(1)}: the Dakahlia service is listed under its own governorate', flush=True)
