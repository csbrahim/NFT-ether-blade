export { ETHER_BLADE_ABI } from "./etherBladeAbi";

/**
 * Address of the v2 deployment. Set it in `.env.local` and in the Vercel project settings:
 *   NEXT_PUBLIC_ETHER_BLADE_ADDRESS=0x...
 * It is intentionally NOT hardcoded: pointing the v2 ABI at the old v1 address would make every call fail.
 */
export const ETHER_BLADE_ADDRESS = process.env.NEXT_PUBLIC_ETHER_BLADE_ADDRESS as `0x${string}`;

if (!ETHER_BLADE_ADDRESS) {
  console.error("Missing NEXT_PUBLIC_ETHER_BLADE_ADDRESS: set it to the deployed EtherBlade v2 address.");
}