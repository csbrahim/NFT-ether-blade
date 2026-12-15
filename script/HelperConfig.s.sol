// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Script} from "forge-std/Script.sol";

contract HelperConfig is Script {
    error HelperConfig__UnsupportedChain(uint256 chainId);

    struct NetworkConfig {
        uint256 mintPrice;
        uint256 maxSupply;
        uint256 trainingBaseCost; // cost to train a blade at level L = trainingBaseCost * L
        address deployer; // account used to broadcast the deployment (it becomes the owner)
    }

    NetworkConfig public activeNetworkConfig;

    address public constant ANVIL_DEFAULT_ACCOUNT = 0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266;

    constructor() {
        if (block.chainid == 11155111) {
            activeNetworkConfig = getSepoliaConfig();
        } else if (block.chainid == 1) {
            activeNetworkConfig = getMainnetConfig();
        } else if (block.chainid == 31337) {
            activeNetworkConfig = getOrCreateAnvilConfig();
        } else {
            revert HelperConfig__UnsupportedChain(block.chainid);
        }
    }

    function getSepoliaConfig() public pure returns (NetworkConfig memory) {
        return NetworkConfig({
            mintPrice: 0.01 ether,
            maxSupply: 5000,
            trainingBaseCost: 0.0005 ether,
            deployer: 0xadeBd71604AC927D0ca67BDd99a3f9127192aeC9
        });
    }

    function getMainnetConfig() public pure returns (NetworkConfig memory) {
        return NetworkConfig({
            mintPrice: 0.01 ether,
            maxSupply: 5000,
            trainingBaseCost: 0.0005 ether,
            deployer: address(0) // MUST be set before mainnet deployment (DeployEtherBlade reverts otherwise)
        });
    }

    function getOrCreateAnvilConfig() public pure returns (NetworkConfig memory) {
        return NetworkConfig({
            mintPrice: 0.01 ether, maxSupply: 5000, trainingBaseCost: 0.0005 ether, deployer: ANVIL_DEFAULT_ACCOUNT
        });
    }

    function getConfig() external view returns (NetworkConfig memory) {
        return activeNetworkConfig;
    }
}
