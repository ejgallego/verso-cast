import { execFileSync } from "node:child_process";
import { createServer } from "node:http";
import { copyFile, mkdir, readFile } from "node:fs/promises";
import { resolve, sep } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { build } from "esbuild";

const root = fileURLToPath(new URL("..", import.meta.url));
const lake = args => execFileSync("lake", args, { cwd: root, encoding: "utf8", stdio: ["ignore", "pipe", "inherit"] });

// One asset-staging path for the small widget and the live comparison.
export async function stageProgram(moduleName, output, { cwd = root } = {}) {
  const pack = JSON.parse(execFileSync("lake", ["--json", "query", `+${moduleName}:virResourcePack`], {
    cwd, encoding: "utf8", stdio: ["ignore", "pipe", "inherit"],
  }));
  lake(["exe", "cast-assets", "site", resolve(cwd, pack), output]);
  return output;
}

export async function stageBrowserDemo(moduleName, output, entryPoint) {
  output = await stageProgram(moduleName, resolve(output));
  await copyFile(resolve(root, "examples/browser/index.html"), resolve(output, "index.html"));
  await build({
    absWorkingDir: root, entryPoints: [entryPoint],
    outfile: resolve(output, "app.js"), bundle: true, format: "esm", target: "es2022",
  });
  return output;
}

export function stageDemo() {
  return stageBrowserDemo("VersoCastDemo", resolve(root, "_out/demo"), "examples/browser/main.mjs");
}

export async function serveDemo(directory) {
  const types = { js: "text/javascript", json: "application/json", wasm: "application/wasm", html: "text/html",
    svg: "image/svg+xml", png: "image/png", css: "text/css",
    woff2: "font/woff2", woff: "font/woff", ttf: "font/ttf" };
  const server = createServer(async (request, response) => {
    try {
      const pathname = decodeURIComponent(new URL(request.url, "http://localhost").pathname);
      const path = resolve(directory, pathname === "/" ? "index.html" : "." + pathname);
      if (!path.startsWith(directory + sep)) throw Error("outside demo output");
      const bytes = await readFile(path);
      const immutable = /^\/[0-9a-f]{64}(?:\.virres$|\/)/.test(pathname);
      response.writeHead(200, { "Content-Type": types[path.split(".").at(-1)] ?? "application/octet-stream",
        "Cache-Control": immutable ? "public, max-age=31536000, immutable" : "no-store" });
      response.end(bytes);
    } catch {
      response.writeHead(404); response.end("Not found");
    }
  });
  await new Promise((accept, reject) => { server.once("error", reject); server.listen(0, "127.0.0.1", accept); });
  return { server, url: `http://127.0.0.1:${server.address().port}/` };
}

if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  const { server, url } = await serveDemo(await stageDemo());
  console.log(`Verso Cast: ${url}`);
  process.once("SIGINT", () => server.close());
  process.once("SIGTERM", () => server.close());
}
