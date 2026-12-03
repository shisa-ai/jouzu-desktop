// Builds everything a packaged Jouzu Desktop ships, from one source tree:
// the web UI (`dist`) and the release host (`host/target/release`). Tauri runs
// this before it compiles the shell, so an installer can never pair a fresh UI
// with a host left over from an earlier build.
//
// Every build gets a new id in `.build-id`. The host and the shell both compile
// it in (see their build.rs); a release shell refuses to start a host with a
// different id, instead of running a mixed install.
import { spawnSync } from "node:child_process";
import { randomBytes } from "node:crypto";
import { copyFileSync, existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { onlyVersionStamped } from "../../../packaging/desktop/set-version.mjs";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const buildId = `${new Date().toISOString().replace(/[-:.]/gu, "")}-${randomBytes(4).toString("hex")}`;
writeFileSync(join(root, ".build-id"), `${buildId}\n`);
// The commit goes in beside the id, so every report names the exact source.
const git = (args) => spawnSync(`git ${args}`, { cwd: root, shell: true, encoding: "utf8" });
const head = git("rev-parse --short=12 HEAD").stdout?.trim() || "unknown";
// A stable release is built from the candidate's commit with its version stamped by
// packaging/desktop/set-version.mjs (#86). That stamp is the release, not a local
// change, so only a difference beyond it marks the build dirty (#205).
const top = git("rev-parse --show-toplevel").stdout?.trim() ?? "";
const changed = (git("diff --name-only HEAD").stdout ?? "").split("\n").map((line) => line.trim()).filter(Boolean);
const version = JSON.parse(readFileSync(join(root, "package.json"), "utf8")).version;
const committed = (path) => {
  const shown = git(`show HEAD:${path}`);
  return shown.status === 0 ? shown.stdout : null;
};
const working = (path) => (existsSync(join(top, path)) ? readFileSync(join(top, path), "utf8") : null);
const dirty = changed.length && !onlyVersionStamped(changed, version, committed, working) ? "-dirty" : "";
writeFileSync(join(root, ".build-commit"), `${head}${dirty}\n`);
console.log(`Jouzu Desktop build ${buildId} commit ${head}${dirty}`);

function run(command) {
  const result = spawnSync(command, { cwd: root, stdio: "inherit", shell: true });
  if (result.status !== 0) process.exit(result.status ?? 1);
}

run("npm run build");

// Tauri passes the triple it is building for. Build the host for the same
// target, then stage it at the one path tauri.conf.json bundles from.
const target = process.env.TAURI_ENV_TARGET_TRIPLE;
const native = /^host: (.+)$/mu.exec(spawnSync("rustc -vV", { shell: true, encoding: "utf8" }).stdout ?? "")?.[1];
const cross = target && target !== native ? target : "";
run(`cargo build --release --locked --manifest-path host/Cargo.toml${cross ? ` --target ${cross}` : ""}`);
const windows = (cross || native || "").includes("windows");
const built = join(root, "host", "target", ...(cross ? [cross] : []), "release", windows ? "jouzu-host.exe" : "jouzu-host");
mkdirSync(join(root, "host", "target", "package"), { recursive: true });
const staged = join(root, "host", "target", "package", "jouzu-host.exe");
copyFileSync(built, staged);

// A Windows release signs every binary it ships (#211). Tauri signs the shell and the installer
// through bundle.windows.signCommand, but the host is bundled as a resource, which Tauri does
// not sign, so it is signed here with the same script. Local and pull request builds have no
// JOUZU_WINDOWS_SIGN and stay unsigned.
if (windows && process.env.JOUZU_WINDOWS_SIGN) {
  run(`pwsh -NoProfile -File "${process.env.JOUZU_WINDOWS_SIGN}" "${staged}"`);
}
