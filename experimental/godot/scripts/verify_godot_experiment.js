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
  "experimental/godot/ios/GodotSafeBootMarker.swift",
  "experimental/godot/ios/GodotDiagnosticsSampler.swift",
  "experimental/godot/project/project.godot",
  "experimental/godot/project/export_presets.cfg",
  "experimental/godot/project/shaders/arkit_ycbcr_passthrough.gdshader",
  "experimental/godot/project/scripts/ar_camera_backdrop.gd",
  "experimental/godot/project/scripts/safe_mode_guard.gd",
  "experimental/godot/project/scripts/save_isolation.gd",
  "experimental/godot/project/scripts/vehicle_profiles.gd",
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

console.log(`Godot experiment verification: ${passed} passed, ${failures.length} failed`);
if (failures.length) {
  console.error("FAILURES:\n" + failures.map((f) => " - " + f).join("\n"));
  process.exit(1);
}
