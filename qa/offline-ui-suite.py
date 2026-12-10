#!/usr/bin/env python3
"""Offline UI smoke suite. All screen contents and details stay in encrypted evidence."""
import json, os, re, subprocess, time, traceback, xml.etree.ElementTree as ET
from pathlib import Path
import struct
evidence = Path(os.environ["RUNNER_TEMP"])/"qa-evidence"
evidence.mkdir(mode=0o700, exist_ok=True)
pkg = "com.lusanstudios.survivalatlas"
results = []
title = "Observa las formas de las nubes"

def adb(*args, timeout=30):
    return subprocess.check_output(["adb",*args],stderr=subprocess.STDOUT,timeout=timeout)
def shell(*args):
    return adb("shell",*args)
def tree():
    for _ in range(3):
        try:
            shell("uiautomator","dump","/sdcard/qa-tree.xml")
            return ET.fromstring(adb("exec-out","cat","/sdcard/qa-tree.xml"))
        except (subprocess.SubprocessError, ET.ParseError):
            time.sleep(1)
    raise RuntimeError("UI hierarchy unavailable")
def bounds(n):
    return tuple(map(int,re.findall(r"\d+",n.attrib["bounds"])))
def label(n):
    return [n.get("text",""),n.get("content-desc","")]
def find(t, what, contains=False):
    for n in t.iter("node"):
        if any((what.casefold() in a.casefold() if contains else a.casefold()==what.casefold()) for a in label(n)):
            x1,y1,x2,y2=bounds(n)
            if x2>x1 and y2>y1 and n.get("visible-to-user","true")!="false":
                return n
    return None
def dims(t):
    nodes=list(t.iter("node"))
    return max(bounds(n)[2] for n in nodes), max(bounds(n)[3] for n in nodes)
def swipe(t, reverse=False):
    w,h=dims(t)
    a,b=(.31,.74) if reverse else (.74,.31)
    shell("input","swipe",str(w//2),str(int(h*a)),str(w//2),str(int(h*b)),"430")
    time.sleep(.5)
def locate(what, contains=False, scrolls=0, reverse=False):
    for i in range(scrolls+1):
        t=tree()
        n=find(t,what,contains)
        if n is not None: return n
        if i<scrolls: swipe(t,reverse)
    raise AssertionError("Selector not found: "+what)
def tap(what,contains=False,scrolls=0):
    a,b,c,d=bounds(locate(what,contains,scrolls))
    shell("input","tap",str((a+c)//2),str((b+d)//2))
    time.sleep(.8)
def back():
    shell("input","keyevent","KEYCODE_BACK")
    time.sleep(.7)
def capture(name):
    png=adb("exec-out","screencap","-p",timeout=15)
    assert png.startswith(b"\x89PNG\r\n\x1a\n")
    (evidence/(name+".png")).write_bytes(png)
    t=tree()
    ET.ElementTree(t).write(evidence/(name+".xml"),encoding="utf-8")
    return t
def home():
    shell("am","force-stop",pkg)
    shell("monkey","-p",pkg,"-c","android.intent.category.LAUNCHER","1")
    time.sleep(3)
    locate("Buscar fichas",scrolls=1)
def case(name,fn):
    try:
        home()
        fn()
        results.append({"case":name,"status":"PASS"})
        print("QA_CASE "+name+" PASS",flush=True)
    except Exception as e:
        results.append({"case":name,"status":"NEEDS_REVIEW","error":str(e),"trace":traceback.format_exc()})
        print("QA_CASE "+name+" NEEDS_REVIEW",flush=True)
        try: capture(name+"-failure")
        except Exception: pass

def open_entry():
    tap("Explorar")
    locate("205 fichas",contains=True)
    tap("Buscar fichas")
    t=tree()
    field=next((n for n in t.iter("node") if n.get("class")=="android.widget.EditText"),None)
    if field is None: raise AssertionError("Search edit field not available")
    a,b,c,d=bounds(field)
    shell("input","tap",str((a+c)//2),str((b+d)//2))
    shell("input","text","nubes")
    time.sleep(1.5)
    t=tree()
    if not any(n.get("class")=="android.widget.EditText" and "nubes" in n.get("text","").lower() for n in t.iter("node")):
        raise AssertionError("Search query not retained")
    if "mInputShown=true" in shell("dumpsys","input_method").decode(errors="replace"): back()
    capture("search-results")
    tap(title,scrolls=5)
    locate(title,scrolls=1)
    capture("entry-top")
def categories():
    tap("Explorar")
    locate("205 fichas",contains=True,scrolls=2)
    capture("explore-catalog")
    tap("Mostrar lista")
    capture("explore-list")
    # Open a category only if the expected exact label is present.
    tap("Agua",scrolls=8)
    locate("Buscar en esta guía",scrolls=3)
    capture("category")
def search_save():
    open_entry()
    tap("Guardar ficha")
    locate("Quitar de guardados")
    home()
    tap("Guardados")
    locate(title,scrolls=6)
    capture("saved-after-restart")
    tap(title,scrolls=2)
    tap("Quitar de guardados")
    locate("Guardar ficha")
def guided():
    open_entry()
    tap("Índice de la ficha")
    capture("entry-index")
    tap("Guía")
    tap("Iniciar práctica guiada",scrolls=8)
    locate("Paso 1 de",contains=True,scrolls=3)
    capture("guided-first")
    tap("Ampliar imagen",scrolls=7)
    capture("image-viewer")
    tap("Ampliar")
    locate("Ampliación 150 %",scrolls=1)
    capture("image-viewer-zoom")
    tap("Restablecer vista")
    locate("Ampliación 100 %",scrolls=1)
    tap("Cerrar visor")
    tap("Siguiente",scrolls=7)
    capture("guided-after-next-viewport")
    locate("Paso 2 de",contains=True,scrolls=12,reverse=True)
    capture("guided-second")
    print("QA_GUIDED_SECOND_VERIFIED",flush=True)
def themes():
    tap("Activar modo nocturno de campo")
    locate("Desactivar modo nocturno de campo")
    capture("night-home")
    tap("Ajustes")
    locate("Tema actual: Campo nocturno",scrolls=2)
    tap("Claro",scrolls=2)
    locate("Tema actual: Claro",scrolls=2)
    capture("light-settings")
    back()
    locate("Buscar fichas",scrolls=2)
    capture("light-home")
    tap("Ajustes")
    tap("Oscuro",scrolls=2)
    locate("Tema actual: Oscuro",scrolls=2)
def tools():
    tap("Herramientas")
    capture("tools")
    tap("Ruta de regreso y lugares",scrolls=4)
    # Keep screenshots even when the live sensor screen prevents UIAutomator from becoming idle.
    for i in range(2):
        time.sleep(2)
        png=adb("exec-out","screencap","-p",timeout=12)
        if png.startswith(b"\x89PNG\r\n\x1a\n"):
            (evidence/("route-raw-"+str(i)+".png")).write_bytes(png)
    locate("Ver expediciones guardadas",scrolls=8)
    capture("return-route")
    tap("Ver expediciones guardadas",scrolls=8)
    capture("saved-expeditions")

# Switch off radios after the private APK is installed; ADB uses host emulator transport.
try:
    shell("cmd","connectivity","airplane-mode","enable")
    shell("svc","wifi","disable")
    shell("svc","data","disable")
    offline=False
    for _ in range(25):
        airplane=shell("settings","get","global","airplane_mode_on").decode().strip()
        wifi=shell("cmd","wifi","status").decode(errors="replace").strip()
        data=shell("settings","get","global","mobile_data").decode().strip()
        connectivity=shell("dumpsys","connectivity").decode(errors="replace")
        default=next((line.strip() for line in connectivity.splitlines() if "Active default network:" in line),"not reported")
        (evidence/"offline.json").write_text(json.dumps({"airplane":airplane,"wifi_status":wifi,"mobile_data":data,"default_network":default}))
        offline=airplane=="1" and "wifi is disabled" in wifi.lower() and default.lower()=="active default network: none"
        if offline: break
        time.sleep(1)
    if not offline:
        print("QA_OFFLINE_STATE_UNVERIFIED",flush=True)
    else:
        print("QA_OFFLINE_RADIOS_OK",flush=True)
    cases=[("catalog",categories),("search_favorite",search_save),("guided_viewer",guided),("themes",themes),("tools_route",tools)]
    selected=os.environ.get("QA_CASE_FILTER","all")
    planned=[(name,fn) for name,fn in cases if selected=="all" or selected==name]
    assert planned, "No test case selected"
    for name,fn in planned:
        case(name,fn)
finally:
    (evidence/"suite-results.json").write_text(json.dumps(results,ensure_ascii=False,indent=2))
    crash=None
    try:
        crash=adb("logcat","-b","crash","-t","200",timeout=20)
        (evidence/"suite-crash.txt").write_bytes(crash)
    except subprocess.SubprocessError:
        print("QA_CRASH_LOG_UNAVAILABLE",flush=True)
    print("QA_CASES_PASS "+str(sum(r["status"]=="PASS" for r in results))+"/"+str(len(results)),flush=True)
    print("QA_FATAL_EXCEPTION "+("UNVERIFIED" if crash is None else "DETECTED" if b"FATAL EXCEPTION" in crash else "NOT_DETECTED"),flush=True)
    # This emulator is disposable; do not let an ADB cleanup timeout hide test results.
    for args in [("cmd","connectivity","airplane-mode","disable"),("svc","wifi","enable"),("svc","data","enable")]:
        try: adb("shell",*args,timeout=5)
        except subprocess.SubprocessError: pass
if not offline or len(results)!=len(planned) or any(r["status"]!="PASS" for r in results) or crash is None or b"FATAL EXCEPTION" in crash:
    raise SystemExit(1)
