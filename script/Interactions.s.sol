// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Script, console} from "forge-std/Script.sol";
import {EtherBlade} from "../src/EtherBlade.sol";
import {DevOpsTools} from "foundry-devops/src/DevOpsTools.sol";

/// @notice Mints a new EtherBlade on the latest deployment (price read from the contract).
contract MintBladeScript is Script {
    function run() external {
        address mostRecentlyDeployed = DevOpsTools.get_most_recent_deployment("EtherBlade", block.chainid);
        mintBlade(mostRecentlyDeployed);
    }

    function mintBlade(address contractAddress) public {
        uint256 price = EtherBlade(contractAddress).i_mintPrice();
        vm.startBroadcast();
        EtherBlade(contractAddress).mintBlade{value: price}();
        vm.stopBroadcast();
        console.log("Minted EtherBlade from contract:", contractAddress);
    }
}

/// @notice Trains an existing EtherBlade. Token id from env TOKEN_ID (default 1).
contract TrainBladeScript is Script {
    function run() external {
        address mostRecentlyDeployed = DevOpsTools.get_most_recent_deployment("EtherBlade", block.chainid);
        uint256 tokenId = vm.envOr("TOKEN_ID", uint256(1));
        trainBlade(mostRecentlyDeployed, tokenId);
    }

    function trainBlade(address contractAddress, uint256 tokenId) public {
        uint256 cost = EtherBlade(contractAddress).getTrainingCost(tokenId);
        vm.startBroadcast();
        EtherBlade(contractAddress).trainBlade{value: cost}(tokenId);
        vm.stopBroadcast();
        console.log("Trained EtherBlade #", tokenId);
    }
}
