import { loadConfig } from "./config.js";
import { advertiseGateway } from "./discovery.js";
import { GatewayService } from "./gateway-service.js";
import { createGatewayHTTPServer } from "./http-server.js";
import { SimulatedCameraAdapter } from "./simulated-camera.js";

const config = await loadConfig();
const controlURL = `http://${config.publicHost}:${config.port}`;
const service = new GatewayService({
  gatewayID: config.gatewayID,
  name: config.name,
  pairingRequired: config.pairingRequired,
  pairingCode: config.pairingCode,
  adapter: new SimulatedCameraAdapter(config.sampleVideoPath, config.recordingsDirectory),
});
service.setOrigin(controlURL);
const server = createGatewayHTTPServer(service);
await new Promise<void>((resolve, reject) => {
  server.once("error", reject);
  server.listen(config.port, config.host, resolve);
});
const discovery = await advertiseGateway(service, config.port, controlURL);

console.log(`Kwils Edge Gateway ready at ${controlURL}`);
console.log(`Pairing code is stored locally at ${config.pairingCodePath}`);
console.log("Adapter: simulated reference camera (not production hardware)");

let shuttingDown = false;
async function shutdown(): Promise<void> {
  if (shuttingDown) return;
  shuttingDown = true;
  await discovery.shutdown();
  await new Promise<void>((resolve) => server.close(() => resolve()));
}
process.on("SIGINT", () => void shutdown().finally(() => process.exit(0)));
process.on("SIGTERM", () => void shutdown().finally(() => process.exit(0)));
