// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {EtherBlade} from "../../src/EtherBlade.sol";
import {DeployEtherBlade} from "../../script/DeployEtherBlade.s.sol";
import {MintBladeScript, TrainBladeScript} from "../../script/Interactions.s.sol";

contract InteractionsTest is Test {
    EtherBlade public blade;

    function setUp() public {
        DeployEtherBlade deployer = new DeployEtherBlade();
        (blade,) = deployer.run();
        vm.deal(DEFAULT_SENDER, 10 ether);
    }

    function test_ScriptInteractions_MintAndTrain() public {
        MintBladeScript mintScript = new MintBladeScript();
        mintScript.mintBlade(address(blade));

        assertEq(blade.balanceOf(DEFAULT_SENDER), 1);
        assertEq(blade.ownerOf(1), DEFAULT_SENDER);
        assertEq(address(blade).balance, blade.i_mintPrice());

        vm.warp(block.timestamp + 1 hours);

        TrainBladeScript trainScript = new TrainBladeScript();
        trainScript.trainBlade(address(blade), 1);

        EtherBlade.BladeStats memory stats = blade.getStats(1);
        assertEq(stats.level, 2);
        assertEq(stats.attackPower, 25);
        assertEq(address(blade).balance, blade.i_mintPrice() + blade.i_trainingBaseCost());
    }
}
