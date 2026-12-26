const fs = require("fs");
const path = require("path");
const { execSync } = require("child_process");

const root = path.resolve(__dirname, "../../..");
const failures = [];
let passed = 0;

function check(cond, msg) {
  if (cond) passed += 1;
  else failures.push(msg);
}

// 1. Classic production files must remain 100% untouched vs baseline commit 3ad126b.
try {
  const diffFiles = execSync("git diff --name-only 3ad126b..HEAD", { cwd: root, encoding: "utf8" })
    .split(/\r?\n/)
    .filter(Boolean);
  const workingFiles = execSync("git status --porcelain", { cwd: root, encoding: "utf8" })
    .split(/\r?\n/)
    .filter(Boolean)
    .map((line) => line.slice(3).trim());
  const touched = new Set([...diffFiles, ...workingFiles]);
  const forbiddenPrefixes = [
    "ios/Runner/",
    "ios/DriveBotJolt/",
    "lib/",
    "ios/Podfile",
    "ios/Runner.xcodeproj/project.pbxproj",
  ];
  for (const f of touched) {
    for (const prefix of forbiddenPrefixes) {
      check(!f.startsWith(prefix), `Classic file modified: ${f}`);
    }
  }
  check(true, "git diff classic check executed");
} catch (err) {
  check(false, `Failed git diff check: ${err.message}`);
}

// 2. Verify codemagic.yaml keeps production workflows & adds manual-only ios-godot-experimental.
const cm = fs.readFileSync(path.join(root, "codemagic.yaml"), "utf8");
check(cm.includes("ios-testflight:"), "Missing ios-testflight workflow");
check(cm.includes("full-gameplay-regression:"), "Missing full-gameplay-regression workflow");
check(cm.includes("ios-godot-experimental:"), "Missing ios-godot-experimental workflow");
const godotSection = cm.split("ios-godot-experimental:")[1] || "";
check(!/^\s*triggering:/m.test(godotSection), "ios-godot-experimental must NOT have triggering:");
check(!/de\.driveassistant\.ar(?!\.godot)/.test(godotSection), "ios-godot-experimental must NOT reference Classic bundle ID de.driveassistant.ar");
check(!godotSection.includes("6772303578"), "ios-godot-experimental must NOT reference Classic App Store Apple ID");
check(godotSection.includes("submit_to_app_store: false"), "ios-godot-experimental must NOT submit to App Store");
check(godotSection.includes('ENABLE_GODOT: "true"'), "Missing ENABLE_GODOT true var");
check(godotSection.includes("de.driveassistant.ar.godot"), "Missing isolated GODOT_BUNDLE_ID");
check(godotSection.includes("TARGETED_DEVICE_FAMILY=1"), "Missing iPhone-only TARGETED_DEVICE_FAMILY=1");

// 3. Verify all required files exist and have balanced delimiters.
const requiredFiles = [
  "docs/godot-feasibility.md",
  "docs/godot-experiment-progress.md",
  "docs/godot-rollback.md",
  "docs/godot-performance-benchmark.md",
  "experimental/godot/feasibility/LibGodotEmbeddingProbe.swift",
  "experimental/godot/ios/GodotARKitBridge.h",
  "experimental/godot/ios/GodotARKitBridge.mm",
  "experimental/godot/ios/GodotARKitPlugin.gdip",
  "experimental/godot/ios/gdextension/GodotARKitGDExtension.mm",
  "experimental/godot/ios/gdextension/build_arkit_gdextension.sh",
  "experimental/godot/ios/GodotSafeBootMarker.swift",
  "experimental/godot/ios/GodotDiagnosticsSampler.swift",
  "experimental/godot/project/project.godot",
  "experimental/godot/project/export_presets.cfg",
  "experimental/godot/project/bin/godot_arkit_bridge.gdextension",
  "experimental/godot/project/shaders/arkit_ycbcr_passthrough.gdshader",
  "experimental/godot/project/shaders/ar_depth_occlusion.gdshader",
  "experimental/godot/project/shaders/pbr_weathered_surface.gdshader",
  "experimental/godot/project/shaders/ar_shadow_catcher.gdshader",
  "experimental/godot/project/shaders/contact_shadow.gdshader",
  "experimental/godot/project/shaders/volumetric_shaft.gdshader",
  "experimental/godot/project/shaders/cinematic_ar_post.gdshader",
  "experimental/godot/project/scripts/ar_camera_backdrop.gd",
  "experimental/godot/project/scripts/safe_mode_guard.gd",
  "experimental/godot/project/scripts/save_isolation.gd",
  "experimental/godot/project/scripts/vehicle_profiles.gd",
  "experimental/godot/project/scripts/pbr_material_library.gd",
  "experimental/godot/project/scripts/ar_lighting_rig.gd",
  "experimental/godot/project/scripts/vehicle_visual_builder.gd",
  "experimental/godot/project/scripts/ar_district_builder.gd",
  "experimental/godot/project/scripts/ar_game_elements.gd",
  "experimental/godot/project/scripts/ar_audio_sfx.gd",
  "experimental/godot/project/scripts/ar_traffic_system.gd",
  "experimental/godot/project/scripts/ar_race_system.gd",
  "experimental/godot/project/scripts/ar_police_system.gd",
  "experimental/godot/project/scripts/ar_mission_system.gd",
  "experimental/godot/project/scripts/ar_inventory_combat.gd",
  "experimental/godot/project/scripts/ar_stunts_records.gd",
  "experimental/godot/project/scripts/ar_hud_overlays.gd",
  "experimental/godot/project/scripts/ar_world_sync.gd",
  "experimental/godot/project/scripts/caravan_controller.gd",
  "experimental/godot/project/scripts/pilot_walker.gd",
  "experimental/godot/project/scripts/performance_diagnostics.gd",
  "experimental/godot/project/scripts/main_ar_controller.gd",
  "experimental/godot/project/scenes/caravan.tscn",
  "experimental/godot/project/scenes/pilot_walker.tscn",
  "experimental/godot/project/scenes/main_ar.tscn",
  "experimental/godot/assets/README.md",
  "experimental/godot/scripts/prepare_godot_assets.py",
  "experimental/godot/scripts/verify_classic_bundle_isolation.sh",
];

function checkBalanced(fullPath) {
  const src = fs.readFileSync(fullPath, "utf8");
  const isHashComment = fullPath.endsWith(".gd") || fullPath.endsWith(".py") || fullPath.endsWith(".sh");
  const stack = [];
  const pairs = { ")": "(", "]": "[", "}": "{" };
  for (let i = 0; i < src.length; i++) {
    const c = src[i], n = src[i + 1];
    if (isHashComment && c === "#") { while (i < src.length && src[i] !== "\n") i++; continue; }
    if (!isHashComment && c === "/" && n === "/") { while (i < src.length && src[i] !== "\n") i++; continue; }
    if (!isHashComment && c === "/" && n === "*") {
      i += 2;
      while (i < src.length && !(src[i] === "*" && src[i + 1] === "/")) i++;
      i++; continue;
    }
    if (c === '"' || (isHashComment && c === "'")) {
      const q = c; i++;
      while (i < src.length) {
        if (src[i] === "\\") { i += 2; continue; }
        if (src[i] === q) break;
        i++;
      }
      continue;
    }
    if (c === "(" || c === "[" || c === "{") stack.push(c);
    else if (pairs[c]) {
      const top = stack.pop();
      if (top !== pairs[c]) return `unmatched '${c}' at offset ${i}`;
    }
  }
  return stack.length === 0 ? null : `unclosed delimiters: ${stack.join("")}`;
}

for (const rel of requiredFiles) {
  const full = path.join(root, rel);
  const exists = fs.existsSync(full);
  check(exists, `Missing file: ${rel}`);
  if (exists && /\.(swift|h|mm|gd|gdshader|py)$/.test(rel)) {
    const err = checkBalanced(full);
    check(err === null, `${rel}: ${err}`);
  }
}

// 4. Safe-mode wording & button checks
const expectedNotice =
  "Der experimentelle Spielmodus konnte nicht erfolgreich gestartet werden. Room Rallye wurde im Classic-Modus geöffnet.";
const safeSwift = fs.readFileSync(path.join(root, "experimental/godot/ios/GodotSafeBootMarker.swift"), "utf8");
const safeGd = fs.readFileSync(path.join(root, "experimental/godot/project/scripts/safe_mode_guard.gd"), "utf8");
const mainScene = fs.readFileSync(path.join(root, "experimental/godot/project/scenes/main_ar.tscn"), "utf8");
check(safeSwift.includes(expectedNotice), "GodotSafeBootMarker.swift missing exact German fallback notice");
check(safeGd.includes(expectedNotice), "safe_mode_guard.gd missing exact German fallback notice");
check(safeGd.includes("CLASSIC-MODUS WIEDERHERSTELLEN"), "safe_mode_guard.gd missing restore button label");
check(mainScene.includes('from="HUD/SafeModePanel/VBox/RestoreClassicButton"'), "main_ar.tscn wrong RestoreClassicButton signal path");

// 5. Save isolation check (must never write Classic keys)
const saveGd = fs.readFileSync(path.join(root, "experimental/godot/project/scripts/save_isolation.gd"), "utf8");
const saveGdCode = saveGd.split(/\r?\n/).filter((l) => !l.trim().startsWith("#")).join("\n");
check(saveGd.includes("user://room_rallye_godot_exp_v1.json"), "save_isolation.gd missing isolated path");
check(!saveGdCode.includes("UserDefaults") && !saveGdCode.includes("SharedPreferences"), "save_isolation.gd must not access Classic stores");

// 6. ARKit bridge safety caps check
const arH = fs.readFileSync(path.join(root, "experimental/godot/ios/GodotARKitBridge.h"), "utf8");
const arMm = fs.readFileSync(path.join(root, "experimental/godot/ios/GodotARKitBridge.mm"), "utf8");
check(arH.includes("GODOT_AR_MAX_PLANES = 48"), "Missing plane cap <= 48");
check(arH.includes("GODOT_AR_MAX_MESH_ANCHORS = 48"), "Missing mesh anchor cap <= 48");
check(arMm.includes("godot_ar_validate_mesh_counts"), "Missing mesh validation helper");
check(arMm.includes("godot_ar_is_finite_mat4"), "Missing finite matrix check");

// 7. iPhone-only export preset check
const preset = fs.readFileSync(path.join(root, "experimental/godot/project/export_presets.cfg"), "utf8");
check(preset.includes('application/bundle_identifier="de.driveassistant.ar.godot"'), "Wrong Godot bundle ID");
check(preset.includes("application/targeted_device_family=0"), "Godot export preset must target iPhone only (0)");

// 8. Next-gen AR graphics contracts (Godot 4.6 Mobile/Metal compatibility)
const projRoot = path.join(root, "experimental/godot/project");
const pbrShader = fs.readFileSync(path.join(projRoot, "shaders/pbr_weathered_surface.gdshader"), "utf8");
for (const token of ["NORMAL_MAP", "ROUGHNESS", "METALLIC", "AO", "CLEARCOAT"]) {
  check(pbrShader.includes(token), `pbr_weathered_surface.gdshader missing ${token}`);
}
for (let s = 0; s <= 5; s++) {
  check(s === 5 ? pbrShader.includes("else {") : pbrShader.includes(`style == ${s}`), `pbr_weathered_surface.gdshader missing material style ${s}`);
}

const shadowCatcher = fs.readFileSync(path.join(projRoot, "shaders/ar_shadow_catcher.gdshader"), "utf8");
check(shadowCatcher.includes("shadow_to_opacity"), "ar_shadow_catcher.gdshader must use shadow_to_opacity");
check(!/void\s+light\s*\([\s\S]*ALPHA\s*=/.test(shadowCatcher), "ar_shadow_catcher.gdshader must NOT write ALPHA inside void light()");

const postShader = fs.readFileSync(path.join(projRoot, "shaders/cinematic_ar_post.gdshader"), "utf8");
check(postShader.includes("hint_screen_texture"), "cinematic_ar_post.gdshader missing hint_screen_texture");
check(postShader.includes("ca_strength"), "cinematic_ar_post.gdshader missing chromatic aberration");
check(postShader.includes("grade_strength"), "cinematic_ar_post.gdshader missing color grading");
check(postShader.includes("grain_strength"), "cinematic_ar_post.gdshader missing film grain");

const lightingRig = fs.readFileSync(path.join(projRoot, "scripts/ar_lighting_rig.gd"), "utf8");
for (const token of ["BG_CAMERA_FEED", "BG_CANVAS", "background_canvas_max_layer = -1", "background_camera_feed_id", "AMBIENT_SOURCE_SKY", "TONE_MAPPER_ACES", "glow_enabled = true", "shadow_enabled = true"]) {
  check(lightingRig.includes(token), `ar_lighting_rig.gd missing ${token}`);
}
for (const forbidden of ["sdfgi_enabled", "ssao_enabled", "ssil_enabled", "ssr_enabled", "volumetric_fog_enabled"]) {
  const codeOnly = lightingRig.split(/\r?\n/).filter((l) => !l.trim().startsWith("#")).join("\n");
  check(!codeOnly.includes(forbidden), `ar_lighting_rig.gd must NOT enable Forward+-only ${forbidden}`);
}

// 8c. Phase 1 ARKit GDExtension, UV transform, LiDAR occlusion & CI checks
const gdextMm = fs.readFileSync(path.join(root, "experimental/godot/ios/gdextension/GodotARKitGDExtension.mm"), "utf8");
const gdextCfg = fs.readFileSync(path.join(projRoot, "bin/godot_arkit_bridge.gdextension"), "utf8");
const ycbcrShader = fs.readFileSync(path.join(projRoot, "shaders/arkit_ycbcr_passthrough.gdshader"), "utf8");
const occShader = fs.readFileSync(path.join(projRoot, "shaders/ar_depth_occlusion.gdshader"), "utf8");
check(gdextMm.includes("godot_arkit_bridge_init"), "GodotARKitGDExtension.mm missing godot_arkit_bridge_init");
check(gdextCfg.includes('entry_symbol = "godot_arkit_bridge_init"'), "godot_arkit_bridge.gdextension missing matching entry_symbol");
check(gdextCfg.includes("GodotARKitBridge.xcframework"), "godot_arkit_bridge.gdextension missing xcframework reference");
check(godotSection.includes("build_arkit_gdextension.sh"), "codemagic.yaml ios-godot-experimental must invoke build_arkit_gdextension.sh");
check(ycbcrShader.includes("uv_row0") && ycbcrShader.includes("uv_row1"), "arkit_ycbcr_passthrough.gdshader missing UV displayTransform uniforms");
check(occShader.includes("depth_draw_opaque") && occShader.includes("SCREEN_UV"), "ar_depth_occlusion.gdshader missing opaque depth/SCREEN_UV occlusion");
check(arH.includes("godot_ar_copy_mesh_anchor") && arMm.includes("ARMeshAnchor"), "GodotARKitBridge missing LiDAR ARMeshAnchor support");
check(arH.includes("ambientColorTemperature") && arMm.includes("lightEstimationEnabled = YES"), "GodotARKitBridge missing ARLightEstimate support");

// 8d. Guard against untyped `const X := [...]` subscripted with `var y := X[...]` (Godot 4.6 parse error)
for (const f of fs.readdirSync(path.join(projRoot, "scripts")).filter((n) => n.endsWith(".gd"))) {
  const src = fs.readFileSync(path.join(projRoot, "scripts", f), "utf8");
  const untypedConsts = [...src.matchAll(/^const\s+([A-Z0-9_]+)\s*:=\s*\[/gm)].map((m) => m[1]);
  for (const name of untypedConsts) {
    const badUse = new RegExp(`var\\s+\\w+\\s*:=\\s*${name}\\s*\\[`);
    check(!badUse.test(src), `${f}: untyped const ${name} subscripted with ':=' (causes Godot 4.6 parse error)`);
  }
}

// 8b. Regression guards for white-screen fix & floating 15cm wheels fix
const projectCfg = fs.readFileSync(path.join(projRoot, "project.godot"), "utf8");
check(projectCfg.includes("viewport/transparent_background=false"), "project.godot must set viewport/transparent_background=false to prevent white iOS UIView bleed");
const caravanScene = fs.readFileSync(path.join(projRoot, "scenes/caravan.tscn"), "utf8");
check((caravanScene.match(/wheel_rest_length = 0\.0045/g) || []).length === 4, "caravan.tscn must set wheel_rest_length = 0.0045 on all 4 wheels");

// 9. Scene layer ordering, load_steps, ExtResource/SubResource consistency & res:// resolution
check(mainScene.includes('[node name="CameraLayer" type="CanvasLayer" parent="."]\nlayer = -1'), "main_ar.tscn CameraLayer must be layer = -1");
check(mainScene.includes('[node name="PostProcessLayer" type="CanvasLayer" parent="."]\nlayer = 0'), "main_ar.tscn PostProcessLayer must be layer = 0");
check(mainScene.includes('[node name="HUD" type="CanvasLayer" parent="."]\nlayer = 1'), "main_ar.tscn HUD must be layer = 1");

for (const sceneRel of ["scenes/main_ar.tscn", "scenes/caravan.tscn", "scenes/pilot_walker.tscn"]) {
  const src = fs.readFileSync(path.join(projRoot, sceneRel), "utf8");
  const headerMatch = src.match(/\[gd_scene\s+load_steps=(\d+)\s+format=3\]/);
  const extIds = new Set();
  const subIds = new Set();
  let dupFound = false;
  for (const m of src.matchAll(/\[ext_resource\s+[^\]]*id="([^"]+)"/g)) {
    if (extIds.has(m[1])) dupFound = true;
    extIds.add(m[1]);
  }
  for (const m of src.matchAll(/\[sub_resource\s+[^\]]*id="([^"]+)"/g)) {
    if (subIds.has(m[1])) dupFound = true;
    subIds.add(m[1]);
  }
  check(!dupFound, `${sceneRel} has duplicate ExtResource/SubResource ID`);
  const expectedSteps = extIds.size + subIds.size + 1;
  check(headerMatch && Number(headerMatch[1]) === expectedSteps, `${sceneRel} load_steps expected ${expectedSteps}, got ${headerMatch ? headerMatch[1] : "missing"}`);
  for (const m of src.matchAll(/ExtResource\("([^"]+)"\)/g)) {
    check(extIds.has(m[1]), `${sceneRel} references missing ExtResource("${m[1]}")`);
  }
  for (const m of src.matchAll(/SubResource\("([^"]+)"\)/g)) {
    check(subIds.has(m[1]), `${sceneRel} references missing SubResource("${m[1]}")`);
  }
}

// Verify every res:// path referenced across .tscn/.gd files exists (icon.png is copied in CI).
function walkProject(dir, out = []) {
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) walkProject(full, out);
    else if (/\.(tscn|gd|gdshader)$/.test(entry.name)) out.push(full);
  }
  return out;
}
for (const file of walkProject(projRoot)) {
  const src = fs.readFileSync(file, "utf8");
  for (const m of src.matchAll(/res:\/\/([^"'\s)]+)/g)) {
    const relRes = m[1];
    if (relRes === "icon.png" || relRes.includes("%")) continue;
    check(fs.existsSync(path.join(projRoot, relRes)), `${path.relative(root, file)} references missing res://${relRes}`);
  }
}

console.log(`Godot experiment verification: ${passed} passed, ${failures.length} failed`);
if (failures.length) {
  console.error("FAILURES:\n" + failures.map((f) => " - " + f).join("\n"));
  process.exit(1);
}
