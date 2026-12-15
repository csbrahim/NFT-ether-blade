// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {HelperConfig} from "../../script/HelperConfig.s.sol";
import {DeployEtherBlade} from "../../script/DeployEtherBlade.s.sol";
import {EtherBlade} from "../../src/EtherBlade.sol";

contract HelperConfigTest is Test {
    function test_AnvilConfigDefault() public {
        HelperConfig config = new HelperConfig();
        HelperConfig.NetworkConfig memory c = config.getConfig();
        assertEq(c.deployer, config.ANVIL_DEFAULT_ACCOUNT());
        assertEq(c.mintPrice, 0.01 ether);
        assertEq(c.maxSupply, 5000);
        assertEq(c.trainingBaseCost, 0.0005 ether);
    }

    function test_SepoliaConfig() public {
        vm.chainId(11155111);
        HelperConfig config = new HelperConfig();
        HelperConfig.NetworkConfig memory c = config.getConfig();
        assertEq(c.deployer, 0xadeBd71604AC927D0ca67BDd99a3f9127192aeC9);
        assertEq(c.mintPrice, 0.01 ether);
        assertEq(c.maxSupply, 5000);
        assertEq(c.trainingBaseCost, 0.0005 ether);
    }

    function test_MainnetConfig() public {
        vm.chainId(1);
        HelperConfig config = new HelperConfig();
        HelperConfig.NetworkConfig memory c = config.getConfig();
        assertEq(c.deployer, address(0));
        assertEq(c.mintPrice, 0.01 ether);
    }

    function test_UnsupportedChainReverts() public {
        vm.chainId(8453); // Base
        vm.expectRevert(abi.encodeWithSelector(HelperConfig.HelperConfig__UnsupportedChain.selector, 8453));
        new HelperConfig();
    }

    function test_DeployUsesConfigValues() public {
        DeployEtherBlade deployer = new DeployEtherBlade();
        (EtherBlade blade, HelperConfig hc) = deployer.run();
        HelperConfig.NetworkConfig memory c = hc.getConfig();
        assertEq(blade.i_mintPrice(), c.mintPrice);
        assertEq(blade.i_maxSupply(), c.maxSupply);
        assertEq(blade.i_trainingBaseCost(), c.trainingBaseCost);
        assertEq(blade.owner(), c.deployer);
    }

    function test_DeployRevertsOnMainnetWithoutDeployer() public {
        vm.chainId(1);
        DeployEtherBlade deployer = new DeployEtherBlade();
        vm.expectRevert(DeployEtherBlade.DeployEtherBlade__DeployerNotSet.selector);
        deployer.run();
    }
}
