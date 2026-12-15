"use client";

import React, { useMemo, useEffect, useState } from "react";
import { useAccount, useReadContracts, useWriteContract, useWaitForTransactionReceipt } from "wagmi";
import { formatEther } from "viem";
import { ETHER_BLADE_ADDRESS, ETHER_BLADE_ABI } from "@/config/contract";
import { decodeTokenURI, EtherBladeMetadata } from "@/utils/decodeMetadata";
import { parseTxError } from "@/utils/parseTxError";
import { Sword, TrendingUp, Shield, Clock, AlertCircle } from "lucide-react";

interface BladeCardProps {
  tokenId: bigint;
  /** Read once by the parent from the contract (TRAINING_COOLDOWN). */
  cooldownSeconds: number;
  paused?: boolean;
  onActionComplete?: () => void;
}

const MAX_LEVEL = 100;
const contract = { address: ETHER_BLADE_ADDRESS, abi: ETHER_BLADE_ABI } as const;

export function BladeCard({ tokenId, cooldownSeconds, paused = false, onActionComplete }: BladeCardProps) {
  const { address: userAddress } = useAccount();

  // Multicall: tokenURI, stats, owner and the *current* training cost in one RPC call
  const { data, isError, isLoading, refetch } = useReadContracts({
    contracts: [
      { ...contract, functionName: "tokenURI", args: [tokenId] },
      { ...contract, functionName: "getStats", args: [tokenId] },
      { ...contract, functionName: "ownerOf", args: [tokenId] },
      { ...contract, functionName: "getTrainingCost", args: [tokenId] }, // reverts at max level
    ],
  });

  const rawTokenURI = data?.[0]?.status === "success" ? data[0].result : undefined;
  const stats = data?.[1]?.status === "success" ? data[1].result : undefined;
  const ownerAddress = data?.[2]?.status === "success" ? data[2].result : undefined;
  const trainingCost = data?.[3]?.status === "success" ? data[3].result : undefined;

  const metadata: EtherBladeMetadata | null = useMemo(
    () => (typeof rawTokenURI === "string" ? decodeTokenURI(rawTokenURI) : null),
    [rawTokenURI]
  );

  const level = stats ? Number(stats.level) : 1;
  const attackPower = stats ? Number(stats.attackPower) : 10;
  const lastTrained = stats ? Number(stats.lastTrained) : 0;

  const isOwner =
    userAddress && ownerAddress ? userAddress.toLowerCase() === ownerAddress.toLowerCase() : false;
  const isMaxLevel = level >= MAX_LEVEL;

  // Live cooldown countdown (lastTrained is set at mint too, so the first training also waits)
  const [secondsRemaining, setSecondsRemaining] = useState<number>(0);

  useEffect(() => {
    const tick = () => {
      if (!lastTrained) return setSecondsRemaining(0);
      const diff = lastTrained + cooldownSeconds - Math.floor(Date.now() / 1000);
      setSecondsRemaining(diff > 0 ? diff : 0);
    };
    tick();
    const interval = setInterval(tick, 1000);
    return () => clearInterval(interval);
  }, [lastTrained, cooldownSeconds]);

  const isCooldownActive = secondsRemaining > 0;

  const formatCountdown = (total: number) => {
    const m = Math.floor(total / 60);
    const s = total % 60;
    return `${m}m ${s.toString().padStart(2, "0")}s`;
  };

  const { writeContract, data: txHash, isPending: isSigning, error: writeError, reset: resetWrite } =
    useWriteContract();
  const { isLoading: isConfirming, isSuccess: isConfirmed } = useWaitForTransactionReceipt({ hash: txHash });

  useEffect(() => {
    if (isConfirmed) {
      refetch(); // new level => new stats, new cost, new art
      onActionComplete?.();
    }
  }, [isConfirmed, refetch, onActionComplete]);

  const handleTrain = () => {
    if (trainingCost === undefined) return;
    resetWrite();
    writeContract({
      ...contract,
      functionName: "trainBlade",
      args: [tokenId],
      value: trainingCost, // exact cost = i_trainingBaseCost * currentLevel
    });
  };

  const getTierGlow = () => {
    if (level >= 20) return "border-yellow-500/60 shadow-yellow-500/20 shadow-2xl";
    if (level >= 10) return "border-cyan-500/60 shadow-cyan-500/20 shadow-2xl";
    return "border-purple-500/30 shadow-purple-500/10 shadow-xl";
  };

  const getTierBadge = () => {
    if (level >= 20) return { label: "Legendary", color: "bg-yellow-500/20 text-yellow-300 border-yellow-500/40" };
    if (level >= 10) return { label: "Adept", color: "bg-cyan-500/20 text-cyan-300 border-cyan-500/40" };
    return { label: "Novice", color: "bg-gray-800 text-gray-300 border-gray-700" };
  };

  const tier = getTierBadge();

  if (isError) {
    return (
      <div className="bg-gray-950 border border-red-500/30 p-6 rounded-2xl text-center text-red-400 flex flex-col items-center gap-2">
        <AlertCircle size={28} />
        <p className="font-semibold">Token #{tokenId.toString()} Failed to Load</p>
        <button onClick={() => refetch()} className="text-xs text-purple-400 underline mt-2">
          Retry
        </button>
      </div>
    );
  }

  if (isLoading || !metadata) {
    return (
      <div className="animate-pulse bg-gray-950 border border-gray-800 p-6 rounded-2xl h-[480px] flex flex-col justify-between">
        <div className="w-full h-56 bg-gray-900 rounded-xl" />
        <div className="space-y-3">
          <div className="h-6 bg-gray-900 rounded-md w-3/4" />
          <div className="grid grid-cols-2 gap-3">
            <div className="h-10 bg-gray-900 rounded-lg" />
            <div className="h-10 bg-gray-900 rounded-lg" />
          </div>
        </div>
        <div className="h-12 bg-gray-900 rounded-xl w-full" />
      </div>
    );
  }

  const trainDisabled =
    !isOwner || isCooldownActive || isMaxLevel || paused || trainingCost === undefined || isSigning || isConfirming;

  return (
    <div className={`bg-gray-950 border p-5 rounded-2xl transition-all duration-300 flex flex-col justify-between ${getTierGlow()}`}>
      <div>
        <div className="flex justify-between items-center mb-3">
          <span className="text-xs font-mono font-bold text-gray-400 bg-gray-900 px-2.5 py-1 rounded-md border border-gray-800">
            #{tokenId.toString()}
          </span>

          <div className="flex items-center gap-2">
            <span className={`text-xs font-bold px-2.5 py-1 rounded-md border ${tier.color}`}>{tier.label}</span>
            {isOwner && (
              <span className="text-xs font-bold px-2 py-1 rounded-md bg-purple-500/20 text-purple-300 border border-purple-500/30 flex items-center gap-1">
                <Shield size={12} /> You
              </span>
            )}
          </div>
        </div>

        <div className="rounded-xl overflow-hidden border border-gray-800 bg-black mb-4 aspect-square flex items-center justify-center p-2 relative group">
          {/* eslint-disable-next-line @next/next/no-img-element */}
          <img
            src={metadata.image}
            alt={metadata.name}
            className="w-full h-full object-contain transition-transform duration-300 group-hover:scale-105"
          />
        </div>

        <h3 className="text-lg font-black text-white mb-3 truncate">{metadata.name}</h3>

        <div className="grid grid-cols-2 gap-2.5 mb-5">
          <div className="bg-gray-900/90 border border-gray-800 p-2.5 rounded-xl flex items-center gap-2.5">
            <TrendingUp size={18} className="text-cyan-400 flex-shrink-0" />
            <div>
              <p className="text-[10px] text-gray-400 uppercase tracking-wider font-semibold">Level</p>
              <p className="text-sm font-black text-white">{level} / {MAX_LEVEL}</p>
            </div>
          </div>

          <div className="bg-gray-900/90 border border-gray-800 p-2.5 rounded-xl flex items-center gap-2.5">
            <Sword size={18} className="text-red-400 flex-shrink-0" />
            <div>
              <p className="text-[10px] text-gray-400 uppercase tracking-wider font-semibold">Attack Power</p>
              <p className="text-sm font-black text-white">{attackPower}</p>
            </div>
          </div>
        </div>
      </div>

      <div>
        {writeError && (
          <p className="text-xs text-red-400 mb-2 text-center bg-red-950/40 p-1.5 rounded border border-red-500/20">
            {parseTxError(writeError)}
          </p>
        )}

        <button
          onClick={handleTrain}
          disabled={trainDisabled}
          className={`w-full py-3.5 rounded-xl font-black text-sm transition-all duration-200 flex items-center justify-center gap-2 ${
            !isOwner
              ? "bg-gray-900 text-gray-500 border border-gray-800 cursor-not-allowed"
              : isMaxLevel
              ? "bg-yellow-950/40 text-yellow-400 border border-yellow-500/30 cursor-not-allowed"
              : isCooldownActive || paused
              ? "bg-gray-900 text-gray-400 border border-gray-800 cursor-not-allowed"
              : "bg-gradient-to-r from-purple-600 via-pink-600 to-red-500 hover:opacity-90 active:scale-95 text-white shadow-lg shadow-purple-500/20"
          }`}
        >
          {isSigning ? (
            "Check Wallet..."
          ) : isConfirming ? (
            "Upgrading Stats on Chain..."
          ) : !isOwner ? (
            `Owned by ${ownerAddress ? `${ownerAddress.slice(0, 6)}...${ownerAddress.slice(-4)}` : "Other"}`
          ) : isMaxLevel ? (
            "🏆 MAX LEVEL REACHED (100)"
          ) : paused ? (
            "⏸️ Game paused"
          ) : isCooldownActive ? (
            <>
              <Clock size={16} className="text-pink-400 animate-spin" />
              <span>Cooldown: {formatCountdown(secondsRemaining)}</span>
            </>
          ) : (
            <>
              <Sword size={16} />
              <span>
                TRAIN BLADE (+15 AP){trainingCost !== undefined ? ` · ${formatEther(trainingCost)} ETH` : ""}
              </span>
            </>
          )}
        </button>
      </div>
    </div>
  );
}