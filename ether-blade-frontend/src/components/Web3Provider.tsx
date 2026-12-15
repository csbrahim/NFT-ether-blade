"use client";

import React, { ReactNode, useState, useSyncExternalStore } from 'react';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { WagmiProvider, http, fallback } from 'wagmi';
import { sepolia } from 'wagmi/chains';
import { RainbowKitProvider, getDefaultConfig, darkTheme } from '@rainbow-me/rainbowkit';
import '@rainbow-me/rainbowkit/styles.css';

const config = getDefaultConfig({
  appName: 'Ether Blade Game',
  // projectId: '044601f652123a43941d6d72612ff544',
  projectId: '6e35e2436998d31c8f5ad23e76628578',
  chains: [sepolia],
  transports: {
    // Multi-RPC Fallback for high reliability & no rate limits
    [sepolia.id]: fallback([
      http('https://ethereum-sepolia-rpc.publicnode.com'),
      http('https://rpc.sepolia.org'),
      http('https://rpc2.sepolia.org'),
      http(), // Default Viem public RPC fallback
    ]),
  },
  ssr: true,
});

const emptySubscribe = () => () => {};

function useIsMounted() {
  return useSyncExternalStore(
    emptySubscribe,
    () => true,
    () => false
  );
}

export function Web3Provider({ children }: { children: ReactNode }) {
  const [queryClient] = useState(
    () =>
      new QueryClient({
        defaultOptions: {
          queries: {
            // Refetch every 10 seconds or on window focus
            refetchOnWindowFocus: false,
            staleTime: 5_000,
          },
        },
      })
  );
  const mounted = useIsMounted();

  return (
    <WagmiProvider config={config}>
      <QueryClientProvider client={queryClient}>
        <RainbowKitProvider
          theme={darkTheme({
            accentColor: '#ec4899', // Pink-500 matching the theme
            accentColorForeground: 'white',
            borderRadius: 'large',
          })}
        >
          {mounted ? children : <div className="min-h-screen bg-black" />}
        </RainbowKitProvider>
      </QueryClientProvider>
    </WagmiProvider>
  );
}