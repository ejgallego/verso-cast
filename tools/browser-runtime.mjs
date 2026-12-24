import { createBrowserHostBindings } from "lean-vir/host-bindings";
import { createBrowserReactHostBindings } from "lean-vir/react-host-bindings";

// Shared demo bootstrap, using dependency-owned host bindings and cleanup.
export async function openReactRuntime(hostOptions = {}) {
  const url = path => new URL(path, import.meta.url);
  const site = await fetch(url("vir-site.json"));
  if (!site.ok) throw Error(`Cast browser resources: HTTP ${site.status}`);
  const { runtimeModule, runtimeManifest, programPack } = await site.json();
  const { createProgram } = await import(url(runtimeModule).href);
  return createProgram({
    runtimeManifestUrl: url(runtimeManifest),
    programPackUrl: url(programPack),
    requireHostBindings: true,
    defaultHostBindings: () => createBrowserHostBindings({
      ...hostOptions,
      reactHostBindings: createBrowserReactHostBindings,
    }),
  });
}
