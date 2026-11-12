import { existsSync } from "node:fs";
import { resolve } from "node:path";

const out = resolve(import.meta.dirname, "../dist/index.cjs");
if (!existsSync(out)) {
  console.error("bundle missing:", out);
  process.exit(1);
}
console.log("bundle ok:", out);
