"use client";

import { useEffect, useState } from "react";
import { ConnectButton } from "@rainbow-me/rainbowkit";
import {
  useAccount,
  useReadContract,
  useReadContracts,
  useWriteContract,
  useWaitForTransactionReceipt,
  useChainId,
} from "wagmi";
import { formatEther } from "viem";
import { sepolia } from "wagmi/chains";
import { ETHER_BLADE_ADDRESS, ETHER_BLADE_ABI } from "@/config/contract";
import { BladeCard } from "@/components/BladeCard";
import { parseTxError } from "@/utils/parseTxError";

const PAGE_SIZE = 12;
const contract = { address: ETHER_BLADE_ADDRESS, abi: ETHER_BLADE_ABI } as const;

export default function Home() {
  const { address, isConnected } = useAccount();
  const chainId = useChainId();
  const isWrongNetwork = isConnected && chainId !== sepolia.id;
  const [visibleCount, setVisibleCount] = useState(PAGE_SIZE);

  // One multicall for all global config/state
  const { data, refetch, isLoading } = useReadContracts({
    contracts: [
      { ...contract, functionName: "totalSupply" },
      { ...contract, functionName: "i_mintPrice" },
      { ...contract, functionName: "i_maxSupply" },
      { ...contract, functionName: "paused" },
      { ...contract, functionName: "MAX_PER_WALLET" },
      { ...contract, functionName: "TRAINING_COOLDOWN" },
    ],
  });

  const { data: mintedByMeRaw, refetch: refetchMinted } = useReadContract({
    ...contract,
    functionName: "getMintedCount",
    args: address ? [address] : undefined,
    query: { enabled: !!address },
  });

  const totalMinted = data?.[0]?.status === "success" ? Number(data[0].result) : 0;
  const mintPrice = data?.[1]?.status === "success" ? (data[1].result as bigint) : undefined;
  const maxSupply = data?.[2]?.status === "success" ? Number(data[2].result) : undefined;
  const paused = data?.[3]?.status === "success" ? (data[3].result as boolean) : false;
  const maxPerWallet = data?.[4]?.status === "success" ? Number(data[4].result) : undefined;
  const cooldownSeconds = data?.[5]?.status === "success" ? Number(data[5].result) : 3600;
  const mintedByMe = mintedByMeRaw !== undefined ? Number(mintedByMeRaw) : 0;

  const soldOut = maxSupply !== undefined && totalMinted >= maxSupply;
  const walletCapReached = maxPerWallet !== undefined && mintedByMe >= maxPerWallet;

  // Newest first, paginated (never render thousands of cards at once)
  const tokenIds = Array.from({ length: Math.min(totalMinted, visibleCount) }, (_, i) => BigInt(totalMinted - i));

  const { writeContract, data: txHash, isPending: isSigning, error: writeError, reset: resetWrite } =
    useWriteContract();
  const { isLoading: isConfirming, isSuccess: isConfirmed } = useWaitForTransactionReceipt({ hash: txHash });

  useEffect(() => {
    if (isConfirmed) {
      refetch();
      refetchMinted();
    }
  }, [isConfirmed, refetch, refetchMinted]);

  const handleMint = () => {
    if (mintPrice === undefined) return;
    resetWrite();
    writeContract({ ...contract, functionName: "mintBlade", value: mintPrice }); // exact payment
  };

  const mintDisabled =
    isSigning || isConfirming || isWrongNetwork || mintPrice === undefined || paused || soldOut || walletCapReached;

  const mintLabel = isSigning
    ? "Check Wallet..."
    : isConfirming
    ? "Forging Blade on Chain..."
    : paused
    ? "PAUSED"
    : soldOut
    ? "SOLD OUT"
    : walletCapReached
    ? `LIMIT REACHED (${maxPerWallet})`
    : mintPrice !== undefined
    ? `FORGE BLADE (${formatEther(mintPrice)} ETH)`
    : "Loading...";

  return (
    <main className="min-h-screen bg-black text-white p-4 sm:p-8">
      <nav className="flex justify-between items-center mb-12 border-b border-gray-800 pb-6 max-w-6xl mx-auto">
        <div className="flex items-center gap-3">
          <span className="text-3xl">⚔️</span>
          <h1 className="text-3xl font-black italic tracking-tighter text-transparent bg-clip-text bg-gradient-to-r from-purple-400 via-pink-500 to-red-500">
            ETHER-BLADE
          </h1>
        </div>
        <ConnectButton />
      </nav>

      {isWrongNetwork && (
        <div className="max-w-6xl mx-auto mb-8 p-4 bg-yellow-900/40 border border-yellow-500/50 text-yellow-300 rounded-xl text-center text-sm font-semibold">
          ⚠️ Please switch your wallet to <span className="underline font-bold">Sepolia Testnet</span> to interact with EtherBlade.
        </div>
      )}

      {paused && (
        <div className="max-w-6xl mx-auto mb-8 p-4 bg-red-950/40 border border-red-500/50 text-red-300 rounded-xl text-center text-sm font-semibold">
          ⏸️ The game is currently paused by the owner. Minting and training are disabled.
        </div>
      )}

      {!isConnected ? (
        <div className="text-center py-24 max-w-2xl mx-auto">
          <div className="inline-block p-4 bg-purple-950/40 border border-purple-500/30 rounded-2xl mb-6 shadow-lg shadow-purple-500/10">
            <span className="text-5xl">🛡️</span>
          </div>
          <h2 className="text-5xl font-black mb-4 tracking-tight">Forge Your On-Chain Blade.</h2>
          <p className="text-gray-400 mb-8 text-lg">
            Connect your wallet to mint 100% on-chain dynamic SVG GameFi NFTs. Train your blade, gain Attack Power, and evolve from Novice to Legendary tier.
          </p>
          <div className="inline-block">
            <ConnectButton />
          </div>
        </div>
      ) : (
        <div className="max-w-6xl mx-auto">
          <div className="flex flex-col sm:flex-row justify-between items-start sm:items-end gap-6 mb-10 bg-gray-950 p-6 rounded-2xl border border-gray-800">
            <div>
              <div className="flex items-center gap-2 mb-1">
                <span className="h-2.5 w-2.5 rounded-full bg-green-500 animate-pulse" />
                <span className="text-xs uppercase tracking-widest text-gray-400 font-bold">Armory Live</span>
              </div>
              <h2 className="text-3xl font-black tracking-tight">Armory Collection</h2>
              <p className="text-gray-400 mt-1 text-sm">
                Total Blades Forged:{" "}
                <span className="text-purple-400 font-bold">
                  {isLoading ? "..." : totalMinted} / {maxSupply?.toLocaleString() ?? "..."}
                </span>{" "}
                | Mint Price:{" "}
                <span className="text-pink-400 font-bold">
                  {mintPrice !== undefined ? `${formatEther(mintPrice)} ETH` : "..."}
                </span>
                {maxPerWallet !== undefined && (
                  <>
                    {" "}| Your mints:{" "}
                    <span className="text-purple-400 font-bold">
                      {mintedByMe} / {maxPerWallet}
                    </span>
                  </>
                )}
              </p>
            </div>

            <button
              onClick={handleMint}
              disabled={mintDisabled}
              className="w-full sm:w-auto px-8 py-4 bg-gradient-to-r from-purple-500 via-pink-600 to-red-500 text-white font-black rounded-xl hover:opacity-90 transition-all active:scale-95 disabled:opacity-40 disabled:pointer-events-none shadow-lg shadow-purple-500/20"
            >
              {mintLabel}
            </button>
          </div>

          {writeError && (
            <div className="mb-6 p-4 bg-red-950/50 border border-red-500/50 text-red-300 rounded-xl text-center text-sm font-medium">
              ❌ Minting Failed: {parseTxError(writeError)}
            </div>
          )}

          {isConfirmed && (
            <div className="mb-6 p-4 bg-green-950/50 border border-green-500/50 text-green-300 rounded-xl text-center text-sm font-medium">
              🎉 Blade successfully forged on-chain! Your card has been generated below.
            </div>
          )}

          {tokenIds.length === 0 ? (
            <div className="text-center py-20 border border-dashed border-gray-800 rounded-2xl bg-gray-950/50">
              <span className="text-4xl mb-3 block">🗡️</span>
              <p className="text-gray-400 font-semibold mb-2">No Blades forged in the armory yet.</p>
              <p className="text-sm text-gray-600">Be the first warrior to forge Token #1 above!</p>
            </div>
          ) : (
            <>
              <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-8">
                {tokenIds.map((id) => (
                  <BladeCard
                    key={id.toString()}
                    tokenId={id}
                    cooldownSeconds={cooldownSeconds}
                    paused={paused}
                    onActionComplete={refetch}
                  />
                ))}
              </div>

              {visibleCount < totalMinted && (
                <div className="text-center mt-10">
                  <button
                    onClick={() => setVisibleCount((c) => c + PAGE_SIZE)}
                    className="px-6 py-3 rounded-xl border border-gray-700 text-gray-300 font-bold hover:bg-gray-900 transition"
                  >
                    Load more ({totalMinted - visibleCount} left)
                  </button>
                </div>
              )}
            </>
          )}
        </div>
      )}
    </main>
  );
}