export interface Attribute {
  trait_type: string;
  value: string | number;
}

export interface EtherBladeMetadata {
  name: string;
  description: string;
  attributes: Attribute[];
  image: string;
}

export function decodeTokenURI(tokenURI: string): EtherBladeMetadata | null {
  try {
    if (!tokenURI.startsWith("data:application/json;base64,")) {
      return null;
    }
    const base64Data = tokenURI.replace("data:application/json;base64,", "");

    // Cross-browser safe base64 decoding with UTF-8 support
    const jsonString = decodeURIComponent(
      atob(base64Data)
        .split("")
        .map((c) => "%" + ("00" + c.charCodeAt(0).toString(16)).slice(-2))
        .join("")
    );

    return JSON.parse(jsonString) as EtherBladeMetadata;
  } catch (err) {
    console.error("Failed to decode tokenURI:", err);
    return null;
  }
}