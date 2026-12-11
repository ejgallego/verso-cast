// Isolate React 18 in this process. VIR and ReactDOM must use the same React.
import { registerHooks } from "node:module";
import { writeFile } from "node:fs/promises";
import * as React from "react";
import { renderToString } from "react-dom/server";
import { createBoundary } from "../../js/boundary.mjs";

registerHooks({
  resolve(name, context, next) {
    if (name === "react" || name === "react-dom" || name === "react-dom/client")
      return next(name, { ...context, parentURL: import.meta.url });
    return next(name, context);
  },
});
const { openTestRuntime } = await import("../runtime.mjs");
const { runtime } = await openTestRuntime("+VersoCastTests.HostComponents:vir");
try {
  const { Boundary } = createBoundary(React);
  const never = () => { throw Error("client component rendered on server"); };
  const View = runtime.call("VersoCastTests.HostComponents.create", Boundary, {
    "run-placement": never, "blueprint-graph": never, "blueprint-theorem": never, badge: never,
  });
  await writeFile(process.argv[2], renderToString(React.createElement(View, { version: 1 })));
} finally { runtime.dispose(); }
