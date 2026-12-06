/**
 * Deploy flow 516 (WhatsApp Cloud API command ingress) to live Node-RED.
 *   node nodered/live-connection/scripts/deploy-flow-516.mjs
 */
import { readFileSync } from "fs";
import { join, dirname } from "path";
import { fileURLToPath } from "url";
import { createClient, loadConfig } from "../src/client.mjs";

const here = dirname(fileURLToPath(import.meta.url));
const repoRoot = join(here, "..", "..");
const flowFile = "516-whatsapp-interface.json";
const patch = JSON.parse(readFileSync(join(repoRoot, "flows", flowFile), "utf8"));
const patchIds = new Set(patch.map((n) => n.id));

const client = createClient(loadConfig());
const live = await client.request("/flows");

if (!live.some((n) => n.id === "mqtt_broker_local")) {
  throw new Error("mqtt_broker_local is missing on Node-RED. Import 00-base-config.json first.");
}

const before = live.length;
const merged = live.filter((n) => !patchIds.has(n.id));
const removed = before - merged.length;
merged.push(...patch);

await client.request("/flows", {
  method: "POST",
  json: merged,
  headers: { "Node-RED-Deployment-Type": "full" },
});

console.log(
  JSON.stringify(
    {
      ok: true,
      flow: flowFile,
      liveNodesBefore: before,
      patchNodes: patch.length,
      replacedExisting: removed,
      liveNodesAfter: merged.length,
    },
    null,
    2
  )
);
