import { BaseError, ContractFunctionRevertedError, UserRejectedRequestError, formatEther } from "viem";

/** Turns a wagmi/viem write error into a short message a player can understand. */
export function parseTxError(err: unknown): string {
  if (!(err instanceof BaseError)) return "Transaction failed.";

  if (err.walk((e) => e instanceof UserRejectedRequestError)) {
    return "Transaction rejected in wallet.";
  }

  const reverted = err.walk((e) => e instanceof ContractFunctionRevertedError);
  if (reverted instanceof ContractFunctionRevertedError) {
    const name = reverted.data?.errorName;
    const args = reverted.data?.args as readonly unknown[] | undefined;

    switch (name) {
      case "EtherBlade__TrainingCooldownActive": {
        const secs = Number(args?.[0] ?? 0);
        return `Cooldown still active: ${Math.ceil(secs / 60)} min left.`;
      }
      case "EtherBlade__IncorrectPayment": {
        const expected = args?.[0] as bigint | undefined;
        return expected !== undefined
          ? `Incorrect payment. The contract expects exactly ${formatEther(expected)} ETH (refresh and retry).`
          : "Incorrect payment.";
      }
      case "EtherBlade__MaxLevelReached":
        return "This blade is already at max level.";
      case "EtherBlade__MaxSupplyReached":
        return "Sold out: max supply reached.";
      case "EtherBlade__MaxPerWalletReached":
        return "Mint limit reached for this wallet.";
      case "EtherBlade__NotAuthorized":
        return "You are not the owner (or approved operator) of this blade.";
      case "EnforcedPause":
        return "The game is paused by the owner.";
      default:
        return `Contract reverted${name ? `: ${name}` : "."}`;
    }
  }

  return err.shortMessage || "Transaction failed.";
}