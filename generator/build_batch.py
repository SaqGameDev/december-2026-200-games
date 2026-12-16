#!/usr/bin/env python3
"""Production pipeline for the 200 paid Godot Android games.

Builds/verifies games from catalogue_data.py + generator/game_defs.py.
Per game: Godot project -> audio -> store assets -> keystore -> headless
import -> self-test -> screenshots (Xvfb) -> signed AAB (Gradle) + APK
(non-Gradle) -> manifest/signature/size verification -> VERIFICATION.md.

Keystore password comes ONLY from the KS_PASS environment variable at runtime.
It is never written to any file or log by this script.

Usage:
  KS_PASS=... build_batch.py 1 10          # games 1..10
  KS_PASS=... build_batch.py 3 3 --skip-export
  build_batch.py --status                  # print status table from records
"""
import json, os, re, shutil, subprocess, sys, time, zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT / "generator"))
from catalogue_data import CATALOGUE
from game_defs import GAME_DEFS

GODOT = os.path.expanduser("~/bin/godot")
JDK = os.path.expanduser("~/jdk17")
SDK = os.path.expanduser("~/Android/Sdk")
TEMPLATES = os.path.expanduser("~/.local/share/godot/export_templates/4.7.2.stable")
AAPT2 = f"{SDK}/build-tools/36.1.0/aapt2"
APKSIGNER = f"{SDK}/build-tools/36.1.0/apksigner"

def run(cmd, env=None, timeout=900, cwd=None):
    e = dict(os.environ)
    e["JAVA_HOME"] = JDK
    e["ANDROID_HOME"] = SDK
    e["ANDROID_SDK_ROOT"] = SDK
    e["PATH"] = f"{JDK}/bin:{SDK}/platform-tools:" + e.get("PATH", "")
    e["JAVA_TOOL_OPTIONS"] = "-Djava.net.preferIPv4Stack=true"
    e["GRADLE_USER_HOME"] = os.path.expanduser("~/.gradle")
    # Proxy for Gradle is handled by ~/.gradle/init.d/egress-proxy.gradle
    # (reads env at build time; no credentials in files or process args).
    if env:
        e.update(env)
    t0 = time.time()
    p = subprocess.run(cmd, env=e, cwd=cwd, timeout=timeout,
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    return p.returncode, p.stdout, time.time() - t0

def first_sentence(short):
    """Feature/project subtitle = first sentence of the short description.
    Patch Pass 8: abbreviation-aware — 'vs.' etc. must not truncate the
    subtitle (#72 shipped '...barricades vs.'). Decimals/ellipses safe."""
    s = short.strip()
    for m in re.finditer(r"[.!](?=\s|$)", s):
        words = s[:m.start()].split()
        last = words[-1].lower().strip("('\"") if words else ""
        if last in {"vs", "etc", "e.g", "i.e", "mr", "mrs", "ms", "dr", "st", "approx", "no"}:
            continue
        return s[:m.start()].rstrip("!") + "."
    return s.rstrip("!") + "." if s else s

def project_godot(g, subtitle):
    portrait = g["orientation"] == "portrait"
    w, h = (720, 1280) if portrait else (1280, 720)
    orient = "portrait" if portrait else "landscape"
    return f"""; {g['name']} — paid offline game. Godot 4.7.2, Android.
config_version=5

[application]
config/name="{g['name']}"
config/description="{subtitle}"
run/main_scene="res://main.tscn"
config/features=PackedStringArray("4.7", "GL Compatibility")
config/icon="res://icon.png"
boot_splash/bg_color=Color(0.07, 0.08, 0.18, 1)
boot_splash/show_image=true
boot_splash/image="res://icon.png"
boot_splash/fullsize=false
boot_splash/use_filter=true

[display]
window/size/viewport_width={w}
window/size/viewport_height={h}
window/stretch/mode="canvas_items"
window/stretch/aspect="expand"
window/handheld/orientation="{orient}"

[input_devices]
pointing/emulate_touch_from_mouse=false
pointing/emulate_mouse_from_touch=false

[rendering]
renderer/rendering_method="gl_compatibility"
renderer/rendering_method.mobile="gl_compatibility"
textures/vram_compression/import_etc2_astc=true
environment/defaults/default_clear_color=Color(0.07, 0.08, 0.18, 1)
anti_aliasing/quality/msaa_2d=0

[audio]
driver/enable_input=false
"""

def export_presets(g):
    portrait = g["orientation"] == "portrait"
    orient = 1 if portrait else 0  # Godot Android: 0 landscape, 1 portrait
    common = f"""custom_template/debug=""
custom_template/release=""
variant/extensions_support=false
variant/app_type=0
architectures/armeabi-v7a=false
architectures/arm64-v8a=true
architectures/x86=false
architectures/x86_64=false
version/code=1
version/name="1.0.0"
package/unique_name="com.msp.{g['xyz']}"
package/name="{g['name']}"
package/signed=true
package/app_category=2
package/retain_data_on_uninstall=false
package/exclude_from_recents=false
package/show_in_android_tv=false
package/show_as_launcher_app=false
screen/immersive_mode=true
screen/orientation={orient}
screen/support_small=true
screen/support_normal=true
screen/support_large=true
screen/support_xlarge=true
user_data_backup/allow=false
command_line/extra_args=""
apk_expansion/enable=false
permissions/vibrate=true
"""
    return f"""[preset.0]

name="Android AAB"
platform="Android"
runnable=true
dedicated_server=false
custom_features=""
export_filter="all_resources"
include_filter=""
exclude_filter="store/*"
export_path="../../builds/{g['xyz']}.aab"
encryption_include_filters=""
encryption_exclude_filters=""
encrypt_pck=false
encrypt_directory=false

[preset.0.options]

gradle_build/use_gradle_build=true
gradle_build/gradle_build_directory=""
gradle_build/android_source_template=""
gradle_build/export_format=1
gradle_build/min_sdk="24"
gradle_build/target_sdk="36"
{common}
[preset.1]

name="Android APK"
platform="Android"
runnable=true
dedicated_server=false
custom_features=""
export_filter="all_resources"
include_filter=""
exclude_filter="store/*"
export_path="../../builds/{g['xyz']}.apk"
encryption_include_filters=""
encryption_exclude_filters=""
encrypt_pck=false
encrypt_directory=false

[preset.1.options]

gradle_build/use_gradle_build=false
gradle_build/export_format=0
{common}"""

MAIN_TSCN = """[gd_scene load_steps=2 format=3]

[ext_resource type="Script" path="res://scripts/main.gd" id="1"]

[node name="Main" type="Control"]
layout_mode = 3
anchors_preset = 15
anchor_right = 1.0
anchor_bottom = 1.0
grow_horizontal = 2
grow_vertical = 2
script = ExtResource("1")
"""

def listing_md(g, d):
    return f"""# {g['name']} — Google Play listing draft

- Package: `com.msp.{g['xyz']}`
- Price: **${g['price']:.2f}** (paid, one-time; tier by content depth — {g['price_reason']})
- Category: Games > {d['category']}
- Tags: {', '.join(d['tags'])}
- Orientation: {g['orientation']}
- Ads: **No** · In-app purchases: **No** · Contains ads declaration: No

## Short description (<=80 chars)
{d['short']}

## Full description
{d['full']}

## Store assets
- Icon: `icon_512.png` (512x512)
- Feature graphic: `feature_1024x500.png` (1024x500)
- Screenshots: `screenshot_*.png` (captured from the actual game)

## Play Console declarations (draft answers)
- Data safety: **No data collected, no data shared.** No analytics, no ads SDKs, no network use.
- Privacy policy URL: **TODO (user)** — required by Play even with no data collection; do not invent.
- Target audience: 13+ (avoid Families policy obligations).
- Content rating (IARC questionnaire inputs): no violence beyond cartoon game action, no sexual content, no gambling, no user-generated content, no location sharing, no digital purchases.
- Permissions in build: `android.permission.VIBRATE` only (haptics). No INTERNET permission.
- App access: all functionality available without login.
- Government/financial/health declarations: not applicable.
"""

def make_project(g, d, proj: Path):
    (proj / "scripts").mkdir(parents=True, exist_ok=True)
    (proj / "assets").mkdir(exist_ok=True)
    (proj / "audio").mkdir(exist_ok=True)
    (proj / "store").mkdir(exist_ok=True)
    shutil.copy(ROOT / "core/core.gd", proj / "scripts/core.gd")
    shutil.copy(ROOT / "games_src" / f"{g['xyz']}.gd", proj / "scripts/main.gd")
    shutil.copy(ROOT / "core/font_bold.ttf", proj / "assets/font_bold.ttf")
    shutil.copy(ROOT / "core/font_reg.ttf", proj / "assets/font_reg.ttf")
    subtitle = first_sentence(d["short"])  # patch8: abbreviation-aware
    (proj / "project.godot").write_text(project_godot(g, subtitle))
    (proj / "main.tscn").write_text(MAIN_TSCN)
    (proj / "export_presets.cfg").write_text(export_presets(g))
    (proj / ".gitignore").write_text(".godot/\nandroid/\n*.apk\n*.aab\n")
    # audio
    seed, root_midi, scale, tempo = d["audio"]
    rc, out, _ = run([sys.executable, str(ROOT / "tools/gen_audio.py"),
                      str(proj / "audio"), str(seed), str(root_midi), scale, str(tempo)])
    assert rc == 0, out
    # store assets + project icon
    c = d["colors"]
    rc, out, _ = run([sys.executable, str(ROOT / "tools/gen_assets.py"),
                      str(proj / "store"), d["motif"], g["name"], subtitle,
                      c[0], c[1], c[2], c[3], str(seed)])
    assert rc == 0, out
    shutil.copy(proj / "store/icon_512.png", proj / "icon.png")
    (proj / "store/listing.md").write_text(listing_md(g, d))

def make_keystore(g):
    ks = ROOT / "keystores" / f"{g['xyz']}.keystore"
    if ks.exists():
        return ks, "existing"
    pw = os.environ.get("KS_PASS", "")
    assert pw, "KS_PASS env var required for keystore generation"
    rc, out, _ = run([f"{JDK}/bin/keytool", "-genkeypair", "-v",
                      "-keystore", str(ks), "-alias", g["xyz"],
                      "-keyalg", "RSA", "-keysize", "2048", "-validity", "10000",
                      "-dname", "CN=MR SAQLAIN PRODUCTIONS, O=MR SAQLAIN PRODUCTIONS, C=PK",
                      "-storepass:env", "KS_PASS", "-keypass:env", "KS_PASS"])
    assert rc == 0 and ks.exists(), out[-2000:]
    return ks, "created"

def install_android_template(proj: Path):
    dest = proj / "android/build"
    if dest.exists():
        shutil.rmtree(proj / "android")
    dest.mkdir(parents=True)
    with zipfile.ZipFile(f"{TEMPLATES}/android_source.zip") as z:
        z.extractall(dest)
    (proj / "android/.build_version").write_text("4.7.2.stable")
    (dest / ".gdignore").write_text("")
    os.chmod(dest / "gradlew", 0o755)
    # gradle JVM args: IPv4 (sandbox) + cap memory for parallel safety
    gp = dest / "gradle.properties"
    txt = gp.read_text()
    txt = txt.replace("org.gradle.jvmargs=-Xmx4536m",
                      "org.gradle.jvmargs=-Xmx1024m -Djava.net.preferIPv4Stack=true")
    # Sandbox egress breaks Java TLS to services.gradle.org / dl.google.com:
    # use the locally cached Gradle distribution + offline dependency cache.
    gp.write_text(txt)
    dist_zip = Path.home() / ".gradle/wrapper/dists/gradle-8.11.1-bin/bpt9gzteqjrbo1mjrsomdt32c/gradle-8.11.1-bin.zip"
    if dist_zip.exists():
        wp = dest / "gradle/wrapper/gradle-wrapper.properties"
        wtxt = wp.read_text()
        wtxt = re.sub(r"distributionUrl=.*",
                      "distributionUrl=file\\://" + str(dist_zip), wtxt)
        wp.write_text(wtxt)

def verify_apk(apk: Path, g):
    info = {}
    rc, out, _ = run([AAPT2, "dump", "badging", str(apk)])
    info["badging_rc"] = rc
    m = re.search(r"package: name='([^']+)' versionCode='([^']+)' versionName='([^']+)'", out)
    if m:
        info["package"], info["version_code"], info["version_name"] = m.groups()
    m = re.search(r"minSdkVersion:'(\d+)'", out)
    if m: info["min_sdk"] = int(m.group(1))
    m = re.search(r"targetSdkVersion:'(\d+)'", out)
    if m: info["target_sdk"] = int(m.group(1))
    m = re.search(r"application-label:'([^']+)'", out)
    if m: info["label"] = m.group(1)
    info["native_code"] = re.findall(r"native-code: '([^']+)'", out)
    rc2, out2, _ = run([AAPT2, "dump", "permissions", str(apk)])
    info["permissions"] = re.findall(r"uses-permission: name='([^']+)'", out2)
    rc3, out3, _ = run([APKSIGNER, "verify", "--verbose", str(apk)])
    info["apksigner_rc"] = rc3
    info["apksigner"] = [ln.strip() for ln in out3.splitlines() if "scheme" in ln or "Verifies" in ln][:5]
    return info

def verify_aab(aab: Path):
    info = {}
    pw = os.environ.get("KS_PASS", "")
    rc, out, _ = run([f"{JDK}/bin/jarsigner", "-verify", str(aab)])
    info["jarsigner_rc"] = rc
    info["jarsigner"] = [ln.strip() for ln in out.splitlines() if ln.strip()][:4]
    with zipfile.ZipFile(aab) as z:
        names = z.namelist()
    info["has_manifest"] = any(n.endswith("AndroidManifest.xml") for n in names)
    info["native_libs"] = sorted({n.split("/")[2] for n in names
                                  if n.startswith("base/lib/") and n.endswith(".so")})
    info["so_files"] = [n for n in names if n.endswith(".so")][:8]
    return info

def build_game(g, skip_export=False):
    d = GAME_DEFS[g["xyz"]]
    proj = ROOT / "games" / f"{g['n']:03d}-{g['xyz']}"
    proj.mkdir(parents=True, exist_ok=True)
    rec = {"n": g["n"], "name": g["name"], "xyz": g["xyz"],
           "package": f"com.msp.{g['xyz']}", "price": g["price"],
           "orientation": g["orientation"], "checks": {}}
    t_start = time.time()
    print(f"=== #{g['n']} {g['name']} ({rec['package']}) ===", flush=True)
    make_project(g, d, proj)
    rec["checks"]["project"] = "ok"
    ks, ks_state = make_keystore(g)
    # fresh save profile so self-test/screenshots show first-run state
    userdata = Path.home() / ".local/share/godot/app_userdata" / g["name"]
    shutil.rmtree(userdata, ignore_errors=True)
    rec["keystore"] = f"keystores/{g['xyz']}.keystore ({ks_state}, alias {g['xyz']})"
    # import
    rc, out, dt = run([GODOT, "--headless", "--path", str(proj), "--import"], timeout=300)
    errs = [ln for ln in out.splitlines() if "ERROR" in ln or "SCRIPT ERROR" in ln]
    rec["checks"]["import"] = {"rc": rc, "errors": errs[:6], "secs": round(dt, 1)}
    print(f"  import rc={rc} errors={len(errs)} {dt:.0f}s", flush=True)
    # self-test
    rc, out, dt = run([GODOT, "--headless", "--path", str(proj), "--", "--self-test"], timeout=300)
    m = re.search(r"SELFTEST (PASS|FAIL).*", out)
    rec["checks"]["selftest"] = {"rc": rc, "result": m.group(0) if m else "NO RESULT",
                                 "errors": [ln for ln in out.splitlines() if "ERROR" in ln][:6],
                                 "secs": round(dt, 1)}
    print(f"  selftest {rec['checks']['selftest']['result']} rc={rc}", flush=True)
    # screenshots under Xvfb
    portrait = g["orientation"] == "portrait"
    screen = "800x1400x24" if portrait else "1400x800x24"
    shotdir = proj / "store"
    rc, out, dt = run(["xvfb-run", "-a", "-s", f"-screen 0 {screen}",
                       GODOT, "--path", str(proj), "--", f"--shots={shotdir}"], timeout=300)
    shots = []
    for i, name in enumerate(["shot_menu.png", "shot_game1.png", "shot_game2.png", "shot_pause.png"], 1):
        src = shotdir / name
        if src.exists():
            dst = shotdir / f"screenshot_{i}_{name[5:]}"
            shutil.move(src, dst)
            from PIL import Image
            with Image.open(dst) as im:
                shots.append({"file": dst.name, "size": f"{im.width}x{im.height}"})
    rec["checks"]["screenshots"] = {"rc": rc, "files": shots}
    print(f"  screenshots {[s['file']+':'+s['size'] for s in shots]}", flush=True)
    if not skip_export:
        (ROOT / "builds").mkdir(exist_ok=True)
        install_android_template(proj)
        env = {"GODOT_ANDROID_KEYSTORE_RELEASE_PATH": str(ks),
               "GODOT_ANDROID_KEYSTORE_RELEASE_USER": g["xyz"],
               "GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD": os.environ.get("KS_PASS", "")}
        aab = ROOT / "builds" / f"{g['xyz']}.aab"
        rc, out, dt = run([GODOT, "--headless", "--path", str(proj),
                           "--export-release", "Android AAB", str(aab)], env=env, timeout=1200)
        if rc != 0 or not aab.exists():
            print("  AAB export failed, retrying once...", flush=True)
            rc2, out, dt2 = run([GODOT, "--headless", "--path", str(proj),
                                 "--export-release", "Android AAB", str(aab)], env=env, timeout=1200)
            rc, dt = rc2, dt + dt2
        rec["checks"]["export_aab"] = {"rc": rc, "secs": round(dt, 1),
                                       "tail": [ln for ln in out.splitlines() if ln.strip()][-4:]}
        print(f"  AAB export rc={rc} {dt:.0f}s", flush=True)
        if rc != 0 or not aab.exists():
            (proj / "export_aab.log").write_text(out[-8000:])
        apk = ROOT / "builds" / f"{g['xyz']}.apk"
        rc, out, dt = run([GODOT, "--headless", "--path", str(proj),
                           "--export-release", "Android APK", str(apk)], env=env, timeout=600)
        rec["checks"]["export_apk"] = {"rc": rc, "secs": round(dt, 1),
                                       "tail": [ln for ln in out.splitlines() if ln.strip()][-4:]}
        print(f"  APK export rc={rc} {dt:.0f}s", flush=True)
        if rc != 0 or not apk.exists():
            (proj / "export_apk.log").write_text(out[-8000:])
        if aab.exists():
            rec["aab"] = {"path": f"builds/{g['xyz']}.aab", "bytes": aab.stat().st_size,
                          **verify_aab(aab)}
        if apk.exists():
            rec["apk"] = {"path": f"builds/{g['xyz']}.apk", "bytes": apk.stat().st_size,
                          **verify_apk(apk, g)}
        # clean heavy intermediates (template re-extractable by this script)
        shutil.rmtree(proj / "android", ignore_errors=True)
        shutil.rmtree(proj / ".godot", ignore_errors=True)
    # asset checks
    from PIL import Image
    assets = {}
    for fn, want in [("icon_512.png", (512, 512)), ("feature_1024x500.png", (1024, 500))]:
        p = proj / "store" / fn
        if p.exists():
            with Image.open(p) as im:
                assets[fn] = {"size": f"{im.width}x{im.height}", "ok": (im.width, im.height) == want}
        else:
            assets[fn] = {"ok": False}
    audio = sorted(p.name for p in (proj / "audio").glob("*.wav"))
    rec["checks"]["store_assets"] = assets
    rec["checks"]["audio_files"] = audio
    rec["total_secs"] = round(time.time() - t_start, 1)
    # verdict
    ok = (rec["checks"]["import"]["rc"] == 0 and not rec["checks"]["import"]["errors"]
          and "PASS" in rec["checks"]["selftest"]["result"]
          and len(shots) >= 3
          and all(a.get("ok") for a in assets.values())
          and len(audio) >= 12)
    if not skip_export:
        ok = ok and rec.get("aab", {}).get("jarsigner_rc") == 0 \
            and rec.get("apk", {}).get("package") == rec["package"] \
            and rec.get("apk", {}).get("target_sdk") == 36 \
            and rec.get("apk", {}).get("apksigner_rc") == 0 \
            and set(rec.get("apk", {}).get("permissions", [])) <= {"android.permission.VIBRATE"}
    rec["verdict"] = "PASS" if ok else "FAIL"
    (proj / "verification.json").write_text(json.dumps(rec, indent=2))
    write_verification_md(proj, g, rec)
    print(f"  VERDICT {rec['verdict']} in {rec['total_secs']}s", flush=True)
    return rec

def write_verification_md(proj, g, rec):
    c = rec["checks"]
    lines = [f"# Verification — #{g['n']} {g['name']}", "",
             f"- Package: `{rec['package']}` · Price tier: ${g['price']:.2f} · {g['orientation']}",
             f"- Keystore: `{rec['keystore']}` (upload key for Play App Signing)",
             f"- Verdict: **{rec['verdict']}** · pipeline time {rec['total_secs']}s", "",
             "## Checks",
             f"- Headless import: rc={c['import']['rc']}, errors={c['import']['errors']}",
             f"- Self-test (menu→play→pause→game-over→restart→save): {c['selftest']['result']}",
             f"- Screenshots: {[(s['file'], s['size']) for s in c['screenshots']['files']]}",
             f"- Store assets: {c['store_assets']}",
             f"- Audio: {len(c['audio_files'])} WAV files (SFX + music loop)"]
    if "aab" in rec:
        a = rec["aab"]
        lines += ["", "## AAB (Play upload)",
                  f"- `{a['path']}` — {a['bytes']/1e6:.1f} MB",
                  f"- jarsigner verify rc={a['jarsigner_rc']}: {a['jarsigner']}",
                  f"- Native ABIs: {a['native_libs']} · libs: {a['so_files']}"]
    if "apk" in rec:
        a = rec["apk"]
        lines += ["", "## APK (device test)",
                  f"- `{a['path']}` — {a['bytes']/1e6:.1f} MB",
                  f"- Package {a.get('package')} v{a.get('version_name')} (code {a.get('version_code')}), label {a.get('label')}",
                  f"- minSdk {a.get('min_sdk')} · targetSdk {a.get('target_sdk')} · native {a.get('native_code')}",
                  f"- Permissions: {a.get('permissions')}",
                  f"- apksigner rc={a.get('apksigner_rc')}: {a.get('apksigner')}"]
    lines += ["", "Not verified: on-device play (no device on this server). "
              "Install the APK on a phone for a real-device check before Play submission."]
    (proj / "VERIFICATION.md").write_text("\n".join(lines) + "\n")

def main():
    if "--status" in sys.argv:
        for g in CATALOGUE:
            proj = ROOT / "games" / f"{g['n']:03d}-{g['xyz']}"
            vf = proj / "verification.json"
            status = "planned"
            if vf.exists():
                status = json.loads(vf.read_text()).get("verdict", "?")
            print(f"{g['n']:3d} {g['name']:<28s} com.msp.{g['xyz']:<28s} ${g['price']:.2f} {status}")
        return
    lo, hi = int(sys.argv[1]), int(sys.argv[2])
    skip = "--skip-export" in sys.argv
    results = []
    for g in CATALOGUE:
        if lo <= g["n"] <= hi:
            if g["xyz"] not in GAME_DEFS:
                print(f"SKIP #{g['n']} {g['name']}: no game definition yet")
                continue
            results.append(build_game(g, skip_export=skip))
    print("\n=== SUMMARY ===")
    for r in results:
        print(f"#{r['n']} {r['name']}: {r['verdict']} ({r['total_secs']}s)")

if __name__ == "__main__":
    main()
