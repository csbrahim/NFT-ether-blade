// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Script, console} from "forge-std/Script.sol";
import {EtherBlade} from "../src/EtherBlade.sol";
import {HelperConfig} from "./HelperConfig.s.sol";

contract DeployEtherBlade is Script {
    error DeployEtherBlade__DeployerNotSet();

    function run() external returns (EtherBlade, HelperConfig) {
        HelperConfig helperConfig = new HelperConfig();
        HelperConfig.NetworkConfig memory config = helperConfig.getConfig();

        if (config.deployer == address(0)) revert DeployEtherBlade__DeployerNotSet();

        // The broadcasting account must match `config.deployer` (same key via --private-key / --account).
        vm.startBroadcast(config.deployer);
        EtherBlade blade = new EtherBlade(config.mintPrice, config.maxSupply, config.trainingBaseCost);
        vm.stopBroadcast();

        console.log("EtherBlade deployed at:", address(blade));
        return (blade, helperConfig);
    }
}
