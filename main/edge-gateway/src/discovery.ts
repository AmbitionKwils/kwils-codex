import { getResponder, type CiaoService, type Responder } from "@homebridge/ciao";
import { deviceCapabilities } from "./contracts.js";
import type { GatewayService } from "./gateway-service.js";

export interface GatewayDiscovery {
  shutdown(): Promise<void>;
}

export async function advertiseGateway(service: GatewayService, port: number, controlURL: string): Promise<GatewayDiscovery> {
  const responder: Responder = getResponder();
  const info = service.info();
  const advertisement: CiaoService = responder.createService({
    name: info.name,
    type: "kwils-capture",
    port,
    txt: discoveryTXT(service, controlURL),
  });
  await advertisement.advertise();
  return {
    async shutdown() {
      await advertisement.end();
      await responder.shutdown();
    },
  };
}

export function discoveryTXT(service: GatewayService, controlURL: string): Record<string, string> {
  return {
    control_url: controlURL,
    protocol_version: service.info().protocol_version,
    source_kind: "gateway",
    pairing_required: String(service.info().pairing_required),
    capabilities: deviceCapabilities.join(","),
  };
}
